import Foundation
import Testing
@testable import RepasoCore

struct CutStripTests {
    @Test func zoomClampsToVideoAndLimits() {
        #expect(CutStrip.clampVisible(30, duration: 600) == 30)
        #expect(CutStrip.clampVisible(2, duration: 600) == 8)
        #expect(CutStrip.clampVisible(1000, duration: 600) == 300)
        #expect(CutStrip.clampVisible(60, duration: 20) == 20)      // never wider than the video
        #expect(CutStrip.clampVisible(60, duration: 3) == 8)        // tiny video: the minimum still applies
        #expect(CutStrip.clampVisible(.nan, duration: 600) == CutStrip.defaultVisible)
    }

    @Test func offsetAndTimeRoundTrip() {
        let pps = CutStrip.pointsPerSecond(visible: 30, width: 360)   // 12 pt/s
        #expect(pps == 12)
        #expect(CutStrip.offset(for: 125, pointsPerSecond: pps, duration: 600) == 1500)
        #expect(CutStrip.time(forOffset: 1500, pointsPerSecond: pps, duration: 600) == 125)
    }

    @Test func timeAndOffsetClampToVideo() {
        #expect(CutStrip.time(forOffset: -40, pointsPerSecond: 12, duration: 600) == 0)
        #expect(CutStrip.time(forOffset: 99_999, pointsPerSecond: 12, duration: 600) == 600)
        #expect(CutStrip.offset(for: 700, pointsPerSecond: 12, duration: 600) == 7200)
        #expect(CutStrip.time(forOffset: .nan, pointsPerSecond: 12, duration: 600) == 0)
    }

    @Test func contentIsPaddedByOneScreen() {
    }

    @Test func tilesStayAtLeastTargetWidth() {
        #expect(CutStrip.tileSpan(pointsPerSecond: 12) == 3)       // 2s is 24pt, 3s is 36pt
        #expect(CutStrip.tileSpan(pointsPerSecond: 20) == 2)
        #expect(CutStrip.tileSpan(pointsPerSecond: 100) == 0.5)
        #expect(CutStrip.tileSpan(pointsPerSecond: 0.01) == 300)
        #expect(CutStrip.tileCount(duration: 61, span: 5) == 13)
        #expect(CutStrip.tileCount(duration: 0, span: 5) == 0)
    }

    @Test func opensCloseEnoughToSeeBothEndsOfTheClip() {
        #expect(CutStrip.visible(fitting: nil, duration: 600) == 15)
        #expect(CutStrip.visible(fitting: 4, duration: 600) == 15)
        #expect(CutStrip.visible(fitting: 10, duration: 600) == 24)   // the start is in the middle, so the end needs half
        #expect(CutStrip.visible(fitting: 90, duration: 600) == 30)   // a long clip: precision over seeing both ends
        #expect(CutStrip.visible(fitting: 90, duration: 12) == 12)
    }

    @Test func fastDragsMayLandOnANearbyFrame() {
        #expect(CutStrip.seekTolerance(speed: 0, latency: 0.05) == 0)
        #expect(CutStrip.seekTolerance(speed: 4, latency: 0.05) == 0.1)     // half of what the finger covers meanwhile
        #expect(CutStrip.seekTolerance(speed: -4, latency: 0.05) == 0.1)
        #expect(CutStrip.seekTolerance(speed: 500, latency: 0.2) == 0.5)
        #expect(CutStrip.seekTolerance(speed: .nan, latency: 0.05) == 0)
    }

    @Test func biggerVideosAreExpectedToSeekSlower() {
        let hd = CutStrip.expectedSeekLatency(frameRate: 30, width: 1920, height: 1080)
        let uhd = CutStrip.expectedSeekLatency(frameRate: 60, width: 3840, height: 2160)
        #expect(hd > 0.03 && hd < 0.06)
        #expect(uhd > 0.3 && uhd <= 0.5)
        #expect(CutStrip.expectedSeekLatency(frameRate: 0, width: 1920, height: 1080) == hd)   // unknown rate: 30
        #expect(CutStrip.expectedSeekLatency(frameRate: 240, width: 3840, height: 2160) == 0.5)
    }

    @Test func overviewCoversTheVideoCoarseToFine() {
        let times = CutStrip.overviewTimes(duration: 60, count: 6)
        #expect(times.sorted() == [5, 15, 25, 35, 45, 55])
        let many = CutStrip.overviewTimes(duration: 640, count: 64)
        #expect(Set(many).count == 64)
        let firstPass = many.prefix(8).sorted()
        #expect(zip(firstPass, firstPass.dropFirst()).allSatisfy { $1 - $0 <= 80 })   // spread over the whole video at once
        #expect(CutStrip.overviewTimes(duration: 0, count: 10).isEmpty)
        #expect(CutStrip.overviewTimes(duration: 60, count: 0).isEmpty)
    }

    @Test func visibleTilesIncludeAMargin() {
        // 20 pt/s, 2s tiles (40pt), a 300pt strip with 100s under the playhead: 92.5...107.5 on screen
        #expect(CutStrip.tiles(around: 100, visible: 15, margin: 0, span: 2, duration: 600) == 46..<54)
        #expect(CutStrip.tiles(around: 100, visible: 15, margin: 15, span: 2, duration: 600) == 38..<62)
        #expect(CutStrip.tiles(around: 0, visible: 15, margin: 0, span: 2, duration: 600) == 0..<4)
        #expect(CutStrip.tiles(around: 600, visible: 15, margin: 0, span: 2, duration: 600) == 296..<300)
        #expect(CutStrip.tiles(around: 0, visible: 15, margin: 0, span: 2, duration: 0).isEmpty)
    }
}
