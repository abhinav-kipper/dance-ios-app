import SwiftUI
import SwiftData
import RepasoCore

/// The cutter: play a recording and trim its clips on the filmstrip. In the import guide it also marks new clips
/// (Mark start → Mark end hands the range to `onClipMarked`, which names it).
struct CutView: View {
    let recording: Recording
    /// Trim…: this clip starts selected, with the strip at it.
    var focusClipID: UUID?
    /// Set by the import guide: Mark start / Mark end are offered and each marked range goes here.
    var onClipMarked: ((ClosedRange<Double>) -> Void)?
    /// Set by the import guide: Done hands over instead of closing.
    var onDone: (() -> Void)?
    @Environment(\.modelContext) private var ctx
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: CutModel?
    @State private var markCount = 0
    /// Set by the "Name" button on the clip-added toast: the tray starts renaming that clip.
    @State private var renameRequest: UUID?
    /// Swipe down on the video to close Cut, like closing a photo.
    @State private var closeDrag: CGFloat = 0
    /// The Mark button explains itself ("where the move begins") until the first clip is cut.
    @AppStorage("hint.cut.marked") private var hasMarked = false

    private var clips: [Clip] {
        FolderContents.sortClips(recording.clips, by: .dateAdded)
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let model {
                content(model)
            }
        }
        .onAppear {
            if model == nil {
                let made = CutModel(recording: recording, videos: env.videos)
                if let focusClipID, let clip = recording.clips.first(where: { $0.id == focusClipID }) {
                    made.selectedID = clip.id
                    made.visibleSeconds = CutStrip.visible(fitting: clip.length, duration: recording.duration)
                    made.seek(clip.start)
                } else if let resumePoint {
                    made.seek(resumePoint)
                }
                model = made
            }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onChange(of: recording.clips.count) { old, new in
            if new > old, let resumePoint { model?.seek(resumePoint) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model?.tearDown()
        }
        .toastHost(env)
    }

    /// In the import guide, where the last clip ended: the next move comes after it. Nil before the first clip, or when
    /// there's no room left for another.
    private var resumePoint: Double? {
        guard onClipMarked != nil,
              let end = recording.clips.filter({ !$0.coversWholeRecording }).max(by: { $0.sortIndex < $1.sortIndex })?.end,
              end < recording.duration - ClipRange.minLength else { return nil }
        return end
    }

    /// Done (or a pull down) leaves the cutter.
    private func finish(_ model: CutModel) {
        model.session.cancelMark()
        if let onDone { onDone() } else { dismiss() }
    }

    /// The clip being trimmed, or the video's date in the guide.
    private var title: String {
        if let focusClipID, let clip = recording.clips.first(where: { $0.id == focusClipID }) { return clip.name }
        return ImportCoordinator.title(recordedAt: recording.recordedAt)
    }

    private func content(_ model: CutModel) -> some View {
        // The video takes every point the controls don't need.
        VStack(spacing: 12) {
            video(model)
                .frame(maxHeight: .infinity)
            TimeReadout(model: model)
            HStack(alignment: .top, spacing: 10) {
                playButton(model)
                    .padding(.top, 10)   // centred on the strip, above its hint line
                Filmstrip(model: model, clips: clips) { clip, range in
                    env.perform { try env.library(ctx).updateRange(clip, start: range.lowerBound, end: range.upperBound) }
                }
            }
            .padding(.horizontal, Theme.gutter)
            if onClipMarked != nil {
                markButton(model)
                    .padding(.horizontal, Theme.gutter)
            }
            ClipTray(model: model, clips: clips, renameRequest: $renameRequest) { clip, name in
                env.perform { try env.library(ctx).updateInfo(clip, name: name, note: clip.note ?? "") }
            }
            .padding(.bottom, 4)
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: Video

    private func video(_ model: CutModel) -> some View {
        ZStack(alignment: .top) {
            if model.missingFile {
                Color.black.overlay(
                    Text("Video file missing").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.rose))
            } else {
                PlayerLayerView(player: model.player)
                    .contentShape(Rectangle())
                    .onTapGesture { model.togglePlay() }
                    .gesture(closeGesture(model), including: onDone == nil ? .all : .none)   // the guide closes with its own bar
                    .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                    .accessibilityAddTraits(.isButton)
            }
            (model.session.isRecording ? Theme.rose : Theme.accent)
                .keyframeAnimator(initialValue: 0.0, trigger: markCount) { view, opacity in
                    view.opacity(opacity)
                } keyframes: { _ in
                    MoveKeyframe(0.35)   // instant jump; a zero-length segment gives the next spring a NaN velocity
                    LinearKeyframe(0, duration: 0.5)
                }
                .allowsHitTesting(false)
            if onDone == nil { topBar(model) }   // in the import guide, the guide's own bar sits here
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 34, bottomTrailingRadius: 34, style: .continuous))
        .offset(y: closeDrag)
        .scaleEffect(1 - min(closeDrag, 300) / 1500, anchor: .top)
    }

    private func topBar(_ model: CutModel) -> some View {
        HStack {
            Button {
                finish(model)
            } label: {
                Text("Done")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
            }
            .controlGlass(in: Capsule(), tint: Theme.overVideoTint)
            Spacer()
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .glassEffect(.regular.tint(Theme.overVideoTint), in: Capsule())
            Spacer()
            Color.clear.frame(width: 70, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 58)
    }

    /// Pull the video down to close; a short pull springs back.
    private func closeGesture(_ model: CutModel) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let dy = value.translation.height
                guard dy > 0, dy > abs(value.translation.width) else { return }
                closeDrag = dy * 0.6
            }
            .onEnded { value in
                if value.translation.height > 110 || value.predictedEndTranslation.height > 260 {
                    withAnimation(Theme.motion(reduceMotion)) { closeDrag = 0 }
                    finish(model)
                } else {
                    withAnimation(Theme.motion(reduceMotion)) { closeDrag = 0 }
                }
            }
    }

    // MARK: Controls

    /// Play / pause at the start of the strip it drives.
    private func playButton(_ model: CutModel) -> some View {
        Button { model.togglePlay() } label: {
            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48)
        }
        .controlGlass(in: Circle())
        .disabled(model.missingFile)
        .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
    }

    private func markButton(_ model: CutModel) -> some View {
        let recording = model.session.isRecording
        return Button { mark(model) } label: {
            HStack(spacing: 10) {
                if recording {
                    Circle()
                        .fill(Theme.onAccent)
                        .frame(width: 10, height: 10)
                        .phaseAnimator([1.0, 0.35]) { view, phase in
                            view.opacity(reduceMotion ? 1 : phase)
                        } animation: { _ in .easeInOut(duration: 0.6) }
                }
                VStack(spacing: 1) {
                    HStack(spacing: 10) {
                        Text(recording ? "Mark end" : "Mark start")
                        if recording, let length = model.session.liveLength(at: model.time) {
                            Text(TimeFormat.length(length))
                                .font(Theme.mono(16, weight: .semibold))
                                .monospacedDigit()
                        }
                    }
                    if !hasMarked {
                        Text(recording ? "where the move ends" : "where the move begins")
                            .font(.system(size: 12, weight: .semibold))
                            .opacity(0.7)
                            .transition(.opacity)
                    }
                }
            }
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(recording ? Theme.rose : Theme.accent, in: Capsule())
            .animation(.easeInOut(duration: 0.35), value: recording)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(markLabel(model))
        .accessibilityHint(recording ? "Marks where the move ends" : "Marks where the move begins")
        .sensoryFeedback(.impact(weight: .medium), trigger: markCount)
    }

    /// "Mark start", or "Mark end, 2.4 seconds" while recording.
    private func markLabel(_ model: CutModel) -> String {
        guard model.session.isRecording else { return "Mark start" }
        return model.session.liveLength(at: model.time).map { "Mark end, \(TimeFormat.length($0))" } ?? "Mark end"
    }

    private func mark(_ model: CutModel) {
        markCount += 1
        guard let range = model.session.mark(at: model.time) else {
            model.play()
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { hasMarked = true }
        model.pause()
        model.seek(range.lowerBound)
        onClipMarked?(range)
    }
}

/// Where the playhead is, centred over the strip like a video editor's timecode. Its own view, so the time ticking
/// redraws only this and not the whole cutter.
private struct TimeReadout: View {
    let model: CutModel

    var body: some View {
        HStack(spacing: 6) {
            Text(TimeFormat.precise(model.time))
                .foregroundStyle(Theme.textPrimary)
            Text("/")
                .foregroundStyle(Theme.textSecondary.opacity(0.6))
            Text(TimeFormat.precise(model.duration))
                .foregroundStyle(Theme.textSecondary)
        }
        .font(Theme.mono(13, weight: .semibold))
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TimeFormat.precise(model.time)) of \(TimeFormat.precise(model.duration))")
        .accessibilityAddTraits([.isStaticText, .updatesFrequently])
    }
}
