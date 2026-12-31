import AVFoundation
import MediaPlayer
import UIKit

enum SleepMode: Equatable {
    case off
    case timer(endsAt: Date)
    case endOfChapter
}

/// The audio engine: one AVPlayer that swaps files as the global position crosses
/// track boundaries, with background audio, lock-screen controls and progress sync.
@MainActor
final class Player: ObservableObject {
    @Published private(set) var item: AbsLibraryItem?
    @Published private(set) var playing = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var chapterIndex = -1
    @Published private(set) var loading = false
    @Published var error: String?
    @Published private(set) var rate: Float = 1
    @Published private(set) var sleep: SleepMode = .off
    @Published var skipBack: Double = UserDefaults.standard.object(forKey: "earmark.skipBack") as? Double ?? 15 {
        didSet { UserDefaults.standard.set(skipBack, forKey: "earmark.skipBack"); updateRemoteSkip() }
    }
    @Published var skipForward: Double = UserDefaults.standard.object(forKey: "earmark.skipFwd") as? Double ?? 30 {
        didSet { UserDefaults.standard.set(skipForward, forKey: "earmark.skipFwd"); updateRemoteSkip() }
    }

    private(set) var tracks: [Track] = []
    var chapters: [AbsChapter] { item?.media.chapters ?? [] }
    var currentChapter: AbsChapter? { chapters.indices.contains(chapterIndex) ? chapters[chapterIndex] : nil }

    /// The audio file loaded right now, if any.
    var streamURL: URL? { (player.currentItem?.asset as? AVURLAsset)?.url }

    private let player = AVPlayer()
    private var trackIndex = 0
    /// Counts seeks; `seeking` stays on until the latest one lands, so ticks can't report the old position.
    private var seekCount = 0
    private var seeking = false
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lastSaved = Date.distantPast
    private var artwork: MPMediaItemArtwork?
    private weak var api: API?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.trackEnded(n.object as? AVPlayerItem) }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.interrupted(n) }
        }
        setupRemoteCommands()
    }

    // MARK: Open / transport

    /// Opens a book and plays it from `start`, or from the saved position when `start` is nil.
    func open(_ summary: AbsLibraryItem, api: API, at start: Double? = nil) async {
        guard !loading else { return } // A second tap must not override the first one's position.
        self.api = api
        loading = true
        error = nil
        defer { loading = false }
        do {
            let full = try await api.item(summary.id)
            let files = full.media.audioFiles ?? []
            guard !files.isEmpty else { error = "This book has no audio files."; return }
            let saved = await api.progress(full.id)
            if let old = item, old.id != full.id { await saveNow() }
            // From here to seek() nothing awaits, so the old book's audio and position can't mix with the new book.
            player.pause()
            playing = false
            player.replaceCurrentItem(with: nil)
            item = full
            tracks = BookMath.buildTracks(files)
            duration = BookMath.totalDuration(tracks)
            rate = UserDefaults.standard.object(forKey: "earmark.rate.\(full.id)") as? Float ?? 1
            let resume = (saved?.isFinished ?? false) ? 0 : (saved?.currentTime ?? 0)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            loadArtwork(api.coverURL(full.id))
            seek(to: start ?? resume)
            play()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func play() {
        guard item != nil else { return }
        player.playImmediately(atRate: rate)
        playing = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        playing = false
        updateNowPlaying()
        Task { await saveNow() }
    }

    func toggle() { playing ? pause() : play() }

    func skip(_ delta: Double) { seek(to: position + delta) }

    func seek(to global: Double) {
        guard !tracks.isEmpty else { return }
        let loc = BookMath.locate(tracks, global)
        if loc.trackIndex != trackIndex || player.currentItem == nil {
            load(track: loc.trackIndex)
        }
        seekCount += 1
        seeking = true
        let thisSeek = seekCount
        player.seek(to: CMTime(seconds: loc.localTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in if self?.seekCount == thisSeek { self?.seeking = false } }
        }
        position = BookMath.toGlobal(tracks, loc.trackIndex, loc.localTime)
        chapterIndex = BookMath.chapterIndex(chapters, position)
        if playing { player.rate = rate }
        updateNowPlaying()
    }

    func previousChapter() {
        guard let c = currentChapter else { return seek(to: 0) }
        // Within the first 3 s of a chapter, go to the previous one; otherwise restart this one.
        if position - c.start < 3, chapterIndex > 0 { seek(to: chapters[chapterIndex - 1].start) } else { seek(to: c.start) }
    }

    func nextChapter() {
        guard chapterIndex + 1 < chapters.count else { return }
        seek(to: chapters[chapterIndex + 1].start)
    }

    func setRate(_ r: Float) {
        rate = r
        if playing { player.rate = r }
        if let id = item?.id { UserDefaults.standard.set(r, forKey: "earmark.rate.\(id)") }
        updateNowPlaying()
    }

    func setSleep(_ mode: SleepMode) { sleep = mode }

    // MARK: Internals

    private func load(track i: Int) {
        guard let item, let api, tracks.indices.contains(i), let url = api.streamURL(item: item.id, ino: tracks[i].ino) else { return }
        trackIndex = i
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    private func tick(_ local: Double) {
        guard item != nil, !seeking, local.isFinite, player.currentItem != nil else { return }
        position = BookMath.toGlobal(tracks, trackIndex, local)
        let newChapter = BookMath.chapterIndex(chapters, position)
        if newChapter != chapterIndex {
            let finished = chapterIndex
            chapterIndex = newChapter
            if sleep == .endOfChapter, finished >= 0, playing { sleep = .off; pause() }
            updateNowPlaying()
        }
        if case .timer(let end) = sleep, Date() >= end { sleep = .off; pause() }
        if playing, Date().timeIntervalSince(lastSaved) > 15 { Task { await saveNow() } }
    }

    private func trackEnded(_ ended: AVPlayerItem?) {
        guard ended === player.currentItem else { return }
        if trackIndex + 1 < tracks.count {
            load(track: trackIndex + 1)
            if playing { player.playImmediately(atRate: rate) }
        } else {
            playing = false
            position = duration
            Task { await saveNow(finished: true) }
            updateNowPlaying()
        }
    }

    private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began { playing = false; updateNowPlaying() }
        else if let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) { play() }
    }

    func saveNow(finished: Bool = false) async {
        guard let item, let api, duration > 0 else { return }
        lastSaved = Date()
        await api.saveProgress(item.id, current: position, duration: duration, finished: finished)
    }

    // MARK: Lock screen / Control Center

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.play() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.toggle() }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(-(self?.skipBack ?? 15)) }; return .success }
        c.skipForwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(self?.skipForward ?? 30) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: e.positionTime) }
            return .success
        }
        c.nextTrackCommand.isEnabled = false
        c.previousTrackCommand.isEnabled = false
        updateRemoteSkip()
    }

    private func updateRemoteSkip() {
        let c = MPRemoteCommandCenter.shared()
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBack)]
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForward)]
    }

    private func updateNowPlaying() {
        guard let item else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentChapter?.title ?? item.title,
            MPMediaItemPropertyAlbumTitle: item.title,
            MPMediaItemPropertyArtist: item.author,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(rate) : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(_ url: URL?) {
        artwork = nil
        guard let url else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) else { return }
            artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            updateNowPlaying()
        }
    }
}
