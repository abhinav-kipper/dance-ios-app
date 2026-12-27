import SwiftUI
import SwiftData
import RepasoCore

/// Compare on the phone: the take and the teacher's clip playing together, the layout, mirroring, speed and pace,
/// and the takes of this clip. With a TV mirrored, the phone is the remote and the TV shows the big picture.
struct CompareView: View {
    @Bindable var model: CompareModel
    let onClose: () -> Void
    let onAgain: () -> Void
    let onDelete: (Take) -> Void
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @State private var confirmingDelete = false
    @State private var choosingShare = false
    @State private var sharing: TakeShareSheet.Kind?

    var body: some View {
        VStack(spacing: 10) {
            topBar
            VoiceTestStrip()
            videos
            ScrollView {
                VStack(spacing: 14) {
                    timeline
                    transport
                    layoutControls
                    playbackControls
                    takesSection
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .overlay {
            if let chip = env.voice.chip {
                CommandChipView(chip: chip)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.25), value: env.voice.chip)
        .overlay(alignment: .top) { TVPreviewInset().padding(.top, 64) }
        .confirmationDialog("Delete this take?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { onDelete(model.take) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The recording is removed from your iPhone.")
        }
        .confirmationDialog("Share this take", isPresented: $choosingShare, titleVisibility: .visible) {
            Button("Side by side for phones") { sharing = .forPhones }
                .disabled(model.missingTeacher)
            Button("Side by side, whole videos") { sharing = .wholeVideos }
                .disabled(model.missingTeacher)
            Button("Just my take") { sharing = .takeOnly }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The class is on the left and you on the right, mirrored as set here. For phones fills an upright "
                 + "screen and trims the sides of each video; whole videos keeps everything.")
        }
        .sheet(item: $sharing) { TakeShareSheet(kind: $0, model: model) }
    }

    // MARK: Top

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .controlGlass(in: Circle())
            .accessibilityLabel("Close compare")
            Spacer()
            VStack(spacing: 1) {
                Text("Compare")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(model.clip.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            VoiceMicButton()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: Videos

    private var videos: some View {
        DualVideoLayout(layout: model.layout, axis: env.tvConnected ? .horizontal : .vertical,
                        overlayOpacity: model.overlayOpacity) {
            CompareVideoView(player: model.teacherPlayer, mirrored: model.take.mirrorTeacher, identifier: "teacher",
                             playing: model.teacherPlaying, seconds: model.teacherTime)
                .overlay { if model.missingTeacher { missing("Class video missing") } }
        } you: {
            CompareVideoView(player: model.takePlayer, mirrored: model.take.mirrorTake, identifier: "take",
                             playing: model.takePlaying, seconds: model.takeTime)
                .overlay { if model.missingTake { missing("Take file missing") } }
        }
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .top) { VoiceHint().padding(.top, 8) }
        .contentShape(Rectangle())
        .onTapGesture { model.togglePlay() }
        .padding(.horizontal, 12)
        .frame(height: env.tvConnected ? 200 : 320)
    }

    private func missing(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
    }

    // MARK: Timeline and transport

    private var timeline: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let x = width * model.progress
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(.white).frame(width: x.isFinite ? x : 0)
                }
                .frame(height: model.isScrubbing ? 6 : 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            model.beginScrub()
                            model.scrub(to: value.location.x / width)
                        }
                        .onEnded { value in
                            model.scrub(to: value.location.x / width)
                            model.endScrub()
                        }
                )
            }
            .frame(height: 28)
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue("\(TimeFormat.precise(model.takeTime)) of \(TimeFormat.precise(model.takeLength))")
            .accessibilityAdjustableAction { direction in
                model.beginScrub()
                model.scrub(to: model.progress + (direction == .increment ? 0.05 : -0.05))
                model.endScrub()
            }
            HStack {
                Text(TimeFormat.precise(model.takeTime))
                Spacer()
                Text(TimeFormat.duration(model.takeLength))
            }
            .font(Theme.mono(12))
            .foregroundStyle(Theme.textSecondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 28) {
            transportButton("backward.frame.fill", label: "Previous frame") { model.step(by: -1) }
            Button(action: model.togglePlay) {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 64, height: 64)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.isPlaying ? "Pause both" : "Play both")
            transportButton("forward.frame.fill", label: "Next frame") { model.step(by: 1) }
            transportButton("arrow.counterclockwise", label: "From the top") { model.restart() }
        }
        .disabled(!model.isReady)
    }

    private func transportButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: Layout and mirroring

    private var layoutControls: some View {
        VStack(spacing: 12) {
            PillPicker(options: CompareLayout.allCases, selection: $model.layout,
                       label: { $0.title }, identifier: { "layout-\($0.rawValue)" })
            if model.layout == .overlay {
                HStack(spacing: 10) {
                    Image(systemName: "circle.lefthalf.filled")
                        .foregroundStyle(Theme.textSecondary)
                    Slider(value: $model.overlayOpacity, in: 0.15...0.85)
                        .tint(Theme.accent)
                        .accessibilityLabel("Teacher see-through")
                }
            }
            HStack(spacing: 10) {
                mirrorToggle("Mirror you", isOn: model.take.mirrorTake) { on in
                    setMirrors(take: on, teacher: model.take.mirrorTeacher)
                }
                mirrorToggle("Mirror teacher", isOn: model.take.mirrorTeacher) { on in
                    setMirrors(take: model.take.mirrorTake, teacher: on)
                }
            }
        }
    }

    private func mirrorToggle(_ title: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        Button { set(!isOn) } label: {
            Label(title, systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? Theme.onAccent : Theme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? Theme.accent : .white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func setMirrors(take: Bool, teacher: Bool) {
        env.perform { try env.library(ctx).setTakeMirrors(model.take, take: take, teacher: teacher) }
    }

    // MARK: Speed and pace

    private var playbackControls: some View {
        VStack(spacing: 10) {
            SpeedControl(speed: $model.speed)
            if model.isSlowTake {
                PillPicker(options: [TakeTimeline.Pace.yours, .teacher], selection: $model.pace,
                           label: { $0 == .yours ? "Your pace" : "Teacher's pace" },
                           identifier: { $0 == .yours ? "pace-yours" : "pace-teacher" })
                Text(model.pace == .yours
                     ? "Recorded at \(SpeedControl.label(model.take.recordedSpeed)): the teacher plays slowed to match."
                     : "Your take speeds up to the teacher's real tempo, without its sound.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: Takes

    private var takesSection: some View {
        let takes = model.allTakes
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Takes (\(takes.count))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    model.pause()
                    choosingShare = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Share take")
                .disabled(model.missingTake)
                Button { confirmingDelete = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.rose)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Delete take")
                Button(action: onAgain) {
                    Label("Again", systemImage: "record.circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("Record again")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(takes.enumerated()), id: \.element.id) { index, take in
                        takeChip(take, number: takes.count - index)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .panelGlass(radius: 22)
    }

    private func takeChip(_ take: Take, number: Int) -> some View {
        let selected = take.id == model.take.id
        return Button { model.select(take) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Take \(number)")
                    .font(.system(size: 14, weight: .semibold))
                Text("\(TimeFormat.duration(take.duration)) · \(SpeedControl.label(take.recordedSpeed))")
                    .font(Theme.mono(11))
                    .opacity(0.75)
            }
            .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Theme.accent : .white.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Take \(number), \(TimeFormat.duration(take.duration)), \(SpeedControl.label(take.recordedSpeed))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
