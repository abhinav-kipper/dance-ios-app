import SwiftUI
import RepasoCore

/// The whole video as a strip that scrolls under a fixed playhead in the middle, like Photos: scroll to move through
/// the video (momentum included), pinch to zoom, tap a spot to bring it to the playhead. Clip ranges, the recording
/// range and the trim handles ride on the strip.
struct Filmstrip: View {
    let model: CutModel
    let clips: [Clip]
    let onTrimEnd: (Clip, ClosedRange<Double>) -> Void

    private let height: CGFloat = 56
    /// One-time hints under the strip, gone once you've scrolled it / trimmed with it.
    @AppStorage("hint.strip.scrolled") private var hasScrolled = false
    @AppStorage("hint.strip.trimmed") private var hasTrimmed = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                StripView(model: model, clips: clips) {
                    if !hasScrolled { withAnimation(.easeOut(duration: 0.3)) { hasScrolled = true } }
                } onTrimmed: { clip, range in
                    onTrimEnd(clip, range)
                    if !hasTrimmed { withAnimation(.easeOut(duration: 0.3)) { hasTrimmed = true } }
                }
                .frame(height: height)
                Playhead(model: model, height: height + 12)
            }
            .frame(height: height + 12)
            StripTimes(model: model, hint: hint)
        }
    }

    /// The next thing to learn about the strip, if any.
    private var hint: String? {
        if clips.contains(where: { $0.id == model.selectedID }) { return hasTrimmed ? nil : "Drag the handles to trim" }
        return hasScrolled ? nil : "Scroll to move · pinch to zoom"
    }
}

/// The fixed line in the middle. Faint while a handle is dragged: the video shows the handle's frame then.
private struct Playhead: View {
    let model: CutModel
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Theme.textPrimary)
            .frame(width: 3, height: height)
            .shadow(color: .white.opacity(0.6), radius: 4)
            .opacity(model.draftRange == nil ? 1 : 0.25)
            .animation(.easeOut(duration: 0.15), value: model.draftRange == nil)
            .frame(width: 44)
            .contentShape(.accessibility, Rectangle())   // a 44pt target for VoiceOver, though the line is 3pt
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playhead")
            .accessibilityValue("\(TimeFormat.precise(model.time)) of \(TimeFormat.precise(model.duration))")
            .accessibilityHint("Swipe up or down to move one second")
            .accessibilityAdjustableAction { direction in
                model.seek(model.time + (direction == .increment ? 1 : -1))
            }
    }
}

/// The times at the strip's left and right edges, with a hint between them.
private struct StripTimes: View {
    let model: CutModel
    let hint: String?

    var body: some View {
        let half = model.visibleSeconds / 2
        let center = model.trimCenter ?? model.time
        return HStack {
            Text(TimeFormat.range(max(0, center - half)))
            Spacer()
            if let hint {
                Text(hint)
                    .foregroundStyle(Theme.rose)
                    .transition(.opacity)
            }
            Spacer()
            Text(TimeFormat.range(min(model.duration, center + half)))
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.textSecondary)
    }
}
