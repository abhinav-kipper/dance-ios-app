import XCTest

/// Practice with camera: record along with a clip, then Compare. The camera is a bundled clip (`-fakeCamera`) and
/// typed transcripts stand in for speech (`-fakeVoice`). Needs `seed.mov` in the app's Documents folder.
@MainActor
final class CameraPracticeUITests: XCTestCase {
    private let app = XCUIApplication()

    func testRecordAlongThenCompare() throws {
        continueAfterFailure = false
        try openCamera(countdown: 3, extra: ["-tvPreview"])   // screenshots show the TV layout in a corner

        // Record: the countdown counts down, then REC shows while the take records
        let record = app.buttons["Record"]
        waitUntilReadyToRecord()
        // One Mirror switch flips the teacher and you together (it's remembered, so start from on)
        let mirror = app.buttons["Mirror"]
        XCTAssertTrue(mirror.exists)
        if !mirror.isSelected { mirror.tap() }
        XCTAssertTrue(app.buttons["Mirror"].isSelected)
        snap("40-camera-ready")
        record.tap()
        let countdown = app.descendants(matching: .any)["countdown"].firstMatch
        XCTAssertTrue(countdown.waitForExistence(timeout: 3), "the countdown shows")
        snap("41-camera-countdown")
        let rec = app.descendants(matching: .any)["rec"].firstMatch
        XCTAssertTrue(rec.waitForExistence(timeout: 8), "REC shows once the countdown reaches Go")
        snap("42-camera-recording")
        RunLoop.current.run(until: .now.addingTimeInterval(2.2))
        app.buttons["Stop"].tap()

        // Compare opens on the new take
        XCTAssertTrue(app.staticTexts["Takes (1)"].waitForExistence(timeout: 15), "Compare opens with the take")
        let take = app.descendants(matching: .any)["take"].firstMatch
        let teacher = app.descendants(matching: .any)["teacher"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 3))
        XCTAssertTrue(teacher.exists)
        waitFor(take, label: "Pause", "the take plays by itself")
        snap("43-compare-side-by-side")

        app.buttons["layout-overlay"].tap()
        XCTAssertTrue(app.buttons["layout-overlay"].isSelected, "Overlay is chosen")
        let mirrorYou = app.buttons["Mirror you"]
        XCTAssertTrue(mirrorYou.isSelected, "the take opens mirrored, as it was seen")
        XCTAssertTrue(app.buttons["Mirror teacher"].isSelected, "and so does the teacher: both sides match")
        mirrorYou.tap()
        XCTAssertFalse(app.buttons["Mirror you"].isSelected, "Mirror you turns off")
        snap("44-compare-overlay")

        // Voice drives both videos together
        hittable(app.buttons.matching(identifier: "Start voice commands")).tap()   // covered screens have one too
        let field = app.textFields["fake-voice"]
        XCTAssertTrue(field.waitForExistence(timeout: 3), "listening shows the voice strip")
        say("stop", in: field)
        XCTAssertTrue(app.staticTexts["pause"].waitForExistence(timeout: 2), "“stop” pauses")
        waitFor(take, label: "Play", "the take paused")
        waitFor(teacher, label: "Play", "the teacher paused with it")

        let takeBefore = take.value as? String
        let teacherBefore = teacher.value as? String
        say("next frame", in: field)
        XCTAssertTrue(app.staticTexts["nextFrame"].waitForExistence(timeout: 2))
        waitForChange(take, from: takeBefore, "next frame moves the take")
        waitForChange(teacher, from: teacherBefore, "and the teacher with it")
        let takeAfter = take.value as? String
        let teacherAfter = teacher.value as? String
        say("back", in: field)
        XCTAssertTrue(app.staticTexts["previousFrame"].waitForExistence(timeout: 2))
        waitForChange(take, from: takeAfter, "back steps the take back")
        waitForChange(teacher, from: teacherAfter, "and the teacher with it")
        XCTAssertEqual(take.label, "Play", "stepping keeps both paused")
        XCTAssertEqual(teacher.label, "Play")
        say("mic off", in: field)

        // Share side by side for phones: the video is made, then the system share sheet opens over it
        hittable(app.buttons.matching(identifier: "Share take")).tap()
        let sideBySide = app.buttons["Side by side for phones"]
        XCTAssertTrue(sideBySide.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Side by side, whole videos"].exists)
        sideBySide.tap()
        // Frame it first: a pinch zooms the class side, Reset undoes it, then Make video
        let classSide = app.descendants(matching: .any)["Class framing"].firstMatch
        XCTAssertTrue(classSide.waitForExistence(timeout: 5), "the framing preview shows")
        let make = app.buttons["Make video"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: make)], timeout: 5)
        XCTAssertEqual(value(of: classSide), "Size 100%")
        classSide.pinch(withScale: 1.5, velocity: 1)
        XCTAssertNotEqual(value(of: classSide), "Size 100%", "a pinch zooms the class side")
        snap("44-share-framing")
        app.buttons["Reset"].tap()
        XCTAssertEqual(value(of: classSide), "Size 100%", "Reset puts it back")
        classSide.pinch(withScale: 1.3, velocity: 1)
        make.tap()
        let shareSheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(shareSheet.waitForExistence(timeout: 30), "the side-by-side video is made, then shared")
        let closeShare = app.buttons["header.closeButton"]
        wait(for: [expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: closeShare)], timeout: 5)
        closeShare.tap()
        XCTAssertTrue(shareSheet.waitForNonExistence(timeout: 5), "closing the share sheet goes back to Compare")
        XCTAssertTrue(app.buttons["Delete take"].waitForExistence(timeout: 3))

        // Deleting the only take closes Compare
        app.buttons["Delete take"].tap()
        let confirm = app.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.buttons["Takes (0)"].waitForExistence(timeout: 5), "back to the camera with no takes")
        waitUntilReadyToRecord()   // the camera is back on, ready for another take

        app.buttons["Close camera"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5), "back in the Player")
    }

    /// A take still matches the class after its clip's start is trimmed: both sides stop on the moment you danced it.
    func testCompareStaysInSyncAfterTrimming() throws {
        continueAfterFailure = false
        try openCamera(countdown: 1, extra: ["-playbackSpeed", "1"])   // whatever speed was used last
        waitUntilReadyToRecord()
        app.buttons["Record"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["rec"].firstMatch.waitForExistence(timeout: 8))
        RunLoop.current.run(until: .now.addingTimeInterval(4))
        app.buttons["Stop"].tap()
        XCTAssertTrue(app.staticTexts["Takes (1)"].waitForExistence(timeout: 15))
        let offset = pausedOffset()
        app.buttons["Close compare"].tap()
        app.buttons["Close camera"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))

        // Trim the start, from the clip's row
        app.closePlayer()
        let row = button(beginningWith: "Wrap and unwrap")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.0)
        app.buttons["Trim…"].tap()
        let handle = app.descendants(matching: .any)["Clip start"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = seconds(handle)
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.2, thenDragTo: grip.withOffset(CGVector(dx: 40, dy: 0)), withVelocity: 80,
                   thenHoldForDuration: 0.3)
        let trimmed = seconds(handle) - before
        XCTAssertGreaterThan(trimmed, 0.5, "the start moved")
        app.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        app.showPlayerControls()
        app.buttons["Practice with camera"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Takes (1)"].waitForExistence(timeout: 8))
        app.buttons["Takes (1)"].tap()
        XCTAssertTrue(app.staticTexts["Takes (1)"].waitForExistence(timeout: 8))
        XCTAssertEqual(pausedOffset(), offset, accuracy: 0.1, "trimming \(trimmed) s didn't move them apart")
        snap("45-compare-after-trim")
    }

    /// Seconds between the two sides once Compare is paused, past the trimmed part (class time − take time).
    private func pausedOffset() -> Double {
        let take = app.descendants(matching: .any)["take"].firstMatch
        let teacher = app.descendants(matching: .any)["teacher"].firstMatch
        waitFor(take, label: "Pause", "the take plays by itself")
        let playing = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { self.seconds(take) > 2.2 } }, evaluatedWith: take)
        wait(for: [playing], timeout: 8)
        take.tap()
        waitFor(take, label: "Play", "paused")
        RunLoop.current.run(until: .now.addingTimeInterval(0.5))
        return seconds(teacher) - seconds(take)
    }

    /// An element's value, as seconds or mm:ss.s.
    private func seconds(_ element: XCUIElement) -> Double {
        value(of: element).split(separator: ":").reduce(0) { $0 * 60 + (Double($1.filter { "0123456789.".contains($0) }) ?? 0) }
    }

    /// Hologram: pick the teacher's dancers on the clip's first frame; their outlines show on the camera.
    /// `-fakePeople` stands in for Vision with two dancers, Dancer 1 on the left.
    func testPickDancersShowsHologram() throws {
        continueAfterFailure = false
        try openCamera(countdown: 3, extra: ["-fakePeople"])
        waitUntilReadyToRecord()
        let hologram = app.descendants(matching: .any)["hologram"].firstMatch
        XCTAssertFalse(hologram.exists, "no hologram until dancers are picked")

        app.buttons["Hologram"].tap()
        let first = app.buttons["Dancer 1"]
        let second = app.buttons["Dancer 2"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), "the dancers are found")
        XCTAssertTrue(second.exists)
        XCTAssertFalse(first.isSelected)
        XCTAssertFalse(second.isSelected)
        first.tap()
        XCTAssertTrue(first.isSelected)
        snap("50-hologram-pick")
        app.buttons["Done"].tap()
        XCTAssertTrue(hologram.waitForExistence(timeout: 3), "the picked dancer shows on the camera")
        XCTAssertEqual(hologram.label, "Hologram, 1 dancer")
        snap("51-hologram-camera")

        app.buttons["Hologram"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.isSelected, "the pick is remembered")
        second.tap()
        app.buttons["Done"].tap()
        waitFor(hologram, label: "Hologram, 2 dancers", "both dancers show")

        app.buttons["Hologram"].tap()
        let show = app.switches["Show on camera"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertEqual(show.value as? String, "1")
        show.switches.firstMatch.tap()
        XCTAssertEqual(show.value as? String, "0")
        app.buttons["Done"].tap()
        XCTAssertTrue(hologram.waitForNonExistence(timeout: 3), "hidden on the camera, picks kept")
        app.buttons["Close camera"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    }

    /// Fitting the hologram on the phone: a drag moves it the way your finger goes (mirrored or not), a pinch grows
    /// it, and the sheet's Reset puts it back.
    func testPinchAndDragFitTheHologram() throws {
        continueAfterFailure = false
        try openCamera(countdown: 3, extra: ["-fakePeople"])
        waitUntilReadyToRecord()
        app.buttons["Hologram"].tap()
        let first = app.buttons["Dancer 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        app.buttons["Done"].tap()
        let hologram = app.descendants(matching: .any)["hologram"].firstMatch
        XCTAssertTrue(hologram.waitForExistence(timeout: 3))
        XCTAssertFalse(value(of: hologram).contains("resized"))
        let before = hologram.frame

        let centre = hologram.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.press(forDuration: 0.05, thenDragTo: centre.withOffset(CGVector(dx: 50, dy: 0)))
        let moved = expectation(for: NSPredicate(format: "value CONTAINS 'resized'"), evaluatedWith: hologram)
        wait(for: [moved], timeout: 3)
        XCTAssertGreaterThan(hologram.frame.midX, before.midX + 25, "the outline follows the finger to the right")
        let widthBefore = hologram.frame.width
        hologram.pinch(withScale: 1.6, velocity: 1)
        XCTAssertGreaterThan(hologram.frame.width, widthBefore * 1.2, "a pinch grows it")
        snap("52-hologram-fitted")

        app.buttons["Hologram"].tap()
        let reset = app.buttons["Reset size and position"]
        XCTAssertTrue(reset.waitForExistence(timeout: 10))
        reset.tap()
        app.buttons["Done"].tap()
        let back = expectation(for: NSPredicate(format: "NOT (value CONTAINS 'resized')"), evaluatedWith: hologram)
        wait(for: [back], timeout: 3)
        XCTAssertEqual(hologram.frame.midX, before.midX, accuracy: 2, "back where it started")
        XCTAssertEqual(hologram.frame.width, before.width, accuracy: 2)
    }

    func testStopDuringCountdownKeepsNothing() throws {
        continueAfterFailure = false
        try openCamera(countdown: 5)
        let record = app.buttons["Record"]
        waitUntilReadyToRecord()
        record.tap()
        XCTAssertTrue(app.descendants(matching: .any)["countdown"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["Stop"].tap()
        XCTAssertTrue(app.buttons["Record"].waitForExistence(timeout: 3), "back to getting ready")
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertFalse(app.descendants(matching: .any)["rec"].firstMatch.exists, "nothing was recorded")
        XCTAssertFalse(app.descendants(matching: .any)["countdown"].firstMatch.exists, "the countdown is gone")
        XCTAssertTrue(app.buttons["Takes (0)"].exists, "no take kept")
        app.buttons["Close camera"].tap()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
    }

    // MARK: Helpers

    private func openCamera(countdown: Int, extra: [String] = []) throws {
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews", "-fakeCamera", "-fakeVoice", "-voiceTest",
                               "-cameraCountdown", "\(countdown)"] + extra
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
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        app.showPlayerControls()
        let camera = app.buttons["Practice with camera"].firstMatch
        XCTAssertTrue(camera.waitForExistence(timeout: 3))
        camera.tap()
        XCTAssertTrue(app.buttons["Close camera"].waitForExistence(timeout: 5), "camera practice opens")
        XCTAssertTrue(app.descendants(matching: .any)["live-camera"].firstMatch.waitForExistence(timeout: 5))
    }

    /// The one a finger can reach: full-screen covers leave the screens under them in the accessibility tree.
    private func hittable(_ query: XCUIElementQuery) -> XCUIElement {
        query.allElementsBoundByIndex.last(where: { $0.isHittable }) ?? query.firstMatch
    }

    /// Record always answers a tap (it says what it's waiting for); the status line says when a take can start.
    private func waitUntilReadyToRecord(timeout: TimeInterval = 10) {
        let status = app.staticTexts["camera-status"]
        let done = expectation(for: NSPredicate(format: "label BEGINSWITH 'Get in place ·'"), evaluatedWith: status)
        wait(for: [done], timeout: timeout)
    }

    private func waitFor(_ element: XCUIElement, label: String, _ message: String, timeout: TimeInterval = 4) {
        let done = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        let result = XCTWaiter.wait(for: [done], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(message) (label is \(element.label))")
    }

    private func waitForChange(_ element: XCUIElement, from old: String?, _ message: String, timeout: TimeInterval = 3) {
        let done = expectation(for: NSPredicate(format: "value != %@", old ?? ""), evaluatedWith: element)
        let result = XCTWaiter.wait(for: [done], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(message) (still \(old ?? "nil"))")
    }

    private func say(_ text: String, in field: XCUIElement) {
        guard field.waitForExistence(timeout: 2) else { return }
        let reachable = hittable(app.textFields.matching(identifier: "fake-voice"))   // covered screens keep theirs
        reachable.tap()
        reachable.typeText(text + "\n")
    }

    private func button(beginningWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func value(of element: XCUIElement) -> String {
        element.value as? String ?? ""
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
