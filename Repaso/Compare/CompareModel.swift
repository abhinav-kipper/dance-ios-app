import AVFoundation
import Observation
import RepasoCore

/// Compare: a take and the teacher's clip on two players driven by one timeline. The take is the master; the
/// teacher is cued to `TakeTimeline.clipTime` on every play, seek and speed change, and re-cued if it drifts.
@Observable @MainActor
final class CompareModel: Identifiable {
    let id = UUID()
    let clip: Clip
    private(set) var take: Take
    let takePlayer = PlayerSync.makePlayer()
    let teacherPlayer = PlayerSync.makePlayer()
    var layout: CompareLayout = .sideBySide
    var overlayOpacity = 0.4
    /// Playback speed: 1 plays the take as recorded (your pace) or the teacher at real speed (teacher's pace).
    var speed: Double = 1 { didSet { if isPlaying { start(at: currentTakeTime, direction: isReversing ? -1 : 1) } } }
    var pace: TakeTimeline.Pace = .yours { didSet { if isPlaying { start(at: currentTakeTime, direction: isReversing ? -1 : 1) } } }
    private(set) var isPlaying = false
    private(set) var isReversing = false
    /// Positions as last seen, for the timeline and accessibility.
    private(set) var takeTime: Double = 0
    private(set) var teacherTime: Double = 0
    /// What each player is really doing (rate ≠ 0), not what was asked.
    private(set) var takePlaying = false
    private(set) var teacherPlaying = false
    private(set) var missingTake = false
    private(set) var missingTeacher = false
    private(set) var isReady = false
    private(set) var isScrubbing = false
    /// Frame by frame (voice): +1 forward, −1 back, 0 off.
    private(set) var holdDirection = 0
    /// Voice "record" / the Again button: record another take.
    @ObservationIgnored var onAgain: (() -> Void)?

    private(set) var timeline: TakeTimeline
    @ObservationIgnored private let takes: VideoStore
    @ObservationIgnored private let videos: VideoStore
    @ObservationIgnored private var frameRate: Double = 30
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var timeObservers: [(AVPlayer, Any)] = []
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var driftTask: Task<Void, Never>?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var scrubResume = false
    @ObservationIgnored private var scrubSeekInFlight = false
    @ObservationIgnored private var pendingScrub: Double?

    init(take: Take, env: AppEnvironment) {
        self.take = take
        clip = take.clip!   // a take always belongs to a clip; deleting the clip deletes its takes
        takes = env.takes
        videos = env.videos
        timeline = Self.timeline(for: take, clip: clip)
        for player in [takePlayer, teacherPlayer] {
            observers.append(NotificationCenter.default.addObserver(
                forName: AVPlayer.rateDidChangeNotification, object: player, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
            let token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            timeObservers.append((player, token))
        }
    }

    var takeLength: Double { max(take.duration, 0.1) }
    var progress: Double { min(1, max(0, takeTime / takeLength)) }
    var isSlowTake: Bool { take.recordedSpeed < 0.999 }

    /// The takes of this clip, newest first.
    var allTakes: [Take] { clip.takesNewestFirst }

    // MARK: Loading

    func load() {
        loadTask?.cancel()
        loadTask = Task { await loadItems(autoplay: true) }
    }

    /// Shows another take of the same clip.
    func select(_ other: Take) {
        guard other.id != take.id else { return }
        stopAll()
        take = other
        timeline = Self.timeline(for: other, clip: clip)
        load()
    }

    /// The files behind the two players (also what Share works from).
    var takeURL: URL { takes.url(for: take.fileName) }
    var teacherURL: URL? { clip.recording.map { videos.url(for: $0.fileName) } }

    private func loadItems(autoplay: Bool) async {
        isReady = false
        let takeURL = takeURL
        missingTake = !FileManager.default.fileExists(atPath: takeURL.path)
        let teacherURL = teacherURL
        missingTeacher = teacherURL.map { !FileManager.default.fileExists(atPath: $0.path) } ?? true
        guard !missingTake else {
            takePlayer.replaceCurrentItem(with: nil)
            return
        }
        let takeItem = AVPlayerItem(url: takeURL)
        takeItem.audioTimePitchAlgorithm = .timeDomain
        takePlayer.replaceCurrentItem(with: takeItem)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: takeItem, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeReachedEnd() }
        }
        var teacherItem: AVPlayerItem?
        if let teacherURL, !missingTeacher {
            let item = AVPlayerItem(url: teacherURL)
            item.audioTimePitchAlgorithm = .timeDomain
            item.forwardPlaybackEndTime = PlayerSync.time(clip.end)
            item.reversePlaybackEndTime = PlayerSync.time(clip.start)
            teacherPlayer.replaceCurrentItem(with: item)
            teacherItem = item
        } else {
            teacherPlayer.replaceCurrentItem(with: nil)
        }
        if let rate = try? await takeItem.asset.loadTracks(withMediaType: .video).first?.load(.nominalFrameRate), rate > 0 {
            frameRate = Double(rate)
        }
        await PlayerSync.waitUntilReady(takeItem)
        if let teacherItem { await PlayerSync.waitUntilReady(teacherItem) }
        guard !Task.isCancelled, takePlayer.currentItem === takeItem else { return }
        isReady = true
        if autoplay {
            start(at: 0, direction: 1)
        } else {
            seekBoth(to: 0)
        }
    }

    // MARK: Transport

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard isReady else { return }
        var t = currentTakeTime
        if t >= takeLength - 0.05 { t = 0 }
        start(at: t, direction: 1)
    }

    func pause() {
        endHold()
        stopAll()
        alignTeacher()
    }

    /// Back to the start of the take, playing.
    func restart() {
        guard isReady else { return }
        start(at: 0, direction: 1)
    }

    /// Plays both backwards. Returns false when either video can't play backwards at this speed.
    @discardableResult
    func reverse() -> Bool {
        guard isReady, let takeItem = takePlayer.currentItem else { return false }
        let rates = currentRates
        func canReverse(_ item: AVPlayerItem?, rate: Double) -> Bool {
            guard let item else { return true }
            return rate >= 1 ? item.canPlayReverse : item.canPlaySlowReverse
        }
        guard canReverse(takeItem, rate: rates.take), canReverse(teacherPlayer.currentItem, rate: rates.teacher) else {
            return false
        }
        var t = currentTakeTime
        if t <= 0.05 { t = takeLength }
        start(at: t, direction: -1)
        return true
    }

    /// Steps both videos `count` frames of the take (negative = back), paused.
    func step(by count: Int) {
        guard isReady, count != 0 else { return }
        if isPlaying { stopAll() }
        let frame = 1 / frameRate
        let index = (currentTakeTime / frame).rounded()
        let last = max(0, (takeLength / frame).rounded(.down) - 1)
        let target = min(max(index + Double(count), 0), last) * frame
        seekBoth(to: target)
    }

    /// Jumps `seconds` (negative = back), keeping play/pause as it was.
    func seek(by seconds: Double) {
        guard isReady else { return }
        let target = min(max(currentTakeTime + seconds, 0), takeLength)
        if isPlaying {
            start(at: target, direction: isReversing ? -1 : 1)
        } else {
            seekBoth(to: target)
        }
    }

    // MARK: Frame by frame (voice)

    func beginHold(_ direction: Int) {
        guard isReady, direction != 0 else { return }
        endHold()
        stopAll()
        holdDirection = direction
        holdTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.step(by: direction)
                try? await Task.sleep(for: .seconds(HoldSeek.frameInterval))
            }
        }
    }

    func endHold() {
        holdTask?.cancel()
        holdTask = nil
        holdDirection = 0
    }

    // MARK: Scrubbing

    func beginScrub() {
        guard !isScrubbing else { return }
        scrubResume = isPlaying
        endHold()
        stopAll()
        isScrubbing = true
    }

    func scrub(to fraction: Double) {
        guard fraction.isFinite, isReady else { return }
        takeTime = min(max(0, fraction), 1) * takeLength
        pendingScrub = takeTime
        seekPendingScrub()
    }

    func endScrub() {
        guard isScrubbing else { return }
        isScrubbing = false
        if scrubResume { play() }
        scrubResume = false
    }

    private func seekPendingScrub() {
        guard !scrubSeekInFlight, let t = pendingScrub else { return }
        pendingScrub = nil
        scrubSeekInFlight = true
        takePlayer.seek(to: PlayerSync.time(t), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scrubSeekInFlight = false
                self.seekTeacher(to: self.timeline.clipTime(atTakeTime: t))
                self.seekPendingScrub()
            }
        }
    }

    func tearDown() {
        loadTask?.cancel()
        endHold()
        stopAll()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        for (player, token) in timeObservers { player.removeTimeObserver(token) }
        timeObservers = []
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        takePlayer.replaceCurrentItem(with: nil)
        teacherPlayer.replaceCurrentItem(with: nil)
    }

    // MARK: Sync

    private var currentRates: TakeTimeline.Rates { timeline.rates(forPlaybackRate: speed, pace: pace) }

    private var currentTakeTime: Double {
        let t = takePlayer.currentTime().seconds
        return t.isFinite ? t : takeTime
    }

    /// Starts both players on the same host-clock moment, the teacher at the take's mapped time.
    private func start(at takeTime: Double, direction: Double) {
        guard isReady else { return }
        endHold()
        let rates = currentRates
        let host = PlayerSync.hostTime(after: 0.05)
        // Both play sound only when it adds something: a sped-up take is silent, and otherwise the take already
        // carries the music as it was heard in the room.
        takePlayer.isMuted = rates.takeIsSpedUp
        teacherPlayer.isMuted = !rates.takeIsSpedUp
        takePlayer.setRate(Float(rates.take * direction), time: PlayerSync.time(takeTime), atHostTime: host)
        cueTeacher(atTakeTime: takeTime, host: host, rates: rates, direction: direction)
        self.takeTime = takeTime
        isPlaying = true
        isReversing = direction < 0
        startDriftCheck()
    }

    private func cueTeacher(atTakeTime t: Double, host: CMTime, rates: TakeTimeline.Rates, direction: Double) {
        guard teacherPlayer.currentItem != nil else { return }
        let clipTime = timeline.clipTime(atTakeTime: t)
        let pastEnd = direction > 0 ? clipTime >= clip.end - 0.02 : clipTime <= clip.start + 0.02
        if pastEnd || !timeline.isClipPlaying(atTakeTime: t, forward: direction > 0) {
            // The clip is over at this point of the take, or hasn't begun: they wait on that frame.
            teacherPlayer.pause()
            seekTeacher(to: clipTime)
        } else {
            teacherPlayer.setRate(Float(rates.teacher * direction), time: PlayerSync.time(clipTime), atHostTime: host)
        }
    }

    /// Re-cues the teacher every half second if it's more than a frame away from where the take says it should be, and
    /// sets it off when the take reaches the clip.
    private func startDriftCheck() {
        driftTask?.cancel()
        driftTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.untilNextCheck ?? 0.5))
                guard !Task.isCancelled, let self, self.isPlaying else { return }
                self.correctDrift()
            }
        }
    }

    private static let cueLead = 0.05

    private var untilNextCheck: Double {
        guard let wait = timeline.takeTimeUntilClipPlays(from: currentTakeTime, forward: !isReversing) else { return 0.5 }
        return min(0.5, max(0.02, wait / currentRates.take - Self.cueLead))
    }

    private func correctDrift() {
        guard teacherPlayer.currentItem != nil, takePlayer.rate != 0 else { return }
        let rates = currentRates
        let direction: Double = isReversing ? -1 : 1
        let lead = Self.cueLead
        let host = PlayerSync.hostTime(after: lead)
        let takeAtHost = currentTakeTime + lead * rates.take * direction
        let expected = timeline.clipTime(atTakeTime: takeAtHost)
        guard timeline.isClipPlaying(atTakeTime: takeAtHost, forward: !isReversing),
              isReversing ? expected > clip.start + 0.02 : expected < clip.end - 0.02 else { return }
        let teacherNow = teacherPlayer.currentTime().seconds
        let teacherAtHost = teacherNow + lead * Double(teacherPlayer.rate)
        if teacherPlayer.rate == 0 || !teacherNow.isFinite || abs(teacherAtHost - expected) > 1 / frameRate {
            cueTeacher(atTakeTime: takeAtHost, host: host, rates: rates, direction: direction)
        }
    }

    private func takeReachedEnd() {
        if isReversing {
            pause()
        } else if isPlaying {
            start(at: 0, direction: 1)   // loops, like the Player
        }
    }

    private func stopAll() {
        driftTask?.cancel()
        driftTask = nil
        takePlayer.pause()
        teacherPlayer.pause()
        isPlaying = false
        isReversing = false
    }

    private func seekBoth(to t: Double) {
        takeTime = t
        takePlayer.seek(to: PlayerSync.time(t), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        seekTeacher(to: timeline.clipTime(atTakeTime: t))
    }

    /// Puts the teacher on the frame matching the take's position.
    private func alignTeacher() {
        let t = currentTakeTime
        takeTime = t
        seekTeacher(to: timeline.clipTime(atTakeTime: t))
    }

    private func seekTeacher(to clipTime: Double) {
        guard teacherPlayer.currentItem != nil else { return }
        teacherTime = clipTime
        teacherPlayer.seek(to: PlayerSync.time(clipTime), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func refresh() {
        takePlaying = takePlayer.rate != 0
        teacherPlaying = teacherPlayer.rate != 0
        guard !isScrubbing else { return }
        let t = takePlayer.currentTime().seconds
        if t.isFinite { takeTime = t }
        let c = teacherPlayer.currentTime().seconds
        if c.isFinite, teacherPlayer.currentItem != nil { teacherTime = c }
    }

    private static func timeline(for take: Take, clip: Clip) -> TakeTimeline {
        TakeTimeline(take, of: clip)
    }
}
