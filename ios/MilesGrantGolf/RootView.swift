import SwiftUI
import MGGKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView {
            Tab("Play", systemImage: "flag.fill") { PlayView() }
            Tab("Scorecard", systemImage: "list.number") { ScorecardView() }
            Tab("Leaders", systemImage: "trophy.fill") { LeaderboardView() }
            Tab("Me", systemImage: "person.crop.circle") { ProfileView() }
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
