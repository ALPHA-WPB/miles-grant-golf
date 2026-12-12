import SwiftUI
import MGGKit

/// "Which hole are you starting on?" (website start screen): the hole closest to you from GPS, with its
/// distance to the pin, a big Start button, and the 18-hole grid with the nearest holes outlined in gold.
struct StartScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let near = model.nearestHoles()
        let sel = near.best ?? 1
        let hole = model.course.hole(sel) ?? model.course.holes[0]
        let pinYards = model.location.coordinate.map { Int(Geo.yards($0, hole.green).rounded()) }
        ScrollView {
            VStack(spacing: 14) {
                Text("MILES GRANT · UNOFFICIAL GOLF COMPANION").font(.system(size: 13, weight: .bold)).tracking(1.2)
                    .foregroundStyle(MG.gold).multilineTextAlignment(.center)
                Text("Which hole are you\nstarting on?").font(MG.title(32)).foregroundStyle(MG.cream).multilineTextAlignment(.center)
                if let alert = model.lightningAlert { LightningBanner(alert: alert) }

                VStack(spacing: 12) {
                    Text(tag(near.best != nil)).font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                    HStack(spacing: 16) {
                        HoleNumberBadge(number: hole.number, size: 76)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hole \(hole.number)").font(.system(size: 28, weight: .black)).foregroundStyle(MG.cream)
                            Text("Par \(hole.par) · \(hole.tee(model.tee).yards) yds").font(.system(size: 18, weight: .semibold)).foregroundStyle(MG.mist)
                            if near.best != nil, let y = pinYards, y <= 1000 {
                                Text("\(y) yds to the pin").font(.system(size: 18, weight: .heavy)).foregroundStyle(MG.gold)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    Button { begin(sel) } label: { Text("⛳ Start on Hole \(hole.number)") }
                        .buttonStyle(MGGoldButtonStyle(size: 22))
                }
                .padding(16)
                .mgPanel(radius: 20, border: MG.gold)

                Text(near.near.count > 1 ? "Or pick another hole — nearest are outlined in gold" : "Or pick another hole")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(MG.mist)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(model.course.holes) { h in
                        let isSel = h.number == sel
                        let isNear = near.near.contains(h.number)
                        Button { begin(h.number) } label: {
                            Text("\(h.number)").font(.system(size: 22, weight: .heavy))
                                .foregroundStyle(isSel ? .black : MG.cream)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(isSel ? MG.gold : MG.panel, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(isNear && !isSel ? MG.gold : MG.line, lineWidth: isNear ? 2.5 : 1))
                                .opacity(!near.near.isEmpty && !isNear && !isSel ? 0.6 : 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Start on hole \(h.number)")
                    }
                }
            }
            .padding(16)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
    }

    private func tag(_ found: Bool) -> String {
        if found { return "📍 Closest to you" }
        if model.location.coordinate == nil {
            return model.location.authorization == .denied ? "📍 Location is off — pick your hole" : "📡 Finding your location…"
        }
        return (model.location.accuracyMeters ?? 999) > 137 ? "📍 GPS is too rough — pick your hole" : "You're not on the course right now"
    }

    private func begin(_ n: Int) {
        model.pickHole(n)
        model.onHoleScreen = true
    }
}
