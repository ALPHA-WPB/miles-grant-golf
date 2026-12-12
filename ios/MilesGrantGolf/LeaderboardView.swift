import SwiftUI
import MGGKit

struct LeaderboardView: View {
    @Environment(AppModel.self) private var model
    @State private var board: Leaderboard?
    @State private var nine = false
    @State private var problem: NetworkProblem?

    var body: some View {
        NavigationStack {
            List { Group {
                Picker("Rounds", selection: $nine) {
                    Text("18 holes").tag(false)
                    Text("9 holes").tag(true)
                }
                .pickerStyle(.segmented)
                let rows = (nine ? board?.nine : board?.eighteen) ?? []
                if rows.isEmpty {
                    if let problem, board == nil {
                        ContentUnavailableView {
                            Label(problem.title, systemImage: problem == .offline ? "wifi.slash" : "exclamationmark.triangle")
                        } description: {
                            Text(problem.message)
                        } actions: {
                            Button("Try again") { Task { await load() } }
                        }
                    } else if board == nil {
                        HStack { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
                    } else {
                        ContentUnavailableView("No completed rounds yet", systemImage: "trophy",
                                               description: Text("Finish a round while signed in to show up here."))
                    }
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
            .listRowBackground(MG.panel)
            }
            .mgList()
            .navigationTitle("Leaderboard")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        do { board = try await model.api.leaderboard(); problem = nil } catch { problem = NetworkProblem(error) }
    }
}
