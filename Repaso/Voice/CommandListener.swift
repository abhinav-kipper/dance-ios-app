import AVFoundation
import Speech
import RepasoCore

/// Something that turns speech into growing partial transcripts.
@MainActor
protocol CommandListener: AnyObject {
    /// The whole transcript so far for the current recognition task.
    var onTranscript: ((String) -> Void)? { get set }
    /// A new recognition task started: transcripts begin from scratch.
    var onNewTask: (() -> Void)? { get set }
    var onFailure: ((String) -> Void)? { get set }
    func start(echoCancellation: Bool) throws
    func stop()
    /// Ends the current recognition task and starts a fresh one; later results of the old task are dropped.
    func startNewTask()
}

/// On-device `SFSpeechRecognizer` fed from the microphone. Restarts its task every ~50s and after silence,
/// since one recognition request is limited to about a minute.
@MainActor
final class SpeechCommandListener: CommandListener {
    var onTranscript: ((String) -> Void)?
    var onNewTask: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var rotateTask: Task<Void, Never>?
    private var running = false

    enum ListenerError: LocalizedError {
        case unavailable
        var errorDescription: String? { "Speech recognition isn't available on this iPhone right now." }
    }

    func start(echoCancellation: Bool) throws {
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw ListenerError.unavailable
        }
        let input = engine.inputNode
        if echoCancellation {
            try input.setVoiceProcessingEnabled(true)
            // Voice processing ducks other audio by default; the music must stay at full volume.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        } else if input.isVoiceProcessingEnabled {
            try input.setVoiceProcessingEnabled(false)
        }
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        Self.installTap(on: input, format: format, box: box)
        engine.prepare()
        try engine.start()
        running = true
        beginTask()
    }

    func startNewTask() { beginTask() }

    func stop() {
        running = false
        rotateTask?.cancel()
        task?.cancel()
        task = nil
        box.request?.endAudio()
        box.request = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func beginTask() {
        guard running, let recognizer else { return }
        generation += 1
        let current = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation   // short commands, not dictation
        request.contextualStrings = VoiceVocabulary.contextualStrings
        let previous = box.request
        box.request = request              // the tap feeds the new request from here on
        previous?.endAudio()
        task?.finish()
        onNewTask?()
        task = recognizer.recognitionTask(with: request, resultHandler: Self.handler { [weak self] text, ended in
            Task { @MainActor in self?.received(text, ended: ended, generation: current) }
        })
        rotateTask?.cancel()
        rotateTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(50))
            guard !Task.isCancelled else { return }
            self?.beginTask()
        }
    }

    private func received(_ text: String?, ended: Bool, generation: Int) {
        guard generation == self.generation else { return }   // a rotated-out task finishing late
        if let text { onTranscript?(text) }
        if ended, running { beginTask() }                       // silence or a recognizer error: listen again
    }

    /// Built outside the main actor: recognition results arrive on a background queue.
    nonisolated private static func handler(
        _ report: @escaping @Sendable (String?, Bool) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            report(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, box: RequestBox) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.request?.append(buffer)
        }
    }
}

/// The current request, shared with the audio thread.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.withLock { _request } }
        set { lock.withLock { _request = newValue } }
    }
}

/// UI tests type transcripts into the voice strip instead of speaking (`-fakeVoice`).
@MainActor
final class FakeCommandListener: CommandListener {
    var onTranscript: ((String) -> Void)?
    var onNewTask: (() -> Void)?
    var onFailure: ((String) -> Void)?
    func start(echoCancellation: Bool) throws {}
    func stop() {}
    private var dropRest = false
    func startNewTask() {
        dropRest = true      // like the real listener: the old task's later results are ignored
        onNewTask?()
    }

    /// `|` separates successive partials of one task, like the real recognizer revising "paws|pause".
    func say(_ text: String) {
        dropRest = false
        onNewTask?()
        for partial in text.split(separator: "|") where !dropRest { onTranscript?(String(partial)) }
    }
}
