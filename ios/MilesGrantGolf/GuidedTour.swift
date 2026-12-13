import SwiftUI
import AVFoundation

/// The guided tour (owner, 2026-12-12): on the Play screen, at most once a day, "Want a quick tour?" (Yes / Not now /
/// Don't ask again). The tour dims the screen, spotlights each main feature in turn and reads it out with the best
/// en-US voice on the phone, with Next and Skip. Screens mark their parts with `.tourTarget("swing")` and so on.
struct TourStep {
    var target: String
    var title: String
    var text: String
}

enum Tour {
    static let steps: [TourStep] = [
        TourStep(target: "swing", title: "Measure every shot",
                 text: "Tap the gold ball just before you swing. Walk to your ball and tap it again. You'll see and hear how far it went and what's left to the pin. The button on your Apple Watch works too."),
        TourStep(target: "map", title: "Tap to measure",
                 text: "Tap anywhere on the hole to see how far it is from you and from there to the pin. Then tap View from here to stand on that spot and look at the green. Press and hold to hide the buttons."),
        TourStep(target: "holebar", title: "Change holes",
                 text: "Use the arrows to move to the next or previous hole, or tap Change to pick any hole."),
        TourStep(target: "inhole", title: "In the hole",
                 text: "When your ball drops, tap In the hole. Your score is saved and the app moves you to the next tee."),
        TourStep(target: "weather", title: "Weather and radar",
                 text: "The Weather tab shows the temperature, wind, rain radar and lightning around the course."),
        TourStep(target: "scorecard", title: "Your scorecard",
                 text: "The Scorecard tab shows every hole, your putts and your shots. Finish your round there to see your summary."),
    ]

    static var todayKey: String { Date().formatted(.iso8601.year().month().day()) }

    /// Ask at most once a day, unless "Don't ask again" was ticked.
    static var shouldAsk: Bool {
        let d = UserDefaults.standard
        return !d.bool(forKey: "tourNever") && d.string(forKey: "tourAskedDay") != todayKey
    }

    static func markAsked(never: Bool) {
        UserDefaults.standard.set(todayKey, forKey: "tourAskedDay")
        if never { UserDefaults.standard.set(true, forKey: "tourNever") }
    }
}

struct TourTargetKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func tourTarget(_ id: String) -> some View {
        anchorPreference(key: TourTargetKey.self, value: .bounds) { [id: $0] }
    }
}

/// Reads the tour aloud with the nicest en-US voice installed (premium, then enhanced, then the default).
@MainActor
final class TourVoice {
    static let shared = TourVoice()
    private let synth = AVSpeechSynthesizer()
    /// The voice's identifier, looked up once off the main thread: asking iOS for its voice list can block for
    /// seconds (it froze the tour in the Simulator), so the first line may use the default voice.
    private var voiceId: String?
    private var lookingUp = false

    private func findVoice() {
        guard voiceId == nil, !lookingUp else { return }
        lookingUp = true
        Task.detached(priority: .utility) {
            let us = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
            let best = us.first { $0.quality == .premium } ?? us.first { $0.quality == .enhanced }
            let id = best?.identifier
            await MainActor.run { TourVoice.shared.voiceId = id ?? ""; TourVoice.shared.lookingUp = false }
        }
    }

    func say(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        guard UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true else { return }
        findVoice()
        let u = AVSpeechUtterance(string: text)
        u.voice = voiceId.flatMap { $0.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: $0) } ?? AVSpeechSynthesisVoice(language: "en-US")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        u.pitchMultiplier = 1.02
        u.preUtteranceDelay = 0.15
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}

/// "Want a quick tour?" card.
struct TourAsk: View {
    var onYes: () -> Void
    var onNo: (_ never: Bool) -> Void
    @State private var never = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "sparkles").font(.system(size: 34)).foregroundStyle(MG.gold)
                Text("Want a quick tour?").font(MG.title(26)).foregroundStyle(MG.cream)
                Text("One minute: how to measure shots, tap the map, change holes and keep score.")
                    .font(.system(size: 15)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                Button("Yes, show me", action: onYes).buttonStyle(MGGoldButtonStyle(size: 18))
                Button("Not now") { onNo(never) }.buttonStyle(MGOutlineButtonStyle(color: MG.cream))
                Button { never.toggle() } label: {
                    Label("Don't ask again", systemImage: never ? "checkmark.square.fill" : "square")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(never ? MG.gold : MG.mist)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(never ? .isSelected : [])
            }
            .padding(22)
            .frame(maxWidth: 360)
            .mgPanel(radius: 22, border: MG.gold, fill: MG.deep.opacity(0.96))
            .padding(24)
        }
    }
}

/// The spotlight: everything dimmed except the current part, with a card that says what it does.
struct TourOverlay: View {
    let anchors: [String: Anchor<CGRect>]
    var onDone: () -> Void
    @State private var index = 0

    /// Only the steps whose part is on screen right now.
    private var steps: [TourStep] { Tour.steps.filter { anchors[$0.target] != nil } }

    var body: some View {
        GeometryReader { geo in
            let list = steps
            if list.isEmpty {
                Color.clear.onAppear(perform: onDone)
            } else {
                let step = list[min(index, list.count - 1)]
                let rect = anchors[step.target].map { geo[$0] } ?? .zero
                let hole = rect.insetBy(dx: -8, dy: -8)
                ZStack(alignment: .topLeading) {
                    // Dim with a cut-out.
                    Path { p in
                        p.addRect(CGRect(origin: .zero, size: geo.size).insetBy(dx: -100, dy: -100))
                        p.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16))
                    }
                    .fill(Color.black.opacity(0.72), style: FillStyle(eoFill: true))
                    .contentShape(Rectangle())
                    .onTapGesture { next(list.count) }
                    RoundedRectangle(cornerRadius: 16).stroke(MG.gold, lineWidth: 3)
                        .frame(width: hole.width, height: hole.height)
                        .offset(x: hole.minX, y: hole.minY)
                        .shadow(color: MG.gold.opacity(0.7), radius: 10)
                        .allowsHitTesting(false)
                    // The card always sits wholly on screen, on the far side from the spotlight, above the dim layer
                    // (owner, 2026-12-13: the Next button was under the black shade). Its size comes from its text,
                    // so it is placed by alignment, not by a guessed height.
                    let spotBelow = hole.midY > geo.size.height * 0.5
                    card(step, number: min(index, list.count - 1) + 1, of: list.count)
                        .frame(width: min(geo.size.width - 32, 380))
                        .padding(.top, spotBelow ? 64 : 0)
                        .padding(.bottom, spotBelow ? 0 : 44)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: spotBelow ? .top : .bottom)
                        .zIndex(2)
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
                .onAppear { TourVoice.shared.say(step.title + ". " + step.text) }
                .onChange(of: index) { _, i in
                    let s = list[min(i, list.count - 1)]
                    TourVoice.shared.say(s.title + ". " + s.text)
                }
            }
        }
        .ignoresSafeArea()
        .onDisappear { TourVoice.shared.stop() }
    }

    private func next(_ count: Int) {
        if index + 1 >= count { onDone() } else { index += 1 }
    }

    private func card(_ s: TourStep, number: Int, of total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.title).font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.gold)
                Spacer()
                Text("\(number) of \(total)").font(.system(size: 13, weight: .bold)).foregroundStyle(MG.mist)
            }
            Text(s.text).font(.system(size: 16)).foregroundStyle(MG.cream).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Skip tour", action: onDone).font(.system(size: 15, weight: .bold)).foregroundStyle(MG.mist)
                Spacer()
                Button(number == total ? "Done" : "Next") { next(total) }
                    .font(.system(size: 17, weight: .heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 22).padding(.vertical, 10).background(MG.gold, in: Capsule())
            }
            .padding(.top, 4)
        }
        .padding(16)
        .mgPanel(radius: 18, border: MG.gold, fill: MG.deep.opacity(0.97))
        .accessibilityElement(children: .contain)
    }
}
