import SwiftUI
import AVFoundation
import MGGKit

/// Simple / Pro (owner, list 4 item 5). Simple is for older players: big, high-contrast, no 3D, very few buttons.
/// What the two modes mean, shown under the picker in Me > Settings and in the Play screen's Simple (i).
enum AppModeInfo {
    static let simple = "Simple: big numbers, a 2D map, one big tap button, the voice on and slower, and it moves to the next hole by itself."
    static let pro = "Pro: everything, including the 3D hole, fly-throughs, the green slope map and all the extras."
}

enum AppMode {
    static let key = "appMode"
    static var isSimple: Bool { UserDefaults.standard.string(forKey: key) == "simple" }
}

/// The Simple Play screen: the 2D overhead map with your shots on it, the distance to the pin and your last shot in
/// huge numbers, front / middle / back, and one big tap square. Extras a–i from list 4:
/// a big end-of-hole score entry; moving on by itself at the next tee (AppModel+Play); the voice on, slower, saying
/// the pin distance when you stop at your ball; full-screen lightning and heat warnings; no pop-ups or timeouts;
/// solid high-contrast panels; buttons at least twice normal size.
struct SimplePlayScreen: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppMode.key) private var appMode = "pro"
    @State private var scoring = false
    @State private var heatDismissedDay: String?
    @State private var lightningDismissed: Date?
    var onFinish: () -> Void = {}

    var body: some View {
        let hole = model.hole
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 10) {
                topBar(hole)
                ZStack(alignment: .topTrailing) {
                    SatelliteHoleMap(hole: hole, tee: model.tee, me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom,
                                     radar: nil, padding: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20), recenter: 0)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: 2))
                    if let last = model.holeShots.last {
                        Text("Last shot: \(Dist.text(last.yards))")
                            .font(.system(size: 18, weight: .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 6).background(.yellow, in: Capsule())
                            .padding(10)
                    }
                }
                .frame(maxHeight: .infinity)
                distances(hole)
                tapSquare
                HStack(spacing: 12) {
                    bigButton("Hole done", icon: "flag.checkered", fill: .white) { scoring = true }
                    bigButton("Pro mode", icon: "slider.horizontal.3", fill: Color(white: 0.25), text: .white) {
                        appMode = "pro"
                    }
                }
                .frame(height: 64)
            }
            .padding(.horizontal, 12).padding(.bottom, 8)

            if scoring {
                SimpleScoreEntry(onSave: {
                    scoring = false
                    if model.currentHole < model.roundHoles.upperBound { model.moveTo(model.currentHole + 1) } else { onFinish() }
                }, onCancel: { scoring = false })
                .transition(.opacity)
                .zIndex(5)
            }
            if let a = model.lightningAlert, lightningDismissed != a.lastStrike {
                FullScreenWarning(icon: "cloud.bolt.fill", title: "LIGHTNING",
                                  text: "\(Int(a.miles.rounded())) miles \(a.direction). Leave the course and take shelter now.",
                                  color: .yellow) { lightningDismissed = a.lastStrike }
                    .zIndex(9)
            } else if let w = model.weather, (w.feelsLikeF ?? w.tempF) >= 100, heatDismissedDay != Self.today {
                FullScreenWarning(icon: "thermometer.sun.fill", title: "VERY HOT",
                                  text: "It feels like \(w.feelsLikeF ?? w.tempF)°. Drink water, find shade and rest between holes.",
                                  color: .orange) { heatDismissedDay = Self.today }
                    .zIndex(9)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: scoring)
        .task { await announceAtBall() }
    }

    private static var today: String { Date.now.formatted(.iso8601.year().month().day()) }

    // MARK: Pieces

    private func topBar(_ hole: Hole) -> some View {
        HStack(spacing: 10) {
            arrow("chevron.left", enabled: model.currentHole > model.roundHoles.lowerBound) { model.previousHole() }
            VStack(spacing: 0) {
                Text("HOLE \(hole.number)").font(.system(size: 34, weight: .black)).foregroundStyle(.white)
                Text("Par \(hole.par)").font(.system(size: 22, weight: .bold)).foregroundStyle(.yellow)
            }
            .frame(maxWidth: .infinity)
            arrow("chevron.right", enabled: model.currentHole < model.roundHoles.upperBound) { model.nextHole() }
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }

    private func arrow(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 30, weight: .black)).foregroundStyle(.black)
                .frame(width: 76, height: 76).background(.white, in: RoundedRectangle(cornerRadius: 16))
        }
        .tapSound(.click)
        .disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(icon == "chevron.left" ? "Previous hole" : "Next hole")
    }

    private func distances(_ hole: Hole) -> some View {
        HStack(spacing: 8) {
            number("FRONT", model.yardsToFront, size: 34)
            number("TO PIN", model.yardsToPin, size: 64, highlight: true)
            number("BACK", model.yardsToBack, size: 34)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func number(_ label: String, _ yards: Int?, size: CGFloat, highlight: Bool = false) -> some View {
        VStack(spacing: 0) {
            Text(label).font(.system(size: 16, weight: .heavy)).foregroundStyle(highlight ? .black : .white)
            Text(yards.map { Dist.text($0) } ?? "–").font(.system(size: size, weight: .black, design: .rounded))
                .foregroundStyle(highlight ? .black : .white).minimumScaleFactor(0.5).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 8)
        .background(highlight ? Color.yellow : Color(white: 0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: highlight ? 0 : 1.5))
        .frame(maxWidth: highlight ? .infinity : 110)
        .accessibilityElement(children: .combine)
    }

    private var tapSquare: some View {
        let first = model.shotFrom == nil
        return Button { model.markShot() } label: {
            VStack(spacing: 4) {
                Image(systemName: first ? "figure.golf" : "mappin.and.ellipse").font(.system(size: 40, weight: .bold))
                Text(first ? "TAP BEFORE YOU SWING" : "TAP AT YOUR BALL").font(.system(size: 28, weight: .black))
                    .minimumScaleFactor(0.6).lineLimit(1)
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity).frame(height: 150)
            .background(MG.gold, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white, lineWidth: 3))
        }
        .tapSound(.shot)
        .accessibilityLabel(first ? "Tap before you swing" : "Tap at your ball")
    }

    private func bigButton(_ title: String, icon: String, fill: Color, text: Color = .black, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 22, weight: .heavy)).foregroundStyle(text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(fill, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: 1.5))
        }
        .tapSound(.click)
    }

    /// Says the distance to the pin once you've stood still for 8 seconds somewhere new (at least 15 yards from the
    /// last place it spoke), so walking up to your ball and stopping tells you the number.
    private func announceAtBall() async {
        var still: (spot: Coordinate, since: Date)?
        var lastSpoken: Coordinate?
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard let here = model.gps, let yards = model.yardsToPin, yards > 5 else { continue }
            if let s = still, Geo.yards(s.spot, here) < 4 {
                if Date().timeIntervalSince(s.since) >= 8, lastSpoken.map({ Geo.yards($0, here) >= 15 }) ?? true {
                    model.speak("\(Dist.spoken(yards)) to the pin.")
                    lastSpoken = here
                }
            } else {
                still = (here, .now)
            }
        }
    }
}

/// Simple mode, a: the score for this hole with huge minus / plus buttons and Save.
struct SimpleScoreEntry: View {
    @Environment(AppModel.self) private var model
    let onSave: () -> Void
    let onCancel: () -> Void
    @State private var strokes = 4

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            VStack(spacing: 24) {
                Text("HOLE \(model.currentHole) SCORE").font(.system(size: 30, weight: .black)).foregroundStyle(.white)
                HStack(spacing: 20) {
                    step("minus") { strokes = max(1, strokes - 1) }
                    Text("\(strokes)").font(.system(size: 110, weight: .black, design: .rounded)).foregroundStyle(.yellow)
                        .frame(minWidth: 120).contentTransition(.numericText())
                    step("plus") { strokes = min(15, strokes + 1) }
                }
                Text("Par \(model.hole.par)").font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                Button {
                    Task {
                        if !model.playing { await model.startScoring() }
                        model.scores[model.currentHole] = strokes
                        model.cupIn()
                        model.holePrompt = nil
                        onSave()
                    }
                } label: {
                    Text("SAVE").font(.system(size: 32, weight: .black)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 90).background(MG.gold, in: RoundedRectangle(cornerRadius: 20))
                }
                .tapSound(.click)
                Button("Cancel", action: onCancel).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).padding(.top, 4)
            }
            .padding(24)
        }
        .onAppear { strokes = model.scores[model.currentHole] ?? max(model.shotBasedScore, model.holeShots.isEmpty ? model.hole.par : 1) }
    }

    private func step(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 44, weight: .black)).foregroundStyle(.black)
                .frame(width: 100, height: 100).background(.white, in: Circle())
        }
        .tapSound(.click)
        .accessibilityLabel(icon == "minus" ? "One less" : "One more")
    }
}

/// Simple mode, e: lightning or heat across the whole screen with a strong buzz.
struct FullScreenWarning: View {
    let icon: String
    let title: String
    let text: String
    let color: Color
    let onOK: () -> Void

    var body: some View {
        ZStack {
            color.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: icon).font(.system(size: 110, weight: .bold))
                Text(title).font(.system(size: 52, weight: .black))
                Text(text).font(.system(size: 26, weight: .bold)).multilineTextAlignment(.center)
                Button(action: onOK) {
                    Text("I UNDERSTAND").font(.system(size: 28, weight: .black)).foregroundStyle(color)
                        .frame(maxWidth: .infinity).frame(height: 84).background(.black, in: RoundedRectangle(cornerRadius: 20))
                }
                .padding(.top, 12)
            }
            .foregroundStyle(.black).padding(28)
        }
        .onAppear {
            let g = UINotificationFeedbackGenerator()
            g.notificationOccurred(.error)
            Task { try? await Task.sleep(for: .seconds(0.4)); g.notificationOccurred(.error) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What Tournament mode does, in one place (Me and Me > Settings).
enum TournamentInfo {
    static let text = "For events that don't allow distance aids beyond yardage: hides \"plays like\" distances (wind, slope and temperature) and club suggestions. Yardages, the map, green slope and scoring all stay."
}

/// More > Accessibility: Simple or Pro, explained (owner, 2026-12-14: Simple moved here from Play).
struct AccessibilitySettingsView: View {
    @AppStorage(AppMode.key) private var appMode = "pro"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Simple or Pro").font(.title3.bold()).foregroundStyle(MG.cream)
                    Picker("App mode", selection: $appMode) {
                        Text("Simple").tag("simple")
                        Text("Pro").tag("pro")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: appMode) { _, m in
                        if m == "simple" { UserDefaults.standard.set(true, forKey: "soundOn"); AppModel.shared.usageEvent("simple_mode") }
                    }
                    Label { Text(AppModeInfo.simple) } icon: { Image(systemName: "textformat.size.larger").foregroundStyle(MG.gold) }
                        .opacity(appMode == "simple" ? 1 : 0.7)
                    Label { Text(AppModeInfo.pro) } icon: { Image(systemName: "cube.fill").foregroundStyle(MG.gold) }
                        .opacity(appMode == "simple" ? 0.7 : 1)
                }
                .font(.body).foregroundStyle(MG.cream)
                .padding(16).mgCard()
                Text("Larger text: the app follows your iPhone's text size (Settings > Display & Brightness > Text Size).")
                    .font(.subheadline).foregroundStyle(MG.mist).padding(.horizontal, 4)
            }
            .padding(14)
        }
    }
}
