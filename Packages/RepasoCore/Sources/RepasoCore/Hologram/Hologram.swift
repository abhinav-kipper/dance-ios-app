import CoreGraphics

/// The teacher's dancers you picked on a clip's first frame, as outlines to stand in on the practice camera.
public struct Hologram: Codable, Equatable, Sendable {
    /// The clip start the outlines came from; a clip trimmed since then needs picking again.
    public var frameTime: Double
    /// The class video's width / height.
    public var frameAspect: Double
    /// Normalized 0...1, top-left origin, left to right (the first is drawn cyan, the second rose).
    public var outlines: [[CGPoint]]
    /// Your pinch on the phone, about the picture's centre, on top of the matched placement.
    public var scale: Double = 1
    /// Your drag on the phone, in fractions of the camera picture.
    public var offset: CGPoint = .zero
    public var showOnCamera = true

    public init(frameTime: Double, frameAspect: Double, outlines: [[CGPoint]]) {
        self.frameTime = frameTime
        self.frameAspect = frameAspect
        self.outlines = outlines.sorted { HologramGeometry.boundingBox($0).midX < HologramGeometry.boundingBox($1).midX }
    }

    public var isAdjusted: Bool { scale != 1 || offset != .zero }
}
