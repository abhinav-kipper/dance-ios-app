/// Smooth scrubbing (Apple QA1820): one seek at a time, always to the newest time asked for, so frames keep coming
/// while the finger moves instead of each seek cancelling the one before.
public struct SeekChain: Equatable, Sendable {
    public struct Seek: Equatable, Sendable {
        public let time: Double
        public let tolerance: Double

        public init(time: Double, tolerance: Double) {
            self.time = time
            self.tolerance = tolerance
        }
    }

    private var current: Seek?
    private var next: Seek?
    /// The last seek was allowed to miss a little and nothing followed it: once the finger rests, seek once more to
    /// land on the exact frame.
    public private(set) var needsSettling = false

    public init() {}

    public var isSeeking: Bool { current != nil }

    /// The seek to start now, or nil when one is on its way (it's followed by the newest request).
    public mutating func request(_ time: Double, tolerance: Double) -> Seek? {
        needsSettling = false
        let seek = Seek(time: time, tolerance: tolerance)
        guard current == nil else {
            next = seek
            return nil
        }
        current = seek
        return seek
    }

    /// The current seek is done: the one to start next, if a newer time was asked for meanwhile.
    public mutating func finished() -> Seek? {
        needsSettling = next == nil && (current?.tolerance ?? 0) > 0
        current = next
        next = nil
        return current
    }
}
