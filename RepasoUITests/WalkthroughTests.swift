import XCTest

/// Drives the core loop on a seeded library and keeps a screenshot of each screen.
/// Needs `seed.mov` in the app's Documents folder (see DemoSeed); skipped otherwise.
@MainActor
final class WalkthroughTests: XCTestCase {
    private let app = XCUIApplication()

    func testCoreLoopWalkthrough() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo"]
        app.launch()
        let turns = button(beginningWith: "Turns")
        guard turns.waitForExistence(timeout: 10) else {
            throw XCTSkip("No seed.mov in the app container; DemoSeed did nothing.")
        }
        snap("01-home")

        // Folder
        turns.tap()
        let wrap = button(beginningWith: "Wrap and unwrap")
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        XCTAssertFalse(button(beginningWith: "Hammerlock exit").exists, "a clip filed in Hammerlock lives there, not here")
        snap("02-folder")

        // Player
        wrap.tap()
        let close = app.buttons["Close player"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        sleep(2)
        snap("03-player")
        app.showPlayerControls()
        app.buttons["speed-0.5"].firstMatch.tap()
        sleep(1)
        snap("04-player-slow")


        // Rename the clip by tapping its name in the panel (paused first, so the panel doesn't slide away mid-step)
        app.descendants(matching: .any)["Video"].firstMatch.tap()
        sleep(1)   // pausing slides the panel back up; let it settle before tapping in it
        app.showPlayerControls()
        app.descendants(matching: .any)["player-clip-name"].firstMatch.tap()   // the Player's label, not the list behind
        let nameField = app.textFields["Clip name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3), "tapping the name starts renaming")
        nameField.typeText("Wrap and unwrap\n")
        XCTAssertTrue(app.staticTexts["Wrap and unwrap"].waitForExistence(timeout: 3))

        // Notes (still paused, panel up): a notebook page, saved on Done, previewed in the panel
        app.buttons["Notes, empty"].tap()
        let page = app.textViews["Notes"]
        XCTAssertTrue(page.waitForExistence(timeout: 3), "Notes opens the notebook")
        page.typeText("Lead with the chest, not the arm")
        snap("04-notebook")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Lead with the chest, not the arm"].firstMatch.waitForExistence(timeout: 3),
                      "the note shows in the panel (tap it to reopen the notebook)")

        // Hold the right side: steps forward frame by frame, then stays paused on that frame with the chip
        let videoElement = app.descendants(matching: .any)["Video"].firstMatch
        videoElement.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.35)).press(forDuration: 1.2)
        let frameChip = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", " seconds")).firstMatch
        XCTAssertTrue(frameChip.waitForExistence(timeout: 2), "holding a side shows the step chip")
        XCTAssertEqual(videoElement.label, "Play", "after stepping it stays paused")
        snap("04-hold-step")
        videoElement.tap()   // play again

        // The panel slides down to its grabber while playing; drag it back up
        let showControls = app.buttons["Show controls"]
        XCTAssertTrue(showControls.waitForExistence(timeout: 6), "panel slides away when idle")
        snap("04a-player-panel-hidden")
        showControls.tap()
        XCTAssertTrue(app.buttons["Hide controls"].waitForExistence(timeout: 3))

        // Swipe to another clip in the folder and back
        let video = app.descendants(matching: .any)["Video"].firstMatch
        let pill = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Turns ")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 3))
        let firstPosition = pill.label
        video.swipeDown()   // "Wrap and unwrap" is last in the folder, so go back one
        XCTAssertTrue(waitForLabel(of: pill, toDifferFrom: firstPosition), "swiping changes the clip")
        snap("04b-player-swiped")
        // On the picture, above the panel: a drag that starts on the timeline scrubs instead
        let upper = video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        upper.press(forDuration: 0.05, thenDragTo: upper.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: .fast,
                    thenHoldForDuration: 0)
        XCTAssertTrue(waitForLabel(of: pill, toBe: firstPosition), "swiping the other way comes back")

        // Pinch to zoom, then reset
        video.pinch(withScale: 2, velocity: 1)
        let reset = app.buttons["Reset zoom"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3), "zooming shows the reset chip")
        snap("04c-player-zoomed")
        reset.tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 3))

        // Pause, then drag sideways to step frames
        video.tap()
        let mid = video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 60, dy: 0)))
        let chip = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", " seconds")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 2), "frame stepping shows the step chip")
        snap("04d-player-frame-step")
        video.tap()   // stepping keeps the top bar away; playing brings it back
        XCTAssertTrue(close.waitForExistence(timeout: 3) && close.isHittable)
        close.tap()

        // Arrange, then drag a clip onto a subfolder card, then Undo
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        app.buttons["Arrange clips and folders"].tap()
        let hammerCard = element(beginningWith: "Hammerlock,")   // the folder card, not a clip
        XCTAssertTrue(hammerCard.waitForExistence(timeout: 3))
        wrap.press(forDuration: 0.6, thenDragTo: hammerCard, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(app.staticTexts["Moved to Hammerlock"].waitForExistence(timeout: 3), "drop shows the Undo toast")
        XCTAssertTrue(wrap.waitForNonExistence(timeout: 3), "the dropped clip now lives in Hammerlock")
        snap("08-drag-moved")
        app.buttons["Undo"].tap()
        XCTAssertTrue(wrap.waitForExistence(timeout: 3), "Undo brings it back")
        app.buttons["Done arranging"].tap()

        // Folders… (outside Arrange, holding opens the menu): tick Footwork, untick Turns, and it moves
        wrap.press(forDuration: 1.0)
        app.buttons["Folders…"].tap()
        let footwork = app.buttons["Footwork"].firstMatch
        XCTAssertTrue(footwork.waitForExistence(timeout: 3))
        footwork.tap()
        app.buttons["Turns"].firstMatch.tap()
        snap("09-folders-sheet")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["In Footwork"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(wrap.waitForNonExistence(timeout: 5), "unticking Turns moves it out")
        snap("09b-after-move")
    }

    /// In Arrange, dragging a clip onto another clip's place reorders them, and the order is kept.
    func testArrangeReordersClips() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo"]
        app.launch()
        let turns = button(beginningWith: "Turns")
        guard turns.waitForExistence(timeout: 10) else {
            throw XCTSkip("No seed.mov in the app container; DemoSeed did nothing.")
        }
        turns.tap()
        let wrap = button(beginningWith: "Wrap and unwrap")
        let whole = button(beginningWith: "Thursday class")
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        XCTAssertLessThan(whole.frame.minY, wrap.frame.minY, "seed order: the full video first")
        app.buttons["Arrange clips and folders"].tap()
        wrap.press(forDuration: 0.6, thenDragTo: whole, withVelocity: .slow, thenHoldForDuration: 0.4)
        snap("11-arrange-reordered")
        let moved = NSPredicate { _, _ in wrap.frame.minY < whole.frame.minY || wrap.frame.minX < whole.frame.minX }
        wait(for: [expectation(for: moved, evaluatedWith: nil)], timeout: 3)
        // Back and forth: each drop stays where it was let go, and none slides back
        let movedBack = NSPredicate { _, _ in whole.frame.minX < wrap.frame.minX && abs(whole.frame.midY - wrap.frame.midY) < 20 }
        for (index, expected) in [movedBack, moved, movedBack, moved].enumerated() {
            wrap.press(forDuration: 0.6, thenDragTo: whole, withVelocity: .slow, thenHoldForDuration: 0.4)
            wait(for: [expectation(for: expected, evaluatedWith: nil)], timeout: 3)
            Thread.sleep(forTimeInterval: 0.6)   // past the settling animation, so a card sliding back is seen
            XCTAssertTrue(expected.evaluate(with: nil), "drag \(index + 2) stays where it was dropped")
        }
        app.buttons["Done arranging"].tap()
        app.buttons["Back to Home"].firstMatch.tap()
        turns.tap()
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        XCTAssertTrue(wrap.frame.minY < whole.frame.minY || wrap.frame.minX < whole.frame.minX, "the new order is kept")
    }

    func testHomeReorderByDrag() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo"]
        app.launch()
        let turns = button(beginningWith: "Turns")
        let footwork = button(beginningWith: "Footwork")
        guard turns.waitForExistence(timeout: 10) else {
            throw XCTSkip("No seed.mov in the app container; DemoSeed did nothing.")
        }
        XCTAssertLessThan(turns.frame.minX, footwork.frame.minX, "seed puts Turns first")
        // Arrange switches press-and-hold from the menu to dragging; the cards stop being links
        app.buttons["Arrange folders"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done arranging"].waitForExistence(timeout: 3))
        let turnsCard = element(beginningWith: "Turns")
        let footworkCard = element(beginningWith: "Footwork")
        footworkCard.press(forDuration: 0.8, thenDragTo: turnsCard, withVelocity: .slow, thenHoldForDuration: 0.5)
        snap("10-home-reordered")
        let moved = NSPredicate { _, _ in footworkCard.frame.minX < turnsCard.frame.minX }
        wait(for: [expectation(for: moved, evaluatedWith: nil)], timeout: 3)
        app.buttons["Done arranging"].tap()
        XCTAssertLessThan(footwork.frame.minX, turns.frame.minX, "the new order is kept")
    }

    private func element(beginningWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func button(beginningWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func waitForLabel(of element: XCUIElement, toBe label: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate { _, _ in element.label == label }
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: nil)], timeout: timeout) == .completed
    }

    private func waitForLabel(of element: XCUIElement, toDifferFrom label: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate { _, _ in element.exists && element.label != label }
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: nil)], timeout: timeout) == .completed
    }

        private func waitForCount(of label: String, toBe count: Int, timeout: TimeInterval = 3) -> Bool {
        let query = app.staticTexts.matching(identifier: label)
        let predicate = NSPredicate { _, _ in query.count == count }
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: nil)], timeout: timeout) == .completed
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
