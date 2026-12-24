import AVFoundation
import Observation
import os
import SwiftData
import UIKit
import RepasoCore

/// Camera practice for one clip: getting ready with the live camera next to the teacher, the countdown, a take
/// recorded in sync with the clip, then Compare. The TV shows whatever this is doing (`env.tvMode`).
@Observable @MainActor
final class CameraPracticeModel {
    enum Phase: Equatable {
        case starting
        case ready
        case counting(Int)
        case recording(elapsed: Double)
        case saving
        case failed(String)
    }

    static let countdownKey = "camera.countdown"
    static let mirrorKey = "camera.mirror"
    static let speedKey = "playbackSpeed"   // shared with the Player

    let clip: Clip
    let engine: CaptureEngine
    let teacherPlayer = PlayerSync.makePlayer()
    private(set) var phase: Phase = .starting
    /// What the countdown shows ("10" … "Go"); nil when not counting.
    private(set) var countdownText: String?
    /// The camera or microphone was refused: the fix is in Settings.
    private(set) var needsSettings = false
    private(set) var teacherReady = false
    private(set) var teacherMissing = false
    /// The class video couldn't be opened (the file is there but won't play).
    private(set) var teacherFailure: String?
    private(set) var lastTake: Take?
    /// A short message under the controls ("Too short to keep").
    private(set) var notice: String?
    /// Compare, while it's open.
    private(set) var compare: CompareModel?
    /// The dancers picked for this clip's hologram, if any (they're picked again if the clip's start moves).
    private(set) var hologram: Hologram?
    var countdownSeconds: Int {
        didSet { UserDefaults.standard.set(countdownSeconds, forKey: Self.countdownKey) }
    }
    /// Both sides mirrored, like a mirror (default), or neither: the teacher and you always match, so standing where
    /// the teacher appears puts you in the teacher's place. Takes remember it for Compare.
    var mirror: Bool {
        didSet { UserDefaults.standard.set(mirror, forKey: Self.mirrorKey) }
    }
    /// The teacher's speed while recording (0.5, 0.75 or 1), shared with the Player.
    var speed: Double {
        didSet { UserDefaults.standard.set(speed, forKey: Self.speedKey) }
    }

    @ObservationIgnored private let env: AppEnvironment
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let session: RecordAlong
    @ObservationIgnored private let speaker = CountdownSpeaker()
    @ObservationIgnored private var recordTask: Task<Void, Never>?
    @ObservationIgnored private var teacherTask: Task<Void, Never>?
    @ObservationIgnored private var cameraTask: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "practice")
    @ObservationIgnored private var elapsedTask: Task<Void, Never>?
    @ObservationIgnored private var voiceResumeTask: Task<Void, Never>?
    @ObservationIgnored private var goTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundObserver: NSObjectProtocol?
    @ObservationIgnored private var storageRanOut = false
    @ObservationIgnored private var closing = false

    init(clip: Clip, env: AppEnvironment, context: ModelContext, engine: CaptureEngine = CaptureEngine()) {
        self.clip = clip
        self.env = env
        self.context = context
        self.engine = engine
        session = RecordAlong(capture: engine)
        countdownSeconds = Self.initialCountdown()
        mirror = UserDefaults.standard.object(forKey: Self.mirrorKey) as? Bool ?? true
        let storedSpeed = UserDefaults.standard.double(forKey: Self.speedKey)
        speed = SpeedControl.speeds.contains(storedSpeed) ? storedSpeed : 1
        session.onTick = { [weak self] tick in self?.tick(tick) }
        session.onStart = { [weak self] host in self?.started(atHostTime: host) }
        engine.onInterrupted = { [weak self] in self?.stop() }
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }   // keeps what was recorded, if at least a second
        }
    }

    /// `-cameraCountdown <seconds>` (UI tests) wins over the remembered length.
    private static func initialCountdown() -> Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-cameraCountdown"), i + 1 < args.count, let s = Int(args[i + 1]) { return s }
        let stored = UserDefaults.standard.integer(forKey: countdownKey)
        return CountdownPlan.choices.contains(stored) ? stored : CountdownPlan.defaultSeconds
    }

    var isBusy: Bool { session.isBusy }
    var canRecord: Bool { recordBlocker == nil && !session.isBusy }
    /// Why Record can't start yet, said on screen or as the voice chip instead of ignoring the tap. Nil when it can,
    /// and while a take is under way (Record is Stop then).
    var recordBlocker: String? {
        if teacherMissing { return "Video file missing" }
        if let teacherFailure { return teacherFailure }
        switch phase {
        case .starting: return "The camera is still starting"
        case .failed: return "The camera is off"
        case .counting, .recording, .saving: return nil
        case .ready: break
        }
        if !engine.isRunning { return "The camera is off" }
        if !teacherReady { return "The class video is still loading" }
        return nil
    }
    /// The Player was sending its video to the TV with AirPlay when practice opened: the TV keeps showing that, and
    /// the split view needs Screen Mirroring instead.
    private(set) var airPlayVideoActive = false
    var isRecording: Bool { if case .recording = phase { true } else { false } }
    var takeCount: Int { clip.takes.count }

    // MARK: Lifecycle

    /// Opens the camera and cues the teacher's clip on its first frame. Both run on tasks this model owns, so the
    /// screen's own task ending early can't leave either half-done.
    func start() {
        airPlayVideoActive = env.tvPlayer?.isExternalPlaybackActive == true && !env.tvConnected
        env.tvMode = .camera(self)
        env.voice.perform = { [weak self] command in self?.runVoice(command) }
        reloadHologram()
        teacherTask = Task { await loadTeacher() }
        cameraTask = Task { await startCamera() }
    }

    private func startCamera() async {
        do {
            try await engine.start(position: engine.position)
            if case .starting = phase { phase = .ready }
            if case .failed = phase { phase = .ready }
            needsSettings = false
        } catch {
            let failure = error as? CaptureEngine.Failure
            needsSettings = failure?.needsSettings ?? false
            phase = .failed(failure?.errorDescription ?? error.localizedDescription)
        }
    }

    private func loadTeacher() async {
        guard let recording = clip.recording else {
            teacherMissing = true
            return
        }
        let url = env.videos.url(for: recording.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            teacherMissing = true
            return
        }
        teacherFailure = nil
        teacherReady = false
        let began = ContinuousClock.now
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain   // slowed music keeps its pitch
        item.forwardPlaybackEndTime = PlayerSync.time(clip.end)
        teacherPlayer.replaceCurrentItem(with: item)
        // No time limit: a big video can take a while; it ends ready or failed.
        var warned = false
        while item.status == .unknown, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            if !warned, ContinuousClock.now - began > .seconds(5) {
                warned = true
                Self.log.error("class video still not ready after 5 s")
            }
        }
        let ms = Int((ContinuousClock.now - began) / .milliseconds(1))
        switch item.status {
        case .readyToPlay:
            Self.log.info("class video ready in \(ms) ms")
            // A take starts the clip at its first frame anyway (setRate's time): the cue only shows that frame.
            teacherReady = true
            cueTeacher()
        case .failed:
            Self.log.error("class video failed after \(ms) ms: \(String(describing: item.error))")
            teacherFailure = "Couldn't open the class video"
        default:
            break   // closed before it was ready
        }
    }

    /// The teacher paused on the clip's first frame. Not awaited: a slow seek must not block a take or its saving.
    private func cueTeacher() {
        teacherPlayer.pause()
        teacherPlayer.seek(to: PlayerSync.time(clip.start), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func retry() {
        if teacherFailure != nil { teacherTask = Task { await loadTeacher() } }
        if case .failed = phase { cameraTask = Task { await startCamera() } }
    }

    func switchCamera() {
        guard phase == .ready else { return }
        Task {
            do {
                try await engine.switchCamera()
            } catch {
                show("Couldn't switch camera")
            }
        }
    }

    /// Leaving the screen: a take in progress is kept (if long enough) but Compare doesn't open.
    func close() {
        closing = true
        teacherTask?.cancel()
        cameraTask?.cancel()
        speaker.stop()
        session.stop()
        compare?.tearDown()
        compare = nil
        engine.stop()
        teacherPlayer.pause()
        env.voice.resume()
        env.tvMode = .player
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        backgroundObserver = nil
    }

    // MARK: Hologram

    var teacherURL: URL? { clip.recording.map { env.videos.url(for: $0.fileName) } }

    func reloadHologram() {
        hologram = env.holograms.load(clipID: clip.id, start: clip.start)
    }

    /// From the Hologram sheet: the new picks, or nil for none.
    func saveHologram(_ new: Hologram?) {
        if let new {
            do {
                try env.holograms.save(new, clipID: clip.id)
            } catch {
                Self.log.error("couldn't save the hologram: \(error.localizedDescription)")
                show("Couldn't save the hologram")
            }
        } else {
            env.holograms.remove(clipID: clip.id)
        }
        reloadHologram()
    }

    /// Your pinch and drag on the phone: shown at once, saved when the gesture ends.
    func adjustHologram(scale: Double, offset: CGPoint, ended: Bool) {
        guard var hologram else { return }
        hologram.scale = scale
        hologram.offset = offset
        self.hologram = hologram
        if ended { try? env.holograms.save(hologram, clipID: clip.id) }
    }

    func resetHologramAdjustment() {
        adjustHologram(scale: 1, offset: .zero, ended: true)
    }

    // MARK: Recording

    func record() {
        guard canRecord else {
            Self.log.info("record ignored: \(self.recordBlocker ?? "busy")")
            if let recordBlocker { show(recordBlocker) }
            return
        }
        notice = nil
        storageRanOut = false
        let url = env.takes.url(for: "\(UUID().uuidString).mov")
        let speed = speed
        let timeline = TakeTimeline(clipStart: clip.start, clipEnd: clip.end, clipOffset: 0, recordedSpeed: speed)
        env.voice.suspend()   // the countdown would be heard as commands ("Go" is "play")
        recordTask = Task {
            let outcome = await session.record(countdown: countdownSeconds, to: url,
                                               maxDuration: timeline.takeTimeOfClipEnd + 1)
            await finish(outcome, fileName: url.lastPathComponent, speed: speed)
        }
    }

    /// Stops the countdown (nothing is kept) or the take (it's kept and Compare opens).
    func stop() {
        guard session.isBusy else { return }
        speaker.stop()
        session.stop()
    }

    private func tick(_ tick: CountdownPlan.Tick) {
        phase = .counting(tick.second)
        countdownText = tick.shows
        speaker.say(tick)
    }

    private func started(atHostTime host: UInt64) {
        let start = CMClockMakeHostTimeFromSystemUnits(host)
        // The take's time 0 and the clip's first frame are the same host-clock moment.
        teacherPlayer.setRate(Float(speed), time: PlayerSync.time(clip.start), atHostTime: start)
        phase = .recording(elapsed: 0)
        goTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.countdownText = nil
        }
        // "Go" may still be in the recognizer's transcript for a moment.
        voiceResumeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.env.voice.resume()
        }
        elapsedTask = Task { [weak self] in
            var checks = 0
            while !Task.isCancelled, let self, self.isRecording {
                let elapsed = CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), start).seconds
                self.phase = .recording(elapsed: max(0, elapsed))
                checks += 1
                if checks % 4 == 0, CaptureEngine.freeBytes() < CaptureEngine.minimumFreeBytesWhileRecording {
                    self.storageRanOut = true
                    self.stop()
                }
                try? await Task.sleep(for: .seconds(0.25))
            }
        }
    }

    private func finish(_ outcome: RecordAlong.Outcome, fileName: String, speed: Double) async {
        Self.log.info("take outcome: \(String(describing: outcome))")
        elapsedTask?.cancel()
        voiceResumeTask?.cancel()
        goTask?.cancel()
        speaker.stop()
        countdownText = nil
        env.voice.resume()
        cueTeacher()
        switch outcome {
        case .recorded(let duration):
            phase = .saving
            do {
                let take = try env.library(context).addTake(to: clip, fileName: fileName, duration: duration,
                                                            recordedSpeed: speed, mirrored: mirror)
                lastTake = take
                phase = .ready
                if storageRanOut { env.showToast("Storage full: take saved up to here", seconds: 3) }
                if !closing { openCompare(take) }
            } catch {
                env.takes.remove(fileName: fileName)
                phase = .ready
                show("Couldn't save the take")
            }
        case .cancelled:
            phase = .ready
        case .discarded:
            phase = .ready
            show("Too short to keep")
        case .failed:
            phase = .ready
            show(storageRanOut ? CaptureEngine.Failure.notEnoughStorage.errorDescription ?? "" : "Couldn't record. Try again.")
        }
    }

    private func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: Compare

    /// Opens Compare on `take` (or the newest take). The camera rests meanwhile.
    func openCompare(_ take: Take? = nil) {
        guard !session.isBusy, let take = take ?? clip.takesNewestFirst.first else { return }
        engine.stop()
        let model = CompareModel(take: take, env: env)
        model.onAgain = { [weak self] in self?.closeCompare(thenRecord: true) }
        compare = model
        env.tvMode = .compare(model)
        env.voice.perform = { [weak model] command in model?.runVoice(command) }
        model.load()
    }

    /// Back to getting ready; with `thenRecord`, a new take starts as soon as the camera is back.
    func closeCompare(thenRecord: Bool = false) {
        guard let compare else { return }
        compare.tearDown()
        self.compare = nil
        guard !closing else { return }
        env.tvMode = .camera(self)
        env.voice.perform = { [weak self] command in self?.runVoice(command) }
        Task {
            await startCamera()
            if thenRecord { record() }
        }
    }

    /// Deletes a take; Compare closes when it was the last one.
    func delete(_ take: Take) {
        let remaining = clip.takesNewestFirst.filter { $0.id != take.id }
        if take.id == lastTake?.id { lastTake = nil }
        // Off the take before it goes: a deleted model mustn't be read again.
        if let compare {
            if let next = remaining.first {
                compare.select(next)
            } else {
                closeCompare()
            }
        }
        env.perform { try env.library(context).deleteTake(take) }
    }
}
