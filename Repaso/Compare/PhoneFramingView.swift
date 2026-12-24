import AVFoundation
import SwiftUI
import RepasoCore

/// Framing the side-by-side video for phones: an upright preview of the finished video, the class on the left and
/// you on the right, playing on Compare's own players. Pinch a side to zoom it, drag to move it, play to check
/// everyone stays in frame, then make the video.
struct PhoneFramingView: View {
    let model: CompareModel
    @Binding var teacherFraming: SideBySideExport.Framing
    @Binding var takeFraming: SideBySideExport.Framing
    let onMake: () -> Void
    @State private var teacherShape: VideoShape?
    @State private var takeShape: VideoShape?

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("Side by side for phones")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Pinch a side to zoom, drag to move it. Play to check everyone stays in frame.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 20)
            preview
                .frame(maxHeight: .infinity)
            HStack {
                Button {
                    model.togglePlay()
                } label: {
                    Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(minHeight: 44)
                }
                Spacer()
                Button("Reset") {
                    teacherFraming = .auto
                    takeFraming = .auto
                }
                .font(.system(size: 15, weight: .semibold))
                .frame(minHeight: 44)
                .disabled(teacherFraming == .auto && takeFraming == .auto)
            }
            .tint(Theme.textPrimary)
            PrimarySheetButton(title: "Make video", isEnabled: teacherShape != nil && takeShape != nil) {
                model.pause()
                onMake()
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.bottom, 12)
        .task {
            let teacherURL = model.teacherURL
            async let take = VideoShape.load(model.takeURL)
            if let teacherURL { teacherShape = await VideoShape.load(teacherURL) }
            takeShape = await take
        }
    }

    /// The finished 1080×1920 video, scaled to fit.
    private var preview: some View {
        GeometryReader { geo in
            let layout = SideBySideExport.frame(.phone, teacher: .zero, take: .zero)
            let scale = min(geo.size.width / layout.size.width, geo.size.height / layout.size.height)
            HStack(spacing: 0) {
                FramingSide(title: "Class", player: model.teacherPlayer, shape: teacherShape, rect: layout.teacher,
                            scale: scale, mirrored: model.take.mirrorTeacher, framing: $teacherFraming)
                FramingSide(title: "You", player: model.takePlayer, shape: takeShape, rect: layout.take,
                            scale: scale, mirrored: model.take.mirrorTake, framing: $takeFraming)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

/// A video's stored size and turn, for placing it as the export will.
struct VideoShape: Equatable {
    var naturalSize: CGSize
    var transform: CGAffineTransform

    static func load(_ url: URL) async -> VideoShape? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        return VideoShape(naturalSize: size, transform: transform)
    }
}

/// One half of the preview: the video placed, mirrored and cropped exactly as the export will, with pinch and drag.
private struct FramingSide: View {
    let title: String
    let player: AVPlayer
    let shape: VideoShape?
    /// The half, in the finished video's pixels.
    let rect: CGRect
    /// Points per pixel of the finished video.
    let scale: CGFloat
    let mirrored: Bool
    @Binding var framing: SideBySideExport.Framing
    @State private var pinchStart: SideBySideExport.Framing?
    @State private var dragStart: SideBySideExport.Framing?

    var body: some View {
        Color.black
            .frame(width: rect.width * scale, height: rect.height * scale)
            .overlay(alignment: .topLeading) {
                if let shape {
                    let placed = SideBySideExport.placedRect(naturalSize: shape.naturalSize,
                                                             preferredTransform: shape.transform, in: rect,
                                                             mirrored: mirrored, fill: true, framing: framing)
                    PlayerLayerView(player: player)
                        .frame(width: placed.width * scale, height: placed.height * scale)
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                        .offset(x: (placed.minX - rect.minX) * scale, y: (placed.minY - rect.minY) * scale)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
            .overlay(alignment: .top) {
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(zooming.simultaneously(with: moving))
            .accessibilityElement()
            .accessibilityLabel("\(title) framing")
            .accessibilityValue("Size \(Int((framing.zoom * 100).rounded()))%")
            .accessibilityHint("Pinch to zoom, drag to move")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(zoom: framing.zoom * 1.1, offset: framing.offset)
                case .decrement: set(zoom: framing.zoom / 1.1, offset: framing.offset)
                @unknown default: break
                }
            }
    }

    private var zooming: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? framing
                pinchStart = start
                set(zoom: start.zoom * value.magnification, offset: start.offset)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private var moving: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = dragStart ?? framing
                dragStart = start
                set(zoom: framing.zoom,
                    offset: CGPoint(x: start.offset.x + value.translation.width / (rect.width * scale),
                                    y: start.offset.y + value.translation.height / (rect.height * scale)))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func set(zoom: Double, offset: CGPoint) {
        guard let shape else { return }
        framing = SideBySideExport.clamped(.init(zoom: zoom, offset: offset), naturalSize: shape.naturalSize,
                                           preferredTransform: shape.transform, in: rect, fill: true)
    }
}
