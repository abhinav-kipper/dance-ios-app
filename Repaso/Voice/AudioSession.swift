import AVFoundation

/// One place that sets the audio session, so the Player and voice listening don't undo each other.
enum AudioSession {
    /// True while voice commands are listening: the session must keep the microphone.
    @MainActor static var listening = false
    /// True while the practice camera is on: it records sound through this same session.
    @MainActor static var capturing = false
    /// Listening or recording: the session needs the microphone.
    @MainActor static var needsMicrophone: Bool { listening || capturing }

    /// Can block, so callers run it off the main thread.
    nonisolated static func apply(listening: Bool) {
        let session = AVAudioSession.sharedInstance()
        if listening {
            // .default mode, not .voiceChat: voiceChat would lower the music's quality and volume.
            let options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowAirPlay, .allowBluetoothA2DP]
            // Changing the category re-routes audio (slow with AirPlay): skip it when it's already set.
            if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != options {
                try? session.setCategory(.playAndRecord, mode: .default, options: options)
            }
        } else if session.category != .playback || session.mode != .moviePlayback {
            try? session.setCategory(.playback, mode: .moviePlayback)
        }
        try? session.setActive(true)
    }
}
