import AVFoundation
import CoreGraphics
import Testing
@testable import RepasoCore

struct SideBySideExportTests {
    // MARK: Layout

    private let upright = CGSize(width: 1080, height: 1920)
    private let landscape = CGSize(width: 1920, height: 1080)

    /// For phones: an upright 1080×1920 video, the class on the left and you on the right, each a tall half.
    @Test func phoneFrameIsUprightWithTwoTallHalves() {
        let frame = SideBySideExport.frame(.phone, teacher: upright, take: landscape)
        #expect(frame.size == CGSize(width: 1080, height: 1920))
        #expect(frame.teacher == CGRect(x: 0, y: 0, width: 540, height: 1920))
        #expect(frame.take == CGRect(x: 540, y: 0, width: 540, height: 1920))
    }

    /// Whole videos: both at one height, touching, so there's no black between or around them.
    @Test func wholeFrameHasNoGap() {
        let frame = SideBySideExport.frame(.whole, teacher: upright, take: upright)
        #expect(frame.size == CGSize(width: 2160, height: 1920))
        #expect(frame.teacher == CGRect(x: 0, y: 0, width: 1080, height: 1920))
        #expect(frame.take == CGRect(x: 1080, y: 0, width: 1080, height: 1920))
    }

    /// Mixed shapes keep their own widths; the frame stays at most 3840 wide, and even.
    @Test func wholeFrameFitsMixedShapes() {
        let frame = SideBySideExport.frame(.whole, teacher: upright, take: landscape)
        #expect(frame.size == CGSize(width: 3838, height: 1640))
        #expect(frame.teacher == CGRect(x: 0, y: 0, width: 922, height: 1640))
        #expect(frame.take == CGRect(x: 922, y: 0, width: 2916, height: 1640))
    }

    /// Small videos aren't blown up.
    @Test func wholeFrameKeepsSmallVideosSize() {
        let small = CGSize(width: 720, height: 1280)
        #expect(SideBySideExport.frame(.whole, teacher: small, take: small).size == CGSize(width: 1440, height: 1280))
    }

    @Test func portraitVideoIsFittedAndCentred() {
        let rect = CGRect(x: 960, y: 0, width: 960, height: 1080)
        let t = SideBySideExport.placement(naturalSize: upright, preferredTransform: .identity, in: rect,
                                           mirrored: false, fill: false)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 1136.25, y: 0))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1743.75, y: 1080))
    }

    @Test func mirroredVideoIsFlippedInPlace() {
        let rect = CGRect(x: 960, y: 0, width: 960, height: 1080)
        let t = SideBySideExport.placement(naturalSize: upright, preferredTransform: .identity, in: rect,
                                           mirrored: true, fill: false)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 1743.75, y: 0))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1136.25, y: 1080))
    }

    /// A phone recording held upright: landscape pixels with a quarter-turn transform, shown portrait.
    @Test func rotatedRecordingIsTurnedThenFitted() {
        let rect = CGRect(x: 0, y: 0, width: 960, height: 1080)
        let t = SideBySideExport.placement(naturalSize: landscape, preferredTransform: quarterTurn, in: rect,
                                           mirrored: false, fill: false)
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 1920, y: 0), CGPoint(x: 0, y: 1080), CGPoint(x: 1920, y: 1080)]
            .map { $0.applying(t) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        expectPoint(CGPoint(x: xs.min()!, y: ys.min()!), CGPoint(x: 176.25, y: 0))
        expectPoint(CGPoint(x: xs.max()!, y: ys.max()!), CGPoint(x: 783.75, y: 1080))
    }

    /// Filling a tall half: an upright video keeps its full height, and the sides that spill over are cropped.
    @Test func filledVideoCoversItsHalfAndIsCropped() {
        let half = CGRect(x: 540, y: 0, width: 540, height: 1920)
        let t = SideBySideExport.placement(naturalSize: upright, preferredTransform: .identity, in: half,
                                           mirrored: false, fill: true)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 270, y: 0))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1350, y: 1920))
        expectRect(SideBySideExport.crop(half, placedBy: t, naturalSize: upright),
                   CGRect(x: 270, y: 0, width: 540, height: 1920))
    }

    /// A landscape video in a tall half loses at most half its width; the rest of the half stays black.
    @Test func fillTrimsAtMostHalfAVideo() {
        let half = CGRect(x: 540, y: 0, width: 540, height: 1920)
        let t = SideBySideExport.placement(naturalSize: landscape, preferredTransform: .identity, in: half,
                                           mirrored: false, fill: true)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 270, y: 656.25))
        expectPoint(CGPoint(x: 1920, y: 1080).applying(t), CGPoint(x: 1350, y: 1263.75))
        expectRect(SideBySideExport.crop(half, placedBy: t, naturalSize: landscape),
                   CGRect(x: 480, y: 0, width: 960, height: 1080))
    }

    /// The crop is in the recording's own pixels, so it follows the quarter turn (and isn't moved by the mirror).
    @Test func cropFollowsTheTurn() {
        let half = CGRect(x: 540, y: 0, width: 540, height: 1920)
        for mirrored in [false, true] {
            let t = SideBySideExport.placement(naturalSize: landscape, preferredTransform: quarterTurn, in: half,
                                               mirrored: mirrored, fill: true)
            expectRect(SideBySideExport.crop(half, placedBy: t, naturalSize: landscape),
                       CGRect(x: 0, y: 270, width: 1920, height: 540))
        }
    }

    // MARK: Framing (zoom and position, for phones)

    private let tallHalf = CGRect(x: 540, y: 0, width: 540, height: 1920)

    /// Zoom scales the automatic size; the offset moves the video by a share of its half.
    @Test func framingZoomsAndMoves() {
        let framing = SideBySideExport.Framing(zoom: 1.2, offset: CGPoint(x: 0.1, y: 0.05))
        let t = SideBySideExport.placement(naturalSize: upright, preferredTransform: .identity, in: tallHalf,
                                           mirrored: false, fill: true, framing: framing)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 216, y: -96))
        expectPoint(CGPoint(x: 1080, y: 1920).applying(t), CGPoint(x: 1512, y: 2208))
        expectRect(SideBySideExport.placedRect(naturalSize: upright, preferredTransform: .identity, in: tallHalf,
                                               mirrored: false, fill: true, framing: framing),
                   CGRect(x: 216, y: -96, width: 1296, height: 2304))
    }

    /// The offset is in the finished video, so with the mirror on the picture still moves the way you dragged.
    @Test func mirroredFramingMovesTheWayYouDrag() {
        let framing = SideBySideExport.Framing(zoom: 1, offset: CGPoint(x: 0.1, y: 0))
        let t = SideBySideExport.placement(naturalSize: upright, preferredTransform: .identity, in: tallHalf,
                                           mirrored: true, fill: true, framing: framing)
        expectPoint(CGPoint(x: 0, y: 0).applying(t), CGPoint(x: 1404, y: 0))
        expectPoint(CGPoint(x: 1080, y: 0).applying(t), CGPoint(x: 324, y: 0))
        expectRect(SideBySideExport.crop(tallHalf, placedBy: t, naturalSize: upright),
                   CGRect(x: 324, y: 0, width: 540, height: 1920))
    }

    /// Zoom runs from the whole video (fit) to 4× the automatic size; the video can't be dragged past its edges,
    /// or out of its half when it's smaller than the half.
    @Test func framingIsKeptInBounds() {
        let wild = SideBySideExport.Framing(zoom: 0.2, offset: CGPoint(x: 2, y: -2))
        #expect(SideBySideExport.clamped(wild, naturalSize: upright, preferredTransform: .identity, in: tallHalf, fill: true)
                == SideBySideExport.Framing(zoom: 0.5, offset: CGPoint(x: 0, y: -0.25)))
        let big = SideBySideExport.Framing(zoom: 10, offset: CGPoint(x: 5, y: 0))
        #expect(SideBySideExport.clamped(big, naturalSize: upright, preferredTransform: .identity, in: tallHalf, fill: true)
                == SideBySideExport.Framing(zoom: 4, offset: CGPoint(x: 3.5, y: 0)))
        #expect(SideBySideExport.Framing.auto == SideBySideExport.Framing(zoom: 1, offset: .zero))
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

    @Test(arguments: [SideBySideExport.Layout.phone, .whole])
    func exportsOneVideoAsLongAsTheTake(layout: SideBySideExport.Layout) async throws {
        let dir = try TestVideo.tempDir()
        let teacher = try await TestVideo.make(seconds: 3, in: dir)
        let take = try await TestVideo.make(seconds: 2, in: dir)
        let out = dir.appendingPathComponent("both.mp4")
        let timeline = TakeTimeline(clipStart: 0.5, clipEnd: 2.5, clipOffset: 0, recordedSpeed: 1)
        try await SideBySideExporter.export(take: take, teacher: teacher, timeline: timeline, takeDuration: 2,
                                            layout: layout, mirrorTake: true, mirrorTeacher: false,
                                            teacherFraming: .init(zoom: 1.3, offset: CGPoint(x: 0.1, y: 0)), takeFraming: .auto,
                                            to: out) { _ in }
        let asset = AVURLAsset(url: out)
        let duration = try await asset.load(.duration).seconds
        #expect(abs(duration - 2) < 0.15)
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let square = CGSize(width: 64, height: 64)
        #expect(try await video.load(.naturalSize) == SideBySideExport.frame(layout, teacher: square, take: square).size)
    }

    /// A clip trimmed since the take was recorded begins part-way into it: until then the teacher waits on their
    /// first frame (not a black half).
    @Test func teacherWaitsOnTheFirstFrame() async throws {
        let dir = try TestVideo.tempDir()
        let teacher = try await TestVideo.make(seconds: 4, in: dir)   // grey, lighter as it goes
        let take = try await TestVideo.make(seconds: 3, in: dir)
        let out = dir.appendingPathComponent("both.mp4")
        let timeline = TakeTimeline(clipStart: 3, clipEnd: 4, clipOffset: 1.5, recordedSpeed: 1)
        try await SideBySideExporter.export(take: take, teacher: teacher, timeline: timeline, takeDuration: 3,
                                            layout: .whole, mirrorTake: false, mirrorTeacher: false, to: out) { _ in }
        let asset = AVURLAsset(url: out)
        #expect(abs(try await asset.load(.duration).seconds - 3) < 0.15)
        let early = try await brightness(of: asset, at: 0.5)
        let start = try await brightness(of: asset, at: 1.55)
        #expect(early.teacher > 0.3, "not black")
        #expect(abs(early.teacher - start.teacher) < 0.05, "the clip's first frame")
        #expect(early.take < start.take, "while you already dance")
        #expect(try await brightness(of: asset, at: 2.3).teacher > start.teacher, "then they move too")
    }

    /// The middle pixel of each half, 0 (black) to 1.
    private func brightness(of asset: AVAsset, at seconds: Double) async throws -> (teacher: Double, take: Double) {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        var pixels = [UInt8](repeating: 0, count: image.width * image.height)
        let ctx = try #require(CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                                         bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                                         bitmapInfo: CGImageAlphaInfo.none.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let row = image.height / 2 * image.width
        return (Double(pixels[row + image.width / 4]) / 255, Double(pixels[row + image.width * 3 / 4]) / 255)
    }

    private let quarterTurn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)

    private func expectRect(_ r: CGRect, _ q: CGRect, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(r.minX - q.minX) < 0.01 && abs(r.minY - q.minY) < 0.01 && abs(r.width - q.width) < 0.01
                && abs(r.height - q.height) < 0.01, "\(r) ≠ \(q)", sourceLocation: sourceLocation)
    }

    private func expectPoint(_ p: CGPoint, _ q: CGPoint, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(p.x - q.x) < 0.01 && abs(p.y - q.y) < 0.01, "\(p) ≠ \(q)", sourceLocation: sourceLocation)
    }
}
