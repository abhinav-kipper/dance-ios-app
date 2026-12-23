import Testing
@testable import RepasoCore

struct VoiceCommandParserTests {
    /// Words that stand alone. `final: true` flushes words that could still grow ("back" → "back 5 seconds").
    @Test(arguments: [
        ("stop", VoiceCommand.pause), ("pause", .pause), ("wait", .pause), ("hold", .pause),
        ("play", .play), ("go", .play), ("continue", .play), ("resume", .play),
        ("again", .again), ("repeat", .again), ("restart", .again), ("from the top", .again),
        ("start over", .again), ("top", .again), ("beginning", .again),
        ("slower", .slower), ("slow", .slower), ("faster", .faster),
        ("normal", .speed(1)), ("full speed", .speed(1)),
        ("next", .nextFrame), ("forward", .nextFrame), ("next frame", .nextFrame), ("frame", .nextFrame),
        ("back", .previousFrame), ("previous", .previousFrame), ("previous frame", .previousFrame),
        ("rewind", .seek(-5)), ("skip", .seek(5)),
    ])
    func eachWord(phrase: String, command: VoiceCommand) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [command])
    }

    // MARK: Seconds

    @Test(arguments: [
        ("go back 5 seconds", VoiceCommand.seek(-5)), ("back 5 seconds", .seek(-5)), ("back five seconds", .seek(-5)),
        ("go forward 10 seconds", .seek(10)), ("forward 10", .seek(10)), ("go forward ten seconds", .seek(10)),
        ("rewind 3", .seek(-3)), ("skip 20 seconds", .seek(20)), ("go back a few seconds", .seek(-3)),
        ("back twenty five seconds", .seek(-25)), ("Go back 5 sec", .seek(-5)), ("ahead 2 seconds", .seek(2)),
    ])
    func seconds(phrase: String, command: VoiceCommand) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0) == [command])
    }

    /// "go back 5 seconds" arrives word by word: "go" must not play and "back" must not step a frame.
    @Test func secondsArrivingWordByWord() {
        var p = CommandParser()
        #expect(p.feed("go", at: 0) == [])
        #expect(p.feed("go back", at: 0.2) == [])
        #expect(p.feed("go back 5", at: 0.4) == [.seek(-5)])
        #expect(p.feed("go back 5 seconds", at: 0.6) == [])
    }

    // MARK: Speed

    @Test(arguments: [
        ("0.75x", VoiceCommand.speed(0.75)), ("0.75 X", .speed(0.75)), ("0.75 times", .speed(0.75)), ("0.75", .speed(0.75)),
        (".75", .speed(0.75)), ("75%", .speed(0.75)), ("point seven five", .speed(0.75)), ("three quarter speed", .speed(0.75)),
        ("0.5x", .speed(0.5)), ("half speed", .speed(0.5)), ("point five", .speed(0.5)), ("50%", .speed(0.5)),
        ("1x", .speed(1)), ("one x", .speed(1)), ("1.0", .speed(1)),
        ("0,75x", .speed(0.75)), ("0,5 X", .speed(0.5)),
    ])
    func speeds(phrase: String, command: VoiceCommand) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [command])
    }

    // MARK: Frame by frame

    @Test(arguments: ["frame by frame", "Frame by frame", "step by step"])
    func frameByFrameStartsStepping(phrase: String) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [.frameByFrame])
    }

    /// "frame by frame" arrives word by word: "frame" must not step a single frame on the way.
    @Test func frameByFrameArrivingWordByWord() {
        var p = CommandParser()
        #expect(p.feed("frame", at: 0) == [])
        #expect(p.feed("frame by", at: 0.2) == [])
        #expect(p.feed("frame by frame", at: 0.4) == [.frameByFrame])
        #expect(p.feed("frame by frame", at: 1.0, final: true) == [])
    }

    @Test func playFrameByFrame() {
        var p = CommandParser()
        #expect(p.feed("play frame by frame", at: 0, final: true) == [.play, .frameByFrame])
    }

    @Test func loneFrameStillStepsOne() {
        var p = CommandParser()
        #expect(p.feed("frame", at: 0) == [])
        #expect(p.feed("frame", at: 0.6, final: true) == [.nextFrame])
    }

    // MARK: Reverse

    @Test(arguments: ["reverse", "Reverse", "backwards", "go backwards", "play backwards", "in reverse"])
    func reverseWords(phrase: String) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true).last == .reverse)
    }

    /// "backwards" can still become "backwards 5 seconds": a jump, not reverse playback.
    @Test func backwardsWithSecondsIsAJump() {
        var p = CommandParser()
        #expect(p.feed("backwards", at: 0) == [])
        #expect(p.feed("backwards 5 seconds", at: 0.3) == [.seek(-5)])
    }

    @Test func reverseIsInstant() {
        var p = CommandParser()
        #expect(p.feed("reverse", at: 0) == [.reverse])
    }

    // MARK: Mic off / on (talking to your partner)

    @Test func micOffIgnoresEverythingUntilMicOn() {
        var p = CommandParser()
        #expect(p.feed("mic off", at: 0) == [.micOff])
        #expect(p.isAsleep)
        p.reset()
        #expect(p.feed("ok now go back and stop then play again", at: 2, final: true) == [])
        p.reset()
        #expect(p.feed("mic on", at: 5) == [.micOn])
        #expect(!p.isAsleep)
        p.reset()
        #expect(p.feed("stop", at: 6) == [.pause])
    }

    @Test(arguments: ["mic off", "mike off", "microphone off", "Repaso off"])
    func sleepWords(phrase: String) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [.micOff])
    }

    @Test(arguments: ["mic on", "mike on", "microphone on", "Repaso on"])
    func wakeWords(phrase: String) {
        var p = CommandParser()
        _ = p.feed("mic off", at: 0, final: true)
        p.reset()
        #expect(p.feed(phrase, at: 1, final: true) == [.micOn])
    }

    /// Mic words work even in wake-word mode, without saying "Repaso" first.
    @Test func micWordsIgnoreWakeWordMode() {
        var p = CommandParser(requiresWakeWord: true)
        #expect(p.feed("mic off", at: 0, final: true) == [.micOff])
        p.reset()
        #expect(p.feed("mic on", at: 1, final: true) == [.micOn])
    }

    @Test(arguments: ["undo", "oops", "cancel"])
    func undoWords(phrase: String) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [.undo])
    }

    // MARK: Frames repeat

    @Test func backBackBackIsThreeFrames() {
        var p = CommandParser()
        #expect(p.feed("back back back", at: 0, final: true) == [.previousFrame, .previousFrame, .previousFrame])
    }

    @Test func nextNextNextIsThreeFrames() {
        var p = CommandParser()
        #expect(p.feed("next", at: 0) == [])                       // could be "next frame"
        #expect(p.feed("next next", at: 0.3) == [.nextFrame])
        #expect(p.feed("next next next", at: 0.6) == [.nextFrame])
        #expect(p.feed("next next next", at: 1.2, final: true) == [.nextFrame])
    }

    @Test func nextFrameCountsOnce() {
        var p = CommandParser()
        #expect(p.feed("next", at: 0) == [])
        #expect(p.feed("next frame", at: 0.2) == [.nextFrame])
        #expect(p.feed("next frame", at: 0.4, final: true) == [])
    }

    // MARK: Recognizer behaviour

    /// Replays the iPhone log of 2026-12-23 22:57: after each pause the recognizer starts a fresh sentence in the
    /// same task ("Stop", then just "Slow", then just "Play"). Each must act, not only the first.
    @Test func freshSentenceAfterPauseActs() {
        var p = CommandParser()
        #expect(p.feed("Stop", at: 3.31) == [.pause])
        #expect(p.feed("Slow", at: 6.60) == [.slower])
        #expect(p.feed("Next", at: 11.21) == [])
        #expect(p.feed("Next", at: 11.81, final: true) == [.nextFrame])
        p.reset()                                                // the controller starts a new task after a command
        #expect(p.feed("Next next", at: 15.62) == [.nextFrame])
        #expect(p.feed("Next next", at: 16.22, final: true) == [.nextFrame])
        p.reset()
        #expect(p.feed("Next", at: 19.62) == [])
        #expect(p.feed("Next", at: 20.22, final: true) == [.nextFrame])
        #expect(p.feed("Play", at: 26.41) == [.play])
        #expect(p.feed("Pause", at: 65.94) == [.pause])
        #expect(p.feed("One", at: 86.35) == [])
        #expect(p.feed("One x", at: 86.51) == [.speed(1)])
        p.reset()
        #expect(p.feed("One", at: 88.72) == [])
        #expect(p.feed("One x", at: 88.92) == [.speed(1)])
        #expect(p.feed("Play", at: 105.11) == [.play])
        #expect(p.feed("Continue", at: 125.91) == [.play])
        #expect(p.feed("Stop", at: 158.91) == [.pause])
        #expect(p.feed("Forward", at: 163.91) == [])
        #expect(p.feed("Forward", at: 164.51, final: true) == [.nextFrame])
        #expect(p.feed("Again", at: 171.43) == [.again])
        #expect(p.feed("Restart", at: 173.80) == [.again])
    }

    /// Log of 2026-12-23 23:11: the recognizer re-sends the same text many times a second, so a new sentence must be
    /// spotted by its first word changing, not by a quiet gap between updates.
    @Test func newSentenceRightAfterRepeatedPartials() {
        var p = CommandParser()
        #expect(p.feed("Stop", at: 87.81) == [.pause])
        #expect(p.feed("Stop", at: 87.95) == [])
        #expect(p.feed("Stop", at: 88.10) == [])
        #expect(p.feed("Stop", at: 88.41, final: true) == [])
        #expect(p.feed("Stop", at: 89.90) == [])
        #expect(p.feed("Play", at: 90.02) == [.play])
        #expect(p.feed("Play", at: 90.20) == [])
        #expect(p.feed("Stop", at: 114.70) == [.pause])
    }

    /// Log of 2026-12-23 23:11: "point five x" is first written "Point five X", then corrected to "Point five 1x";
    /// that "1x" is the unit, not a second command that sets 1×.
    @Test func pointFiveXCorrectedToOneXStaysHalfSpeed() {
        var p = CommandParser()
        #expect(p.feed("Point", at: 136.71) == [])
        #expect(p.feed("Point five", at: 137.00) == [.speed(0.5)])
        #expect(p.feed("Point five X", at: 137.52) == [])
        #expect(p.feed("Point five 1x", at: 139.10) == [])
        #expect(p.feed("Point five X play", at: 142.13) == [.play])
    }

    @Test(arguments: ["0.5 1x", "0.75 1x", "half speed 1x", "point seven five 1x"])
    func oneXAfterASpeedIsItsUnit(phrase: String) {
        var p = CommandParser()
        let commands = p.feed(phrase, at: 0, final: true)
        #expect(commands.count == 1)
        #expect(commands.first != .speed(1))
    }

    /// The same sentence growing ("Next forward" → "Next forward forward") adds only the new word.
    @Test func growingSentenceAddsOnlyNewWords() {
        var p = CommandParser()
        #expect(p.feed("Next forward", at: 65.03, final: true) == [.nextFrame, .nextFrame])
        #expect(p.feed("Next forward forward", at: 68.41, final: true) == [.nextFrame])
    }

    /// A quick correction ("paws" → "pause") is still the same sentence, not a fresh one.
    @Test func quickCorrectionIsNotAFreshSentence() {
        var p = CommandParser()
        #expect(p.feed("stop", at: 0) == [.pause])
        #expect(p.feed("Stop", at: 0.2) == [])
    }

    @Test func commonMishearingsOfPause() {
        var p = CommandParser()
        #expect(p.feed("paws", at: 0, final: true) == [.pause])
        p = CommandParser()
        #expect(p.feed("clause", at: 0, final: true) == [.pause])
    }

    /// The recognizer's first guess is often wrong and corrected a moment later.
    @Test func revisedWordStillFires() {
        var p = CommandParser()
        #expect(p.feed("pa", at: 0) == [])
        #expect(p.feed("pause", at: 0.2) == [.pause])
        #expect(p.feed("pause", at: 0.4) == [])
    }

    @Test func revisedWordMidSentenceFires() {
        var p = CommandParser()
        #expect(p.feed("ok a", at: 0) == [])
        #expect(p.feed("ok again", at: 0.2) == [.again])
        #expect(p.feed("ok again play", at: 0.9) == [.play])
    }

    /// From the device log: "Again play" acted only on "play".
    @Test func againThenPlayBothFire() {
        var p = CommandParser()
        #expect(p.feed("Again play", at: 0) == [.again, .play])
    }

    @Test func growingPartialsDoNotRefire() {
        var p = CommandParser()
        #expect(p.feed("stop", at: 0) == [.pause])
        #expect(p.feed("stop", at: 0.1) == [])
        #expect(p.feed("stop now", at: 0.2) == [])
        #expect(p.feed("stop now play", at: 0.9) == [.play])
    }

    @Test func slowBecomingSlowerFiresOnce() {
        var p = CommandParser()
        #expect(p.feed("slow", at: 0) == [.slower])
        #expect(p.feed("slower", at: 0.1) == [])
    }

    @Test func sameCommandDebounced() {
        var p = CommandParser()
        #expect(p.feed("stop", at: 0) == [.pause])
        #expect(p.feed("stop stop", at: 0.3) == [])
        #expect(p.feed("stop stop stop", at: 1.0) == [.pause])
    }

    @Test func caseAndPunctuation() {
        var p = CommandParser()
        #expect(p.feed("OK, Stop!", at: 0) == [.pause])
    }

    @Test func newTaskResets() {
        var p = CommandParser()
        #expect(p.feed("stop", at: 0) == [.pause])
        p.reset()
        #expect(p.feed("stop", at: 5) == [.pause])
    }

    @Test func wakeWordGates() {
        var p = CommandParser(requiresWakeWord: true)
        #expect(p.feed("stop", at: 0) == [])
        #expect(p.feed("stop repaso pause", at: 1) == [.pause])
        #expect(p.feed("stop repaso pause slower", at: 2) == [.slower])   // armed for 3s
        #expect(p.feed("stop repaso pause slower faster", at: 5) == [])   // expired
    }

    @Test func bachataLyricsDoNotMatch() {
        var p = CommandParser()
        let lyrics = "no no no baby corazón te quiero amor solo mi vida bailando contigo quédate aquí yo te amo"
        #expect(p.feed(lyrics, at: 0, final: true) == [])
    }

    @Test func namesIgnoreLocale() {
        #expect(VoiceCommand.speed(0.5).name == "speed 0.5")
        #expect(VoiceCommand.speed(0.75).name == "speed 0.75")
        #expect(VoiceCommand.seek(-5).name == "back 5s")
    }

    @Test func contextualStringsCoverVocabulary() {
        let strings = VoiceVocabulary.contextualStrings
        #expect(strings.contains("from the top"))
        #expect(strings.contains("go back 5 seconds"))
        #expect(strings.contains("0.75x"))
        #expect(strings.contains("repaso"))
    }
}

struct StepJumpTests {
    @Test func clampsToRange() {
        #expect(StepJump.target(current: 5, range: 4...12, by: -2) == 4)
        #expect(StepJump.target(current: 8, range: 4...12, by: -2) == 6)
        #expect(StepJump.target(current: 11, range: 4...12, by: 2) == 12)
    }
}
