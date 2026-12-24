import AVFoundation
import AudioToolbox
import RepasoCore

/// Speaks a `CountdownPlan`: "5, 6, 7, 8" and "Go" aloud, a soft tick on the silent seconds.
@MainActor
final class CountdownSpeaker {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "en-US")

    func say(_ tick: CountdownPlan.Tick) {
        guard let words = tick.says else {
            AudioServicesPlaySystemSound(1104)   // the keyboard click: a soft tick
            return
        }
        synthesizer.stopSpeaking(at: .immediate)   // never let a word run into the next second
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = voice
        utterance.rate = 0.55   // a little faster than the default 0.5, so each word fits its second
        utterance.volume = 1
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
