import AVFoundation

/// One place that sets the audio session, so the Player and voice listening don't undo each other.
enum AudioSession {
    /// True while voice commands are listening: the session must keep the microphone.
    @MainActor static var listening = false

    /// Can block, so callers run it off the main thread.
    nonisolated static func apply(listening: Bool) {
        let session = AVAudioSession.sharedInstance()
        if listening {
            // .default mode, not .voiceChat: voiceChat would lower the music's quality and volume.
            try? session.setCategory(.playAndRecord, mode: .default,
                                     options: [.defaultToSpeaker, .allowAirPlay, .allowBluetoothA2DP])
        } else {
            try? session.setCategory(.playback, mode: .moviePlayback)
        }
        try? session.setActive(true)
    }
}
