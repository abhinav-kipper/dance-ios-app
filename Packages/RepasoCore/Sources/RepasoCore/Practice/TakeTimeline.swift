import Foundation

/// Maps time in a take to time in the clip it was danced to, so Compare keeps both on the same moment:
/// `clipTime = clipStart + (takeTime − clipOffset) × recordedSpeed`, clamped to the clip.
public struct TakeTimeline: Sendable, Equatable {
    /// How Compare plays a take recorded slower than real speed.
    public enum Pace: String, Sendable, CaseIterable {
        /// The take as recorded; the teacher slowed to the speed you danced to.
        case yours
        /// The teacher at real speed; the take sped up to match.
        case teacher
    }

    public struct Rates: Sendable, Equatable {
        public let take: Double
        public let teacher: Double

        public init(take: Double, teacher: Double) {
            self.take = take
            self.teacher = teacher
        }

        /// Faster than recorded: played without sound.
        public var takeIsSpedUp: Bool { take > 1 }
    }

    public let clipStart: Double
    public let clipEnd: Double
    public let clipOffset: Double
    public let recordedSpeed: Double

    public init(clipStart: Double, clipEnd: Double, clipOffset: Double, recordedSpeed: Double) {
        self.clipStart = clipStart
        self.clipEnd = max(clipStart, clipEnd)
        self.clipOffset = clipOffset
        self.recordedSpeed = recordedSpeed > 0 ? recordedSpeed : 1
    }

    /// `take` against its clip as it's trimmed now.
    public init(_ take: Take, of clip: Clip) {
        self.init(clipStart: clip.start, clipEnd: clip.end, clipOffset: take.clipOffset, recordedSpeed: take.recordedSpeed)
    }

    public func clipTime(atTakeTime takeTime: Double) -> Double {
        min(max(clipStart + (takeTime - clipOffset) * recordedSpeed, clipStart), clipEnd)
    }

    public func takeTime(atClipTime clipTime: Double) -> Double {
        clipOffset + (clipTime - clipStart) / recordedSpeed
    }

    /// The teacher's rate that keeps pace with the take playing at `rate` (your pace).
    public func teacherRate(forPlaybackRate rate: Double) -> Double {
        rate * recordedSpeed
    }

    /// Both players' rates for a chosen playback speed. Either way the two show the same moment, because the ratio of
    /// teacher rate to take rate is always `recordedSpeed`.
    public func rates(forPlaybackRate rate: Double, pace: Pace) -> Rates {
        switch pace {
        case .yours: Rates(take: rate, teacher: teacherRate(forPlaybackRate: rate))
        case .teacher: Rates(take: rate / recordedSpeed, teacher: rate)
        }
    }

    /// Where in the take the teacher's clip ends.
    public var takeTimeOfClipEnd: Double { takeTime(atClipTime: clipEnd) }

    /// Whether the teacher moves at this point of the take. A take can begin before the clip (its start was trimmed
    /// since) and run on after it: there the teacher waits on the clip's first or last frame.
    public func isClipPlaying(atTakeTime takeTime: Double, forward: Bool) -> Bool {
        forward ? takeTime >= clipOffset && takeTime < takeTimeOfClipEnd
                : takeTime > clipOffset && takeTime <= takeTimeOfClipEnd
    }

    /// Seconds of the take until the teacher starts moving; nil if they already are, or won't.
    public func takeTimeUntilClipPlays(from takeTime: Double, forward: Bool) -> Double? {
        let wait = forward ? clipOffset - takeTime : takeTime - takeTimeOfClipEnd
        return wait > 0 ? wait : nil
    }
}
