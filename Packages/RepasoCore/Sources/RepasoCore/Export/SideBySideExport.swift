import CoreGraphics
import Foundation

/// The layout and timing of a side-by-side video of a take: the teacher on the left, you on the right,
/// played at your pace (the take as recorded, the class video at the speed you danced to).
public enum SideBySideExport {
    public enum Layout: String, Sendable, CaseIterable {
        /// An upright 1080×1920 video that fills a phone screen: each video fills a tall half, its sides trimmed.
        case phone
        /// The two whole videos next to each other at one height, with no black between or around them.
        case whole
    }

    /// The video's size and where each side goes, from the two videos' upright sizes.
    /// Teacher on the left, you on the right, as in Compare and on the TV.
    public static func frame(_ layout: Layout, teacher: CGSize, take: CGSize) -> (size: CGSize, teacher: CGRect, take: CGRect) {
        switch layout {
        case .phone:
            return (CGSize(width: 1080, height: 1920), CGRect(x: 0, y: 0, width: 540, height: 1920),
                    CGRect(x: 540, y: 0, width: 540, height: 1920))
        case .whole:
            let aspects = [teacher, take].map { $0.height > 0 ? $0.width / $0.height : 1 }
            // As tall as the taller video, but no taller than 1920 nor wider than 3840 (4K) in all.
            let height = even(min(max(teacher.height, take.height), 1920, 3840 / (aspects[0] + aspects[1])))
            let widths = aspects.map { even(height * $0) }
            return (CGSize(width: widths[0] + widths[1], height: height),
                    CGRect(x: 0, y: 0, width: widths[0], height: height),
                    CGRect(x: widths[0], y: 0, width: widths[1], height: height))
        }
    }

    /// Your zoom and position for one side, chosen before making the video for phones.
    public struct Framing: Equatable, Sendable {
        /// Times the automatic size.
        public var zoom: Double
        /// How far the video is moved, as a share of its half's width and height, in the finished video (so after
        /// mirroring: it moves the way you dragged it).
        public var offset: CGPoint

        public static let auto = Framing(zoom: 1, offset: .zero)

        public init(zoom: Double, offset: CGPoint) {
            self.zoom = zoom
            self.offset = offset
        }
    }

    /// Where a video track's pixels go: turned upright by its `preferredTransform`, centred in `rect`, and flipped
    /// left to right in place when `mirrored`. It's fitted whole, or with `fill` scaled to cover `rect` (crop it with
    /// `crop`) but never trimmed by more than half its width or height; then your `framing` zooms and moves it.
    public static func placement(naturalSize: CGSize, preferredTransform: CGAffineTransform, in rect: CGRect,
                                 mirrored: Bool, fill: Bool, framing: Framing = .auto) -> CGAffineTransform {
        let shown = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        guard shown.width > 0, shown.height > 0 else { return .identity }
        let framing = clamped(framing, naturalSize: naturalSize, preferredTransform: preferredTransform, in: rect, fill: fill)
        let scale = automaticScale(shown.size, in: rect, fill: fill) * framing.zoom
        let placed = CGSize(width: shown.width * scale, height: shown.height * scale)
        var t = preferredTransform
            .concatenating(CGAffineTransform(translationX: -shown.minX, y: -shown.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: rect.minX + (rect.width - placed.width) / 2,
                                             y: rect.minY + (rect.height - placed.height) / 2))
        if mirrored {
            t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * rect.midX, ty: 0))
        }
        return t.concatenating(CGAffineTransform(translationX: framing.offset.x * rect.width,
                                                 y: framing.offset.y * rect.height))
    }

    /// Where the whole upright video lands (it may spill past `rect`; the crop trims that).
    public static func placedRect(naturalSize: CGSize, preferredTransform: CGAffineTransform, in rect: CGRect,
                                  mirrored: Bool, fill: Bool, framing: Framing = .auto) -> CGRect {
        CGRect(origin: .zero, size: naturalSize).applying(
            placement(naturalSize: naturalSize, preferredTransform: preferredTransform, in: rect, mirrored: mirrored,
                      fill: fill, framing: framing))
    }

    /// `framing` kept to what makes sense: from the whole video (fit) up to 4× the automatic size, and moved no
    /// further than its edges (or, when it's smaller than its half, no further than the half's edges).
    public static func clamped(_ framing: Framing, naturalSize: CGSize, preferredTransform: CGAffineTransform,
                               in rect: CGRect, fill: Bool) -> Framing {
        let shown = uprightSize(naturalSize: naturalSize, preferredTransform: preferredTransform)
        guard shown.width > 0, shown.height > 0, rect.width > 0, rect.height > 0 else { return .auto }
        let base = automaticScale(shown, in: rect, fill: fill)
        let fit = min(rect.width / shown.width, rect.height / shown.height)
        let zoom = min(max(framing.zoom, fit / base), 4)
        let placed = CGSize(width: shown.width * base * zoom, height: shown.height * base * zoom)
        let limit = CGPoint(x: abs(placed.width - rect.width) / 2 / rect.width,
                            y: abs(placed.height - rect.height) / 2 / rect.height)
        return Framing(zoom: zoom, offset: CGPoint(x: min(max(framing.offset.x, -limit.x), limit.x),
                                                   y: min(max(framing.offset.y, -limit.y), limit.y)))
    }

    /// Fit, or fill trimmed by at most half the width or height.
    private static func automaticScale(_ shown: CGSize, in rect: CGRect, fill: Bool) -> Double {
        let fit = min(rect.width / shown.width, rect.height / shown.height)
        return fill ? min(max(rect.width / shown.width, rect.height / shown.height), 2 * fit) : fit
    }

    /// The part of a track's own pixels that lands inside `rect` once placed by `transform`: what to crop it to,
    /// so a filled video doesn't spill into the other half.
    public static func crop(_ rect: CGRect, placedBy transform: CGAffineTransform, naturalSize: CGSize) -> CGRect {
        rect.applying(transform.inverted()).intersection(CGRect(origin: .zero, size: naturalSize))
    }

    /// A video's size once turned upright.
    public static func uprightSize(naturalSize: CGSize, preferredTransform: CGAffineTransform) -> CGSize {
        CGRect(origin: .zero, size: naturalSize).applying(preferredTransform).size
    }

    private static func even(_ value: Double) -> Double { (value / 2).rounded() * 2 }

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
