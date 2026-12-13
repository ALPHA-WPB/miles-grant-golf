import SwiftUI
import MGGKit

/// Me > Handicap (owner, list 4 item 6): an unofficial index estimated from your rounds, the index used for net scores,
/// and a link to GHIN for official posting.
struct HandicapView: View {
    @Environment(AppModel.self) private var model
    @State private var estimate: HandicapEstimate.Result?
    @State private var loaded = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    Text("Your estimated handicap").font(.headline).foregroundStyle(MG.mist)
                    if let e = estimate {
                        Text(Self.show(e.index)).font(.system(size: 64, weight: .black, design: .rounded)).foregroundStyle(MG.gold)
                        Text("Best \(e.used) of your last \(e.of) scores").font(.subheadline).foregroundStyle(MG.cream)
                        if model.localHandicapIndex != e.index {
                            Button { model.localHandicapIndex = e.index } label: {
                                Text("Use \(Self.show(e.index)) for net scores").font(.headline)
                            }
                            .buttonStyle(MGGoldButtonStyle(size: 17))
                            .padding(.top, 6)
                        } else {
                            Label("Used for your net scores", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    } else if !loaded {
                        ProgressView().tint(MG.gold).padding()
                    } else {
                        Text("Not yet").font(.system(size: 44, weight: .black)).foregroundStyle(MG.gold)
                        Text(model.user == nil ? "Sign in so your rounds are saved, then play 3 rounds of 18 (or 6 nines)."
                                               : "Play 3 rounds of 18 holes (or 6 nines) to see an estimate.")
                            .multilineTextAlignment(.center).foregroundStyle(MG.cream)
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(MG.red) }
                }
                .frame(maxWidth: .infinity).padding(18).mgCard()

                VStack(alignment: .leading, spacing: 8) {
                    Text("How it works").font(.headline).foregroundStyle(MG.cream)
                    Text("Worked out the World Handicap System way from your most recent 20 scores: each hole counts at most a double bogey plus your strokes, then the average of your best scores. Two nines count as one round.")
                    Text("Unofficial. The app doesn't have Miles Grant's course rating and slope yet, so it uses par and a slope of 113. An official index comes from posting scores with GHIN.")
                        .foregroundStyle(MG.mist)
                    Link(destination: URL(string: "https://www.ghin.com")!) {
                        Label("Post official scores at GHIN", systemImage: "arrow.up.right.square").font(.headline).foregroundStyle(MG.gold)
                    }
                    .padding(.top, 4)
                }
                .font(.subheadline).foregroundStyle(MG.cream)
                .frame(maxWidth: .infinity, alignment: .leading).padding(16).mgCard()

                NavigationLink { MeSettingsView() } label: {
                    Label("Type your own index instead", systemImage: "pencil").font(.headline).foregroundStyle(MG.gold)
                }
            }
            .padding(14)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
        .navigationTitle("Handicap")
        .task {
            defer { loaded = true }
            guard model.user != nil else { return }
            do {
                let rounds = try await model.api.roundHistoryDetail(limit: 60)
                let cards = rounds.map { r in
                    Dictionary(r.holes.compactMap { h in h.strokes.map { (h.hole, $0) } }, uniquingKeysWith: { a, _ in a })
                }
                estimate = HandicapEstimate.compute(cards: cards, holes: model.course.holes, currentIndex: model.handicapIndex)
            } catch {
                problem = (error as? APIError)?.message ?? NetworkProblem(error).message
            }
        }
    }

    /// A plus handicap is stored negative and shown with a +.
    static func show(_ v: Double) -> String {
        let s = abs(v).formatted(.number.precision(.fractionLength(1)))
        return v < 0 ? "+" + s : s
    }
}
