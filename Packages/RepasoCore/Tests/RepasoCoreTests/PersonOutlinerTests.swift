import CoreGraphics
import CoreVideo
import Testing
@testable import RepasoCore

struct PersonOutlinerTests {
    /// 4×4, label 2 in the top-right 2×2, nobody elsewhere.
    private let grid = LabelGrid(width: 4, height: 4, labels: [0, 0, 2, 2,
                                                               0, 0, 2, 2,
                                                               0, 0, 0, 0,
                                                               0, 0, 0, 0])

    @Test func labelUnderPoint() {
        #expect(grid.label(at: CGPoint(x: 0.9, y: 0.1)) == 2)
    }

    @Test func labelNearbyCounts() {
        #expect(grid.label(at: CGPoint(x: 0.4, y: 0.1), radius: 0.2) == 2)
        #expect(grid.label(at: CGPoint(x: 0.1, y: 0.9), radius: 0.04) == nil)
    }

    /// Vision's per-person masks are soft (0...1): only confident cells count, and the stronger person wins a cell.
    @Test func labelsFromSoftMasks() throws {
        let a = try makeFloatMask(width: 4, height: 4) { x, y in x < 2 && y < 2 ? 0.9 : (x == 2 && y == 2 ? 0.6 : 0.3) }
        let b = try makeFloatMask(width: 4, height: 4) { x, y in x >= 2 && y >= 2 ? 0.8 : 0.1 }
        let grid = try #require(LabelGrid(instanceMasks: [(1, a), (2, b)]))
        #expect(grid.labels == [1, 1, 0, 0,
                                1, 1, 0, 0,
                                0, 0, 2, 2,
                                0, 0, 2, 2])
    }

    @Test func outlineOfRectangleMask() throws {
        let mask = try makeMask(width: 100, height: 200) { x, y in (20..<60).contains(x) && (50..<150).contains(y) }
        let outline = try #require(try PersonOutliner.outline(ofMask: mask))
        let box = HologramGeometry.boundingBox(outline)
        #expect(abs(box.minX - 0.2) < 0.03, "\(box)")
        #expect(abs(box.minY - 0.25) < 0.03, "top-left origin: \(box)")
        #expect(abs(box.width - 0.4) < 0.03, "\(box)")
        #expect(abs(box.height - 0.5) < 0.03, "\(box)")
    }

    @Test func emptyMaskHasNoOutline() throws {
        let mask = try makeMask(width: 100, height: 200) { _, _ in false }
        #expect(try PersonOutliner.outline(ofMask: mask) == nil)
    }

    private func makeFloatMask(width: Int, height: Int, value: (Int, Int) -> Float) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_OneComponent32Float,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let mask = try #require(buffer)
        CVPixelBufferLockBaseAddress(mask, [])
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let base = try #require(CVPixelBufferGetBaseAddress(mask))
        for y in 0..<height {
            let row = (base + y * rowBytes).assumingMemoryBound(to: Float.self)
            for x in 0..<width { row[x] = value(x, y) }
        }
        CVPixelBufferUnlockBaseAddress(mask, [])
        return mask
    }

    /// A one-byte-per-pixel mask: 255 where `inside`, 0 elsewhere; row 0 is the top.
    private func makeMask(width: Int, height: Int, inside: (Int, Int) -> Bool) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_OneComponent8,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let mask = try #require(buffer)
        CVPixelBufferLockBaseAddress(mask, [])
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let base = try #require(CVPixelBufferGetBaseAddress(mask)).assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width { base[y * rowBytes + x] = inside(x, y) ? 255 : 0 }
        }
        CVPixelBufferUnlockBaseAddress(mask, [])
        return mask
    }
}
