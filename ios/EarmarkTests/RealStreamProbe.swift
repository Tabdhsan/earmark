import AVFoundation
import Network
import XCTest
@testable import Earmark

/// Temporary evidence for PLA-901: the real AVPlayer, streaming from a local server that breaks mid-file.
@MainActor
final class RealStreamProbe: XCTestCase {
    func testProbe() async throws {
        let server = try WavServer()
        try await Task.sleep(for: .seconds(1))
        let api = API(server: URL(string: "http://127.0.0.1:\(server.port)")!, token: "t")
        let engine = AVPlayerEngine()
        let player = Player(engine: engine)
        func log(_ s: String) { print("PROBE \(s): status=\(engine.status) fileTime=\(engine.time) position=\(player.position) playing=\(player.playing) saves=\(server.saves.map { $0.components(separatedBy: "currentTime\":").last!.prefix(7) }) error=\(player.error ?? "-")") }
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func post(_ t: AVAudioSession.InterruptionType, _ o: UInt) {
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: t.rawValue, AVAudioSessionInterruptionOptionKey: o])
        }
        await player.open(try await api.item("x"), api: api, at: 600)
        await wait(4); log("1 playing file 1")
        server.broken = true
        player.seek(to: 1600); await wait(1); log("2 server broken, sought to 1600 in file 2 (starts at 1000)")
        player.seek(to: 1700); await wait(1); log("3 scrubbed to 1700")
        post(.began, 0); await wait(1); log("4 interruption began")
        server.broken = false
        post(.ended, 1); await wait(6); log("5 server fine, interruption ended")
        player.seek(to: 1800); await wait(4); log("6 scrubbed to 1800")
        await player.saveNow(); log("7 saved")
        player.pause()
    }
}

/// Two silent WAV files (1000 s and 1400 s, 44.1 kHz stereo) with byte ranges, plus the two JSON routes.
private final class WavServer: @unchecked Sendable {
    let listener: NWListener
    var broken = false
    var saves: [String] = []
    var port: UInt16 { listener.port?.rawValue ?? 0 }
    private let q = DispatchQueue(label: "wav")

    init() throws {
        listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.q); self.read(c, Data()) }
        listener.start(queue: q)
    }

    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, done, err in
            let all = had + (d ?? Data())
            guard let head = all.range(of: Data("\r\n\r\n".utf8)) else { if !done && err == nil { self.read(c, all) } else { c.cancel() }; return }
            let text = String(decoding: all[..<head.lowerBound], as: UTF8.self)
            if text.hasPrefix("PATCH"), !all.suffix(1).elementsEqual(Data("}".utf8)) { self.read(c, all); return }
            self.answer(c, text, String(decoding: all[head.upperBound...], as: UTF8.self))
        }
    }

    private func answer(_ c: NWConnection, _ head: String, _ body: String) {
        let path = head.split(separator: " ")[1]
        if head.hasPrefix("PATCH") { saves.append(body); return send(c, "200 OK", "application/json", Data("{}".utf8)) }
        if path.contains("/file/") {
            if broken { return send(c, "404 Not Found", "text/plain", Data()) }
            return file(c, head, seconds: path.contains("f1") ? 1000 : 1400)
        }
        if path.contains("progress") { return send(c, "404 Not Found", "text/plain", Data()) }
        send(c, "200 OK", "application/json", Data(#"{"id":"x","media":{"metadata":{"title":"X"},"chapters":[{"id":0,"start":0,"end":1000,"title":"1"},{"id":1,"start":1000,"end":2400,"title":"2"}],"audioFiles":[{"index":1,"ino":"f1","duration":1000},{"index":2,"ino":"f2","duration":1400}]}}"#.utf8))
    }

    private func file(_ c: NWConnection, _ head: String, seconds: Int) {
        let bytes = seconds * 176_400, total = bytes + 44
        var h = Data("RIFF".utf8)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { h.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { h.append(contentsOf: $0) } }
        u32(bytes + 36); h.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(2); u32(44100); u32(176_400); u16(4); u16(16); h.append(Data("data".utf8)); u32(bytes)
        var from = 0, to = total - 1
        if let line = head.components(separatedBy: "\r\n").first(where: { $0.lowercased().hasPrefix("range: bytes=") }) {
            let p = line.dropFirst(13).split(separator: "-", omittingEmptySubsequences: false)
            from = Int(p[0]) ?? 0
            if p.count > 1, let t = Int(p[1]) { to = min(t, total - 1) }
        }
        let out = "HTTP/1.1 206 Partial Content\r\nContent-Type: audio/wav\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(from)-\(to)/\(total)\r\nContent-Length: \(to - from + 1)\r\nConnection: close\r\n\r\n"
        c.send(content: Data(out.utf8), completion: .contentProcessed { _ in self.stream(c, h, from, to) })
    }

    private func stream(_ c: NWConnection, _ h: Data, _ at: Int, _ to: Int) {
        if broken { return c.cancel() }
        if at > to { return c.send(content: nil, isComplete: true, completion: .contentProcessed { _ in c.cancel() }) }
        let n = min(65536, to - at + 1)
        var d = at < h.count ? Data(h[at..<min(h.count, at + n)]) : Data()
        d.append(Data(count: n - d.count))
        c.send(content: d, completion: .contentProcessed { e in if e == nil { self.stream(c, h, at + n, to) } else { c.cancel() } })
    }

    private func send(_ c: NWConnection, _ status: String, _ type: String, _ body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
    }
}
