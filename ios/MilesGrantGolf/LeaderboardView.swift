import SwiftUI
import MGGKit

struct LeaderboardView: View {
    @Environment(AppModel.self) private var model
    @State private var board: Leaderboard?
    @State private var nine = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Picker("Rounds", selection: $nine) {
                    Text("18 holes").tag(false)
                    Text("9 holes").tag(true)
                }
                .pickerStyle(.segmented)
                let rows = (nine ? board?.nine : board?.eighteen) ?? []
                if rows.isEmpty {
                    Text(failed ? "Couldn't load the leaderboard." : board == nil ? "Loading…" : "No completed rounds yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, e in
                    HStack {
                        Text("\(i + 1)").font(.headline).frame(width: 28, alignment: .leading)
                        Text(e.full_name)
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("\(e.avg_score, specifier: "%.1f")").font(.headline).monospacedDigit()
                            Text("\(e.rounds_played) round\(e.rounds_played == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Leaderboard")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        do { board = try await model.api.leaderboard(); failed = false } catch { failed = true }
    }
}
