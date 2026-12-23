import SwiftUI

/// The mirrored TV: the open Player's video full screen (a second layer on the same AVPlayer, so slow motion,
/// loops and frame steps match the phone exactly), the command chip, and a caption that fades after 3s.
struct TVPlayerView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var captionVisible = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = env.tvPlayer {
                PlayerLayerView(player: player).ignoresSafeArea()
                if captionVisible && !env.tvCaption.isEmpty {
                    Text(env.tvCaption)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(40)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .transition(.opacity)
                }
            } else {
                VStack(spacing: 12) {
                    Text("Repaso").font(.system(size: 64, weight: .bold)).foregroundStyle(.white)
                    Text("Open a clip on your iPhone").font(.system(size: 28)).foregroundStyle(.white.opacity(0.7))
                }
            }
            if let chip = env.voice.chip {
                CommandChipView(chip: chip, scale: 2.2)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: env.voice.chip)
        .animation(.easeOut(duration: 0.6), value: captionVisible)
        .task(id: env.tvCaption) {
            captionVisible = true
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { captionVisible = false }
        }
    }
}

/// The big glass confirmation shown after a voice command, on the phone and the TV.
struct CommandChipView: View {
    let chip: CommandChip
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 10 * scale) {
            Image(systemName: chip.symbol)
                .font(.system(size: 24 * scale, weight: .bold))
            Text(chip.text)
                .font(.system(size: 24 * scale, weight: .bold))
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24 * scale)
        .padding(.vertical, 14 * scale)
        .glassEffect(.regular.tint(.black.opacity(0.35)), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("voice-chip")
    }
}
