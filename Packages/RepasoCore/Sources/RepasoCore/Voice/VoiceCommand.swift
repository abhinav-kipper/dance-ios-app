import Foundation

public enum VoiceCommand: Hashable, Sendable {
    case pause, play, again, slower, faster
    /// One frame forward / back (pauses first).
    case nextFrame, previousFrame
    /// Jump this many seconds (negative = back).
    case seek(Double)
    /// Set this playback speed (0.5, 0.75 or 1).
    case speed(Double)
    /// Keep stepping one frame at a time until told otherwise.
    case frameByFrame
    /// Play backwards at the current speed (or step backwards, in frame-by-frame mode).
    case reverse
    /// Stop acting on commands (talking to your partner) until `micOn`.
    case micOff, micOn
    /// Undo the last command.
    case undo
    /// Camera practice: start a take (or another one, from Compare).
    case record
    /// Camera practice: open Compare on the newest take.
    case compare
    /// Compare: switch layout.
    case layout(CompareLayout)

    /// Short name for the test strip and log.
    public var name: String {
        switch self {
        case .pause: "pause"
        case .play: "play"
        case .again: "again"
        case .slower: "slower"
        case .faster: "faster"
        case .nextFrame: "nextFrame"
        case .previousFrame: "previousFrame"
        case .seek(let s): s < 0 ? "back \(Int(-s))s" : "forward \(Int(s))s"
        case .speed(let v): "speed \(String(format: "%g", v))"   // "speed 0.5" in every locale
        case .frameByFrame: "frameByFrame"
        case .reverse: "reverse"
        case .micOff: "micOff"
        case .micOn: "micOn"
        case .undo: "undo"
        case .record: "record"
        case .compare: "compare"
        case .layout(let layout): "layout \(layout.rawValue)"
        }
    }

    /// Commands where every spoken repeat counts (each "back" is one more frame).
    var stacks: Bool {
        switch self {
        case .nextFrame, .previousFrame, .seek: true
        default: false
        }
    }
}

/// The spoken words. Short, distinct English words; "no" is deliberately absent (common in Spanish lyrics).
public enum VoiceVocabulary {
    /// Fixed phrases, longest first so "next frame" wins over "next" and "go back" over "go".
    public static let phrases: [(words: [String], command: VoiceCommand)] = [
        (["frame", "by", "frame"], .frameByFrame), (["step", "by", "step"], .frameByFrame),
        (["go", "backwards"], .reverse), (["in", "reverse"], .reverse),
        (["mic", "off"], .micOff), (["mike", "off"], .micOff), (["microphone", "off"], .micOff), (["repaso", "off"], .micOff),
        (["mic", "on"], .micOn), (["mike", "on"], .micOn), (["microphone", "on"], .micOn), (["repaso", "on"], .micOn),
        (["side", "by", "side"], .layout(.sideBySide)),
        (["start", "recording"], .record),
        (["three", "quarter", "speed"], .speed(0.75)), (["three", "quarters", "speed"], .speed(0.75)),
        (["point", "seven", "five"], .speed(0.75)),
        (["from", "the", "top"], .again),
        (["start", "over"], .again),
        (["full", "speed"], .speed(1)), (["one", "x"], .speed(1)),
        (["half", "speed"], .speed(0.5)), (["point", "five"], .speed(0.5)),
        (["next", "frame"], .nextFrame), (["previous", "frame"], .previousFrame), (["last", "frame"], .previousFrame),
        (["go", "back"], .previousFrame), (["go", "forward"], .nextFrame),
        (["stop"], .pause), (["pause"], .pause), (["wait"], .pause), (["hold"], .pause),
        (["paws"], .pause), (["pose"], .pause), (["clause"], .pause),   // how the iPhone mishears "pause"
        (["play"], .play), (["go"], .play), (["continue"], .play), (["resume"], .play),
        (["again"], .again), (["repeat"], .again), (["restart"], .again), (["top"], .again), (["beginning"], .again),
        (["slower"], .slower), (["slow"], .slower),
        (["faster"], .faster), (["fast"], .faster),
        (["normal"], .speed(1)),
        (["next"], .nextFrame), (["forward"], .nextFrame), (["frame"], .nextFrame),
        (["back"], .previousFrame), (["previous"], .previousFrame),
        (["rewind"], .seek(-5)), (["skip"], .seek(5)),
        (["undo"], .undo), (["oops"], .undo), (["cancel"], .undo),
        (["reverse"], .reverse), (["backwards"], .reverse), (["backward"], .reverse),
        // Camera practice. Not "recording" alone: "stop recording" must only stop.
        (["record"], .record), (["compare"], .compare),
        (["overlay"], .layout(.overlay)), (["ghost"], .layout(.overlay)), (["split"], .layout(.sideBySide)),
    ]

    /// Words that start "<direction> <number> seconds".
    static let directions: [String: Double] = [
        "back": -1, "backward": -1, "backwards": -1, "rewind": -1,
        "forward": 1, "forwards": 1, "ahead": 1, "skip": 1,
    ]
    static let secondsWords: Set<String> = ["second", "seconds", "sec", "secs", "s"]
    static let speedUnits: Set<String> = ["x", "times", "speed"]
    static let speeds: Set<Double> = [0.5, 0.75, 1]

    /// Trailing words that may still grow into a longer command, so they wait for the next word or a flush:
    /// "go" / "back" / "forward" (→ "go back 5 seconds"), "next" / "previous" (→ "next frame").
    static let mayGrow: Set<[String]> = [
        ["go"], ["go", "back"], ["go", "forward"], ["back"], ["forward"], ["rewind"], ["skip"],
        ["backwards"], ["backward"], ["go", "backwards"],
        ["next"], ["previous"],
    ]

    /// How the recognizer may spell the wake word.
    public static let wakeWords: Set<String> = ["repaso", "repasso", "rapaso"]

    /// Hints for the speech recognizer.
    public static var contextualStrings: [String] {
        phrases.map { $0.words.joined(separator: " ") }
            + ["go back 5 seconds", "go forward 5 seconds", "go forward 10 seconds", "0.75x", "0.5x", "1x", "repaso"]
    }

    /// Lowercased words and numbers ("0.75x" → "0.75", "x"; "75%" → "75", "%"); other punctuation dropped.
    /// A decimal comma ("0,75" on a comma-locale iPhone) becomes a dot.
    public static func tokens(_ text: String) -> [String] {
        let pattern = /\d*[.,]\d+|\d+|%|\p{L}+/
        return text.lowercased().matches(of: pattern).map { String($0.output).replacingOccurrences(of: ",", with: ".") }
    }

    static let numberWords: [String: Double] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "sixty": 60,
    ]

    /// A number at `i` and how many words it took: "5", "five", "twenty five", "a few", "a couple".
    static func number(_ t: [String], at i: Int) -> (value: Double, length: Int)? {
        guard i < t.count else { return nil }
        if let v = Double(t[i]) { return (v, 1) }
        if t[i] == "a", i + 1 < t.count {
            if t[i + 1] == "few" { return (3, 2) }
            if t[i + 1] == "couple" { return (2, 2) }
        }
        guard let v = numberWords[t[i]] else { return nil }
        if v >= 20, i + 1 < t.count, let ones = numberWords[t[i + 1]], ones < 10 { return (v + ones, 2) }
        return (v, 1)
    }
}

/// Turns a stream of partial transcripts into commands, each spoken word acted on once.
///
/// The recognizer's first guess for a word is often wrong and corrected a moment later ("paws" → "pause",
/// "a" → "again"), so every partial is re-read in full. A word position is acted on (or deliberately skipped)
/// once; a corrected word at a position not yet handled still fires.
public struct CommandParser: Sendable {
    public static let debounce: TimeInterval = 0.6
    public static let wakeWindow: TimeInterval = 3

    public var requiresWakeWord: Bool
    /// Word positions in the current recognition task already acted on or skipped.
    private var handled: Set<Int> = []
    /// Word positions where a wake word was already seen.
    private var wakeSeen: Set<Int> = []
    private var lastFired: [VoiceCommand: TimeInterval] = [:]
    private var armedUntil: TimeInterval = -.infinity
    private var lastTokens: [String] = []
    /// After "mic off": only "mic on" is acted on.
    public private(set) var isAsleep = false

    public init(requiresWakeWord: Bool = false) {
        self.requiresWakeWord = requiresWakeWord
    }

    /// Call when a new recognition task starts: its transcripts begin from scratch.
    public mutating func reset() {
        handled = []
        wakeSeen = []
        lastTokens = []
    }

    /// `partial` is the whole transcript so far for the current task; returns commands for words not yet handled.
    /// `final` means no more words are coming soon (the recognizer went quiet), so a trailing word that could
    /// still have grown ("back" → "back 5 seconds") is acted on as it stands.
    public mutating func feed(_ partial: String, at time: TimeInterval, final: Bool = false) -> [VoiceCommand] {
        let tokens = VoiceVocabulary.tokens(partial)
        // After a pause the iPhone's recognizer starts a fresh sentence in the same task ("Stop" … then just
        // "Play"): its words sit at positions already handled, so they must be read as new. A sentence that is
        // still growing or being corrected keeps its first word; a fresh one almost never does. (It re-sends the
        // same text many times a second, so a quiet gap can't be used to spot it. The controller also starts a
        // new task after every command, so "back … back" each arrive fresh.)
        if let first = tokens.first, let previous = lastTokens.first, first != previous { reset() }
        lastTokens = tokens
        // The recognizer shortened its text: positions past the end are free for new words again.
        handled = handled.filter { $0 < tokens.count }
        wakeSeen = wakeSeen.filter { $0 < tokens.count }
        var out: [VoiceCommand] = []
        var i = 0
        while i < tokens.count {
            guard let (length, command) = Self.match(tokens, at: i) else {
                if VoiceVocabulary.wakeWords.contains(tokens[i]), wakeSeen.insert(i).inserted {
                    armedUntil = time + Self.wakeWindow
                }
                i += 1
                continue
            }
            defer { i += length }
            if !final, Self.mayStillGrow(tokens, at: i, length: length, command: command) { continue }
            guard handled.insert(i).inserted else { continue }
            let isMicWord = command == .micOff || command == .micOn
            if isAsleep && command != .micOn { continue }          // talking to your partner: ignore
            guard isMicWord || !requiresWakeWord || time <= armedUntil else { continue }
            if !command.stacks, let last = lastFired[command], time - last < Self.debounce { continue }
            lastFired[command] = time
            if command == .micOff { isAsleep = true }
            if command == .micOn { isAsleep = false }
            out.append(command)
        }
        return out
    }

    /// Words that may still turn into a longer command, so they wait for the next word or a flush:
    /// "back" → "back 5 seconds", "go" → "go back", "next" → "next frame", "frame" / "frame by" → "frame by frame".
    /// Never "stop" or "play": those must act at once.
    private static func mayStillGrow(_ t: [String], at i: Int, length: Int, command: VoiceCommand) -> Bool {
        if (command == .pause || command == .play) && t[i] != "go" { return false }   // "go" may become "go back"
        if i + length == t.count, VoiceVocabulary.mayGrow.contains(Array(t[i..<i + length])) { return true }
        let tail = Array(t[i...])
        return VoiceVocabulary.phrases.contains { $0.words.count > tail.count && $0.words.starts(with: tail) }
    }

    static func match(_ t: [String], at i: Int) -> (Int, VoiceCommand)? {
        if let seek = matchSeconds(t, at: i) { return seek }
        if let (length, command) = matchSpeed(t, at: i) { return (length + speedUnitLength(t, at: i + length), command) }
        for phrase in VoiceVocabulary.phrases {
            let n = phrase.words.count
            guard i + n <= t.count, Array(t[i..<i + n]) == phrase.words else { continue }
            if case .speed = phrase.command { return (n + speedUnitLength(t, at: i + n), phrase.command) }
            return (n, phrase.command)
        }
        return nil
    }

    /// Words after a speed that are its unit: "x", "times", "speed", or "1x" (the iPhone corrects "point five X"
    /// to "point five 1x").
    private static func speedUnitLength(_ t: [String], at j: Int) -> Int {
        guard j < t.count else { return 0 }
        if VoiceVocabulary.speedUnits.contains(t[j]) { return 1 }
        if t[j] == "1", j + 1 < t.count, t[j + 1] == "x" { return 2 }
        return 0
    }

    /// "[go] back|forward <number> [seconds]".
    private static func matchSeconds(_ t: [String], at i: Int) -> (Int, VoiceCommand)? {
        var j = i
        if t[j] == "go", j + 1 < t.count, VoiceVocabulary.directions[t[j + 1]] != nil { j += 1 }
        guard let sign = VoiceVocabulary.directions[t[j]],
              let (value, numberLength) = VoiceVocabulary.number(t, at: j + 1), value > 0 else { return nil }
        var end = j + 1 + numberLength
        if end < t.count, VoiceVocabulary.secondsWords.contains(t[end]) { end += 1 }
        return (end - i, .seek(sign * value))
    }

    /// "0.75x", "0.75 times", "75%", "0.75", "1x".
    private static func matchSpeed(_ t: [String], at i: Int) -> (Int, VoiceCommand)? {
        guard let value = Double(t[i]) else { return nil }
        let next = i + 1 < t.count ? t[i + 1] : nil
        if let next, next == "%" || next == "percent", VoiceVocabulary.speeds.contains(value / 100) {
            return (2, .speed(value / 100))
        }
        guard VoiceVocabulary.speeds.contains(value) else { return nil }
        if let next, VoiceVocabulary.speedUnits.contains(next) { return (2, .speed(value)) }
        return t[i].contains(".") ? (1, .speed(value)) : nil   // a bare "0.75", but never a bare "1"
    }
}

public enum StepJump {
    /// `current + seconds`, kept inside `range`.
    public static func target(current: Double, range: ClosedRange<Double>, by seconds: Double) -> Double {
        min(max(current + seconds, range.lowerBound), range.upperBound)
    }
}
