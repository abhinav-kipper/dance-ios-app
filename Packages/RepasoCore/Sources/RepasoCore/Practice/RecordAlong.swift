import Foundation

/// What `RecordAlong` needs from a camera: start writing a take, finish it, or throw it away.
@MainActor
public protocol CaptureRecording: AnyObject {
    /// Starts writing to `url`. Returns the host time (mach units) that is the take's time 0; the teacher's clip is
    /// started at that same moment.
    func beginRecording(to url: URL) async throws -> UInt64
    /// Finishes the file; returns its length in seconds.
    func finishRecording() async throws -> Double
    /// Stops without keeping anything; deletes any partial file.
    func cancelRecording()
}

/// One take, start to finish: the countdown, recording until stopped (or until the clip has played), then keeping the
/// file or throwing it away. The screen drives it; the camera and the clock are injected so it can be tested.
@MainActor
public final class RecordAlong {
    public typealias Sleep = @MainActor (Duration) async throws -> Void

    public enum Phase: Equatable, Sendable {
        case ready
        /// Seconds left in the countdown.
        case counting(Int)
        case recording
        case finishing
    }

    public enum Outcome: Equatable, Sendable {
        /// Stopped before recording began: no file was written.
        case cancelled
        case recorded(duration: Double)
        /// Shorter than `minimumTake`: the file was deleted.
        case discarded
        /// The camera failed; any partial file was deleted.
        case failed
    }

    /// Takes shorter than this aren't kept (a stray tap on Record, or an interruption right after "Go").
    public static let minimumTake = 1.0

    public private(set) var phase: Phase = .ready
    /// While recording: the host time of the take's first moment, for the elapsed time.
    public private(set) var startedHostTime: UInt64?
    /// Each second of the countdown, "Go" included.
    public var onTick: ((CountdownPlan.Tick) -> Void)?
    /// Recording began at this host time: start the teacher's clip then.
    public var onStart: ((UInt64) -> Void)?

    private let capture: CaptureRecording
    private let sleep: Sleep
    private var stopRequested = false
    private var waiter: CheckedContinuation<Void, Never>?
    private var timer: Task<Void, Never>?

    public init(capture: CaptureRecording, sleep: @escaping Sleep = { try await Task.sleep(for: $0) }) {
        self.capture = capture
        self.sleep = sleep
    }

    public var isBusy: Bool { phase != .ready }

    /// Counts down `countdown` seconds, then records to `url` until `stop()` or `maxDuration` seconds.
    public func record(countdown: Int, to url: URL, maxDuration: Double) async -> Outcome {
        guard phase == .ready else { return .cancelled }
        stopRequested = false
        defer {
            phase = .ready
            startedHostTime = nil
        }
        for tick in CountdownPlan(seconds: countdown).ticks {
            if stopRequested { return .cancelled }
            phase = .counting(tick.second)
            onTick?(tick)
            if tick.second > 0 { await wait(.seconds(1)) }
        }
        if stopRequested { return .cancelled }
        let start: UInt64
        do {
            start = try await capture.beginRecording(to: url)
        } catch {
            capture.cancelRecording()
            return .failed
        }
        startedHostTime = start
        phase = .recording
        onStart?(start)
        if !stopRequested { await wait(.seconds(maxDuration)) }
        phase = .finishing
        do {
            let duration = try await capture.finishRecording()
            guard duration >= Self.minimumTake else {
                try? FileManager.default.removeItem(at: url)
                return .discarded
            }
            return .recorded(duration: duration)
        } catch {
            capture.cancelRecording()
            return .failed
        }
    }

    /// Ends the countdown (nothing is recorded) or the recording (the take is kept).
    public func stop() {
        guard phase != .ready else { return }
        stopRequested = true
        wake()
    }

    private func wait(_ duration: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiter = continuation
            let sleep = sleep
            timer = Task { [weak self] in
                try? await sleep(duration)
                guard !Task.isCancelled else { return }   // stop() already woke the waiter
                self?.wake()
            }
        }
    }

    private func wake() {
        timer?.cancel()
        timer = nil
        let waiter = waiter
        self.waiter = nil
        waiter?.resume()
    }
}
