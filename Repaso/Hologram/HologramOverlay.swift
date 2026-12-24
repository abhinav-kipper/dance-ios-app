import SwiftUI
import RepasoCore

/// The hologram on the live camera: the picked dancers' outlines, glowing where they stood in the class video.
/// Drawn in the camera's level picture inside `LiveCameraView`, before its mirror, so it turns and flips with the
/// picture. On the phone a pinch resizes it and a drag moves it; on the TV it only shows.
struct HologramOverlay: View {
    struct Content {
        let hologram: Hologram
        let recording: Bool
        /// Scale, offset, and whether the gesture ended (save then). Nil: no gestures (the TV).
        var onAdjust: ((Double, CGPoint, Bool) -> Void)?
    }

    let content: Content
    let levelAspect: Double
    /// The angle the picture is shown at minus the capture angle (a multiple of 90).
    let turnDegrees: Double
    @State private var pinchStart: Double?
    @State private var dragStart: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let frame = HologramGeometry.pictureFrame(levelAspect: levelAspect, pane: geo.size, turnDegrees: turnDegrees)
            let picture = frame.picture
            let outlines = HologramGeometry.place(content.hologram, cameraAspect: levelAspect)
                .map { $0.map { CGPoint(x: picture.minX + $0.x * picture.width, y: picture.minY + $0.y * picture.height) } }
            let union = outlines.map(HologramGeometry.boundingBox).reduce(CGRect.null) { $0.union($1) }
            ZStack(alignment: .topLeading) {
                if content.onAdjust != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(adjusting(picture: picture.size).simultaneously(with: moving(picture: picture.size)))
                }
                ForEach(outlines.indices, id: \.self) { i in
                    let colour = HologramStyle.colour(at: i)
                    path(outlines[i]).fill(colour.opacity(0.12))
                    path(outlines[i])
                        .stroke(colour, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                        .shadow(color: colour, radius: 8)
                }
                .allowsHitTesting(false)
                // What VoiceOver and UI tests find: the hologram, where it is on screen.
                Color.clear
                    .frame(width: max(union.width, 1), height: max(union.height, 1))
                    .offset(x: union.isNull ? 0 : union.minX, y: union.isNull ? 0 : union.minY)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("hologram")
                    .accessibilityLabel(outlines.count == 1 ? "Hologram, 1 dancer" : "Hologram, \(outlines.count) dancers")
                    .accessibilityValue(content.hologram.isAdjusted ? "resized" : "")
                    .accessibilityHint(content.onAdjust == nil ? "" : "Pinch to resize it, drag to move it")
            }
            .frame(width: frame.box.width, height: frame.box.height)
            .clipShape(Rectangle().path(in: picture))
            .opacity(content.recording ? 0.45 : 1)
            .rotationEffect(.degrees(turnDegrees))
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func path(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }

    // MARK: Gestures (in the level picture's own coordinates, so turning and mirroring are already undone)

    private func adjusting(picture: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? content.hologram.scale
                pinchStart = start
                content.onAdjust?(Self.clampScale(start * value.magnification), content.hologram.offset, false)
            }
            .onEnded { value in
                let start = pinchStart ?? content.hologram.scale
                pinchStart = nil
                content.onAdjust?(Self.clampScale(start * value.magnification), content.hologram.offset, true)
            }
    }

    private func moving(picture: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = dragStart ?? content.hologram.offset
                dragStart = start
                content.onAdjust?(content.hologram.scale, Self.offset(start, value.translation, picture), false)
            }
            .onEnded { value in
                let start = dragStart ?? content.hologram.offset
                dragStart = nil
                content.onAdjust?(content.hologram.scale, Self.offset(start, value.translation, picture), true)
            }
    }

    private static func clampScale(_ scale: Double) -> Double { min(max(scale, 0.5), 2) }

    private static func offset(_ start: CGPoint, _ translation: CGSize, _ picture: CGSize) -> CGPoint {
        guard picture.width > 0, picture.height > 0 else { return start }
        return CGPoint(x: min(max(start.x + translation.width / picture.width, -0.5), 0.5),
                       y: min(max(start.y + translation.height / picture.height, -0.5), 0.5))
    }
}
