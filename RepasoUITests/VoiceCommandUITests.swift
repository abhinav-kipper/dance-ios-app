import XCTest

/// Voice commands in the Player, with typed transcripts standing in for speech (`-fakeVoice`) and the test panel
/// (`-voiceTest`) showing what was recognised.
/// Needs `seed.mov` in the app's Documents folder (see DemoSeed); skipped otherwise.
@MainActor
final class VoiceCommandUITests: XCTestCase {
    private let app = XCUIApplication()

    func testVoiceCommandsDrivePlayer() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews", "-fakeVoice", "-voiceTest"]
        app.launch()
        let turns = button(beginningWith: "Turns")
        guard turns.waitForExistence(timeout: 15) else {
            throw XCTSkip("No seed.mov in the app container; DemoSeed did nothing.")
        }
        turns.tap()
        let wrap = button(beginningWith: "Wrap and unwrap")
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        wrap.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))

        // Mic on (pausing shows the top bar, which fades while playing): the test strip appears
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        RunLoop.current.run(until: .now.addingTimeInterval(0.7))
        let mic = app.buttons["Start voice commands"]
        XCTAssertTrue(mic.waitForExistence(timeout: 3))
        mic.tap()
        let field = app.textFields["fake-voice"]
        XCTAssertTrue(field.waitForExistence(timeout: 3), "listening shows the voice strip")
        XCTAssertTrue(app.buttons["Stop voice commands"].waitForExistence(timeout: 3))

        say("play", in: field)
        XCTAssertTrue(app.staticTexts["play"].waitForExistence(timeout: 2), "“play” resumes")
        say("ok stop", in: field)
        XCTAssertTrue(app.staticTexts["pause"].waitForExistence(timeout: 2), "“stop” pauses")
        let video = app.descendants(matching: .any)["Video"].firstMatch
        XCTAssertEqual(video.label, "Play", "the video really paused")
        snap("30-voice-paused")

        // The recognizer's first guess is corrected a moment later: the corrected word must still act
        say("play|pl|play", in: field)
        XCTAssertTrue(app.staticTexts["play"].waitForExistence(timeout: 2))
        say("paws|pause", in: field)
        XCTAssertTrue(app.staticTexts["pause"].waitForExistence(timeout: 2), "“paws” corrected to “pause” pauses")
        XCTAssertEqual(video.label, "Play")
        say("a|again", in: field)
        XCTAssertTrue(app.staticTexts["again"].waitForExistence(timeout: 2), "“a” corrected to “again” restarts")
        XCTAssertTrue(video.label == "Pause", "“again” plays from the top")
        say("stop", in: field)

        // Frame by frame: three "next frame"s step three frames, paused
        let position = app.descendants(matching: .any)["Position"].firstMatch
        app.showPlayerControls()
        let before = position.value as? String ?? ""
        say("next frame next frame next frame", in: field)
        XCTAssertTrue(app.staticTexts["nextFrame"].waitForExistence(timeout: 2))
        XCTAssertNotEqual(position.value as? String ?? "", before, "next frame moves the playhead")
        XCTAssertEqual(video.label, "Play", "stepping keeps it paused")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '0 wrong'")).firstMatch.exists)
        let afterNext = position.value as? String ?? ""
        say("back back back", in: field)   // each "back" is one frame back
        XCTAssertTrue(app.staticTexts["previousFrame"].waitForExistence(timeout: 2))
        XCTAssertNotEqual(position.value as? String ?? "", afterNext, "back steps the playhead back")
        say("previous", in: field)         // a lone "previous" acts after a short pause, and stays on this clip
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertTrue(app.staticTexts["Turns 3 / 3"].exists, "voice never changes the clip")
        snap("32-voice-frames")

        say("normal", in: field)   // speed persists between runs: start from 1×
        say("slower", in: field)
        XCTAssertTrue(app.staticTexts["slower"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["speed-0.75"].firstMatch.isSelected, "“slower” moves the speed pill")
        say("0.5x", in: field)
        XCTAssertTrue(app.staticTexts["speed 0.5"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["speed-0.5"].firstMatch.isSelected, "“0.5x” sets 0.5×")
        say("1x", in: field)
        XCTAssertTrue(app.buttons["speed-1.0"].firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["speed-1.0"].firstMatch.isSelected, "“1x” sets 1×")

        // The iPhone writes "point five x" as "Point five X", then corrects it to "Point five 1x": stays at 0.5×
        say("Point|Point five|Point five X|Point five 1x", in: field)
        XCTAssertTrue(app.staticTexts["speed 0.5"].waitForExistence(timeout: 2))
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertTrue(app.buttons["speed-0.5"].firstMatch.isSelected, "“point five x” stays at 0.5×, not 1×")

        say("go|go back|go back 5|go back 5 seconds", in: field)
        XCTAssertTrue(app.staticTexts["back 5s"].waitForExistence(timeout: 2), "“go back 5 seconds” jumps 5s")
        XCTAssertEqual(video.label, "Play", "“go” inside “go back” doesn't start playing")

        say("baby corazón no no", in: field)   // lyrics: nothing happens
        XCTAssertTrue(app.staticTexts["back 5s"].exists, "lyrics don't change the last command")

        // Frame by frame keeps stepping until another command
        say("stop", in: field)
        app.showPlayerControls()
        say("frame|frame by|frame by frame", in: field)
        XCTAssertTrue(app.staticTexts["frameByFrame"].waitForExistence(timeout: 2))
        let stepA = position.value as? String ?? ""
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertNotEqual(position.value as? String ?? "", stepA, "frame by frame keeps stepping")
        say("stop", in: field)
        RunLoop.current.run(until: .now.addingTimeInterval(0.3))
        let stepB = position.value as? String ?? ""
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertEqual(position.value as? String ?? "", stepB, "“stop” ends frame by frame")

        // Reverse: plays backwards at the current speed; in frame-by-frame mode it steps backwards
        say("go back 5 seconds", in: field)   // leave room before the clip's start
        say("forward 8 seconds", in: field)
        say("reverse", in: field)
        XCTAssertTrue(app.staticTexts["reverse"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Can't reverse this video"].exists, "this video can play backwards")
        XCTAssertTrue(video.waitForLabel("Pause"), "reverse is playing")
        let revA = position.value as? String ?? ""
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        let revB = position.value as? String ?? ""
        XCTAssertLessThan(revB, revA, "the playhead moves backwards (\(revA) → \(revB))")
        say("frame by frame", in: field)
        say("reverse", in: field)
        RunLoop.current.run(until: .now.addingTimeInterval(0.3))
        let revC = position.value as? String ?? ""
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertLessThan(position.value as? String ?? "", revC, "frame by frame, then reverse, steps backwards")
        XCTAssertEqual(video.label, "Play", "stepping backwards stays paused")
        say("stop", in: field)

        // Mic off: talking to a partner doesn't trigger anything until "mic on"
        say("mic off", in: field)
        XCTAssertTrue(app.staticTexts["Mic off: say “mic on” to use commands again"].waitForExistence(timeout: 2))
        say("ok let's play it again", in: field)
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertEqual(video.label, "Play", "commands are ignored while the mic is off")
        say("mic on", in: field)
        say("play", in: field)
        XCTAssertTrue(video.waitForLabel("Pause"), "commands work again after “mic on”")
        say("oops", in: field)
        XCTAssertTrue(video.waitForLabel("Play"), "“oops” undoes the last command")

        // Wrong: undoes the last command and counts it ("oops" already counted one)
        say("play", in: field)
        XCTAssertTrue(video.waitForLabel("Pause"))
        app.buttons["Wrong"].tap()
        XCTAssertTrue(video.waitForLabel("Play"), "Wrong undoes “play”")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '2 wrong'")).firstMatch
            .waitForExistence(timeout: 2))
        snap("31-voice-strip")

        // Mic off: the strip goes away
        app.buttons["Stop voice commands"].tap()
        XCTAssertFalse(field.waitForExistence(timeout: 1))
    }

    private func say(_ text: String, in field: XCUIElement) {
        guard field.waitForExistence(timeout: 2) else { return }
        field.tap()
        field.typeText(text + "\n")
    }

    private func button(beginningWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// Listening stops by itself after a quiet spell (20 minutes; 3 seconds here).
@MainActor
final class VoiceAutoOffUITests: XCTestCase {
    func testMicTurnsOffAfterQuietSpell() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews", "-fakeVoice", "-voiceAutoOff", "3"]
        app.launch()
        let turns = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Turns")).firstMatch
        guard turns.waitForExistence(timeout: 15) else { throw XCTSkip("No seed.mov in the app container.") }
        turns.tap()
        let wrap = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wrap and unwrap")).firstMatch
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        wrap.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        RunLoop.current.run(until: .now.addingTimeInterval(0.7))
        app.buttons["Start voice commands"].tap()
        XCTAssertTrue(app.textFields["fake-voice"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["fake-voice"].waitForNonExistence(timeout: 8), "listening stops after the quiet spell")
        XCTAssertTrue(app.buttons["Start voice commands"].exists)
    }
}

/// Without `-voiceTest`, listening shows what you can say until you've said something, and none of the test panel.
@MainActor
final class VoiceEverydayUITests: XCTestCase {
    private let app = XCUIApplication()

    func testListeningShowsNoTestPanel() throws {
        try openPausedPlayer()
        let video = app.descendants(matching: .any)["Video"].firstMatch
        app.buttons["Start voice commands"].tap()
        let field = app.textFields["fake-voice"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Wrong"].exists, "no test panel")
        XCTAssertFalse(app.buttons["Echo cancel"].exists)
        XCTAssertFalse(app.staticTexts["0 cmd · 0 wrong"].exists)
        let hint = app.staticTexts["voice-hint"]
        XCTAssertTrue(hint.exists, "it says what you can say")

        field.tap()
        field.typeText("play\n")
        XCTAssertTrue(video.waitForLabel("Pause"), "commands work")
        XCTAssertTrue(hint.waitForNonExistence(timeout: 2), "the hint goes once you know")
        field.tap()
        field.typeText("mic off\n")
        XCTAssertTrue(app.staticTexts["Mic off · say “mic on”"].firstMatch.waitForExistence(timeout: 2))
        RunLoop.current.run(until: .now.addingTimeInterval(2))
        XCTAssertTrue(hint.exists, "it stays, so you know why nothing happens")
        field.tap()
        field.typeText("mic on\n")
        XCTAssertTrue(hint.waitForNonExistence(timeout: 2))
    }

    /// The camera screen says what to say itself ("record"), and "back" does nothing there: only "Mic off" shows.
    func testCameraSuggestsOnlyItsOwnCommands() throws {
        try openPausedPlayer()
        app.showPlayerControls()
        app.buttons["Practice with camera"].tap()
        XCTAssertTrue(app.buttons["Close camera"].waitForExistence(timeout: 5))
        // The Player behind the camera has a mic button too
        let mics = app.buttons.matching(identifier: "Start voice commands").allElementsBoundByIndex
        try XCTUnwrap(mics.last { $0.isHittable }).tap()
        let field = app.textFields["fake-voice"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        let hint = app.staticTexts["voice-hint"]
        XCTAssertFalse(hint.exists, "no commands that do nothing here")
        field.tap()
        field.typeText("mic off\n")
        XCTAssertTrue(hint.waitForExistence(timeout: 2))
        XCTAssertEqual(hint.label, "Mic off · say “mic on”")
    }

    private func openPausedPlayer() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews", "-fakeVoice", "-fakeCamera"]
        app.launch()
        let turns = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Turns")).firstMatch
        guard turns.waitForExistence(timeout: 15) else { throw XCTSkip("No seed.mov in the app container.") }
        turns.tap()
        let wrap = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wrap and unwrap")).firstMatch
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        wrap.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        RunLoop.current.run(until: .now.addingTimeInterval(0.7))
    }
}

/// The real (not fake) mic path: asking for microphone and speech permission must not crash.
@MainActor
final class VoicePermissionUITests: XCTestCase {
    func testMicPermissionPromptDoesNotCrash() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .microphone)
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews"]
        app.launch()
        let turns = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Turns")).firstMatch
        guard turns.waitForExistence(timeout: 15) else { throw XCTSkip("No seed.mov in the app container.") }
        turns.tap()
        let wrap = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Wrap and unwrap")).firstMatch
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        wrap.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        RunLoop.current.run(until: .now.addingTimeInterval(0.7))
        app.buttons["Start voice commands"].tap()

        // Answer every system permission prompt (speech, then microphone)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "OK"])).firstMatch
            if allow.waitForExistence(timeout: 4) { allow.tap() }
        }
        RunLoop.current.run(until: .now.addingTimeInterval(2))
        XCTAssertEqual(app.state, .runningForeground, "the app is still running after the permission prompts")
        XCTAssertTrue(app.buttons["Close player"].exists)
    }
}

extension XCUIElement {
    /// Waits for this element's label to become `label`.
    @MainActor
    func waitForLabel(_ label: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: self)], timeout: timeout) == .completed
    }
}
