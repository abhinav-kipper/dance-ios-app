import AVFoundation
import Observation
import QuartzCore
import RepasoCore

/// Playback, mark state and scrubbing for Cut mode. One thing moves the time at any moment: the finger on the strip
/// (from touch to the end of its momentum), or the player. A finger always wins, and the video stays where it's left.
@Observable @MainActor
final class CutModel {
    let player = AVPlayer()
    let duration: Double
    private(set) var time: Double = 0
    private(set) var isPlaying = false
    private(set) var missingFile = false
    var session: CutSession
    var selectedID: UUID?
    /// Live range while a trim handle is dragged (saved on release).
    private(set) var draftRange: ClosedRange<Double>?
    /// The time in the middle of the strip while a handle is dragged: the strip holds still and the video shows the edge.
    private(set) var trimCenter: Double?
    /// Seconds across the filmstrip; pinching the strip changes it.
    var visibleSeconds: Double
    /// The strip is being moved or a handle dragged: the video follows the finger, not the other way round.
    private(set) var isScrubbing = false
    @ObservationIgnored let frames: StripFrames

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var seeks = SeekChain()
    /// Play was asked for while a seek was on its way: it starts from where that lands.
    @ObservationIgnored private var playAfterSeek = false
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// How long this video takes to show an exact frame, and how fast the finger moves: together they decide how
    /// exact a frame has to be while dragging.
    @ObservationIgnored private var exactLatency = 0.03
    @ObservationIgnored private var scrubSpeed = 0.0
    @ObservationIgnored private var lastScrub = (time: 0.0, at: 0.0)

    init(recording: Recording, videos: VideoStore) {
        duration = recording.duration
        session = CutSession(duration: recording.duration)
        visibleSeconds = CutStrip.visible(fitting: nil, duration: recording.duration)
        let url = videos.url(for: recording.fileName)
        frames = StripFrames(url: url, duration: recording.duration)
        missingFile = !FileManager.default.fileExists(atPath: url.path)
        player.automaticallyWaitsToMinimizeStalling = false
        if !missingFile {
            let item = AVPlayerItem(url: url)
            item.audioTimePitchAlgorithm = .timeDomain
            player.replaceCurrentItem(with: item)
            Task { [weak self] in
                if let guess = await Self.expectedLatency(of: item.asset) { self?.exactLatency = guess }
            }
        }
        // Off the main thread: setCategory can block while another player holds the session.
        Task.detached(priority: .userInitiated) {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        }
        // 60 Hz, so the strip glides with playback rather than stepping after it.
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            let seconds = t.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }
    }

    // MARK: Transport

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard !missingFile else { return }
        if time >= duration - 0.05 {
            seek(0)
        } else if isScrubbing || seeks.needsSettling {
            seek(time)   // takes over from a strip that's still gliding, from the exact frame under the playhead
        }
        isPlaying = true
        if seeks.isSeeking { playAfterSeek = true } else { player.play() }
    }

    func pause() {
        playAfterSeek = false
        player.pause()
        isPlaying = false
    }

    /// Moves to exactly `t`, taking over from the strip if it was moving.
    func seek(_ t: Double) {
        isScrubbing = false
        move(to: t, tolerance: 0)
    }

    // MARK: Scrubbing

    /// A finger is on the strip: the video pauses, and stays paused where the finger leaves it.
    func beginScrub() {
        guard !isScrubbing else { return }
        pause()
        isScrubbing = true
        scrubSpeed = 0
        lastScrub = (time, CACurrentMediaTime())
    }

    func scrub(to t: Double) {
        guard isScrubbing else { return }
        let now = CACurrentMediaTime()
        // A finger that rested has only just started moving: don't count the rest, or its first frames count as slow.
        let elapsed = now - lastScrub.at
        let speed = (t - lastScrub.time) / min(max(elapsed, 0.001), 0.05)
        scrubSpeed = elapsed < 0.1 ? scrubSpeed + 0.4 * (speed - scrubSpeed) : speed
        lastScrub = (t, now)
        move(to: t, tolerance: CutStrip.seekTolerance(speed: scrubSpeed, latency: exactLatency))
    }

    func endScrub() {
        guard isScrubbing else { return }
        seek(time)   // the exact frame
    }

    // MARK: Trimming

    func beginTrim(_ range: ClosedRange<Double>) {
        beginScrub()
        trimCenter = time
        draftRange = range
    }

    /// The range under the finger; the video shows the edge being moved.
    func trim(to range: ClosedRange<Double>, showing edge: Double) {
        guard draftRange != nil else { return }
        draftRange = range
        scrub(to: edge)
    }

    /// Lets go, leaving `edge` under the playhead.
    func endTrim(showing edge: Double) {
        draftRange = nil
        trimCenter = nil
        seek(edge)
    }

    func tearDown() {
        pause()
        settling?.cancel()
        frames.stop()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.replaceCurrentItem(with: nil)
    }

    // MARK: Seeking

    private func move(to t: Double, tolerance: Double) {
        guard t.isFinite else { return }
        time = min(max(0, t), duration)
        guard !missingFile else { return }
        if let seek = seeks.request(time, tolerance: tolerance) { start(seek) }
    }

    private func start(_ seek: SeekChain.Seek) {
        let begun = CACurrentMediaTime()
        let slack = CMTime(seconds: seek.tolerance, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seek.time, preferredTimescale: 600),
                    toleranceBefore: slack, toleranceAfter: slack) { [weak self] _ in
            Task { @MainActor in self?.landed(seek, after: CACurrentMediaTime() - begun) }
        }
    }

    private func landed(_ seek: SeekChain.Seek, after latency: Double) {
        // Learn only from frames that had to be decoded: one that used its slack landed on a key frame, which is
        // quick however slow the video is, and the frame already on screen takes no time at all.
        if latency > 0.004, abs(player.currentTime().seconds - seek.time) < 0.02 {
            exactLatency += 0.5 * (min(latency, 0.5) - exactLatency)
        }
        if let next = seeks.finished() {
            start(next)
        } else if playAfterSeek {
            playAfterSeek = false
            player.play()
        } else if seeks.needsSettling {
            settleWhenStill()
        }
    }

    nonisolated private static func expectedLatency(of asset: AVAsset) async -> Double? {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, rate) = try? await track.load(.naturalSize, .nominalFrameRate) else { return nil }
        return CutStrip.expectedSeekLatency(frameRate: Double(rate), width: size.width, height: size.height)
    }

    /// The finger rests on the strip after a quick move: show the exact frame under the playhead.
    private func settleWhenStill() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, let self, seeks.needsSettling else { return }
            move(to: time, tolerance: 0)
        }
    }

    private func tick(_ t: Double) {
        // While a seek is on its way the player still reports the old time; NaN means unknown.
        guard isPlaying, !seeks.isSeeking, t.isFinite else { return }
        time = t
        if t >= duration - 0.02 { isPlaying = false }
    }
}
