import Testing
@testable import RepasoCore

/// Camera practice words: record a take, open Compare, switch its layout.
struct CameraVoiceTests {
    @Test(arguments: [
        ("record", VoiceCommand.record), ("start recording", .record), ("Record", .record),
        ("compare", .compare),
        ("overlay", .layout(.overlay)), ("ghost", .layout(.overlay)),
        ("side by side", .layout(.sideBySide)), ("split", .layout(.sideBySide)),
    ])
    func eachWord(phrase: String, command: VoiceCommand) {
        var p = CommandParser()
        #expect(p.feed(phrase, at: 0, final: true) == [command])
    }

    /// "record" acts at once, like "stop": nothing longer starts with it.
    @Test func recordIsNotDeferred() {
        var p = CommandParser()
        #expect(p.feed("record", at: 0) == [.record])
    }

    @Test func sideBySideArrivingWordByWord() {
        var p = CommandParser()
        #expect(p.feed("side", at: 0) == [])
        #expect(p.feed("side by", at: 0.2) == [])
        #expect(p.feed("side by side", at: 0.4) == [.layout(.sideBySide)])
    }

    /// "stop recording" stops; it must not start another take.
    @Test func stopRecordingOnlyStops() {
        var p = CommandParser()
        #expect(p.feed("stop recording", at: 0, final: true) == [.pause])
    }

    /// "start over" still restarts; "start recording" records.
    @Test func startOverStaysAgain() {
        var p = CommandParser()
        #expect(p.feed("start over", at: 0, final: true) == [.again])
    }

    @Test func names() {
        #expect(VoiceCommand.record.name == "record")
        #expect(VoiceCommand.compare.name == "compare")
        #expect(VoiceCommand.layout(.overlay).name == "layout overlay")
        #expect(VoiceCommand.layout(.sideBySide).name == "layout sideBySide")
    }

    @Test func contextualStringsIncludeCameraWords() {
        let strings = VoiceVocabulary.contextualStrings
        #expect(strings.contains("record"))
        #expect(strings.contains("side by side"))
        #expect(strings.contains("overlay"))
    }
}
