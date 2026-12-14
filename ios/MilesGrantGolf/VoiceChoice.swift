import AVFoundation
import SwiftUI

/// The ONE voice every spoken line uses (shot callouts, the tour, Simple mode, warnings). Owner, 2026-12-14: a British
/// male voice only, never switching between male and female. The best installed en-GB male voice (Premium, then
/// Enhanced, then standard; Daniel or Arthur first), else Daniel's built-in voice, which every iPhone has.
/// Asking iOS for its voice list can block for seconds, so the list is read once off the main thread at launch.
@MainActor
enum VoiceChoice {
    static let key = "speechVoiceId"
    private static var best: String?
    private static var lookingUp = false
    /// Built into iOS: British male, used until the lookup finishes (or if nothing better is installed).
    nonisolated static let fallbackId = "com.apple.voice.compact.en-GB.Daniel"

    /// British male names Apple ships, best first.
    nonisolated static let preferred = ["Daniel", "Arthur", "Oliver", "Malcolm", "Jamie"]

    static var voice: AVSpeechSynthesisVoice {
        // A saved choice counts only if it is a British male voice (older builds offered female voices).
        if let id = UserDefaults.standard.string(forKey: key), !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id),
           isBritishMale(v) { return v }
        lookUp()
        if let id = best, !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        if let v = AVSpeechSynthesisVoice(identifier: fallbackId) { return v }
        // Last resort: any en-GB male voice, never a female one.
        return AVSpeechSynthesisVoice.speechVoices().first(where: isBritishMale) ?? AVSpeechSynthesisVoice(language: "en-GB")!
    }

    nonisolated static func isBritishMale(_ v: AVSpeechSynthesisVoice) -> Bool {
        v.language == "en-GB" && v.gender == .male && !v.voiceTraits.contains(.isNoveltyVoice)
    }

    static func lookUp() {
        guard best == nil, !lookingUp else { return }
        lookingUp = true
        Task.detached(priority: .utility) {
            let id = rank(AVSpeechSynthesisVoice.speechVoices()).first?.identifier
            await MainActor.run { best = id ?? ""; lookingUp = false }
        }
    }

    /// British male voices, best first: quality (Premium, Enhanced, standard), then the preferred names.
    nonisolated static func rank(_ all: [AVSpeechSynthesisVoice]) -> [AVSpeechSynthesisVoice] {
        let males = all.filter(isBritishMale)
        func q(_ v: AVSpeechSynthesisVoice) -> Int { v.quality == .premium ? 0 : v.quality == .enhanced ? 1 : 2 }
        func name(_ v: AVSpeechSynthesisVoice) -> Int { preferred.firstIndex { v.name.hasPrefix($0) } ?? preferred.count }
        return males.sorted { (q($0), name($0), $0.name) < (q($1), name($1), $1.name) }
    }

    static func describe(_ v: AVSpeechSynthesisVoice) -> String {
        let place = Locale.current.localizedString(forRegionCode: String(v.language.suffix(2))) ?? v.language
        let quality = v.quality == .premium ? "Premium" : v.quality == .enhanced ? "Enhanced" : "Standard"
        return "\(place) · \(quality)"
    }
}

/// Profile > Voice: the British male voices on this iPhone, with a sample, and how to download a nicer one.
struct VoicePickerView: View {
    @AppStorage(VoiceChoice.key) private var chosen = ""
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var loading = true
    private let sampler = AVSpeechSynthesizer()

    var body: some View {
        List {
            Section {
                row(id: "", title: "Automatic", detail: "The best British male voice on this iPhone")
                if loading { ProgressView() }
                ForEach(voices, id: \.identifier) { v in
                    row(id: v.identifier, title: v.name.replacingOccurrences(of: " (Enhanced)", with: "").replacingOccurrences(of: " (Premium)", with: ""),
                        detail: VoiceChoice.describe(v))
                }
            } footer: {
                Text("Tap the play button to hear a voice, then tap the voice to use it.")
            }
            Section("Get nicer voices") {
                Text("Premium and Enhanced voices sound the most natural. To download one (free): open Settings > Accessibility > Spoken Content > Voices > English, pick Daniel or Arthur (United Kingdom), and choose Premium or Enhanced. Then come back here and pick it.")
                    .font(.callout)
                Button("Open Settings") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            }
        }
        .navigationTitle("Voice")
        .task {
            let found = await Task.detached(priority: .userInitiated) { VoiceChoice.rank(AVSpeechSynthesisVoice.speechVoices()) }.value
            voices = found
            loading = false
        }
        .onDisappear { sampler.stopSpeaking(at: .immediate) }
    }

    private func row(id: String, title: String, detail: String) -> some View {
        HStack {
            Button {
                chosen = id
                play(id)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(.primary)
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if chosen == id { Image(systemName: "checkmark").foregroundStyle(MG.gold) }
                }
                .contentShape(Rectangle())
            }
            .tapSound(.click)
            Button { play(id) } label: { Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(MG.gold) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Play a sample of \(title)")
        }
    }

    private func play(_ id: String) {
        sampler.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: "Shot two, one hundred and forty eight yards. You are seventy four yards from the pin.")
        u.voice = id.isEmpty ? VoiceChoice.voice : AVSpeechSynthesisVoice(identifier: id)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        sampler.speak(u)
    }
}
