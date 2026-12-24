import CoreGraphics

/// Where the hologram goes on the camera picture.
public enum HologramGeometry {
    /// The outlines in the camera's level picture (normalized, top-left). Each dancer keeps their share of the frame
    /// height and their distance from the centre; widths keep the class video's pixel proportions whatever the two
    /// pictures' shapes. Then your pinch (scale about the centre) and drag (offset).
    public static func place(_ hologram: Hologram, cameraAspect: Double) -> [[CGPoint]] {
        let squeeze = cameraAspect > 0 ? hologram.frameAspect / cameraAspect : 1
        let s = hologram.scale
        return hologram.outlines.map { outline in
            outline.map { p in
                CGPoint(x: 0.5 + (p.x - 0.5) * squeeze * s + hologram.offset.x,
                        y: 0.5 + (p.y - 0.5) * s + hologram.offset.y)
            }
        }
    }

    public static func boundingBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var (minX, minY, maxX, maxY) = (first.x, first.y, first.x, first.y)
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// A picture `aspect` (width / height) wide, fitted and centred in `bounds`.
    public static func fit(aspect: Double, in bounds: CGRect) -> CGRect {
        guard aspect > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        if bounds.width / bounds.height > aspect {
            let width = bounds.height * aspect
            return CGRect(x: bounds.minX + (bounds.width - width) / 2, y: bounds.minY, width: width, height: bounds.height)
        }
        let height = bounds.width / aspect
        return CGRect(x: bounds.minX, y: bounds.minY + (bounds.height - height) / 2, width: bounds.width, height: height)
    }

    /// The level picture inside a pane whose picture is turned by `turnDegrees` (the angle shown minus the capture
    /// angle, a multiple of 90): draw in `box`, then turn it and centre it in the pane.
    public static func pictureFrame(levelAspect: Double, pane: CGSize, turnDegrees: Double) -> (box: CGSize, picture: CGRect) {
        let quarterTurn = !Int(turnDegrees.rounded()).isMultiple(of: 180)
        let box = quarterTurn ? CGSize(width: pane.height, height: pane.width) : pane
        return (box, fit(aspect: levelAspect, in: CGRect(origin: .zero, size: box)))
    }
}
