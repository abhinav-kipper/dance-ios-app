import CoreGraphics
import Testing
@testable import RepasoCore

struct HologramGeometryTests {
    private let left = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.4, y: 0.2), CGPoint(x: 0.4, y: 0.8), CGPoint(x: 0.2, y: 0.8)]
    private let right = [CGPoint(x: 0.6, y: 0.3), CGPoint(x: 0.8, y: 0.3), CGPoint(x: 0.8, y: 0.9), CGPoint(x: 0.6, y: 0.9)]

    // MARK: Hologram

    @Test func outlinesSortLeftToRight() {
        let h = Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [right, left])
        #expect(h.outlines == [left, right])
        #expect(h.scale == 1)
        #expect(h.offset == .zero)
        #expect(h.showOnCamera)
        #expect(!h.isAdjusted)
    }

    // MARK: Placement

    @Test func sameShapeKeepsPoints() {
        let h = Hologram(frameTime: 0, frameAspect: 0.5625, outlines: [left])
        expect(HologramGeometry.place(h, cameraAspect: 0.5625)[0], left)
    }

    @Test func widerCameraKeepsProportions() {
        let h = Hologram(frameTime: 0, frameAspect: 0.5625, outlines: [[CGPoint(x: 0.75, y: 0.2)]])
        expect(HologramGeometry.place(h, cameraAspect: 16.0 / 9.0)[0], [CGPoint(x: 0.5791015625, y: 0.2)])
    }

    @Test func scaleAndOffsetApply() {
        var h = Hologram(frameTime: 0, frameAspect: 0.5625, outlines: [[CGPoint(x: 0.75, y: 0.2)]])
        h.scale = 1.2
        h.offset = CGPoint(x: 0.05, y: -0.1)
        #expect(h.isAdjusted)
        expect(HologramGeometry.place(h, cameraAspect: 0.5625)[0], [CGPoint(x: 0.85, y: 0.04)])
    }

    @Test func boundingBoxOfPoints() {
        let box = HologramGeometry.boundingBox([CGPoint(x: 0.2, y: 0.3), CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.4, y: 0.9)])
        expect(box, CGRect(x: 0.2, y: 0.1, width: 0.3, height: 0.8))
    }

    @Test func fitLetterboxes() {
        expect(HologramGeometry.fit(aspect: 0.5625, in: CGRect(x: 0, y: 0, width: 400, height: 300)),
               CGRect(x: 115.625, y: 0, width: 168.75, height: 300))
    }

    @Test func pictureFrameUnturned() {
        let (box, picture) = HologramGeometry.pictureFrame(levelAspect: 0.5625, pane: CGSize(width: 200, height: 400),
                                                           turnDegrees: 0)
        #expect(box == CGSize(width: 200, height: 400))
        expect(picture, CGRect(x: 0, y: 200.0 / 9.0, width: 200, height: 3200.0 / 9.0))
    }

    @Test func pictureFrameQuarterTurn() {
        let (box, picture) = HologramGeometry.pictureFrame(levelAspect: 16.0 / 9.0, pane: CGSize(width: 200, height: 400),
                                                           turnDegrees: 90)
        #expect(box == CGSize(width: 400, height: 200))
        expect(picture, CGRect(x: 200.0 / 9.0, y: 0, width: 3200.0 / 9.0, height: 200))
    }

    // MARK: Helpers

    private func expect(_ a: [CGPoint], _ b: [CGPoint], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(a.count == b.count, sourceLocation: sourceLocation)
        for (p, q) in zip(a, b) {
            #expect(abs(p.x - q.x) < 1e-9 && abs(p.y - q.y) < 1e-9, "\(p) ≠ \(q)", sourceLocation: sourceLocation)
        }
    }

    private func expect(_ a: CGRect, _ b: CGRect, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(abs(a.minX - b.minX) < 1e-9 && abs(a.minY - b.minY) < 1e-9 && abs(a.width - b.width) < 1e-9
                && abs(a.height - b.height) < 1e-9, "\(a) ≠ \(b)", sourceLocation: sourceLocation)
    }
}
