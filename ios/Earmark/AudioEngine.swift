import AVFoundation

/// What `Player` needs from AVPlayer. Tests swap in a fake, because a simulator can't be made
/// to break a stream at a chosen moment.
@MainActor
protocol AudioEngine: AnyObject {
    /// Twice a second while playing, and when the time jumps.
    var onTick: (() -> Void)? { get set }
    /// The loaded file played to its end.
    var onEnd: (() -> Void)? { get set }
    /// The loaded file became playable.
    var onReady: (() -> Void)? { get set }
    /// The loaded file can't be played any further; `status` is `.failed`.
    var onFail: (() -> Void)? { get set }

    var url: URL? { get }
    var status: AudioStatus { get }
    /// Seconds into the loaded file. A failed file reports 0.
    var time: Double { get }
    /// Length of the loaded file, NaN until it's known.
    var duration: Double { get }

    /// Swaps the audio file; nil unloads it.
    func load(_ url: URL?)
    func play(rate: Float)
    func setRate(_ rate: Float)
    func pause()
    /// `done` gets false when the seek didn't land.
    func seek(to seconds: Double, done: @escaping @MainActor (Bool) -> Void)
}

enum AudioStatus { case empty, loading, ready, failed }

@MainActor
final class AVPlayerEngine: AudioEngine {
    var onTick: (() -> Void)?
    var onEnd: (() -> Void)?
    var onReady: (() -> Void)?
    var onFail: (() -> Void)?

    private var player = AVPlayer()
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    /// The item stopped before its end. AVPlayer can still call such an item ready.
    private var broken = false

    init() {
        observePlayer()
        let center = NotificationCenter.default
        center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if self?.isCurrent(n) == true { self?.onEnd?() } }
        }
        center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(n) else { return }
                self.broken = true
                self.onFail?()
            }
        }
        // AVPlayer waits out a stall by itself, unless the item died with it.
        center.addObserver(forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(n), self.status == .failed else { return }
                self.onFail?()
            }
        }
    }

    var url: URL? { (player.currentItem?.asset as? AVURLAsset)?.url }

    var status: AudioStatus {
        guard let item = player.currentItem else { return .empty }
        if broken || player.status == .failed { return .failed }
        switch item.status {
        case .readyToPlay: return .ready
        case .failed: return .failed
        default: return .loading
        }
    }

    var time: Double { player.currentTime().seconds }
    var duration: Double { player.currentItem?.duration.seconds ?? .nan }

    func load(_ url: URL?) {
        broken = false
        if player.status == .failed { // A failed AVPlayer can't play anything again.
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            player = AVPlayer()
            observePlayer()
        }
        player.replaceCurrentItem(with: url.map { AVPlayerItem(url: $0) })
    }

    func play(rate: Float) { player.playImmediately(atRate: rate) }
    func setRate(_ rate: Float) { player.rate = rate }
    func pause() { player.pause() }

    func seek(to seconds: Double, done: @escaping @MainActor (Bool) -> Void) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            Task { @MainActor in done(finished) }
        }
    }

    private func isCurrent(_ n: Notification) -> Bool {
        guard let item = n.object as? AVPlayerItem else { return false }
        return item === player.currentItem
    }

    private func observePlayer() {
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onTick?() }
        }
        statusObserver = player.observe(\.currentItem?.status) { [weak self] _, _ in
            Task { @MainActor in
                // By now another item may be loaded, so look at the status again.
                switch self?.status {
                case .ready: self?.onReady?()
                case .failed: self?.onFail?()
                default: break
                }
            }
        }
    }
}
