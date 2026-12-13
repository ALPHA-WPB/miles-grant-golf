import AVFoundation
import SwiftUI

/// The voice every spoken line uses (shot callouts, the tour). Owner, 2026-12-13: a natural female voice, ideally
/// slightly British, not the robotic default. Picks the person's choice from Profile > Voice; otherwise the best
/// installed English female voice, British first, Premium before Enhanced before standard.
/// Asking iOS for its voice list can block for seconds, so the list is read once off the main thread.
@MainActor
enum VoiceChoice {
    static let key = "speechVoiceId"
    private static var best: String?
    private static var lookingUp = false

    /// Names Apple ships as natural female English voices, best first (British, then Irish/Australian, then US).
    nonisolated static let preferred = ["Serena", "Kate", "Stephanie", "Martha", "Moira", "Karen", "Catherine", "Ava", "Zoe", "Allison", "Susan", "Samantha"]

    /// The voice to use now (nil only before the first lookup finishes; the caller then uses en-GB).
    static var voice: AVSpeechSynthesisVoice {
        if let id = UserDefaults.standard.string(forKey: key), !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        lookUp()
        if let id = best, !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return AVSpeechSynthesisVoice(language: "en-GB") ?? AVSpeechSynthesisVoice(language: "en-US")!
    }

    static func lookUp() {
        guard best == nil, !lookingUp else { return }
        lookingUp = true
        Task.detached(priority: .utility) {
            let id = rank(AVSpeechSynthesisVoice.speechVoices()).first?.identifier
            await MainActor.run { best = id ?? ""; lookingUp = false }
        }
    }

    /// English female voices, best first: quality (Premium, Enhanced, standard), then British first, then the
    /// preferred names. Novelty voices (Bad News, Bubbles...) are left out.
    nonisolated static func rank(_ all: [AVSpeechSynthesisVoice]) -> [AVSpeechSynthesisVoice] {
        let english = all.filter { $0.language.hasPrefix("en") && $0.gender == .female && !$0.voiceTraits.contains(.isNoveltyVoice) }
        func q(_ v: AVSpeechSynthesisVoice) -> Int { v.quality == .premium ? 0 : v.quality == .enhanced ? 1 : 2 }
        func region(_ v: AVSpeechSynthesisVoice) -> Int {
            switch v.language { case "en-GB": 0; case "en-IE", "en-AU", "en-ZA": 1; default: 2 }
        }
        func name(_ v: AVSpeechSynthesisVoice) -> Int { preferred.firstIndex { v.name.hasPrefix($0) } ?? preferred.count }
        return english.sorted { (q($0), region($0), name($0), $0.name) < (q($1), region($1), name($1), $1.name) }
    }

    static func describe(_ v: AVSpeechSynthesisVoice) -> String {
        let place = Locale.current.localizedString(forRegionCode: String(v.language.suffix(2))) ?? v.language
        let quality = v.quality == .premium ? "Premium" : v.quality == .enhanced ? "Enhanced" : "Standard"
        return "\(place) · \(quality)"
    }
}

/// Profile > Voice: every installed English female voice, with a sample, and how to download nicer ones.
struct VoicePickerView: View {
    @AppStorage(VoiceChoice.key) private var chosen = ""
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var loading = true
    private let sampler = AVSpeechSynthesizer()

    var body: some View {
        List {
            Section {
                row(id: "", title: "Automatic", detail: "The best voice on this iPhone (British first)")
                if loading { ProgressView() }
                ForEach(voices, id: \.identifier) { v in
                    row(id: v.identifier, title: v.name.replacingOccurrences(of: " (Enhanced)", with: "").replacingOccurrences(of: " (Premium)", with: ""),
                        detail: VoiceChoice.describe(v))
                }
            } footer: {
                Text("Tap the play button to hear a voice, then tap the voice to use it.")
            }
            Section("Get nicer voices") {
                Text("Premium and Enhanced voices sound the most natural. To download one (free): open Settings > Accessibility > Spoken Content > Voices > English, pick a voice such as Serena or Kate (United Kingdom), and choose Premium or Enhanced. Then come back here and pick it.")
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
            .buttonStyle(.plain)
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
