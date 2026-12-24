import AVFoundation
import Observation
import RepasoCore
import UIKit
import os

/// The practice camera: a live feed for the phone and TV previews, and takes written with `AVAssetWriter` whose
/// time 0 is a host-clock moment the teacher's clip is started on too. `-fakeCamera` (UI tests, the simulator)
/// plays a bundled video as the feed instead.
@Observable @MainActor
final class CaptureEngine: CaptureRecording {
    enum Failure: LocalizedError, Equatable {
        case cameraDenied, microphoneDenied, noCamera, notEnoughStorage, couldNotRecord

        var errorDescription: String? {
            switch self {
            case .cameraDenied: "Repaso needs the camera to record your practice. Allow it in Settings."
            case .microphoneDenied: "Repaso records sound with your practice, so it needs the microphone. Allow it in Settings."
            case .noCamera: "There's no camera available."
            case .notEnoughStorage: "Not enough storage to record. Free up some space and try again."
            case .couldNotRecord: "Couldn't record. Try again."
            }
        }

        /// The fix is in Settings.
        var needsSettings: Bool { self == .cameraDenied || self == .microphoneDenied }
    }

    /// Below this, a take isn't started; while recording, it stops early and keeps what it has.
    static let minimumFreeBytesToStart: Int64 = 300 * 1_000_000
    static let minimumFreeBytesWhileRecording: Int64 = 150 * 1_000_000
    /// Time 0 is set this far ahead, so the teacher's clip can be scheduled to start exactly on it.
    static let startLead = CMTime(value: 1, timescale: 5)

    let isFake: Bool
    /// The live camera's frames, for the phone and TV views. Nil for the fake camera.
    private(set) var liveFeed: LiveFeed?
    /// The fake camera's feed, for previews.
    private(set) var fakeFrames: AVPlayer?
    /// Degrees to turn the camera image so it's level: how takes are recorded, and how the TV shows the live feed.
    private(set) var captureAngle: CGFloat = 0
    /// Degrees to turn the phone's own preview (the app's interface is portrait).
    private(set) var previewAngle: CGFloat = 0
    private(set) var position: AVCaptureDevice.Position = .back
    private(set) var isRunning = false
    /// Called when the camera is interrupted (a call, another app taking it): the take stops and keeps what it has.
    @ObservationIgnored var onInterrupted: (() -> Void)?

    @ObservationIgnored private let backend = CaptureBackend()
    @ObservationIgnored private var coordinator: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var angleObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var runtimeErrorObserver: NSObjectProtocol?
    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private var fakeStart: CMTime?
    @ObservationIgnored private var fakeURL: URL?
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "camera")

    init(fake: Bool = ProcessInfo.processInfo.arguments.contains("-fakeCamera")) {
        isFake = fake
    }

    /// The camera picture's width / height once turned level (as the TV shows it). The session runs at 1920×1080
    /// as the sensor sees it; the fake camera is its movie's shape, shown unturned.
    var levelAspect: Double {
        if isFake { return fakeAspect }
        return Int(captureAngle.rounded()).isMultiple(of: 180) ? 16.0 / 9.0 : 9.0 / 16.0
    }
    private var fakeAspect = 16.0 / 9.0

    // MARK: Session

    func start(position: AVCaptureDevice.Position) async throws {
        if isFake {
            startFake()
            return
        }
        let began = ContinuousClock.now
        guard await Self.requestAccess(for: .video) else { throw Failure.cameraDenied }
        guard await Self.requestAccess(for: .audio) else { throw Failure.microphoneDenied }
        AudioSession.capturing = true
        liveFeed = backend.feed   // the views are in place the moment frames arrive
        backend.feed.markStart()
        // The audio session and the camera set up side by side: each can take a few hundred milliseconds.
        async let audio: Void = Task.detached { AudioSession.apply(listening: true) }.value
        try await backend.configure(position: position)
        await audio
        self.position = position
        if let device = backend.device { observeRotation(of: device) }
        observeInterruptions()
        await backend.startRunning()
        isRunning = true
        let ms = Int((ContinuousClock.now - began) / .milliseconds(1))
        Self.log.info("camera started in \(ms) ms, running: \(self.backend.session.isRunning)")
    }

    /// Switches between the back and front camera (not while recording).
    func switchCamera() async throws {
        let next: AVCaptureDevice.Position = position == .back ? .front : .back
        guard !isFake else {
            position = next
            return
        }
        try await backend.configure(position: next)
        position = next
        if let device = backend.device { observeRotation(of: device) }
    }

    func stop() {
        if isFake {
            fakeFrames?.pause()
            looper = nil
            fakeFrames = nil
        } else {
            backend.stopRunning()
            if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
            interruptionObserver = nil
            if let runtimeErrorObserver { NotificationCenter.default.removeObserver(runtimeErrorObserver) }
            runtimeErrorObserver = nil
            angleObservations = []
            coordinator = nil
            if AudioSession.capturing {
                AudioSession.capturing = false
                let microphone = AudioSession.needsMicrophone
                Task.detached { AudioSession.apply(listening: microphone) }
            }
        }
        isRunning = false
    }

    // MARK: CaptureRecording

    func beginRecording(to url: URL) async throws -> UInt64 {
        guard Self.freeBytes() >= Self.minimumFreeBytesToStart else { throw Failure.notEnoughStorage }
        if isFake {
            let start = CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), Self.startLead)
            fakeStart = start
            fakeURL = url
            return CMClockConvertHostTimeToSystemUnits(start)
        }
        let transform = CGAffineTransform(rotationAngle: captureAngle * .pi / 180)
        return try await backend.beginRecording(to: url, transform: transform, lead: Self.startLead)
    }

    func finishRecording() async throws -> Double {
        if isFake { return try await finishFake() }
        return try await backend.finishRecording()
    }

    func cancelRecording() {
        if isFake {
            if let fakeURL { try? FileManager.default.removeItem(at: fakeURL) }
            fakeStart = nil
            fakeURL = nil
            return
        }
        backend.cancelRecording()
    }

    static func freeBytes() -> Int64 {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    // MARK: Fake camera

    private func startFake() {
        guard fakeFrames == nil, let url = Bundle.main.url(forResource: "test-camera", withExtension: "mov") else { return }
        let player = AVQueuePlayer()
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.play()
        fakeFrames = player
        isRunning = true
        Task {
            guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
                  let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) else { return }
            let shown = CGRect(origin: .zero, size: size).applying(turn)
            if shown.height > 0 { fakeAspect = shown.width / shown.height }
        }
    }

    /// "Records" by copying as many seconds of the bundled video as have passed since time 0.
    private func finishFake() async throws -> Double {
        defer {
            fakeStart = nil
            fakeURL = nil
        }
        guard let fakeStart, let fakeURL,
              let source = Bundle.main.url(forResource: "test-camera", withExtension: "mov") else { return 0 }
        let elapsed = CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), fakeStart).seconds
        guard elapsed >= RecordAlong.minimumTake else { return max(0, elapsed) }
        let asset = AVURLAsset(url: source)
        let length = min(elapsed, try await asset.load(.duration).seconds)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw Failure.couldNotRecord
        }
        export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: length, preferredTimescale: 600))
        try await export.export(to: fakeURL, as: .mov)
        return length
    }

    // MARK: Rotation and interruptions

    private func observeRotation(of device: AVCaptureDevice) {
        // No preview layer: the phone's interface is always portrait, which is what the coordinator then assumes.
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.coordinator = coordinator
        captureAngle = coordinator.videoRotationAngleForHorizonLevelCapture
        previewAngle = coordinator.videoRotationAngleForHorizonLevelPreview
        angleObservations = Self.observeAngles(coordinator) { [weak self] capture, preview in
            Task { @MainActor in
                self?.captureAngle = capture
                self?.previewAngle = preview
            }
        }
    }

    /// Built outside the main actor: KVO may call back on any thread.
    nonisolated private static func observeAngles(_ coordinator: AVCaptureDevice.RotationCoordinator,
                                                  report: @escaping @Sendable (CGFloat, CGFloat) -> Void) -> [NSKeyValueObservation] {
        let changed: @Sendable (AVCaptureDevice.RotationCoordinator) -> Void = { c in
            report(c.videoRotationAngleForHorizonLevelCapture, c.videoRotationAngleForHorizonLevelPreview)
        }
        return [
            coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { c, _ in changed(c) },
            coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { c, _ in changed(c) },
        ]
    }

    private func observeInterruptions() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: backend.session, queue: .main
        ) { [weak self] note in
            let reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int) ?? -1
            MainActor.assumeIsolated {
                Self.log.error("capture interrupted, reason \(reason)")
                self?.onInterrupted?()
            }
        }
        // A runtime error stops the session; media services being reset is recoverable by starting it again.
        runtimeErrorObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: backend.session, queue: .main
        ) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            let code = error?.code.rawValue ?? 0
            MainActor.assumeIsolated {
                Self.log.error("capture runtime error \(code): \(String(describing: error))")
                self?.onInterrupted?()
                if error?.code == .mediaServicesWereReset, let self { Task { await self.backend.startRunning() } }
            }
        }
    }

    nonisolated private static func requestAccess(for type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: type)
        default: false
        }
    }
}

/// The capture session and the take writer. Session work runs on `sessionQueue`; frames and all writer state on
/// `dataQueue`, so nothing here is touched from two threads at once.
private final class CaptureBackend: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate,
                                    AVCaptureAudioDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let feed = LiveFeed()
    /// Set on `sessionQueue` during `configure`, read after it returns.
    private(set) var device: AVCaptureDevice?
    private let sessionQueue = DispatchQueue(label: "com.amudgal.repaso.capture.session")
    private let dataQueue = DispatchQueue(label: "com.amudgal.repaso.capture.data")
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var outputsAdded = false
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "camera")

    // Writer state: dataQueue only.
    private var writer: AVAssetWriter?
    private var videoWriterInput: AVAssetWriterInput?
    private var audioWriterInput: AVAssetWriterInput?
    private var startTime = CMTime.invalid
    private var lastVideoTime = CMTime.invalid
    private var framesWritten = 0
    private var outputURL: URL?

    func configure(position: AVCaptureDevice.Position) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [self] in
                do {
                    try configureOnQueue(position: position)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configureOnQueue(position: AVCaptureDevice.Position) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // The app's own session (playAndRecord, set by AudioSession) is shared with voice listening and playback.
        session.automaticallyConfiguresApplicationAudioSession = false
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        // Back from Compare on the same camera: keep its input (rebuilding it is most of the wait).
        if videoInput?.device.position != position {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
                throw CaptureEngine.Failure.noCamera
            }
            let input = try AVCaptureDeviceInput(device: camera)
            if let videoInput { session.removeInput(videoInput) }
            guard session.canAddInput(input) else { throw CaptureEngine.Failure.noCamera }
            session.addInput(input)
            videoInput = input
            device = camera
        }
        if !outputsAdded {
            if let mic = AVCaptureDevice.default(for: .audio), let micInput = try? AVCaptureDeviceInput(device: mic),
               session.canAddInput(micInput) {
                session.addInput(micInput)
            }
            videoOutput.alwaysDiscardsLateVideoFrames = false   // a take shouldn't drop frames
            videoOutput.setSampleBufferDelegate(self, queue: dataQueue)
            audioOutput.setSampleBufferDelegate(self, queue: dataQueue)
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
            if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
            outputsAdded = true
        }
        // Takes are stored as the camera sees them: unrotated frames (the writer's transform turns them level) and
        // unmirrored, even from the front camera.
        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            if connection.isVideoRotationAngleSupported(0) { connection.videoRotationAngle = 0 }
        }
    }

    func startRunning() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [self] in
                if !session.isRunning { session.startRunning() }
                continuation.resume()
            }
        }
    }

    func stopRunning() {
        sessionQueue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func beginRecording(to url: URL, transform: CGAffineTransform, lead: CMTime) async throws -> UInt64 {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt64, Error>) in
            dataQueue.async { [self] in
                do {
                    continuation.resume(returning: try beginOnQueue(url: url, transform: transform, lead: lead))
                } catch {
                    discardOnQueue()
                    try? FileManager.default.removeItem(at: url)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func beginOnQueue(url: URL, transform: CGAffineTransform, lead: CMTime) throws -> UInt64 {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Written in fragments, so a file cut short is still playable up to the last one.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        let codec: AVVideoCodecType = videoOutput.availableVideoCodecTypesForAssetWriter(writingTo: .mov).contains(.hevc)
            ? .hevc : .h264
        let videoSettings = videoOutput.recommendedVideoSettings(forVideoCodecType: codec, assetWriterOutputFileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        video.expectsMediaDataInRealTime = true
        video.transform = transform
        guard writer.canAdd(video) else { throw CaptureEngine.Failure.couldNotRecord }
        writer.add(video)
        var audio: AVAssetWriterInput?
        if audioOutput.connection(with: .audio) != nil,
           let settings = audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mov) {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                audio = input
            }
        }
        guard writer.startWriting() else { throw writer.error ?? CaptureEngine.Failure.couldNotRecord }
        // Time 0 is a moment just ahead on the host clock; frames before it are dropped.
        let hostClock = CMClockGetHostTimeClock()
        let startHost = CMTimeAdd(CMClockGetTime(hostClock), lead)
        let start = CMSyncConvertTime(startHost, from: hostClock, to: session.synchronizationClock ?? hostClock)
        writer.startSession(atSourceTime: start)
        self.writer = writer
        videoWriterInput = video
        audioWriterInput = audio
        startTime = start
        lastVideoTime = .invalid
        framesWritten = 0
        outputURL = url
        return CMClockConvertHostTimeToSystemUnits(startHost)
    }

    func finishRecording() async throws -> Double {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double, Error>) in
            dataQueue.async { [self] in
                guard let writer else {
                    continuation.resume(returning: 0)
                    return
                }
                guard framesWritten > 0, writer.status == .writing else {
                    Self.log.error("take ended with \(self.framesWritten) frames, status \(writer.status.rawValue)")
                    discardOnQueue()
                    continuation.resume(returning: 0)
                    return
                }
                let end = CMTimeAdd(lastVideoTime, CMTime(value: 1, timescale: 30))
                let duration = CMTimeSubtract(end, startTime).seconds
                writer.endSession(atSourceTime: end)
                videoWriterInput?.markAsFinished()
                audioWriterInput?.markAsFinished()
                clearOnQueue()
                nonisolated(unsafe) let finishing = writer
                writer.finishWriting {
                    if finishing.status == .completed {
                        continuation.resume(returning: duration)
                    } else {
                        Self.log.error("finishWriting failed: \(String(describing: finishing.error))")
                        continuation.resume(throwing: finishing.error ?? CaptureEngine.Failure.couldNotRecord)
                    }
                }
            }
        }
    }

    func cancelRecording() {
        dataQueue.async { [self] in discardOnQueue() }
    }

    private func discardOnQueue() {
        writer?.cancelWriting()
        if let outputURL { try? FileManager.default.removeItem(at: outputURL) }
        clearOnQueue()
    }

    private func clearOnQueue() {
        writer = nil
        videoWriterInput = nil
        audioWriterInput = nil
        outputURL = nil
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput { feed.show(sampleBuffer) }
        guard let writer, writer.status == .writing else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard CMTimeCompare(time, startTime) >= 0 else { return }   // before time 0
        if output === videoOutput {
            guard let input = videoWriterInput, input.isReadyForMoreMediaData else { return }
            if input.append(sampleBuffer) {
                lastVideoTime = time
                framesWritten += 1
            }
        } else if let input = audioWriterInput, input.isReadyForMoreMediaData {
            input.append(sampleBuffer)
        }
    }
}

/// Hands each live camera frame to every display layer showing it (the phone, and the TV when mirrored). Called on
/// the capture data queue; layers come and go on the main thread.
final class LiveFeed: @unchecked Sendable {
    private let lock = NSLock()
    /// Each view's renderer, taken from its layer on the main thread; the layer owns it, so it goes with the view.
    private let renderers = NSHashTable<AVSampleBufferVideoRenderer>.weakObjects()
    private var startedAt: ContinuousClock.Instant?
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "camera")

    @MainActor
    func add(_ layer: AVSampleBufferDisplayLayer) {
        let renderer = layer.sampleBufferRenderer
        lock.withLock { renderers.add(renderer) }
    }

    @MainActor
    func remove(_ layer: AVSampleBufferDisplayLayer) {
        let renderer = layer.sampleBufferRenderer
        lock.withLock { renderers.remove(renderer) }
    }

    /// The camera is starting: the first frame after this is logged with how long it took.
    func markStart() {
        lock.withLock { startedAt = .now }
    }

    func show(_ sampleBuffer: CMSampleBuffer) {
        let (targets, started) = lock.withLock {
            let started = startedAt
            startedAt = nil
            return (renderers.allObjects, started)
        }
        if let started {
            Self.log.info("first camera frame after \(Int((ContinuousClock.now - started) / .milliseconds(1))) ms, \(targets.count) views")
        }
        guard !targets.isEmpty else { return }
        // Live frames are shown as they arrive, not on a playback clock.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        for renderer in targets {
            if renderer.status == .failed { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(sampleBuffer) }
        }
    }
}
