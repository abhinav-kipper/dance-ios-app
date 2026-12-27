import SwiftUI

/// Top-bar mic: grey when off, green with a pulsing ring while listening, slashed when voice isn't allowed.
struct VoiceMicButton: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showHelp = false

    var body: some View {
        let voice = env.voice
        Button {
            if case .unavailable = voice.state { showHelp = true; return }
            Task { await voice.toggle() }
        } label: {
            let active = voice.isListening && !voice.isAsleep
            Image(systemName: voice.isAsleep ? "mic.slash.fill" : icon(voice.state))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(active ? Theme.onAccent : Theme.textPrimary)
                .frame(width: 44, height: 44)
                .background(active ? Theme.accent : (voice.isAsleep ? Theme.rose.opacity(0.55) : Theme.overVideoTint),
                            in: Circle())
                .overlay {
                    if active && !reduceMotion {
                        Circle().stroke(Theme.accent, lineWidth: 2)
                            .phaseAnimator([1.0, 1.35]) { ring, scale in
                                ring.scaleEffect(scale).opacity(2 - scale * 1.4)
                            } animation: { _ in .easeOut(duration: 1.1) }
                    }
                }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(voice.isListening ? "Stop voice commands" : "Start voice commands")
        .alert("Voice commands are off", isPresented: $showHelp) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Try again") { Task { await voice.start() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            if case .unavailable(let message) = voice.state { Text(message) }
        }
    }

    private func icon(_ state: VoiceController.State) -> String {
        switch state {
        case .listening, .starting: "mic.fill"
        case .unavailable: "mic.slash"
        case .off: "mic"
        }
    }
}

/// While listening: what you can say, until you've said something, and that the mic is off after "mic off". The green
/// mic button and the chip after each command say the rest.
struct VoiceHint: View {
    @Environment(AppEnvironment.self) private var env
    /// Off where the screen says what to say itself (the camera: "say “record”").
    var suggests = true

    private var text: String? {
        guard env.voice.isListening, !VoiceController.isTesting else { return nil }   // the test panel says it
        if env.voice.isAsleep { return "Mic off · say “mic on”" }
        return suggests && env.voice.showsHint ? "Say “stop”, “back” or “slower”" : nil
    }

    var body: some View {
        ZStack {
            if let text {
                Text(text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .glassEffect(.regular.tint(Theme.overVideoTint), in: Capsule())
                    .accessibilityIdentifier("voice-hint")
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: text)
        .allowsHitTesting(false)
    }
}

/// Under the top bar while listening, in tests only: the panel of a voice test (`-voiceTest`), and the box UI tests
/// type speech into (`-fakeVoice`).
struct VoiceTestStrip: View {
    @Environment(AppEnvironment.self) private var env
    @State private var fakeText = ""

    var body: some View {
        if env.voice.state != .off, VoiceController.isTesting || env.voice.fake {
            VStack(alignment: .leading, spacing: 8) {
                if VoiceController.isTesting { VoiceTestPanel() }
                if env.voice.fake {
                    TextField("Say…", text: $fakeText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("fake-voice")
                        .onSubmit { env.voice.fakeSay(fakeText); fakeText = "" }
                }
            }
            .padding(12)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12)
        }
    }
}

/// What was heard, the last command and its latency, counters, test switches, a Wrong button (undo + count a false
/// trigger) and the log to share.
private struct VoiceTestPanel: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        @Bindable var voice = env.voice
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(voice.isAsleep ? Theme.rose : voice.isListening ? Theme.accent : Theme.textSecondary)
                    .frame(width: 8, height: 8)
                Text(voice.isAsleep ? "Mic off: say “mic on” to use commands again"
                     : voice.transcript.isEmpty ? "Listening… say “stop”, “back”, “slower”"
                     : "“\(String(voice.transcript.suffix(48)))”")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .accessibilityIdentifier("voice-transcript")
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let command = voice.lastCommand {
                    Text(command.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("voice-last-command")
                }
                if let ms = voice.lastLatencyMs {
                    Text("\(ms) ms").font(Theme.mono(12)).foregroundStyle(Theme.textSecondary)
                }
                Text("\(voice.commandCount) cmd · \(voice.falseCount) wrong")
                    .font(Theme.mono(12)).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
                Button("Wrong") { voice.markFalseTrigger() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.rose)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHint("Undoes the last voice command and counts it as a mistake")
            }
            HStack(spacing: 14) {
                Toggle("Wake word", isOn: $voice.wakeWord).toggleStyle(.button)
                Toggle("Echo cancel", isOn: $voice.echoCancellation).toggleStyle(.button)
                    .disabled(voice.isListening)   // applies when listening starts
                Spacer(minLength: 0)
                if let log = VoiceTestLog.allLogs.first {
                    ShareLink(item: log) { Image(systemName: "square.and.arrow.up") }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Share voice test log")
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .tint(Theme.accent)
        }
    }
}
