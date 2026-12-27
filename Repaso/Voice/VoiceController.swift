import AVFoundation
import Speech
import SwiftUI
import RepasoCore

/// The confirmation shown on the phone and the TV after a command, e.g. `◀︎ 2s` or `0.5×`.
struct CommandChip: Identifiable, Equatable {
    let id = UUID()
    let symbol: String
    let text: String
}

/// Voice commands for the Player: permissions, listening, parsing and the chip. What it hears is never kept, except in a
/// voice test (`-voiceTest`).
@Observable @MainActor
final class VoiceController {
    enum State: Equatable {
        case off, starting, listening
        case unavailable(String)   // permission denied or recognizer missing; shown when the mic is tapped
    }

    private(set) var state: State = .off
    private(set) var transcript = ""
    private(set) var lastCommand: VoiceCommand?
    private(set) var lastLatencyMs: Int?
    private(set) var commandCount = 0
    /// After "mic off": still listening, but only "mic on" is acted on (talking to your partner).
    private(set) var isAsleep = false
    /// During the camera countdown: still listening, but nothing is acted on (the app would hear itself say "Go").
    private(set) var isSuspended = false
    private(set) var falseCount = 0
    var chip: CommandChip?
    /// "Say “stop”…": shown when listening starts, until the first command or a few seconds have passed.
    private(set) var showsHint = false
    /// A voice test: shows the test panel and writes the test log. Off unless the app is launched with `-voiceTest`
    /// (Xcode: Edit Scheme › Run › Arguments).
    static let isTesting = ProcessInfo.processInfo.arguments.contains("-voiceTest")
    /// Voice test switches.
    var wakeWord = false { didSet { parser.requiresWakeWord = wakeWord } }
    var echoCancellation = false

    /// Set by the Player: runs a command and returns its chip, or nil if it didn't apply. A second closure undoes it.
    var perform: ((VoiceCommand) -> (chip: CommandChip, undo: () -> Void)?)?

    let fake = ProcessInfo.processInfo.arguments.contains("-fakeVoice")
    private(set) var listener: CommandListener?
    private var parser = CommandParser()
    private var lastUndo: (() -> Void)?
    private var chipTask: Task<Void, Never>?
    /// Acts on a trailing "next"/"previous" once no word has followed for a moment (it may have been "next frame").
    private var flushTask: Task<Void, Never>?
    static let flushDelay = 0.6
    /// Listening stops by itself after this long without a command (battery, and no surprise triggers).
    /// UI tests shorten it with `-voiceAutoOff <seconds>`.
    static let autoOffAfter: TimeInterval = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-voiceAutoOff"), i + 1 < args.count, let s = Double(args[i + 1]) { return s }
        return 20 * 60
    }()
    private var autoOffTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    private var transcriptAt = Date()
    /// Nil outside a voice test: nothing that's heard is written down.
    private let log: VoiceTestLog? = isTesting ? VoiceTestLog() : nil

    var isListening: Bool { state == .listening }

    func toggle() async {
        if state == .listening || state == .starting { stop() } else { await start() }
    }

    func start() async {
        state = .starting
        if !fake {
            guard await Self.requestPermissions() else {
                state = .unavailable("Allow the microphone and speech recognition for Repaso in Settings to use voice commands.")
                return
            }
        }
        AudioSession.listening = true
        await Task.detached { AudioSession.apply(listening: true) }.value
        let listener: CommandListener = fake ? FakeCommandListener() : SpeechCommandListener()
        listener.onNewTask = { [weak self] in
            self?.flushTask?.cancel()
            self?.parser.reset()
        }
        listener.onTranscript = { [weak self] text in self?.heard(text) }
        listener.onFailure = { [weak self] message in self?.fail(message) }
        do {
            try listener.start(echoCancellation: echoCancellation)
        } catch {
            fail(error.localizedDescription)
            return
        }
        self.listener = listener
        parser = CommandParser(requiresWakeWord: wakeWord)
        isAsleep = false
        log?.begin(settings: ["wakeWord": wakeWord, "echoCancellation": echoCancellation, "fake": fake])
        state = .listening
        armAutoOff()
        showsHint = true
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.showsHint = false }
        }
    }

    func stop() {
        flushTask?.cancel()
        autoOffTask?.cancel()
        hintTask?.cancel()
        showsHint = false
        listener?.stop()
        listener = nil
        transcript = ""
        if state == .listening || state == .starting { state = .off }
        AudioSession.listening = false
        let microphone = AudioSession.needsMicrophone   // the camera may still be recording sound
        Task.detached { AudioSession.apply(listening: microphone) }
        log?.end(commands: commandCount, falseTriggers: falseCount)
    }

    /// The owner tapped the chip/strip right after a wrong action: undo it and count a false trigger.
    func markFalseTrigger() {
        guard let undo = lastUndo else { return }
        undo()
        lastUndo = nil
        falseCount += 1
        log?.record(["event": "falseTrigger", "command": lastCommand?.name ?? ""])
        show(CommandChip(symbol: "arrow.uturn.backward", text: "Undone"))
    }

    /// Stops acting on what it hears, keeping the microphone (and the camera's recording) as it is.
    func suspend() {
        isSuspended = true
        flushTask?.cancel()
    }

    /// Acts on commands again, starting from a clean transcript so nothing said while suspended fires late.
    func resume() {
        guard isSuspended else { return }
        isSuspended = false
        flushTask?.cancel()
        parser.reset()
        listener?.startNewTask()
    }

    /// UI tests: type a transcript as if spoken.
    func fakeSay(_ text: String) { (listener as? FakeCommandListener)?.say(text) }

    private func heard(_ text: String) {
        if text != transcript { log?.record(["event": "heard", "text": String(text.suffix(80))]) }
        transcript = text
        // Scheduled before acting: if this text fires a command, the new task that follows cancels the flush,
        // so the old text is never read a second time (that fired "slower" twice: 1× → 0.5×).
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.flushDelay))
            guard !Task.isCancelled else { return }
            self?.act(on: text, final: true)
        }
        act(on: text, final: false)
    }

    private func act(on text: String, final: Bool) {
        let heardAt = Date()
        let at = heardAt.timeIntervalSinceReferenceDate
        var commands = parser.feed(text, at: at, final: final)
        // A new task starts below, so a trailing word held back in case it grew ("back back back") won't get
        // another chance: act on it now.
        if !commands.isEmpty && !final { commands += parser.feed(text, at: at, final: true) }
        let suspended = isSuspended
        if !commands.isEmpty && !suspended {
            armAutoOff()
            showsHint = false
        }
        defer {
            // A fresh task after each command: the next "back" arrives in a clean transcript, never at a word
            // position the parser has already used.
            if !commands.isEmpty { listener?.startNewTask() }
        }
        for command in commands {
            if suspended {
                log?.record(["event": "ignored", "command": command.name, "reason": "suspended"])
                continue
            }
            switch command {
            case .micOff, .micOn:
                isAsleep = command == .micOff
                lastCommand = command
                log?.record(["event": "command", "command": command.name, "partial": String(text.suffix(60))])
                show(isAsleep ? CommandChip(symbol: "mic.slash.fill", text: "Mic off · say “mic on”")
                              : CommandChip(symbol: "mic.fill", text: "Mic on"))
                continue
            case .undo:
                markFalseTrigger()
                continue
            default:
                break
            }
            guard let result = perform?(command) else {
                log?.record(["event": "ignored", "command": command.name])   // didn't apply (e.g. faster at 1×)
                continue
            }
            let latency = Int(Date().timeIntervalSince(heardAt) * 1000)
            lastCommand = command
            lastLatencyMs = latency
            lastUndo = result.undo
            commandCount += 1
            show(result.chip)
            log?.record(["event": "command", "command": command.name, "partial": String(text.suffix(60)),
                        "latencyMs": latency])
        }
    }

    private func armAutoOff() {
        autoOffTask?.cancel()
        autoOffTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.autoOffAfter))
            guard !Task.isCancelled, let self, self.isListening else { return }
            self.log?.record(["event": "autoOff"])
            self.stop()
            let minutes = Int((Self.autoOffAfter / 60).rounded())
            self.show(CommandChip(symbol: "mic.slash", text: minutes >= 1 ? "Mic off after \(minutes) min quiet" : "Mic off"))
        }
    }

    private func show(_ chip: CommandChip) {
        self.chip = chip
        chipTask?.cancel()
        chipTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { self?.chip = nil }
        }
    }

    private func fail(_ message: String) {
        stop()
        state = .unavailable(message)
    }

    /// Nonisolated: the speech callback arrives on a background queue, and a main-actor closure there traps.
    nonisolated private static func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in done.resume(returning: status == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// The log of a voice test: one JSON object per line in Documents/VoiceLogs, shared back for analysis. No audio is kept.
@MainActor
final class VoiceTestLog {
    private static let directory = URL.documentsDirectory.appending(path: "VoiceLogs", directoryHint: .isDirectory)
    private(set) var fileURL: URL?
    private var started = Date()

    func begin(settings: [String: Any]) {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        started = Date()
        let stamp = started.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        fileURL = Self.directory.appending(path: "voice-\(stamp).jsonl")
        record(["event": "start", "settings": settings])
    }

    func end(commands: Int, falseTriggers: Int) {
        record(["event": "stop", "commands": commands, "falseTriggers": falseTriggers])
    }

    func record(_ fields: [String: Any]) {
        guard let fileURL else { return }
        var line = fields
        line["t"] = (Date().timeIntervalSince(started) * 1000).rounded() / 1000
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            handle.seekToEndOfFile()
            handle.write(data + Data("\n".utf8))
            try? handle.close()
        } else {
            try? (data + Data("\n".utf8)).write(to: fileURL)
        }
    }

    /// Every log so far, newest first.
    static var allLogs: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func removeAll() { try? FileManager.default.removeItem(at: directory) }
}
