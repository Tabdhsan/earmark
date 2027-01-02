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
    var streamURL: URL? { engine.url }

    private let engine: AudioEngine
    private var trackIndex = 0
    /// Counts seeks; `seeking` stays on until the latest one lands, so ticks can't report the old position.
    private var seekCount = 0
    private var seeking = false
    /// iOS took the audio away (a notification, a call). The position stays put until play or the interruption's end.
    private var interrupted = false
    /// A broken file is being loaded again. Nothing is saved until it's back at `position`.
    private var recovering = false
    private var recoveries = 0
    private var recoveredAt = 0.0
    private var retry: Task<Void, Never>?
    /// Keeps iOS from suspending the app between attempts on a locked phone, when no audio plays.
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    /// The book played to its end. Later saves must not mark it unfinished.
    private var atEnd = false
    private var saveCount = 0
    private var lastSave: Task<Void, Never>?
    private var lastSaved = Date.distantPast
    private var artwork: MPMediaItemArtwork?
    private weak var api: API?

    /// Waits before each attempt to load a broken file again.
    private let retryDelays: [Double]

    init(engine: AudioEngine? = nil, retryDelays: [Double] = [0, 1, 2, 5, 10]) {
        self.engine = engine ?? AVPlayerEngine()
        self.retryDelays = retryDelays
        self.engine.onTick = { [weak self] in self?.tick() }
        self.engine.onEnd = { [weak self] in self?.trackEnded() }
        self.engine.onReady = { [weak self] in self?.fileReady() }
        self.engine.onFail = { [weak self] in self?.fileFailed() }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.interruptionChanged(n) }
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
            resetRecovery()
            if let old = item, old.id != full.id { await saveNow() }
            // From here to seek() nothing awaits, so the old book's audio and position can't mix with the new book.
            resetRecovery()
            interrupted = false
            engine.pause()
            playing = false
            engine.load(nil)
            item = full
            tracks = BookMath.buildTracks(files)
            duration = BookMath.totalDuration(tracks)
            rate = UserDefaults.standard.object(forKey: "earmark.rate.\(full.id)") as? Float ?? 1
            let resume = (saved?.isFinished ?? false) ? 0 : (saved?.currentTime ?? 0)
            let loc = BookMath.locate(tracks, start ?? resume)
            // Before anything can throw: play and saves must never pair this book with the old position.
            position = BookMath.toGlobal(tracks, loc.trackIndex, loc.localTime)
            chapterIndex = BookMath.chapterIndex(chapters, position)
            atEnd = false
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            loadArtwork(api.coverURL(full.id))
            seek(to: position)
            play()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func play() {
        guard item != nil else { return }
        playing = true
        atEnd = false
        let broken = interrupted ? !inPlace : engine.status == .failed || engine.status == .empty || lostPlace
        if interrupted { activateSession() }
        interrupted = false
        if broken {
            resetRecovery()
            recover()
        } else {
            engine.play(rate: rate)
        }
        updateNowPlaying()
    }

    func pause() {
        engine.pause()
        playing = false
        updateNowPlaying()
        Task { await saveNow() }
    }

    func toggle() { playing ? pause() : play() }

    func skip(_ delta: Double) { seek(to: position + delta) }

    func seek(to global: Double) {
        guard !tracks.isEmpty else { return }
        resetRecovery()
        atEnd = false
        let loc = BookMath.locate(tracks, global)
        if loc.trackIndex != trackIndex || engine.status == .empty || engine.status == .failed {
            load(track: loc.trackIndex)
        }
        position = BookMath.toGlobal(tracks, loc.trackIndex, loc.localTime)
        chapterIndex = BookMath.chapterIndex(chapters, position)
        seekFile()
        if playing { engine.setRate(rate) }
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
        if playing { engine.setRate(r) }
        if let id = item?.id { UserDefaults.standard.set(r, forKey: "earmark.rate.\(id)") }
        updateNowPlaying()
    }

    func setSleep(_ mode: SleepMode) { sleep = mode }

    // MARK: Internals

    private func load(track i: Int) {
        guard let item, let api, tracks.indices.contains(i), let url = api.streamURL(item: item.id, ino: tracks[i].ino) else { return }
        trackIndex = i
        // A seek in the old file is over.
        seekCount += 1
        seeking = false
        engine.load(url)
    }

    /// Seeks the loaded file to `position`.
    private func seekFile() {
        guard tracks.indices.contains(trackIndex) else { return }
        seekCount += 1
        seeking = true
        let thisSeek = seekCount, early = engine.status != .ready
        engine.seek(to: position - tracks[trackIndex].startOffset) { [weak self] landed in
            guard let self, self.seekCount == thisSeek else { return }
            if early, !landed { return } // fileReady seeks again.
            self.seekDone(landed)
        }
    }

    private func seekDone(_ landed: Bool) {
        // While the file loads, fileReady seeks again. A failed one goes through fileFailed.
        guard engine.status == .ready else { return }
        if landed, !lostPlace {
            seeking = false
            if recovering { endRecovery() }
        } else if !interrupted { // Otherwise play or the interruption's end sorts it out.
            recover()
        }
    }

    // MARK: Recovery
    // After an interruption the file can be dead, or back at 0 while seeks don't land. Believing its time
    // put the book back at the start of the file, which is the start of a chapter (PLA-901).
    // So `position` is the truth: the file follows it, and may only move it forward.

    /// The file is earlier than `position` without anyone having asked for that.
    private var lostPlace: Bool {
        guard engine.status == .ready, tracks.indices.contains(trackIndex) else { return false }
        var expected = position - tracks[trackIndex].startOffset
        // The server's length can be a bit longer than the real file.
        if engine.duration.isFinite { expected = min(expected, engine.duration) }
        return engine.time < expected - 1
    }

    private var inPlace: Bool { engine.status == .ready && !seeking && !lostPlace }

    private func fileReady() {
        if seeking { seekFile() } else if recovering { endRecovery() }
    }

    private func fileFailed() {
        guard retry == nil, !interrupted else { return } // Already on it, or it waits for the interruption's end.
        if playing { recover() } else if recovering { endRecovery() }
    }

    /// Loads the file again at `position`, waiting a bit longer each time. Gives up after the last delay.
    private func recover() {
        guard item != nil, !tracks.isEmpty else { return }
        guard recoveries < retryDelays.count else {
            engine.pause()
            seekCount += 1
            seeking = false
            engine.load(nil)
            playing = false
            error = "Playback stopped because the audio couldn't be loaded. Press play to try again."
            endRecovery()
            return
        }
        recovering = true
        recoveredAt = position
        let delay = retryDelays[recoveries]
        recoveries += 1
        engine.pause() // It may be playing from the wrong place.
        beginBackgroundTask()
        updateNowPlaying()
        guard delay > 0 else { return reload() }
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.retry = nil
            self?.reload()
        }
    }

    private func reload() {
        load(track: BookMath.locate(tracks, position).trackIndex)
        seekFile()
        if playing {
            activateSession()
            engine.play(rate: rate)
        }
    }

    private func endRecovery() {
        recovering = false
        endBackgroundTask()
        updateNowPlaying()
        // Pausing during the recovery didn't save. While playing, the next tick does.
        if !playing { Task { await saveNow() } }
    }

    private func resetRecovery() {
        retry?.cancel()
        retry = nil
        recovering = false
        recoveries = 0
        endBackgroundTask()
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func activateSession() { try? AVAudioSession.sharedInstance().setActive(true) }

    private func tick() {
        guard item != nil, !seeking, !interrupted, !recovering, engine.status == .ready, engine.time.isFinite else { return }
        if lostPlace {
            if playing { recover() }
            return
        }
        move(to: BookMath.toGlobal(tracks, trackIndex, engine.time))
        // Only real progress earns new attempts, or a file that always breaks at the same spot would retry forever.
        if recoveries > 0, position > recoveredAt + 10 { recoveries = 0 }
        if case .timer(let end) = sleep, Date() >= end { sleep = .off; pause() }
        if playing, Date().timeIntervalSince(lastSaved) > 15 { Task { await saveNow() } }
    }

    /// Playback reached `global` by itself.
    private func move(to global: Double) {
        position = global
        let newChapter = BookMath.chapterIndex(chapters, position)
        guard newChapter != chapterIndex else { return }
        let finished = chapterIndex
        chapterIndex = newChapter
        if sleep == .endOfChapter, finished >= 0, playing { sleep = .off; pause() }
        updateNowPlaying()
    }

    private func trackEnded() {
        if trackIndex + 1 < tracks.count {
            load(track: trackIndex + 1)
            move(to: tracks[trackIndex].startOffset)
            if playing { engine.play(rate: rate) }
        } else {
            playing = false
            position = duration
            atEnd = true
            Task { await saveNow() }
            updateNowPlaying()
        }
    }

    private func interruptionChanged(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            // The last tick can be half a second old.
            if item != nil, !interrupted, !recovering, inPlace, engine.time.isFinite {
                position = BookMath.toGlobal(tracks, trackIndex, engine.time)
            }
            interrupted = true
            resetRecovery()
            engine.pause()
            playing = false
            updateNowPlaying()
        } else {
            interrupted = true // So play checks the file even if the start of the interruption never came.
            let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) { return play() }
            interrupted = false
            if !inPlace {
                resetRecovery()
                recover()
            }
        }
    }

    /// Saves go out one at a time, so a slow old one can't land on top of a newer one.
    func saveNow() async {
        guard let item, let api, duration > 0, !recovering || atEnd else { return }
        lastSaved = Date()
        saveCount += 1
        let n = saveCount, finished = atEnd, previous = lastSave, current = self.position, total = self.duration
        let save = Task {
            await previous?.value
            // Something newer is waiting already. The end of a book and the last save of another book still count.
            guard n == saveCount || finished || self.item?.id != item.id else { return }
            await api.saveProgress(item.id, current: current, duration: total, finished: finished)
        }
        lastSave = save
        await save.value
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
            MPNowPlayingInfoPropertyPlaybackRate: playing && !recovering ? Double(rate) : 0,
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
