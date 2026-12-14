import Foundation
import AVFoundation
import WatchKit
import MGGKit
import os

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
        u.voice = WatchVoice.voice
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}

/// The ONE voice every spoken line on the Watch uses (owner, 2026-12-14): a British male, never switching between male
/// and female. Same rule as the iPhone's VoiceChoice (MGGKit VoicePick): the best en-GB male voice installed on the
/// watch. Reading the voice list can be slow, so it is read once, off the main thread, when the app starts; the
/// choice is kept so the next launch speaks with it from the first word.
@MainActor
enum WatchVoice {
    static let key = "watchVoiceId"
    static let tierKey = "watchVoiceTier"
    private static let log = Logger(subsystem: "golf.milesgrant.app.watchkitapp", category: "voice")
    private static var cached: AVSpeechSynthesisVoice?
    /// British male, built into watchOS; used until the lookup finishes if nothing was kept yet.
    static let fallbackId = "com.apple.voice.compact.en-GB.Daniel"

    static var voice: AVSpeechSynthesisVoice? {
        if let cached { return cached }
        if let id = UserDefaults.standard.string(forKey: key), let v = AVSpeechSynthesisVoice(identifier: id) {
            cached = v; return v
        }
        return AVSpeechSynthesisVoice(identifier: fallbackId)
    }

    /// How good the kept voice is ("britishMale" is what was asked for); shown in the iPhone's Watch settings later.
    static var tier: String? { UserDefaults.standard.string(forKey: tierKey) }

    /// Read the installed voices and keep the best one.
    static func lookUp() {
        Task.detached(priority: .utility) {
            let all = AVSpeechSynthesisVoice.speechVoices().map(candidate)
            let choice = VoicePick.choose(all)
            await MainActor.run { apply(choice) }
        }
    }

    private static func apply(_ choice: VoicePick.Choice?) {
        guard let choice, let v = AVSpeechSynthesisVoice(identifier: choice.id) else {
            log.error("No English voice installed on this watch; the system default voice speaks")
            return
        }
        cached = v
        UserDefaults.standard.set(choice.id, forKey: key)
        UserDefaults.standard.set(choice.tier.rawValue, forKey: tierKey)
        if choice.tier == .britishMale {
            log.info("Voice: \(choice.name, privacy: .public)")
        } else {
            log.error("No British male voice on this watch; using \(choice.name, privacy: .public) (\(choice.tier.rawValue, privacy: .public))")
        }
    }

    nonisolated private static func candidate(_ v: AVSpeechSynthesisVoice) -> VoicePick.Candidate {
        VoicePick.Candidate(
            id: v.identifier, name: v.name, language: v.language,
            gender: v.gender == .male ? .male : v.gender == .female ? .female : .unspecified,
            quality: v.quality == .premium ? .premium : v.quality == .enhanced ? .enhanced : .standard,
            novelty: v.voiceTraits.contains(.isNoveltyVoice))
    }
}
