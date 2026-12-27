import Testing
@testable import RepasoCore

struct PracticeTimingTests {
    @Test func normalSpeedStartsAtClipStart() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 1)
        #expect(t.clipTime(atTakeTime: 0) == 10)
        #expect(t.clipTime(atTakeTime: 4) == 14)
        #expect(t.clipTime(atTakeTime: 30) == 20)       // clamped
    }

    @Test func halfSpeedTakeMapsLinearly() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 0.5)
        #expect(t.clipTime(atTakeTime: 8) == 14)        // 8 s of take = 4 s of clip
        #expect(t.teacherRate(forPlaybackRate: 1) == 0.5)
        #expect(t.teacherRate(forPlaybackRate: 0.5) == 0.25)
        #expect(t.takeTime(atClipTime: 14) == 8)
        // Lined up at every point, not only the start: the last frame of the clip is 20 s into the take.
        for takeTime in stride(from: 0.0, through: 20, by: 2.5) {
            #expect(t.takeTime(atClipTime: t.clipTime(atTakeTime: takeTime)) == takeTime)
        }
        #expect(t.clipTime(atTakeTime: 20) == 20)
    }

    @Test func offsetShiftsStart() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 1.5, recordedSpeed: 1)
        #expect(t.clipTime(atTakeTime: 1.5) == 10)
        #expect(t.clipTime(atTakeTime: 0) == 10)        // before the clip began: clamped
    }

    /// Outside the clip the teacher waits: before it begins, and once it's over.
    @Test func clipPlaysOnlyWhileTheTakeIsInsideIt() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 2, recordedSpeed: 0.5)   // 2–22 s of the take
        #expect(!t.isClipPlaying(atTakeTime: 0, forward: true))
        #expect(t.isClipPlaying(atTakeTime: 2, forward: true))
        #expect(t.isClipPlaying(atTakeTime: 21.9, forward: true))
        #expect(!t.isClipPlaying(atTakeTime: 22, forward: true))
        // Backwards: it starts from the clip's last frame and stops at its first.
        #expect(!t.isClipPlaying(atTakeTime: 25, forward: false))
        #expect(t.isClipPlaying(atTakeTime: 22, forward: false))
        #expect(!t.isClipPlaying(atTakeTime: 2, forward: false))
    }

    @Test func timeUntilTheClipPlays() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 2, recordedSpeed: 1)
        #expect(t.takeTimeUntilClipPlays(from: 0.5, forward: true) == 1.5)
        #expect(t.takeTimeUntilClipPlays(from: 5, forward: true) == nil, "already playing")
        #expect(t.takeTimeUntilClipPlays(from: 13, forward: true) == nil, "it's over")
        #expect(t.takeTimeUntilClipPlays(from: 15, forward: false) == 3)
        #expect(t.takeTimeUntilClipPlays(from: 1, forward: false) == nil)
    }

    @Test func threeQuarterSpeed() {
        let t = TakeTimeline(clipStart: 0, clipEnd: 9, clipOffset: 0, recordedSpeed: 0.75)
        #expect(t.clipTime(atTakeTime: 4) == 3)
        #expect(t.takeTime(atClipTime: 9) == 12)
    }

    @Test func yourPaceSlowsTheTeacher() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 0.5)
        #expect(t.rates(forPlaybackRate: 1, pace: .yours) == .init(take: 1, teacher: 0.5))
        #expect(t.rates(forPlaybackRate: 0.5, pace: .yours) == .init(take: 0.5, teacher: 0.25))
    }

    @Test func teachersPaceSpeedsTheTakeUp() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 0.5)
        let rates = t.rates(forPlaybackRate: 1, pace: .teacher)
        #expect(rates == .init(take: 2, teacher: 1))
        #expect(rates.takeIsSpedUp)
        // Mapping doesn't depend on pace: both still show the same moment.
        #expect(t.rates(forPlaybackRate: 1, pace: .teacher).teacher / rates.take == 0.5)
        // A take recorded at full speed is the same either way.
        let full = TakeTimeline(clipStart: 0, clipEnd: 5, clipOffset: 0, recordedSpeed: 1)
        #expect(full.rates(forPlaybackRate: 0.75, pace: .teacher) == .init(take: 0.75, teacher: 0.75))
        #expect(!full.rates(forPlaybackRate: 1, pace: .teacher).takeIsSpedUp)
    }

    @Test func takeLengthCoversTheClipPlusTail() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 0.5)
        #expect(t.takeTimeOfClipEnd == 20)
    }

    @Test func tenSecondCountdown() {
        let plan = CountdownPlan(seconds: 10)
        #expect(plan.ticks.map(\.second) == Array((0...10).reversed()))
        #expect(plan.ticks.compactMap(\.says) == ["5", "6", "7", "8", "Go"])
        #expect(plan.ticks.first?.shows == "10" && plan.ticks.last?.shows == "Go")
    }

    @Test func fiveSecondCountdownSaysOnlyLastFour() {
        let plan = CountdownPlan(seconds: 5)
        #expect(plan.ticks.map(\.says) == [nil, "5", "6", "7", "8", "Go"])
    }

    @Test func shortCountdownKeepsTheEndOfTheCount() {
        // Shorter than the count (UI tests use 3 s): the count still ends on "8, Go".
        #expect(CountdownPlan(seconds: 3).ticks.map(\.says) == ["6", "7", "8", "Go"])
        #expect(CountdownPlan(seconds: 0).ticks.map(\.shows) == ["Go"])
    }

    @Test func choicesAndDefault() {
        #expect(CountdownPlan.choices == [5, 10, 15, 20])
        #expect(CountdownPlan.defaultSeconds == 10)
    }
}
