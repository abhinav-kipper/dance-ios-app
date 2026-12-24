import AVFoundation
import SwiftUI

/// The practice camera's live feed, turned level and (by default) mirrored like a mirror. The phone and the TV each
/// show one; `angle` is the engine's preview angle on the phone and its capture angle on the TV.
///
/// Each view draws the camera's frames itself (`CaptureEngine.liveFeed`) instead of using a capture preview layer: a
/// capture session feeds only one preview layer, so the phone and a mirrored TV would leave one of them black.
struct LiveCameraView: View {
    let engine: CaptureEngine
    let angle: CGFloat
    var mirrored = true
    /// The picked dancers' outlines, drawn on the picture before the mirror so they flip with it.
    var hologram: HologramOverlay.Content?

    var body: some View {
        Group {
            if let feed = engine.liveFeed {
                LiveFeedLayerView(feed: feed, angle: angle)
            } else if let frames = engine.fakeFrames {
                PlayerLayerView(player: frames)
            } else {
                Color.black.overlay {
                    Image(systemName: "video.slash")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Live camera")
        .accessibilityIdentifier("live-camera")
        .overlay {
            if let hologram, hologram.hologram.showOnCamera {
                // The fake camera's movie is shown as it is; live frames are turned by `angle`.
                HologramOverlay(content: hologram, levelAspect: engine.levelAspect,
                                turnDegrees: engine.liveFeed == nil ? 0 : Double(angle - engine.captureAngle))
            }
        }
        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }
}

/// An `AVSampleBufferDisplayLayer` the live feed draws into, aspect-fit and turned by `angle` degrees (clockwise).
private struct LiveFeedLayerView: UIViewRepresentable {
    let feed: LiveFeed
    let angle: CGFloat

    func makeUIView(context: Context) -> FeedView {
        let view = FeedView()
        view.backgroundColor = .black
        view.angle = angle
        view.feed = feed
        feed.add(view.displayLayer)
        return view
    }

    func updateUIView(_ view: FeedView, context: Context) {
        if view.angle != angle {
            view.angle = angle
            view.setNeedsLayout()
        }
    }

    static func dismantleUIView(_ view: FeedView, coordinator: ()) {
        view.feed?.remove(view.displayLayer)
    }

    final class FeedView: UIView {
        let displayLayer = AVSampleBufferDisplayLayer()
        var angle: CGFloat = 0
        weak var feed: LiveFeed?

        override init(frame: CGRect) {
            super.init(frame: frame)
            displayLayer.videoGravity = .resizeAspect
            layer.addSublayer(displayLayer)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Frames arrive as the sensor sees them (landscape); a quarter turn swaps the layer's sides.
            let quarterTurn = Int(angle.rounded()) % 180 != 0
            let size = quarterTurn ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            displayLayer.setAffineTransform(.identity)
            displayLayer.bounds = CGRect(origin: .zero, size: size)
            displayLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            displayLayer.setAffineTransform(CGAffineTransform(rotationAngle: angle * .pi / 180))
            CATransaction.commit()
        }
    }
}
