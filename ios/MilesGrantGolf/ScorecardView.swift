import SwiftUI
import MGGKit

struct ScorecardView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmFinish = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        stat("Strokes", "\(model.totalStrokes)")
                        Spacer()
                        stat("To par", toPar(model.totalStrokes - model.parForScoredHoles))
                        Spacer()
                        stat("Holes", "\(model.scores.count)")
                    }
                }
                ForEach([("Front 9", 1...9), ("Back 9", 10...18)], id: \.0) { title, range in
                    Section(title) {
                        ForEach(model.course.holes.filter { range.contains($0.number) }) { hole in
                            Button { model.currentHole = hole.number } label: { row(hole) }
                                .foregroundStyle(.primary)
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
                        Button("Finish round", role: .destructive) { confirmFinish = true }
                    } footer: {
                        Text(model.round == nil ? "Not signed in: this card stays on this phone." : "Saved to your account as you go.")
                    }
                }
            }
            .navigationTitle("Scorecard")
            .confirmationDialog("Finish this round?", isPresented: $confirmFinish) {
                Button("Finish round", role: .destructive) { Task { await model.finishRound() } }
            }
        }
    }

    private func row(_ hole: Hole) -> some View {
        HStack {
            Text("\(hole.number)").font(.headline).frame(width: 28, alignment: .leading)
            Text("Par \(hole.par)").foregroundStyle(.secondary)
            Text("\(hole.tee(model.tee).yards) yds").foregroundStyle(.secondary).font(.caption)
            Spacer()
            if model.unsyncedHoles.contains(hole.number) {
                Image(systemName: "icloud.slash").foregroundStyle(.secondary).font(.caption2)
                    .accessibilityLabel("Not yet synced")
            }
            if let s = model.scores[hole.number] {
                Text("\(s)").font(.title3.bold()).foregroundStyle(s < hole.par ? .red : s == hole.par ? .primary : .secondary)
            } else {
                Text("–").foregroundStyle(.tertiary)
            }
            if hole.number == model.currentHole { Image(systemName: "location.fill").foregroundStyle(Color.mgGold).font(.caption) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel(hole))
    }

    private func rowLabel(_ hole: Hole) -> String {
        let score = model.scores[hole.number].map { "\($0) stroke\($0 == 1 ? "" : "s")" } ?? "no score"
        var parts = ["Hole \(hole.number), par \(hole.par), \(hole.tee(model.tee).yards) yards, \(score)"]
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
