import SwiftUI
import RepasoCore

/// The Hologram sheet: tap the teacher's dancers on the clip's first frame (yours, and your partner's), then Done.
struct HologramSheet: View {
    let existing: Hologram?
    /// The new hologram, or nil to have none (nothing picked).
    let onDone: (Hologram?) -> Void
    /// Undo your pinch and drag on the camera.
    let onReset: () -> Void
    @State private var picker: HologramPicker
    @State private var showOnCamera: Bool
    @State private var resetAsked = false
    @Environment(\.dismiss) private var dismiss

    init(clip: Clip, teacherURL: URL, existing: Hologram?, onDone: @escaping (Hologram?) -> Void,
         onReset: @escaping () -> Void) {
        self.existing = existing
        self.onDone = onDone
        self.onReset = onReset
        _picker = State(initialValue: HologramPicker(clip: clip, teacherURL: teacherURL, existing: existing))
        _showOnCamera = State(initialValue: existing?.showOnCamera ?? true)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Hologram")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done", action: done)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(minHeight: 44)
            }
            Text("Tap the dancers to place: yours, and your partner's if you practise together.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            picture
                .frame(maxHeight: .infinity)
            Text(picker.hint ?? " ")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.rose)
                .accessibilityHidden(picker.hint == nil)
            Toggle("Show on camera", isOn: $showOnCamera)
                .font(.system(size: 15, weight: .semibold))
                .tint(Theme.accent)
                .disabled(picker.picked.isEmpty)
            if existing?.isAdjusted == true, !resetAsked {
                Button("Reset size and position") {
                    resetAsked = true
                    onReset()
                }
                .font(.system(size: 15, weight: .semibold))
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 20)
        .padding(.bottom, 12)
        .repasoSheet(detents: [.large])
        .task { await picker.load() }
    }

    @ViewBuilder
    private var picture: some View {
        if let frame = picker.frame {
            Image(decorative: frame, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay { people }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { stateCard }
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(0.06))
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay { stateCard }
        }
    }

    /// Every person found, outlined; the picked ones in their hologram colours. Taps go by Vision's map of who is
    /// where, so a tap just beside a dancer still picks them.
    private var people: some View {
        GeometryReader { geo in
            let size = geo.size
            let order = pickedLeftToRight
            ZStack {
                Color.clear.contentShape(Rectangle())
                ForEach(Array(picker.people.enumerated()), id: \.element.id) { index, person in
                    let colour = order.firstIndex(of: person.id).map { HologramStyle.colour(at: $0) }
                    outlinePath(person.outline, in: size)
                        .fill(colour?.opacity(0.15) ?? .clear)
                    outlinePath(person.outline, in: size)
                        .stroke(colour ?? .white.opacity(0.7), lineWidth: colour == nil ? 1.5 : 3)
                        .shadow(color: colour ?? .clear, radius: colour == nil ? 0 : 6)
                    // What VoiceOver and UI tests find: one button per dancer, over their outline.
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: max(person.box.width * size.width, 44), height: max(person.box.height * size.height, 44))
                        .position(x: person.box.midX * size.width, y: person.box.midY * size.height)
                        .accessibilityElement()
                        .accessibilityLabel("Dancer \(index + 1)")
                        .accessibilityAddTraits(picker.picked.contains(person.id) ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { picker.toggle(person) }
                }
            }
            .coordinateSpace(.named("frame"))
            .gesture(SpatialTapGesture(coordinateSpace: .named("frame")).onEnded { value in
                picker.tap(at: CGPoint(x: value.location.x / size.width, y: value.location.y / size.height))
            })
        }
    }

    private func outlinePath(_ outline: [CGPoint], in size: CGSize) -> Path {
        Path { path in
            path.addLines(outline.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
            path.closeSubpath()
        }
    }

    @ViewBuilder
    private var stateCard: some View {
        switch picker.state {
        case .loading:
            VStack(spacing: 10) {
                ProgressView()
                Text("Finding the dancers…")
            }
            .modifier(StateCard())
        case .nobody:
            Text("No one found in the first frame of this clip.").modifier(StateCard())
        case .failed(let message):
            Text(message).modifier(StateCard())
        case .ready:
            EmptyView()
        }
    }

    /// Picked labels in the hologram's colour order (left to right), as `Hologram` sorts its outlines.
    private var pickedLeftToRight: [Int] {
        picker.people.filter { picker.picked.contains($0.id) }.map(\.id)
    }

    private func done() {
        var hologram = picker.makeHologram(keeping: existing)
        hologram?.showOnCamera = showOnCamera
        if resetAsked {
            hologram?.scale = 1
            hologram?.offset = .zero
        }
        onDone(hologram)
        dismiss()
    }
}

private struct StateCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .multilineTextAlignment(.center)
            .padding(18)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(20)
    }
}

/// The hologram's colours: the leftmost dancer cyan, the other rose.
enum HologramStyle {
    static func colour(at index: Int) -> Color { index == 0 ? .cyan : Theme.rose }
}
