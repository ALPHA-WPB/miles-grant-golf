import Foundation
import AVFoundation
import WatchKit
import MGGKit

/// Speaks callouts (MGGKit wording) through AirPods when they're connected, otherwise the Watch speaker.
/// Follows the iPhone's voice settings and the Watch's mute toggle; with "Mute when wrist down" on, it only speaks
/// while the wrist is raised or right after a tap, so it never talks during someone else's swing.
@MainActor
final class VoiceOut: NSObject {
    private let synth = AVSpeechSynthesizer()
    /// When the golfer last touched the screen or pressed a button.
    var lastInteraction: Date = .distantPast

    func noteInteraction() { lastInteraction = .now }

    var wristRaised: Bool { WKApplication.shared().applicationState == .active }

    func speak(_ text: String, settings: WatchSettings) {
        let justTapped = Date.now.timeIntervalSince(lastInteraction) < 6
        guard settings.shouldSpeak(wristRaised: wristRaised, justTapped: justTapped) else { return }
        let session = AVAudioSession.sharedInstance()
        // While the sound check listens (play-and-record) the session already plays out: switching category would
        // stop the microphone mid-round, so only set up playback when nothing else owns the session.
        if session.category != .playAndRecord {
            // Voice prompts duck other audio; the system sends them to connected AirPods, else the speaker.
            try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .mixWithOthers])
            try? session.setActive(true)
        }
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }
        let u = AVSpeechUtterance(string: text)
        u.volume = Float(max(0.1, min(1, settings.voiceVolume)))
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.05
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}
