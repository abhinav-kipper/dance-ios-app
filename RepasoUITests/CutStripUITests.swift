import XCTest

/// The Cut strip does what the finger does: the video stays with it while paused, a drag beats playback, and a trim
/// handle moves exactly as far as the finger. Needs `seed.mov` in the app's Documents folder (see DemoSeed).
@MainActor
final class CutStripUITests: XCTestCase {
    private let app = XCUIApplication()
    private var playhead: XCUIElement { app.descendants(matching: .any)["Playhead"].firstMatch }
    private var clipStart: XCUIElement { app.descendants(matching: .any)["Clip start"].firstMatch }
    private var clipEnd: XCUIElement { app.descendants(matching: .any)["Clip end"].firstMatch }

    func testVideoStaysWithAPausedDrag() throws {
        let pointsPerSecond = try openTrim()
        deselectClip()
        let before = seconds(playhead)
        drag(by: 120)
        XCTAssertEqual(seconds(playhead), before - 120 / pointsPerSecond, accuracy: 1.5,
                       "the time under the playhead moves as far as the strip was dragged")
        drag(by: -60)
        XCTAssertEqual(seconds(playhead), before - 60 / pointsPerSecond, accuracy: 2, "and back again")

        // Tapping a spot glides it to the playhead.
        let settled = seconds(playhead)
        playhead.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 100, dy: 0)).tap()
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(seconds(playhead), settled + 100 / pointsPerSecond, accuracy: 0.3, "the tapped spot is at the playhead")
    }

    func testDraggingBackBeatsPlayback() throws {
        let pointsPerSecond = try openTrim()
        deselectClip()
        app.buttons["Play"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 3))
        let before = seconds(playhead)
        drag(by: 120)
        let released = seconds(playhead)
        XCTAssertLessThan(released, before - 120 / pointsPerSecond + 3, "dragging back goes back, though it was playing")
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 2), "the drag paused it")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(seconds(playhead), released, accuracy: 0.05, "it stays where it was left")
        app.buttons["Play"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        let resumed = seconds(playhead)
        XCTAssertGreaterThan(resumed, released, "Play carries on from there")
        XCTAssertLessThan(resumed, released + 4)
    }

    func testTrimHandleFollowsTheFinger() throws {
        let pointsPerSecond = try openTrim()
        let start = seconds(clipStart), end = seconds(clipEnd)
        let grip = clipStart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.2, thenDragTo: grip.withOffset(CGVector(dx: 40, dy: 0)), withVelocity: 80,
                   thenHoldForDuration: 0.3)
        XCTAssertEqual(seconds(clipStart), start + 40 / pointsPerSecond, accuracy: 0.6, "40 points of finger, 40 points of trim")
        XCTAssertEqual(seconds(clipEnd), end, accuracy: 0.01, "the other end stays")
        XCTAssertEqual(seconds(playhead), seconds(clipStart), accuracy: 0.11, "the video shows the new start")

        // Touching a handle without moving it changes nothing.
        let trimmed = seconds(clipStart)
        clipStart.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).press(forDuration: 0.3)
        XCTAssertEqual(seconds(clipStart), trimmed, accuracy: 0.01, "a touch alone doesn't trim")
    }

    // MARK: Helpers

    /// Opens "Wrap and unwrap" (0:30–0:41) with Trim…; returns the strip's points per second.
    private func openTrim() throws -> Double {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting", "-seedDemo", "-noLivePreviews"]
        app.launch()
        let turns = button(beginningWith: "Turns")
        guard turns.waitForExistence(timeout: 15) else {
            throw XCTSkip("No seed.mov in the app container; DemoSeed did nothing.")
        }
        turns.tap()
        let wrap = button(beginningWith: "Wrap and unwrap")
        XCTAssertTrue(wrap.waitForExistence(timeout: 5))
        wrap.press(forDuration: 1.0)
        app.buttons["Trim…"].tap()
        XCTAssertTrue(clipEnd.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)   // the cutter slides in
        // Each handle's touch area reaches 8 points into the clip.
        return (clipEnd.frame.minX - clipStart.frame.maxX + 16) / (seconds(clipEnd) - seconds(clipStart))
    }

    /// Taps the selected card in the tray, so its trim handles leave the strip.
    private func deselectClip() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.937)).tap()
        XCTAssertTrue(clipStart.waitForNonExistence(timeout: 3))
    }

    /// A slow drag from the playhead that stops before the finger lifts (no momentum).
    private func drag(by dx: CGFloat) {
        let mid = playhead.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: 150,
                  thenHoldForDuration: 0.4)
    }

    /// Reads "00:30.0" or "00:30.0 of 00:52.4" as seconds.
    private func seconds(_ element: XCUIElement) -> Double {
        let text = (element.value as? String ?? "").components(separatedBy: " ")[0]
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 else { XCTFail("no time in '\(text)'"); return .nan }
        return parts[0] * 60 + parts[1]
    }

    private func button(beginningWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }
}
