import CoreGraphics
import Foundation

/// The layout and timing of a side-by-side video of a take: the teacher on the left, you on the right,
/// played at your pace (the take as recorded, the class video at the speed you danced to).
public enum SideBySideExport {
    /// A 1080p landscape frame: two portrait halves fit a phone's portrait videos at full height.
    public static let renderSize = CGSize(width: 1920, height: 1080)

    /// Teacher on the left, you on the right, as in Compare and on the TV.
    public static func halves() -> (left: CGRect, right: CGRect) {
        let half = renderSize.width / 2
        return (CGRect(x: 0, y: 0, width: half, height: renderSize.height),
                CGRect(x: half, y: 0, width: half, height: renderSize.height))
    }

    /// Where a video track's pixels go: turned upright by its `preferredTransform`, fitted and centred in `rect`,
    /// and flipped left to right in place when `mirrored`.
    public static func placement(naturalSize: CGSize, preferredTransform: CGAffineTransform, in rect: CGRect,
                                 mirrored: Bool) -> CGAffineTransform {
        let shown = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        guard shown.width > 0, shown.height > 0 else { return .identity }
        let scale = min(rect.width / shown.width, rect.height / shown.height)
        let fitted = CGSize(width: shown.width * scale, height: shown.height * scale)
        var t = preferredTransform
            .concatenating(CGAffineTransform(translationX: -shown.minX, y: -shown.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: rect.minX + (rect.width - fitted.width) / 2,
                                             y: rect.minY + (rect.height - fitted.height) / 2))
        if mirrored {
            t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * rect.midX, ty: 0))
        }
        return t
    }

    /// The part of the clip that plays next to the take, and when, in take time.
    public struct Segment: Equatable, Sendable {
        public var clipStart: Double
        public var clipEnd: Double
        public var takeStart: Double
        public var takeEnd: Double

        public init(clipStart: Double, clipEnd: Double, takeStart: Double, takeEnd: Double) {
            self.clipStart = clipStart
            self.clipEnd = clipEnd
            self.takeStart = takeStart
            self.takeEnd = takeEnd
        }
    }

    /// The class video as it played while you recorded: from the clip's start until the take or the clip ends.
    public static func teacherSegment(_ timeline: TakeTimeline, takeDuration: Double) -> Segment {
        let takeStart = min(max(0, timeline.clipOffset), takeDuration)
        let takeEnd = max(takeStart, min(takeDuration, timeline.takeTimeOfClipEnd))
        return Segment(clipStart: timeline.clipTime(atTakeTime: takeStart), clipEnd: timeline.clipTime(atTakeTime: takeEnd),
                       takeStart: takeStart, takeEnd: takeEnd)
    }

    /// "<clip name> side by side.mp4", share-safe.
    public static func fileName(for clipName: String) -> String {
        String(ClipExport.fileName(for: clipName).dropLast(4)) + " side by side.mp4"
    }
}
