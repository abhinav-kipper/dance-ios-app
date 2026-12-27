import SwiftUI
import SwiftData
import RepasoCore

/// Practice with camera, on the phone: a remote for the TV (teacher | live camera) with a small preview of the
/// same, the countdown length and speed, Record, the front/back switch and the takes.
struct CameraPracticeView: View {
    let clip: Clip
    @Environment(AppEnvironment.self) private var env
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var model: CameraPracticeModel?

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let model {
                CameraPracticeContent(model: model) {
                    model.close()
                    dismiss()
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            guard model == nil else { return }
            let model = CameraPracticeModel(clip: clip, env: env, context: ctx)
            self.model = model
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model?.close()
        }
    }
}

private struct CameraPracticeContent: View {
    @Bindable var model: CameraPracticeModel
    let close: () -> Void
    @Environment(AppEnvironment.self) private var env
    @State private var pickingHologram = false

    var body: some View {
        VStack(spacing: 10) {
            topBar
            VoiceTestStrip()
            videos
            status
            controls
        }
        .overlay {
            if let chip = env.voice.chip {
                CommandChipView(chip: chip)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.25), value: env.voice.chip)
        .overlay(alignment: .top) { TVPreviewInset().padding(.top, 64) }
        .sheet(isPresented: $pickingHologram) {
            if let url = model.teacherURL {
                HologramSheet(clip: model.clip, teacherURL: url, existing: model.hologram,
                              onDone: { model.saveHologram($0) }, onReset: { model.resetHologramAdjustment() })
            }
        }
        .fullScreenCover(item: Binding(get: { model.compare }, set: { if $0 == nil { model.closeCompare() } })) { compare in
            CompareView(model: compare, onClose: { model.closeCompare() }, onAgain: { model.closeCompare(thenRecord: true) },
                        onDelete: { model.delete($0) })
        }
    }

    // MARK: Top

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .controlGlass(in: Circle())
            .accessibilityLabel("Close camera")
            Spacer()
            VStack(spacing: 1) {
                Text("Practice with camera")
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
        DualVideoLayout(layout: .sideBySide, axis: .vertical) {
            PlayerLayerView(player: model.teacherPlayer)
                .scaleEffect(x: model.mirror ? -1 : 1, y: 1)
                .accessibilityElement()
                .accessibilityLabel("Teacher's clip")
        } you: {
            LiveCameraView(engine: model.engine, angle: model.engine.previewAngle, mirrored: model.mirror,
                           hologram: model.hologram.map {
                               HologramOverlay.Content(hologram: $0, recording: model.isRecording) { scale, offset, ended in
                                   model.adjustHologram(scale: scale, offset: offset, ended: ended)
                               }
                           })
                .overlay(alignment: .topTrailing) { recChip(scale: 1).padding(8) }
                .overlay(alignment: .topLeading) { hologramButton.padding(8) }
        }
        .overlay(alignment: .top) { VoiceHint(suggests: false).padding(.top, 8) }
        .overlay { countdown(size: 120) }
        .overlay {
            if case .failed(let message) = model.phase { failureCard(message) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
    }

    // MARK: Hologram

    private var hologramShown: Bool { model.hologram?.showOnCamera == true }

    private var hologramButton: some View {
        Button { pickingHologram = true } label: {
            Image(systemName: "figure.2")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(hologramShown ? Theme.onAccent : .white)
                .frame(width: 40, height: 40)
                .background(hologramShown ? Theme.accent : .black.opacity(0.45), in: Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(model.isBusy || model.teacherURL == nil)
        .accessibilityLabel("Hologram")
        .accessibilityHint("Pick the teacher's dancers to stand in on the camera")
        .accessibilityAddTraits(hologramShown ? .isSelected : [])
    }

    @ViewBuilder
    private func countdown(size: CGFloat) -> some View {
        if let text = model.countdownText {
            Text(text)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(text == "Go" ? Theme.accent : .white)
                .shadow(color: .black.opacity(0.6), radius: 12)
                .contentTransition(.numericText(countsDown: true))
                .animation(.easeOut(duration: 0.2), value: text)
                .accessibilityIdentifier("countdown")
                .accessibilityLabel(text)
        }
    }

    @ViewBuilder
    private func recChip(scale: CGFloat) -> some View {
        if case .recording(let elapsed) = model.phase {
            Text("● REC \(TimeFormat.duration(elapsed))")
                .font(Theme.mono(14 * scale, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10 * scale)
                .padding(.vertical, 5 * scale)
                .background(Color.red.opacity(0.85), in: Capsule())
                .accessibilityIdentifier("rec")
        }
    }

    private func failureCard(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash")
                .font(.system(size: 28))
                .foregroundStyle(Theme.rose)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                if model.needsSettings {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Try again") { model.retry() }
                    .buttonStyle(.bordered)
            }
            .frame(minHeight: 44)
        }
        .padding(22)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(20)
    }

    // MARK: Status

    private var status: some View {
        VStack(spacing: 4) {
            Text(statusText)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("camera-status")
            if model.teacherFailure != nil {
                Button("Try again") { model.retry() }
                    .font(.system(size: 14, weight: .semibold))
                    .frame(minHeight: 44)
            }
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.rose)
            } else if model.airPlayVideoActive {
                Text("Your TV is playing the Player through AirPlay. For the split view, turn on Screen Mirroring in Control Center.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            } else if !env.tvConnected {
                Text("Mirror your screen to a TV for the big split view.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
    }

    private var statusText: String {
        if model.teacherMissing { return "Video file missing" }
        switch model.phase {
        case .starting: return "Starting the camera…"
        case .ready: return model.recordBlocker.map { "\($0)…" } ?? "Get in place · say “record” or tap Record"
        case .counting: return "Get in place…"
        case .recording: return "Dance! · say “stop” or tap Stop"
        case .saving: return "Saving the take…"
        case .failed: return "Camera off"
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Text("Countdown")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                PillPicker(options: CountdownPlan.choices, selection: $model.countdownSeconds,
                           label: { "\($0) s" }, identifier: { "countdown-\($0)" })
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Countdown length")
            }
            .disabled(model.isBusy)
            SpeedControl(speed: $model.speed)
                .disabled(model.isBusy)   // the take keeps the speed it started at
            ZStack {
                HStack(spacing: 10) {
                    Button(action: model.switchCamera) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(model.isBusy)
                    .accessibilityLabel(model.engine.position == .back ? "Use front camera" : "Use back camera")
                    Button { model.mirror.toggle() } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(model.mirror ? Theme.onAccent : Theme.textPrimary)
                            .frame(width: 52, height: 52)
                            .background(model.mirror ? Theme.accent : .white.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel("Mirror")
                    .accessibilityHint("Flips the teacher and you together")
                    .accessibilityAddTraits(model.mirror ? .isSelected : [])
                    Spacer()
                    Button { model.openCompare() } label: {
                        Text("Takes (\(model.takeCount))")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(.white.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(model.takeCount == 0 || model.isBusy)
                }
                recordButton   // centred, whatever the sides hold
            }
            .disabled(model.phase == .saving)
        }
        .disabled(model.teacherMissing)
        .padding(16)
        .panelGlass(radius: Theme.Radius.panel)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var recordButton: some View {
        let busy = model.isBusy
        return Button {
            busy ? model.stop() : model.record()
        } label: {
            ZStack {
                Circle().strokeBorder(.white, lineWidth: 4).frame(width: 80, height: 80)
                RoundedRectangle(cornerRadius: busy ? 8 : 32, style: .continuous)
                    .fill(Color.red)
                    .frame(width: busy ? 32 : 64, height: busy ? 32 : 64)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: busy)
            .frame(width: 84, height: 84)
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .opacity(busy || model.canRecord ? 1 : 0.45)   // still tappable: it says what it's waiting for
        .accessibilityLabel(busy ? "Stop" : "Record")
        .accessibilityHint(busy ? "" : model.recordBlocker ?? "")
        .sensoryFeedback(.impact(weight: .medium), trigger: busy)
    }
}
