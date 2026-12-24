import CoreGraphics
import CoreVideo
import Foundation
import os
import Vision

/// Everyone Vision found in one frame: each person's outline, and the map to tell which person a tap is on.
public struct FoundPeople: Sendable {
    public let frameAspect: Double
    /// Person label → outline, normalized 0...1, top-left origin.
    public let outlines: [Int: [CGPoint]]
    public let labels: LabelGrid

    public init(frameAspect: Double, outlines: [Int: [CGPoint]], labels: LabelGrid) {
        self.frameAspect = frameAspect
        self.outlines = outlines
        self.labels = labels
    }
}

/// Finds and outlines the people in a frame of the class video. Runs once per clip, when you pick dancers.
public enum PersonOutliner {
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "hologram")

    public static func find(in image: CGImage) throws -> FoundPeople {
        let began = Date()
        let request = VNGeneratePersonInstanceMaskRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let aspect = Double(image.width) / Double(max(image.height, 1))
        guard let observation = request.results?.first else {
            log.info("no people found")
            return FoundPeople(frameAspect: aspect, outlines: [:], labels: LabelGrid(width: 1, height: 1, labels: [0]))
        }
        let masks = try observation.allInstances.map { (label: $0, mask: try observation.generateMask(forInstances: [$0])) }
        guard let grid = LabelGrid(instanceMasks: masks) else {
            let format = masks.first.map { CVPixelBufferGetPixelFormatType($0.mask) } ?? 0
            log.error("unexpected person mask format \(format)")
            throw CocoaError(.featureUnsupported)
        }
        var outlines: [Int: [CGPoint]] = [:]
        for label in observation.allInstances {
            guard let mask = grid.mask(of: label), let outline = try outline(ofMask: mask) else { continue }
            outlines[label] = outline
        }
        log.info("found \(outlines.count) people in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        return FoundPeople(frameAspect: aspect, outlines: outlines, labels: grid)
    }

    /// The outline of the white shape in a mask: its largest outer contour, simplified. Nil for an empty mask.
    public static func outline(ofMask mask: CVPixelBuffer) throws -> [CGPoint]? {
        let request = VNDetectContoursRequest()
        request.detectsDarkOnLight = false
        request.contrastAdjustment = 1
        request.maximumImageDimension = 512
        try VNImageRequestHandler(cvPixelBuffer: mask, options: [:]).perform([request])
        guard let contour = request.results?.first?.topLevelContours.max(by: { $0.pointCount < $1.pointCount }) else {
            return nil
        }
        let simple = (try? contour.polygonApproximation(epsilon: 0.004)) ?? contour
        let points = simple.normalizedPoints.map { CGPoint(x: Double($0.x), y: 1 - Double($0.y)) }   // Vision is bottom-left
        return points.count >= 3 ? points : nil
    }
}
