import Foundation
import Testing
@testable import RepasoCore

/// A camera that writes a file when recording begins, like the real one.
@MainActor
final class FakeCapture: CaptureRecording {
    var began = 0
    var finished = 0
    var cancelled = 0
    var url: URL?
    var duration = 5.0
    var beginError: Error?

    func beginRecording(to url: URL) async throws -> UInt64 {
        if let beginError { throw beginError }
        began += 1
        self.url = url
        try Data("frames".utf8).write(to: url)
        return 1234
    }

    func finishRecording() async throws -> Double {
        finished += 1
        return duration
    }

    func cancelRecording() {
        cancelled += 1
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}

@MainActor
struct RecordAlongTests {
    /// Sleeps that never end on their own: only `stop()` (or the test) moves things on.
    static let forever: RecordAlong.Sleep = { _ in try await Task.sleep(for: .seconds(3600)) }
    static let instant: RecordAlong.Sleep = { _ in await Task.yield() }

    func url() throws -> URL { try TestVideo.tempDir().appendingPathComponent("take.mov") }

    @Test func cancelDuringCountdownLeavesNoFile() async throws {
        let capture = FakeCapture()
        let session = RecordAlong(capture: capture, sleep: Self.forever)
        var ticks: [String] = []
        session.onTick = { ticks.append($0.shows) }
        let target = try url()
        let run = Task { await session.record(countdown: 10, to: target, maxDuration: 30) }
        while session.phase == .ready { await Task.yield() }
        #expect(session.phase == .counting(10))
        session.stop()
        let outcome = await run.value
        #expect(outcome == .cancelled)
        #expect(capture.began == 0)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(ticks == ["10"])
        #expect(session.phase == .ready)
    }

    @Test func countdownThenRecordsUntilStopped() async throws {
        let capture = FakeCapture()
        var sleeps = 0
        let session = RecordAlong(capture: capture, sleep: { d in
            if d >= .seconds(5) { try await Task.sleep(for: .seconds(3600)) }   // the recording itself: wait for stop
            sleeps += 1
        })
        var ticks: [String?] = []
        var startedAt: UInt64?
        session.onTick = { ticks.append($0.says) }
        session.onStart = { startedAt = $0 }
        let target = try url()
        let run = Task { await session.record(countdown: 5, to: target, maxDuration: 30) }
        while session.phase != .recording { await Task.yield() }
        #expect(startedAt == 1234)
        #expect(session.startedHostTime == 1234)
        session.stop()
        #expect(await run.value == .recorded(duration: 5))
        #expect(ticks == [nil, "5", "6", "7", "8", "Go"])
        #expect(sleeps == 5)                       // one second per number, none after "Go"
        #expect(capture.finished == 1 && capture.cancelled == 0)
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(session.phase == .ready)
    }

    @Test func stopsByItselfAfterMaxDuration() async throws {
        let capture = FakeCapture()
        var waited: [Duration] = []
        let session = RecordAlong(capture: capture, sleep: { waited.append($0) })
        let outcome = await session.record(countdown: 0, to: try url(), maxDuration: 12)
        #expect(outcome == .recorded(duration: 5))
        #expect(waited == [.seconds(12)])
    }

    @Test func tooShortTakeIsDiscarded() async throws {
        let capture = FakeCapture()
        capture.duration = 0.6
        let session = RecordAlong(capture: capture, sleep: Self.instant)
        let target = try url()
        #expect(await session.record(countdown: 0, to: target, maxDuration: 12) == .discarded)
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func cameraFailureCleansUp() async throws {
        struct Broken: Error {}
        let capture = FakeCapture()
        capture.beginError = Broken()
        let session = RecordAlong(capture: capture, sleep: Self.instant)
        let outcome = await session.record(countdown: 0, to: try url(), maxDuration: 12)
        #expect(outcome == .failed)
        #expect(capture.cancelled == 1)
        #expect(session.phase == .ready)
    }

    @Test func recordWhileBusyDoesNothing() async throws {
        let capture = FakeCapture()
        let session = RecordAlong(capture: capture, sleep: Self.forever)
        let first = try url()
        let run = Task { await session.record(countdown: 3, to: first, maxDuration: 12) }
        while session.phase == .ready { await Task.yield() }
        #expect(await session.record(countdown: 3, to: try url(), maxDuration: 12) == .cancelled)
        session.stop()
        _ = await run.value
        #expect(capture.began == 0)
    }
}
