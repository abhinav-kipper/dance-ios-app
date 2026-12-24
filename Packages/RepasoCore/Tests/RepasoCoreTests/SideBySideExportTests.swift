import AVFoundation
import CoreGraphics
import Testing
@testable import RepasoCore

struct SideBySideExportTests {
    // MARK: Layout

    @Test func canvasSplitsIntoTwoHalves() {
        let (left, right) = SideBySideExport.halves()
        #expect(left == CGRect(x: 0, y: 0, width: 960, height: 1080))
        #expect(right == CGRect(x: 960, y: 0, width: 960, height: 1080))
    }

    @Test func portraitVideoIsFittedAndCentredInItsHalf() {
        let right = SideBySideExport.halves().right
        let t = SideBySideExport.placement(naturalSize: CGSize(width: 1080, height: 1920), preferredTransform: .identity,
                                           in: right, mirrored: false)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 1136.25, y: 0))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1743.75, y: 1080))
    }

    @Test func mirroredVideoIsFlippedInPlace() {
        let right = SideBySideExport.halves().right
        let t = SideBySideExport.placement(naturalSize: CGSize(width: 1080, height: 1920), preferredTransform: .identity,
                                           in: right, mirrored: true)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 1743.75, y: 0))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1136.25, y: 1080))
    }

    /// A phone recording held upright: landscape pixels with a quarter-turn transform, shown portrait.
    @Test func rotatedRecordingIsTurnedThenFitted() {
        let left = SideBySideExport.halves().left
        let quarterTurn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let t = SideBySideExport.placement(naturalSize: CGSize(width: 1920, height: 1080), preferredTransform: quarterTurn,
                                           in: left, mirrored: false)
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 1920, y: 0), CGPoint(x: 0, y: 1080), CGPoint(x: 1920, y: 1080)]
            .map { $0.applying(t) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        expectPoint(CGPoint(x: xs.min()!, y: ys.min()!), CGPoint(x: 176.25, y: 0))
        expectPoint(CGPoint(x: xs.max()!, y: ys.max()!), CGPoint(x: 783.75, y: 1080))
    }

    // MARK: Teacher timing

    @Test func teacherPlaysAlongAtRecordedSpeed() {
        let realSpeed = TakeTimeline(clipStart: 30, clipEnd: 41, clipOffset: 0, recordedSpeed: 1)
        #expect(SideBySideExport.teacherSegment(realSpeed, takeDuration: 10)
                == .init(clipStart: 30, clipEnd: 40, takeStart: 0, takeEnd: 10))
        let halfSpeed = TakeTimeline(clipStart: 30, clipEnd: 41, clipOffset: 0, recordedSpeed: 0.5)
        #expect(SideBySideExport.teacherSegment(halfSpeed, takeDuration: 10)
                == .init(clipStart: 30, clipEnd: 35, takeStart: 0, takeEnd: 10))
    }

    @Test func teacherStopsAtTheClipsEnd() {
        let realSpeed = TakeTimeline(clipStart: 30, clipEnd: 41, clipOffset: 0, recordedSpeed: 1)
        #expect(SideBySideExport.teacherSegment(realSpeed, takeDuration: 15)
                == .init(clipStart: 30, clipEnd: 41, takeStart: 0, takeEnd: 11))
        let halfSpeed = TakeTimeline(clipStart: 30, clipEnd: 41, clipOffset: 0, recordedSpeed: 0.5)
        #expect(SideBySideExport.teacherSegment(halfSpeed, takeDuration: 25)
                == .init(clipStart: 30, clipEnd: 41, takeStart: 0, takeEnd: 22))
    }

    @Test func fileNameSaysSideBySide() {
        #expect(SideBySideExport.fileName(for: "Wrap and unwrap") == "Wrap and unwrap side by side.mp4")
        #expect(SideBySideExport.fileName(for: "Turn 1/2") == "Turn 1-2 side by side.mp4")
    }

    // MARK: Export

    @Test func exportsOneLandscapeVideoAsLongAsTheTake() async throws {
        let dir = try TestVideo.tempDir()
        let teacher = try await TestVideo.make(seconds: 3, in: dir)
        let take = try await TestVideo.make(seconds: 2, in: dir)
        let out = dir.appendingPathComponent("both.mp4")
        let timeline = TakeTimeline(clipStart: 0.5, clipEnd: 2.5, clipOffset: 0, recordedSpeed: 1)
        try await SideBySideExporter.export(take: take, teacher: teacher, timeline: timeline, takeDuration: 2,
                                            mirrorTake: true, mirrorTeacher: false, to: out) { _ in }
        let asset = AVURLAsset(url: out)
        let duration = try await asset.load(.duration).seconds
        #expect(abs(duration - 2) < 0.15)
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await video.load(.naturalSize) == SideBySideExport.renderSize)
    }

    private func expectPoint(_ p: CGPoint, _ q: CGPoint, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(p.x - q.x) < 0.01 && abs(p.y - q.y) < 0.01, "\(p) ≠ \(q)", sourceLocation: sourceLocation)
    }
}
