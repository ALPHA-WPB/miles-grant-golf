import SwiftUI
import MGGKit

/// Shown when a round is finished (and from the Scorecard tab afterwards): gross, net, putts,
/// against par, and each nine.
struct RoundSummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let round: FinishedRound

    var body: some View {
        let s = round.summary(course: model.course)
        NavigationStack {
            List { Group {
                Section {
                    VStack(spacing: 14) {
                        Text(title(s)).font(.headline).foregroundStyle(.secondary)
                        HStack(alignment: .top) {
                            big("Gross", "\(s.total.gross)", RoundSummary.toParText(s.total.toPar))
                            if let net = s.total.net, let ntp = s.total.netToPar {
                                Spacer()
                                big("Net", "\(net)", RoundSummary.toParText(ntp))
                            }
                            if let p = s.total.putts {
                                Spacer()
                                big("Putts", "\(p)", s.total.puttsHoles < s.total.holesPlayed ? "\(s.total.puttsHoles) holes" : perHole(p, s.total.puttsHoles))
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                Section("By nine") {
                    Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            Text("").gridColumnAlignment(.leading)
                            Text("Gross"); Text("vs par")
                            if s.playingHandicap != nil { Text("Net") }
                            Text("Putts")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        if let f = s.front { nineRow("Front", f, s) }
                        if let b = s.back { nineRow("Back", b, s) }
                        if s.front != nil && s.back != nil { Divider(); nineRow("Total", s.total, s).bold() }
                    }
                    .monospacedDigit()
                }

                if let shots = round.shots, !shots.isEmpty {
                    Section {
                        ForEach(shots.keys.sorted(), id: \.self) { hole in
                            if let list = shots[hole], !list.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Hole \(hole) · \(list.count) shot\(list.count == 1 ? "" : "s")")
                                        .font(.subheadline.weight(.semibold))
                                    ShotStripView(shots: list)
                                }
                            }
                        }
                    } header: {
                        Text("Shots")
                    } footer: {
                        Text("Tracked by your Apple Watch: yards to the next shot, or to the pin for a hole's last shot.")
                    }
                }

                Section {
                    if let h = s.playingHandicap {
                        LabeledContent("Handicap strokes", value: "\(h)")
                        if let i = round.handicapIndex { LabeledContent("Handicap index", value: i.formatted(.number.precision(.fractionLength(1)))) }
                    } else {
                        Text("Add your handicap index in the Me tab to see net scores.").foregroundStyle(.secondary)
                    }
                    LabeledContent("Tees", value: round.tee.label)
                    LabeledContent("Holes", value: "\(s.total.holesPlayed)")
                } footer: {
                    Text("Strokes are saved to your account when signed in. Putts, shots and net scores are kept on this phone.")
                }
            }
            .listRowBackground(MG.panel)
            }
            .mgList()
            .navigationTitle("Round summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func title(_ s: RoundSummary) -> String {
        let kind = switch s.roundType {
        case .all18: "18 holes"
        case .front9: "Front 9"
        case .back9: "Back 9"
        default: s.total.holesPlayed == 1 ? "1 hole" : "\(s.total.holesPlayed) holes"
        }
        return "\(kind) · \(round.finishedAt.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func perHole(_ putts: Int, _ holes: Int) -> String {
        holes == 0 ? "" : "\((Double(putts) / Double(holes)).formatted(.number.precision(.fractionLength(1)))) a hole"
    }

    private func big(_ label: String, _ value: String, _ detail: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
            Text(detail).font(.callout.weight(.semibold)).foregroundStyle(Color.mgGold)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value), \(detail)")
    }

    private func nineRow(_ label: String, _ p: RoundSummary.Part, _ s: RoundSummary) -> some View {
        GridRow {
            Text(label)
            Text("\(p.gross)")
            Text(RoundSummary.toParText(p.toPar)).foregroundStyle(.secondary)
            if s.playingHandicap != nil { Text(p.net.map(String.init) ?? "–") }
            Text(p.putts.map(String.init) ?? "–")
        }
    }
}
