import SwiftUI
import MGGKit

/// End-of-hole card: "5 on Hole 7?" with − / + and Save. Says what was counted ("3 shots + 2 putts").
struct HoleCardView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let hole: Int
    @State private var strokes = 0
    @State private var putts = 0
    @State private var penalties = 0
    @State private var fairway: Bool?
    @State private var gir: Bool?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                FitText("\(strokes) on Hole \(hole)?", size: 22, weight: .bold, color: WatchTheme.gold)
                Stepper(value: $strokes, in: 1...HoleCard.maxStrokes) {
                    FitText("\(strokes)", size: 34, weight: .bold).frame(maxWidth: .infinity)
                }
                .accessibilityLabel("Strokes \(strokes)")
                if let g = model.guess(for: hole) {
                    Text(g.breakdown).font(.footnote).foregroundStyle(WatchTheme.dim)
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                }
                CountRow(title: "Putts", value: $putts, range: 0...strokes)
                CountRow(title: "Penalties", value: Binding(get: { penalties }, set: { new in
                    strokes = max(1, min(HoleCard.maxStrokes, strokes + new - penalties))
                    penalties = new
                }), range: 0...9)
                if (model.course.hole(hole)?.par ?? 4) >= 4 {
                    YesNoRow(title: "Fairway", value: $fairway)
                }
                YesNoRow(title: "Green in reg.", value: $gir)
                BottomButton(title: "Save") {
                    model.saveCard(hole: hole, strokes: strokes, putts: putts, penalties: penalties, fairwayHit: fairway, gir: gir)
                    dismiss()
                }
            }
            .scenePadding(.horizontal)
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let c = model.sync.cards.cards[hole] {
            strokes = c.strokes; putts = c.putts ?? 0; penalties = c.penalties; fairway = c.fairwayHit; gir = c.greenInRegulation
        } else if let g = model.guess(for: hole) {
            strokes = g.strokes; putts = g.putts; penalties = g.penalties; fairway = g.fairwayHit; gir = g.greenInRegulation
        } else {
            strokes = model.course.hole(hole)?.par ?? 4
        }
    }
}

/// "Putts  − 2 +".
struct CountRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.footnote).foregroundStyle(WatchTheme.dim).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            Button { value = max(range.lowerBound, value - 1) } label: { Image(systemName: "minus") }
                .buttonStyle(.bordered).frame(width: 36).accessibilityLabel("Fewer \(title.lowercased())")
            Text("\(value)").font(.system(.body, design: .rounded).weight(.bold)).monospacedDigit()
                .frame(minWidth: 22).lineLimit(1).minimumScaleFactor(0.6)
            Button { value = min(range.upperBound, value + 1) } label: { Image(systemName: "plus") }
                .buttonStyle(.bordered).frame(width: 36).accessibilityLabel("More \(title.lowercased())")
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(value)")
    }
}

/// "Fairway  ✓ ✗" (tap again to clear).
struct YesNoRow: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.footnote).foregroundStyle(WatchTheme.dim).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            choice(true, "checkmark")
            choice(false, "xmark")
        }
    }

    private func choice(_ v: Bool, _ icon: String) -> some View {
        Button { value = value == v ? nil : v } label: { Image(systemName: icon) }
            .buttonStyle(.bordered)
            .tint(value == v ? WatchTheme.gold : nil)
            .frame(width: 36)
            .accessibilityLabel("\(title) \(v ? "yes" : "no")")
            .accessibilityAddTraits(value == v ? .isSelected : [])
    }
}

/// Scorecard page: the current hole (strokes, putts, +1 penalty) and a compact round summary.
struct ScorecardPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let n = model.currentHole
        let card = model.sync.cards.cards[n]
        let g = model.guess(for: n)
        ScrollView {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button { model.step(-1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.bordered).frame(width: 36).accessibilityLabel("Previous hole")
                    VStack(spacing: 0) {
                        FitText("\(card?.strokes ?? g?.strokes ?? 0)", size: 34, weight: .bold)
                        Text(card == nil ? "so far" : "saved").font(.caption2).foregroundStyle(WatchTheme.dim)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    Button { model.step(1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.bordered).frame(width: 36).accessibilityLabel("Next hole")
                }
                if let g {
                    Text(g.breakdown).font(.footnote).foregroundStyle(WatchTheme.dim)
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                }
                Button { model.addPenalty() } label: {
                    Label("+1 penalty", systemImage: "drop.triangle").frame(maxWidth: .infinity)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .buttonStyle(.bordered)
                RoundSummaryGrid()
                BottomButton(title: card == nil ? "Score hole \(n)" : "Edit hole \(n)", systemImage: "pencil") {
                    model.openCard(n)
                }
            }
            .scenePadding(.horizontal)
        }
        .pageToolbar(model.holeTitle)
        .containerBackground(WatchTheme.background.gradient, for: .tabView)
    }
}

/// Thru / total / to par, and the holes as small chips.
struct RoundSummaryGrid: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let cards = model.sync.cards.cards
        let total = cards.values.reduce(0) { $0 + $1.strokes }
        VStack(spacing: 4) {
            FitText(cards.isEmpty ? "No holes scored" :
                        "Thru \(cards.count) · \(total) · \(RoundSummary.toParText(model.toPar ?? 0))",
                    size: 15, weight: .semibold, color: WatchTheme.gold)
            let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 6)
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(1...18, id: \.self) { h in
                    let s = cards[h]?.strokes
                    let par = model.course.hole(h)?.par ?? 4
                    VStack(spacing: 0) {
                        Text("\(h)").font(.system(size: 8)).foregroundStyle(WatchTheme.dim)
                        Text(s.map(String.init) ?? "·").font(.system(.caption2, design: .rounded).weight(.bold)).monospacedDigit()
                            .foregroundStyle(s.map { $0 < par ? WatchTheme.front : $0 > par ? WatchTheme.back : .white } ?? WatchTheme.dim)
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 1)
                    .background(h == model.currentHole ? WatchTheme.gold.opacity(0.25) : WatchTheme.panel,
                                in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cards.isEmpty ? "No holes scored" : "\(cards.count) holes, \(total) strokes")
        }
    }
}
