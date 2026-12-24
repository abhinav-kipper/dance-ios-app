import SwiftUI
import RepasoCore

/// The mirrored TV, laid out for whatever the phone is doing: the Player's video, camera practice or Compare.
struct TVRouterView: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        switch env.tvMode {
        case .player: TVPlayerView()
        case .camera(let model): TVCameraView(model: model)
        case .compare(let model): TVCompareView(model: model)
        }
    }
}

/// Camera practice on the TV: the teacher's clip and you, side by side and big, with the countdown and REC.
struct TVCameraView: View {
    let model: CameraPracticeModel
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DualVideoLayout(layout: .sideBySide, spacing: 8) {
                PlayerLayerView(player: model.teacherPlayer)
                    .scaleEffect(x: model.mirror ? -1 : 1, y: 1)
                    .overlay(alignment: .topLeading) { TVTag(text: "Teacher") }
            } you: {
                LiveCameraView(engine: model.engine, angle: model.engine.captureAngle, mirrored: model.mirror,
                               hologram: model.hologram.map { HologramOverlay.Content(hologram: $0, recording: model.isRecording) })
                    .overlay(alignment: .topLeading) { TVTag(text: "You") }
                    .overlay(alignment: .topTrailing) {
                        if case .recording(let elapsed) = model.phase {
                            Text("● REC \(TimeFormat.duration(elapsed))")
                                .font(Theme.mono(30, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(Color.red.opacity(0.85), in: Capsule())
                                .padding(28)
                        }
                    }
            }
            .padding(24)
            if let text = model.countdownText {
                Text(text)
                    .font(.system(size: 260, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(text == "Go" ? Theme.accent : .white)
                    .shadow(color: .black.opacity(0.6), radius: 24)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.2), value: text)
            } else if model.phase == .ready {
                Text("Get in place · say “record”")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 14)
                    .background(.black.opacity(0.45), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(48)
            }
            TVChip()
        }
    }
}

/// Compare on the TV: the same layout as the phone, full screen.
struct TVCompareView: View {
    let model: CompareModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            DualVideoLayout(layout: model.layout, overlayOpacity: model.overlayOpacity, spacing: 8) {
                PlayerLayerView(player: model.teacherPlayer)
                    .scaleEffect(x: model.take.mirrorTeacher ? -1 : 1, y: 1)
                    .overlay(alignment: .topLeading) { TVTag(text: "Teacher") }
            } you: {
                PlayerLayerView(player: model.takePlayer)
                    .scaleEffect(x: model.take.mirrorTake ? -1 : 1, y: 1)
                    .overlay(alignment: .topLeading) { TVTag(text: "You") }
            }
            .padding(24)
            if model.isSlowTake {
                Text(model.pace == .yours ? "Your pace" : "Teacher's pace")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.45), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(48)
            }
            TVChip()
        }
    }
}

private struct TVTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.black.opacity(0.45), in: Capsule())
            .padding(20)
    }
}

/// The voice command chip, TV-sized.
private struct TVChip: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        ZStack {
            if let chip = env.voice.chip {
                CommandChipView(chip: chip, scale: 2.2)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: env.voice.chip)
    }
}
