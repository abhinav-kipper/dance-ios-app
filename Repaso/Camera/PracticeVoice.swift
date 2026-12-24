import RepasoCore

/// Voice commands on the camera screen and in Compare. Each returns its chip and how to undo it, or nil when the
/// command doesn't apply here.
typealias VoiceResult = (chip: CommandChip, undo: () -> Void)

extension CameraPracticeModel {
    func runVoice(_ command: VoiceCommand) -> VoiceResult? {
        switch command {
        case .record:
            guard !isBusy else { return nil }
            if let recordBlocker {   // say why, rather than seem not to hear
                return (CommandChip(symbol: "exclamationmark.circle", text: recordBlocker), {})
            }
            record()
            return (CommandChip(symbol: "record.circle", text: "Get ready"), { [weak self] in self?.stop() })
        case .pause:
            guard isBusy else { return nil }
            let wasRecording = isRecording
            stop()
            return (CommandChip(symbol: "stop.fill", text: wasRecording ? "Stopped" : "Cancelled"), {})
        case .compare:
            guard !isBusy, takeCount > 0 else { return nil }
            openCompare()
            return (CommandChip(symbol: "rectangle.split.2x1", text: "Compare"), { [weak self] in self?.closeCompare() })
        case .slower, .faster, .speed:
            guard !isBusy else { return nil }   // the teacher's speed is set before a take
            return Self.speedChange(command, current: speed) { [weak self] in self?.speed = $0 }
        default:
            return nil
        }
    }

    /// "slower" / "faster" / "0.5x": the speed it moves to, as a chip that can be undone.
    static func speedChange(_ command: VoiceCommand, current: Double, set: @escaping (Double) -> Void) -> VoiceResult? {
        let speeds = SpeedControl.speeds
        let i = speeds.firstIndex(where: { abs($0 - current) < 0.01 }) ?? speeds.count - 1
        let target: Double
        switch command {
        case .slower: target = speeds[max(0, i - 1)]
        case .faster: target = speeds[min(speeds.count - 1, i + 1)]
        case .speed(let value): target = value
        default: return nil
        }
        guard abs(target - current) > 0.01 else {
            return (CommandChip(symbol: "speedometer", text: "Already \(SpeedControl.label(target))"), {})
        }
        set(target)
        return (CommandChip(symbol: target < current ? "tortoise.fill" : "hare.fill", text: SpeedControl.label(target)),
                { set(current) })
    }
}

extension CompareModel {
    /// The Player's commands, driving both videos, plus layouts and "record".
    func runVoice(_ command: VoiceCommand) -> VoiceResult? {
        let wasHolding = holdDirection != 0
        if command != .frameByFrame { endHold() }
        switch command {
        case .pause:
            pause()
            return (CommandChip(symbol: "pause.fill", text: "Paused"), { [weak self] in self?.play() })
        case .play:
            play()
            return (CommandChip(symbol: "play.fill", text: "Play"), { [weak self] in self?.pause() })
        case .again:
            restart()
            return (CommandChip(symbol: "arrow.counterclockwise", text: "From the top"), {})
        case .nextFrame, .previousFrame:
            let count = command == .nextFrame ? 1 : -1
            step(by: count)
            return (CommandChip(symbol: count > 0 ? "forward.frame.fill" : "backward.frame.fill",
                                text: count > 0 ? "Next frame" : "Previous frame"), { [weak self] in self?.step(by: -count) })
        case .frameByFrame:
            beginHold(1)
            return (CommandChip(symbol: "forward.frame", text: "Frame by frame"), { [weak self] in self?.endHold() })
        case .reverse:
            if wasHolding {
                beginHold(-1)
                return (CommandChip(symbol: "backward.frame", text: "Reverse frame by frame"), { [weak self] in self?.endHold() })
            }
            guard reverse() else { return (CommandChip(symbol: "exclamationmark.circle", text: "Can't reverse this video"), {}) }
            return (CommandChip(symbol: "backward.fill", text: "Reverse \(SpeedControl.label(speed))"), { [weak self] in self?.play() })
        case .seek(let seconds):
            seek(by: seconds)
            return (CommandChip(symbol: seconds < 0 ? "gobackward" : "goforward", text: "\(Int(abs(seconds)))s"),
                    { [weak self] in self?.seek(by: -seconds) })
        case .slower, .faster, .speed:
            return CameraPracticeModel.speedChange(command, current: speed) { [weak self] in self?.speed = $0 }
        case .layout(let new):
            let before = layout
            layout = new
            return (CommandChip(symbol: new == .overlay ? "square.on.square" : "rectangle.split.2x1", text: new.title),
                    { [weak self] in self?.layout = before })
        case .record:
            guard let onAgain else { return nil }
            onAgain()
            return (CommandChip(symbol: "record.circle", text: "Again"), {})
        case .compare, .micOff, .micOn, .undo:
            return nil
        }
    }
}
