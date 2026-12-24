import AVFoundation
import SwiftUI
import RepasoCore

/// Teacher and you, arranged by a `CompareLayout`: side by side (stacked when `axis` is vertical, on the phone),
/// you with the teacher see-through on top, or you alone. Shared by the camera screen, Compare and the TV.
struct DualVideoLayout<Teacher: View, You: View>: View {
    let layout: CompareLayout
    var axis: Axis = .horizontal
    var overlayOpacity: Double = 0.4
    var spacing: CGFloat = 4
    @ViewBuilder let teacher: () -> Teacher
    @ViewBuilder let you: () -> You

    var body: some View {
        switch layout {
        case .sideBySide:
            let stack = axis == .horizontal ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
            stack {
                teacher().frame(maxWidth: .infinity, maxHeight: .infinity)
                you().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .overlay:
            ZStack {
                you()
                teacher().opacity(overlayOpacity).allowsHitTesting(false)
            }
        case .takeOnly:
            you()
        }
    }
}

/// One player in Compare: aspect-fit, optionally mirrored, and readable by UI tests (label is what a tap would do,
/// value is the position in seconds).
struct CompareVideoView: View {
    let player: AVPlayer
    let mirrored: Bool
    let identifier: String
    let playing: Bool
    let seconds: Double

    var body: some View {
        PlayerLayerView(player: player)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            .accessibilityElement()
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(playing ? "Pause" : "Play")
            .accessibilityValue(String(format: "%.3f", seconds))
    }
}

/// A row of choices with a sliding pill, like the speed control.
struct PillPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var identifier: (Value) -> String = { "\($0)" }
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { value in
                let active = value == selection
                Button {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { selection = value }
                } label: {
                    Text(label(value))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(active ? Theme.onAccent : Theme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if active { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "pill", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier(value))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(minHeight: 44)
        .controlGlass(in: Capsule())
    }
}
