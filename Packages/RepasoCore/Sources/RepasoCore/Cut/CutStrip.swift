import Foundation

/// Geometry of Cut's scrolling filmstrip: the whole video lies along a strip that scrolls under a fixed playhead
/// in the middle. The strip is padded by half its visible width on both sides, so content offset `x` puts
/// time `x / pointsPerSecond` under the playhead.
public enum CutStrip {
    /// Seconds across the strip when Cut opens: close enough that a small move of the finger is a frame or two.
    public static let defaultVisible = 15.0
    /// Trimming a longer clip opens wider to show both its ends, up to this.
    public static let maxFittedVisible = 30.0
    public static let minVisible = 8.0
    public static let maxVisible = 300.0
    /// Thumbnail tiles cover one of these spans, picked so a tile is at least `tileTargetWidth` wide.
    public static let tileSpans: [Double] = [0.5, 1, 2, 3, 5, 10, 15, 30, 60, 120, 300]
    public static let tileTargetWidth = 32.0

    /// Zoom limits for a video: never wider than the whole video (or 5 minutes), never below 8s.
    public static func clampVisible(_ seconds: Double, duration: Double) -> Double {
        let upper = max(minVisible, min(maxVisible, duration))
        guard seconds.isFinite else { return min(defaultVisible, upper) }
        return min(max(seconds, minVisible), upper)
    }

    /// Seconds to show when Cut opens. With a clip to trim, its start sits in the middle, so its end needs the
    /// right half of the strip (and a little room for the handle).
    public static func visible(fitting clipLength: Double?, duration: Double) -> Double {
        let wanted = (clipLength ?? 0) * 2.4
        return clampVisible(min(maxFittedVisible, max(defaultVisible, wanted)), duration: duration)
    }

    public static func pointsPerSecond(visible: Double, width: Double) -> Double {
        guard visible > 0, width > 0 else { return 1 }
        return width / visible
    }

    /// Scroll offset that puts `time` under the playhead.
    public static func offset(for time: Double, pointsPerSecond pps: Double, duration: Double) -> Double {
        min(max(0, time), max(0, duration)) * pps
    }

    /// Time under the playhead at scroll offset `x`.
    public static func time(forOffset x: Double, pointsPerSecond pps: Double, duration: Double) -> Double {
        guard pps > 0, x.isFinite else { return 0 }
        return min(max(0, x / pps), max(0, duration))
    }

    public static func tileSpan(pointsPerSecond pps: Double) -> Double {
        tileSpans.first { $0 * pps >= tileTargetWidth } ?? tileSpans[tileSpans.count - 1]
    }

    public static func tileCount(duration: Double, span: Double) -> Int {
        guard duration > 0, span > 0 else { return 0 }
        return Int((duration / span).rounded(.up))
    }

    /// Tiles on screen with `center` under the playhead, plus `margin` seconds on each side.
    public static func tiles(around center: Double, visible: Double, margin: Double, span: Double, duration: Double) -> Range<Int> {
        let count = tileCount(duration: duration, span: span)
        guard count > 0, center.isFinite else { return 0..<0 }
        let reach = max(0, visible / 2 + margin)
        let first = min(max(0, Int(((center - reach) / span).rounded(.down))), count - 1)
        let end = min(max(first + 1, Int(((center + reach) / span).rounded(.up))), count)
        return first..<end
    }

    // MARK: Scrubbing

    /// How far off a frame may be while the finger moves at `speed` (seconds of video per second) and a seek takes
    /// `latency`. By the time the frame shows, the finger has covered `speed × latency`, so half of that can't be
    /// seen, and it lets the decoder pick a frame it reaches quickly. Slow drags get the exact frame.
    public static func seekTolerance(speed: Double, latency: Double) -> Double {
        let slack = abs(speed) * max(0, latency) / 2
        return slack.isFinite ? min(0.5, slack) : 0
    }

    /// A first guess at how long an exact seek takes, until real ones are timed. Phones write a full key frame about
    /// once a second, so on average half a second of frames is decoded on the way, at some 1.5 ms per million pixels.
    public static func expectedSeekLatency(frameRate: Double, width: Double, height: Double) -> Double {
        let frames = (frameRate > 0 ? frameRate : 30) / 2
        return min(0.5, frames * width * height / 1_000_000 * 0.0015)
    }

    /// Evenly spread times for a quick overview of the whole video, ordered so the first few already span it and
    /// the rest fill the gaps.
    public static func overviewTimes(duration: Double, count: Int) -> [Double] {
        guard duration > 0, count > 0 else { return [] }
        let spacing = duration / Double(count)
        var order: [Int] = []
        var step = 8
        while step >= 1 {
            order += stride(from: 0, to: count, by: step).filter { step == 8 || $0 % (step * 2) != 0 }
            step /= 2
        }
        return order.map { (Double($0) + 0.5) * spacing }
    }
}
