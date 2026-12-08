import SwiftUI
import MGGKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    #if DEBUG
    // Test hook: `-MGGTab 1` opens on the Scorecard (0 Play, 1 Scorecard, 2 Leaders, 3 Me).
    @State private var tab = UserDefaults.standard.integer(forKey: "MGGTab")
    #else
    @State private var tab = 0
    #endif

    var body: some View {
        @Bindable var model = model
        TabView(selection: $tab) {
            Tab("Play", systemImage: "flag.fill", value: 0) { PlayView() }
            Tab("Scorecard", systemImage: "list.number", value: 1) { ScorecardView() }
            Tab("Leaders", systemImage: "trophy.fill", value: 2) { LeaderboardView() }
            Tab("Me", systemImage: "person.crop.circle", value: 3) { ProfileView() }
        }
        .sheet(item: $model.finishedRound) { RoundSummaryView(round: $0) }
        // Taps on the Home / Lock Screen widgets (milesgrant://play, scorecard, leaders, me, round/last).
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            tab = link.tab
            switch link {
            case .play(let hole?) where model.playing && hole != model.currentHole: model.goToHole(hole)
            case .lastRound: model.finishedRound = model.lastFinishedRound
            default: break
            }
        }
        .alert("Miles Grant Golf", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }
}

struct LightningBanner: View {
    let alert: LightningRule.Alert

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            HStack(spacing: 10) {
                Image(systemName: "cloud.bolt.fill").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lightning \(alert.miles, specifier: "%.0f") mi \(alert.direction)").font(.headline)
                    Text("Take shelter. All clear \(alert.allClearAt, style: .relative) from now if no more strikes.")
                        .font(.caption)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .foregroundStyle(.black)
            .background(.yellow, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("Lightning warning. \(alert.miles, specifier: "%.0f") miles \(alert.direction). Take shelter.")
        }
    }
}
