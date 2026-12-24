import CoreGraphics
import CoreVideo

/// Vision's person map: one number per cell, the same number for one person, 0 for nobody.
public struct LabelGrid: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Row-major, top row first.
    public let labels: [UInt8]

    public init(width: Int, height: Int, labels: [UInt8]) {
        self.width = width
        self.height = height
        self.labels = labels
    }

    /// From a `kCVPixelFormatType_OneComponent8` buffer (Vision's instance mask).
    public init?(pixelBuffer: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_OneComponent8 else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let (w, h) = (CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer))
        let rowBytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var labels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w { labels[y * w + x] = bytes[y * rowBytes + x] }
        }
        self.init(width: w, height: h, labels: labels)
    }

    /// From Vision's soft per-person masks (`kCVPixelFormatType_OneComponent32Float`, 0...1, all the same size): a cell
    /// is a person's where their mask is at least `threshold`, and the strongest person wins where masks overlap.
    /// (Vision's own label map is generous at the edges, so outlines from it spill into the background.)
    public init?(instanceMasks: [(label: Int, mask: CVPixelBuffer)], threshold: Float = 0.5) {
        guard let first = instanceMasks.first?.mask else { return nil }
        let (w, h) = (CVPixelBufferGetWidth(first), CVPixelBufferGetHeight(first))
        var labels = [UInt8](repeating: 0, count: w * h)
        var strength = [Float](repeating: threshold, count: w * h)
        for (label, mask) in instanceMasks {
            guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
                  CVPixelBufferGetWidth(mask) == w, CVPixelBufferGetHeight(mask) == h else { return nil }
            CVPixelBufferLockBaseAddress(mask, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
            let rowBytes = CVPixelBufferGetBytesPerRow(mask)
            for y in 0..<h {
                let row = (base + y * rowBytes).assumingMemoryBound(to: Float.self)
                for x in 0..<w where row[x] >= strength[y * w + x] {
                    strength[y * w + x] = row[x]
                    labels[y * w + x] = UInt8(clamping: label)
                }
            }
        }
        self.init(width: w, height: h, labels: labels)
    }

    /// The person at `point` (normalized, top-left); else the nearest one within `radius` (a fraction of the width:
    /// fingers miss); else nil.
    public func label(at point: CGPoint, radius: Double = 0.04) -> Int? {
        guard width > 0, height > 0 else { return nil }
        let (px, py) = (point.x * Double(width), point.y * Double(height))
        let (cx, cy) = (min(max(Int(px), 0), width - 1), min(max(Int(py), 0), height - 1))
        if labels[cy * width + cx] != 0 { return Int(labels[cy * width + cx]) }
        let reach = radius * Double(width)
        let span = Int(reach.rounded(.up))
        var best: (distance: Double, label: Int)?
        for y in max(0, cy - span)...min(height - 1, cy + span) {
            for x in max(0, cx - span)...min(width - 1, cx + span) {
                let label = labels[y * width + x]
                guard label != 0 else { continue }
                // Distance from the point to the nearest edge of this cell.
                let dx = max(Double(x) - px, 0, px - Double(x + 1))
                let dy = max(Double(y) - py, 0, py - Double(y + 1))
                let distance = (dx * dx + dy * dy).squareRoot()
                if distance <= reach, distance < (best?.distance ?? .infinity) { best = (distance, Int(label)) }
            }
        }
        return best?.label
    }

    /// One person as a white-on-black mask the size of the grid.
    func mask(of label: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_OneComponent8,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        guard let mask = buffer else { return nil }
        CVPixelBufferLockBaseAddress(mask, [])
        defer { CVPixelBufferUnlockBaseAddress(mask, []) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width { bytes[y * rowBytes + x] = Int(labels[y * width + x]) == label ? 255 : 0 }
        }
        return mask
    }
}
