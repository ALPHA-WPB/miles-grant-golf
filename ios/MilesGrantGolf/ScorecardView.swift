import SwiftUI
import MGGKit

struct ScorecardView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmFinish = false
    @State private var showLast: FinishedRound?
    @State private var showTogether = false

    var body: some View {
        let summary = model.summary
        NavigationStack {
            List { Group {
                Section {
                    HStack {
                        stat("Strokes", "\(summary.total.gross)")
                        Spacer()
                        stat("To par", toPar(summary.total.toPar))
                        if let net = summary.total.net {
                            Spacer()
                            stat("Net", "\(net)")
                        }
                        Spacer()
                        stat("Putts", summary.total.putts.map(String.init) ?? "–")
                        Spacer()
                        stat("Holes", "\(summary.total.holesPlayed)")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 2) {
                        if summary.playingHandicap == nil {
                            Text("Add your handicap index in the Me tab to see net scores.")
                        } else {
                            Text("Dots show handicap strokes on each hole.")
                        }
                        if !model.shots.isEmpty {
                            Text("Shots under a hole come from your Apple Watch, with yards to the next shot. Tap one to pick the club.")
                        }
                    }
                }
                SharedCardSection()
                if model.playing && model.user != nil {
                    Section {
                        Button { showTogether = true } label: {
                            Label(model.sharedCard.map { $0.players.count > 1 } == true ? "Playing with friends" : "Play with friends",
                                  systemImage: "person.3.fill").font(.headline)
                        }
                    } footer: {
                        Text("Friends join with this round's code and everyone sees one scorecard.")
                    }
                }
                ForEach([("Front 9", 1...9), ("Back 9", 10...18)], id: \.0) { title, range in
                    Section(title) {
                        ForEach(model.course.holes.filter { range.contains($0.number) }) { hole in
                            Button { model.currentHole = hole.number } label: { row(hole, summary) }
                                .foregroundStyle(.primary)
                            if let shots = model.shots[hole.number], !shots.isEmpty {
                                ShotStripView(shots: shots) { shot, club in model.setClub(club, for: shot) }
                                    .listRowInsets(EdgeInsets(top: 0, leading: 48, bottom: 6, trailing: 12))
                                    .listRowSeparator(.hidden, edges: .top)
                            }
                        }
                    }
                }
                if !model.unsyncedHoles.isEmpty {
                    Section {
                        Label("\(model.unsyncedHoles.count) \(model.unsyncedHoles.count == 1 ? "hole" : "holes") waiting to sync",
                              systemImage: "arrow.triangle.2.circlepath.icloud")
                            .foregroundStyle(.secondary).font(.callout)
                    } footer: {
                        Text("Saved on this phone. They'll upload on their own once you're back in coverage.")
                    }
                }
                if model.round != nil || !model.scores.isEmpty {
                    Section {
                        // First tap arms it; the confirm button then flashes "Tap again to end your round" for 6 s.
                        if confirmFinish {
                            Button { confirmFinish = false; Task { await model.finishRound() } } label: {
                                TimelineView(.periodic(from: .now, by: 0.6)) { t in
                                    let on = Int(t.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 0
                                    Label("Tap again to end your round", systemImage: "flag.checkered")
                                        .font(.headline).foregroundStyle(on ? .black : MG.red)
                                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                                        .background(on ? MG.red : .clear, in: RoundedRectangle(cornerRadius: 10))
                                        .animation(.easeInOut(duration: 0.25), value: on)
                                }
                            }
                            .task {
                                try? await Task.sleep(for: .seconds(6))
                                confirmFinish = false
                            }
                            .accessibilityLabel("Confirm: end your round")
                        } else {
                            Button("Finish round", role: .destructive) {
                                confirmFinish = true
                            }
                        }
                    } footer: {
                        Text(confirmFinish ? "Press the flashing button to confirm you're ending the round." : model.round == nil ? "Not signed in: this card stays on this phone." : "Saved to your account as you go.")
                    }
                } else if let last = model.lastFinishedRound {
                    Section {
                        Button { showLast = last } label: { Label("Last round summary", systemImage: "chart.bar.doc.horizontal") }
                    }
                }
            }
            .listRowBackground(MG.panel)
            }
            .mgList()
            .sheet(isPresented: $showTogether) { PlayTogetherSheet() }
            .navigationTitle("Scorecard")
            .sheet(item: $showLast) { RoundSummaryView(round: $0) }
        }
    }

    private func row(_ hole: Hole, _ summary: RoundSummary) -> some View {
        let extra = summary.strokesReceived[hole.number] ?? 0
        return HStack {
            Text("\(hole.number)").font(.headline).frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("Par \(hole.par)").foregroundStyle(.secondary)
                Text("\(hole.tee(model.tee).yards) yds · Hcp \(hole.handicap)").foregroundStyle(.secondary).font(.caption2)
            }
            if extra > 0 {
                HStack(spacing: 2) { ForEach(0..<extra, id: \.self) { _ in Circle().fill(Color.mgGold).frame(width: 5, height: 5) } }
            }
            Spacer()
            if let p = model.putts[hole.number] {
                Text("\(p) putt\(p == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
            }
            if model.unsyncedHoles.contains(hole.number) {
                Image(systemName: "icloud.slash").foregroundStyle(.secondary).font(.caption2)
                    .accessibilityLabel("Not yet synced")
            }
            if let s = model.scores[hole.number] {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(s)").font(.title3.bold()).foregroundStyle(MG.scoreColor(s - hole.par))
                    if let n = summary.net(hole: hole.number, strokes: s), n != s {
                        Text("net \(n)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("–").foregroundStyle(.tertiary)
            }
            if hole.number == model.currentHole { Image(systemName: "location.fill").foregroundStyle(Color.mgGold).font(.caption) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel(hole, summary))
    }

    private func rowLabel(_ hole: Hole, _ summary: RoundSummary) -> String {
        let score = model.scores[hole.number].map { "\($0) stroke\($0 == 1 ? "" : "s")" } ?? "no score"
        var parts = ["Hole \(hole.number), par \(hole.par), \(hole.tee(model.tee).yards) yards, \(score)"]
        if let n = summary.net(hole: hole.number, strokes: model.scores[hole.number]) { parts.append("net \(n)") }
        if let p = model.putts[hole.number] { parts.append("\(p) putt\(p == 1 ? "" : "s")") }
        if let x = summary.strokesReceived[hole.number], x > 0 { parts.append("\(x) handicap stroke\(x == 1 ? "" : "s")") }
        if model.unsyncedHoles.contains(hole.number) { parts.append("not yet synced") }
        if hole.number == model.currentHole { parts.append("current hole") }
        return parts.joined(separator: ", ")
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack { Text(value).font(.title2.bold()).monospacedDigit(); Text(label).font(.caption).foregroundStyle(.secondary) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label): \(value)")
    }

    private func toPar(_ d: Int) -> String { d == 0 ? "E" : d > 0 ? "+\(d)" : "\(d)" }
}
