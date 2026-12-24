/// Decoded frames by time. A strip tile whose own frame isn't decoded yet shows the nearest one instead of a hole.
public struct FrameShelf<Frame> {
    private struct Entry {
        let time: Double
        var frame: Frame
        var keep: Bool
    }

    private var entries: [Entry] = []   // by time

    public init() {}

    public var count: Int { entries.count }

    /// `keep`: part of the overview, never trimmed away.
    public mutating func insert(_ frame: Frame, at time: Double, keep: Bool = false) {
        let i = index(for: time)
        if i < entries.count, entries[i].time == time {
            entries[i].frame = frame
            entries[i].keep = entries[i].keep || keep
        } else {
            entries.insert(Entry(time: time, frame: frame, keep: keep), at: i)
        }
    }

    public func nearest(to time: Double) -> (frame: Frame, distance: Double)? {
        let i = index(for: time)
        return entries[max(0, i - 1)..<min(entries.count, i + 1)]
            .map { (frame: $0.frame, distance: abs($0.time - time)) }
            .min { $0.distance < $1.distance }
    }

    /// Keeps at most `limit` frames besides the overview: the ones nearest `time`.
    public mutating func trim(toLoose limit: Int, around time: Double) {
        let loose = entries.filter { !$0.keep }.map { abs($0.time - time) }.sorted()
        guard loose.count > limit else { return }
        let reach = limit > 0 ? loose[limit - 1] : -1
        entries.removeAll { !$0.keep && abs($0.time - time) > reach }
    }

    /// First entry at or after `time`.
    private func index(for time: Double) -> Int {
        var low = 0, high = entries.count
        while low < high {
            let mid = (low + high) / 2
            if entries[mid].time < time { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
