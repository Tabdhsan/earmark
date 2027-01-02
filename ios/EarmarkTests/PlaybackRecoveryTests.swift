import AVFoundation
import XCTest
@testable import Earmark

/// PLA-901: a notification interrupted *Ready Player One*, and from then on playback and every scrub
/// snapped back to the start of the chapter. The book has one audio file per chapter, so that's the
/// start of the file. The fixture has the book's real lengths from chapter 37 on.
@MainActor
final class PlaybackRecoveryTests: XCTestCase {
    private let chapter38 = 54477.33, chapter39 = 55833.66, outro = 56409.35, bookEnd = 56444.35
    private let midChapter38 = 55000.0

    private var player: Player!
    private var engine: FakeEngine!
    private let api = API(server: URL(string: "http://rpo.test")!, token: "t")

    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: "earmark.rate.rpo")
        StubRPO.saves = []
        StubRPO.lastFinished = false
        StubRPO.firstSaveDelay = 0
        StubRPO.savedPosition = midChapter38
        URLProtocol.registerClass(StubRPO.self)
        engine = FakeEngine()
        player = Player(engine: engine, retryDelays: [0, 0.01, 0.01])
    }

    override func tearDown() async throws {
        player.pause()
        await pass(0.05)
        URLProtocol.unregisterClass(StubRPO.self)
        UserDefaults.standard.removeObject(forKey: "earmark.rate.rpo")
    }

    // MARK: Interruptions

    func testAnInterruptionThatBreaksTheStreamResumesWhereItWas() async throws {
        try await openAndPlay()
        interrupt()
        XCTAssertFalse(player.playing)
        engine.breakStream()
        engine.onTick?()
        endInterruption(shouldResume: true)
        await pass()
        engine.finishLoading()
        XCTAssertTrue(player.playing)
        XCTAssertEqual(engine.rate, 1)
        await assertStillInChapter38()
    }

    func testAnInterruptionWithoutResumeStaysPausedWhereItWas() async throws {
        try await openAndPlay()
        interrupt()
        engine.breakStream()
        endInterruption(shouldResume: false)
        await pass()
        engine.finishLoading()
        engine.onTick?()
        XCTAssertFalse(player.playing)
        XCTAssertEqual(engine.rate, 0)
        player.play()
        await assertStillInChapter38()
    }

    // iOS doesn't promise an end for every interruption, so play has to recover by itself.
    func testPlayRecoversWhenTheInterruptionNeverEnds() async throws {
        try await openAndPlay()
        interrupt()
        engine.breakStream()
        player.play()
        await pass()
        engine.finishLoading()
        await assertStillInChapter38()
    }

    func testAnInterruptionThatRewindsTheStreamResumesWhereItWas() async throws {
        try await openAndPlay()
        interrupt()
        engine.time = 0 // Still "ready", but back at the start of the file.
        engine.onTick?()
        endInterruption(shouldResume: true)
        await pass()
        engine.finishLoading()
        await assertStillInChapter38()
    }

    func testAHarmlessInterruptionKeepsTheLoadedFile() async throws {
        try await openAndPlay()
        let loads = engine.loads.count
        interrupt()
        endInterruption(shouldResume: true)
        XCTAssertTrue(player.playing)
        XCTAssertEqual(engine.rate, 1)
        XCTAssertEqual(engine.loads.count, loads)
        await assertStillInChapter38()
    }

    // MARK: Broken files

    func testAFileThatBreaksMidTrackIsLoadedAgainAtTheSamePlace() async throws {
        try await openAndPlay()
        engine.breakStream()
        engine.onTick?()
        await pass()
        XCTAssertEqual(engine.loads.suffix(2), ["ino38", "ino38"])
        engine.finishLoading()
        XCTAssertTrue(player.playing)
        await assertStillInChapter38()
    }

    func testScrubbingLandsAfterAnInterruptionBrokeTheStream() async throws {
        try await openAndPlay()
        interrupt()
        engine.breakStream()
        player.seek(to: 55200)
        await pass()
        engine.finishLoading()
        player.play()
        await pass()
        engine.finishLoading()
        engine.onTick?()
        XCTAssertEqual(player.position, 55200, accuracy: 1)
        XCTAssertEqual(engine.time, 55200 - chapter38, accuracy: 1)
    }

    func testNothingIsSavedWhileRecovering() async throws {
        try await openAndPlay()
        engine.breakStream()
        await pass()
        StubRPO.saves = []
        await player.saveNow()
        XCTAssertEqual(StubRPO.saves, [])
        engine.finishLoading()
        await player.saveNow()
        XCTAssertEqual(StubRPO.saves.last ?? 0, midChapter38, accuracy: 1)
    }

    func testAFileThatStaysBrokenStopsWithAnErrorAndKeepsThePlace() async throws {
        try await openAndPlay()
        let loads = engine.loads.count
        for _ in 0..<10 {
            engine.breakStream()
            await pass(0.03)
        }
        XCTAssertEqual(engine.loads.count - loads, 3, "one load for each retry delay")
        XCTAssertFalse(player.playing)
        XCTAssertNotNil(player.error)
        XCTAssertEqual(player.position, midChapter38, accuracy: 1)
        // Play tries again from the same place.
        player.play()
        await pass()
        engine.finishLoading()
        await assertStillInChapter38()
    }

    func testTheWrongPlaceIsSilentWhileItWaitsForTheNextAttempt() async throws {
        player = Player(engine: engine, retryDelays: [0, 60])
        try await openAndPlay()
        engine.breakStream()
        await pass()
        engine.finishLoading()
        XCTAssertEqual(engine.rate, 1)
        engine.time = 0
        engine.onTick?()
        XCTAssertEqual(engine.rate, 0)
        XCTAssertEqual(player.position, midChapter38, accuracy: 1)
    }

    func testAFileThatDropsSeeksWhileLoadingStillResumesInPlace() async throws {
        engine.dropsEarlySeeks = true
        try await openAndPlay()
        XCTAssertEqual(engine.loads, ["ino38"])
        await assertStillInChapter38()
    }

    // The server's length can be longer than what the file really plays.
    func testSeekingPastTheRealEndOfAFileIsNotAFailure() async throws {
        try await openAndPlay()
        let loads = engine.loads.count
        engine.duration = 1350
        player.seek(to: chapter39 - 1)
        engine.onTick?()
        XCTAssertEqual(engine.loads.count, loads)
        XCTAssertEqual(player.position, chapter38 + 1350, accuracy: 0.01)
    }

    // MARK: Track changes and resume

    // The reported night: a notification in chapter 38, then the chapter plays to its end.
    func testAfterAnInterruptionTheChapterStillEndsInTheNextOne() async throws {
        try await openAndPlay()
        interrupt()
        engine.breakStream()
        endInterruption(shouldResume: true)
        await pass()
        engine.finishLoading()
        await assertStillInChapter38()
        engine.time = 1356
        engine.onTick?()
        engine.onEnd?()
        engine.finishLoading()
        engine.time = 0.5
        engine.onTick?()
        await player.saveNow()
        XCTAssertEqual(engine.loads.last, "ino39")
        XCTAssertEqual(player.position, chapter39 + 0.5, accuracy: 0.01)
        XCTAssertEqual(player.currentChapter?.title, "Chapter 39")
        XCTAssertGreaterThanOrEqual(StubRPO.saves.min() ?? 0, midChapter38 - 1)
    }

    func testAnInterruptionAfterTheEndKeepsTheBookFinished() async throws {
        StubRPO.savedPosition = bookEnd - 1
        try await openAndPlay()
        engine.onEnd?()
        for _ in 0..<100 where !StubRPO.lastFinished { await pass() }
        interrupt()
        engine.breakStream()
        endInterruption(shouldResume: false)
        engine.finishLoading()
        await player.saveNow()
        XCTAssertTrue(StubRPO.lastFinished)
    }

    func testTheEndOfAFileContinuesIntoTheNextOne() async throws {
        StubRPO.savedPosition = chapter39 - 1
        try await openAndPlay()
        player.setRate(1.5)
        engine.onEnd?()
        XCTAssertEqual(engine.loads.last, "ino39")
        XCTAssertEqual(player.position, chapter39, accuracy: 0.01)
        engine.onTick?() // Before the new file is ready.
        engine.finishLoading()
        XCTAssertEqual(engine.rate, 1.5)
        engine.time = 0.5
        engine.onTick?()
        XCTAssertEqual(player.position, chapter39 + 0.5, accuracy: 0.01)
        XCTAssertEqual(player.currentChapter?.title, "Chapter 39")
        await player.saveNow()
        XCTAssertGreaterThanOrEqual(StubRPO.saves.min() ?? 0, chapter39 - 1)
        XCTAssertEqual(StubRPO.saves.last ?? 0, chapter39 + 0.5, accuracy: 0.01)
    }

    func testANextFileThatFailsToLoadDoesNotGoBack() async throws {
        StubRPO.savedPosition = chapter39 - 1
        try await openAndPlay()
        engine.onEnd?()
        engine.breakStream()
        await pass()
        engine.finishLoading()
        engine.time = 0.5
        engine.onTick?()
        XCTAssertEqual(engine.loads.suffix(2), ["ino39", "ino39"])
        XCTAssertEqual(player.position, chapter39 + 0.5, accuracy: 0.01)
    }

    func testSleepAtTheEndOfTheChapterStopsAtTheNextFile() async throws {
        StubRPO.savedPosition = chapter39 - 1
        try await openAndPlay()
        player.setSleep(.endOfChapter)
        engine.onEnd?()
        engine.finishLoading()
        engine.time = 0.5
        engine.onTick?()
        XCTAssertFalse(player.playing)
        XCTAssertEqual(engine.rate, 0)
        XCTAssertEqual(player.sleep, .off)
        XCTAssertEqual(player.position, chapter39, accuracy: 1)
    }

    func testTheEndOfTheLastFileFinishesTheBook() async throws {
        StubRPO.savedPosition = bookEnd - 1
        try await openAndPlay()
        engine.onEnd?()
        for _ in 0..<100 where !StubRPO.lastFinished { await pass() }
        XCTAssertFalse(player.playing)
        XCTAssertEqual(player.position, bookEnd, accuracy: 0.01)
        XCTAssertEqual(StubRPO.saves.last ?? 0, bookEnd, accuracy: 0.01)
        XCTAssertTrue(StubRPO.lastFinished)
    }

    func testResumingInALaterFileOpensThatFile() async throws {
        StubRPO.savedPosition = 56000
        try await openAndPlay()
        XCTAssertEqual(engine.loads, ["ino39"])
        XCTAssertEqual(engine.time, 166.34, accuracy: 0.01)
        XCTAssertEqual(player.position, 56000, accuracy: 0.01)
        XCTAssertEqual(player.currentChapter?.title, "Chapter 39")
    }

    // MARK: Saves

    func testASlowOldSaveCannotOverwriteANewerOne() async throws {
        try await openAndPlay()
        StubRPO.saves = []
        StubRPO.firstSaveDelay = 0.3
        let old = Task { await self.player.saveNow() }
        await pass(0.05)
        player.seek(to: 55500)
        await player.saveNow()
        await old.value
        await pass(0.4)
        XCTAssertEqual(StubRPO.saves.last ?? 0, 55500, accuracy: 0.01)
    }

    // MARK: Helpers

    /// Opens the book at the saved position and lets it play for a moment.
    private func openAndPlay() async throws {
        await player.open(try await api.item("rpo"), api: api)
        XCTAssertNil(player.error)
        engine.finishLoading()
        engine.onTick?()
        await player.saveNow()
        await pass()
    }

    private func assertStillInChapter38(file: StaticString = #filePath, line: UInt = #line) async {
        engine.onTick?()
        await player.saveNow()
        XCTAssertEqual(player.position, midChapter38, accuracy: 1, file: file, line: line)
        XCTAssertEqual(engine.time, midChapter38 - chapter38, accuracy: 1, file: file, line: line)
        XCTAssertEqual(player.currentChapter?.title, "Chapter 38", file: file, line: line)
        XCTAssertGreaterThanOrEqual(StubRPO.saves.min() ?? 0, midChapter38 - 1, "a save went back", file: file, line: line)
    }

    private func interrupt() { post(.began, []) }
    private func endInterruption(shouldResume: Bool) { post(.ended, shouldResume ? .shouldResume : []) }

    private func post(_ type: AVAudioSession.InterruptionType, _ options: AVAudioSession.InterruptionOptions) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
            AVAudioSessionInterruptionOptionKey: options.rawValue,
        ])
    }

    private func pass(_ seconds: Double = 0.03) async { try? await Task.sleep(for: .seconds(seconds)) }
}

/// Breaks the way PLA-901 describes: the file is back at 0 and seeks on it don't land.
@MainActor
private final class FakeEngine: AudioEngine {
    var onTick: (() -> Void)?
    var onEnd: (() -> Void)?
    var onReady: (() -> Void)?
    var onFail: (() -> Void)?
    private(set) var url: URL?
    private(set) var status = AudioStatus.empty
    var time = 0.0
    var duration = Double.nan
    /// Seeks sent while the file loads are lost.
    var dropsEarlySeeks = false
    private(set) var rate: Float = 0
    /// The ino of every file loaded so far.
    private(set) var loads: [String] = []
    private var pending: (target: Double, done: @MainActor (Bool) -> Void)?

    func load(_ url: URL?) {
        self.url = url
        time = 0
        status = url == nil ? .empty : .loading
        if let url { loads.append(url.lastPathComponent) }
        drop()
    }
    func play(rate: Float) { self.rate = rate }
    func setRate(_ rate: Float) { self.rate = rate }
    func pause() { rate = 0 }

    func seek(to seconds: Double, done: @escaping @MainActor (Bool) -> Void) {
        drop()
        switch status {
        case .ready: time = duration.isFinite ? min(seconds, duration) : seconds; done(true)
        case .loading: pending = (seconds, done)
        case .empty, .failed: done(false)
        }
    }

    func finishLoading() {
        guard status == .loading else { return }
        status = .ready
        if dropsEarlySeeks { drop() } else if let p = pending { pending = nil; time = p.target; p.done(true) }
        onReady?()
    }

    func breakStream() {
        guard status != .empty else { return }
        status = .failed
        time = 0
        drop()
        onFail?()
    }

    private func drop() {
        let p = pending
        pending = nil
        p?.done(false)
    }
}

private final class StubRPO: URLProtocol {
    private struct Save: Decodable { let currentTime: Double; let isFinished: Bool }
    nonisolated(unsafe) static var savedPosition = 0.0
    /// Positions in the order the server applied them.
    nonisolated(unsafe) static var saves: [Double] = []
    nonisolated(unsafe) static var lastFinished = false
    nonisolated(unsafe) static var firstSaveDelay = 0.0

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "rpo.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url!.path
        if request.httpMethod == "PATCH" {
            let save = try! JSONDecoder().decode(Save.self, from: body())
            let delay = Self.firstSaveDelay
            Self.firstSaveDelay = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                Self.saves.append(save.currentTime)
                Self.lastFinished = save.isFinished
                self.respond("{}")
            }
        } else if path.hasPrefix("/api/me/progress/") {
            respond(#"{"libraryItemId":"rpo","currentTime":\#(Self.savedPosition),"duration":56444.35,"progress":0.9,"isFinished":false}"#)
        } else if path == "/api/items/rpo" {
            // Everything before chapter 37 is one file here.
            respond("""
            {"id":"rpo","media":{"duration":56444.35,"metadata":{"title":"Ready Player One"},
            "chapters":[{"id":0,"start":0,"end":53003.45,"title":"Chapters 1-36"},
            {"id":1,"start":53003.45,"end":54477.33,"title":"Chapter 37"},
            {"id":2,"start":54477.33,"end":55833.66,"title":"Chapter 38"},
            {"id":3,"start":55833.66,"end":56409.35,"title":"Chapter 39"},
            {"id":4,"start":56409.35,"end":56444.35,"title":"Outro"}],
            "audioFiles":[{"index":37,"ino":"ino1","duration":53003.45},
            {"index":38,"ino":"ino37","duration":1473.88},
            {"index":39,"ino":"ino38","duration":1356.33},
            {"index":40,"ino":"ino39","duration":575.69},
            {"index":41,"ino":"ino40","duration":35}]}}
            """)
        } else {
            respond("", status: 404)
        }
    }

    private func respond(_ text: String, status: Int = 200) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands a protocol the body as a stream.
    private func body() -> Data {
        guard let s = request.httpBodyStream else { return request.httpBody ?? Data() }
        s.open()
        defer { s.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let n = s.read(&buffer, maxLength: buffer.count), n > 0 { data.append(buffer, count: n) }
        return data
    }
}
