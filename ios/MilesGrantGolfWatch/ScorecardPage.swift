import SwiftUI
import MGGKit

/// End-of-hole card: "5 on Hole 7?" with − / + and Save. Says what was counted ("3 shots + 2 putts"). Left alone
/// for 6 seconds it saves what it shows and the main screen says "Hole 7: 5 saved" (A9).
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
                CountRow(title: "Strokes", value: $strokes, range: 1...HoleCard.maxStrokes, big: true)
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
            .glassPanel(radius: 16, padding: 6)
            .scenePadding(.horizontal)
        }
        .onAppear(perform: load)
        .onChange(of: draft) { _, d in model.cardDraft = d; model.touch() }
    }

    private var draft: WatchModel.CardDraft {
        .init(hole: hole, strokes: strokes, putts: putts, penalties: penalties, fairway: fairway, gir: gir)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let d = model.defaultDraft(for: hole)
        strokes = d.strokes; putts = d.putts; penalties = d.penalties; fairway = d.fairway; gir = d.gir
        model.cardDraft = d
    }
}

/// "Putts  − 2 +", with 44-point buttons.
struct CountRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var big = false

    var body: some View {
        VStack(spacing: 1) {
            Text(title).font(.system(.footnote, design: .rounded).weight(.bold)).foregroundStyle(WatchTheme.dim)
                .lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                RoundButton(icon: "minus", label: "Fewer \(title.lowercased())") { value = max(range.lowerBound, value - 1) }
                Text("\(value)").font(.system(big ? .title2 : .body, design: .rounded).weight(.bold)).monospacedDigit()
                    .frame(minWidth: 26, maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.6)
                RoundButton(icon: "plus", label: "More \(title.lowercased())") { value = min(range.upperBound, value + 1) }
            }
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
        RoundButton(icon: icon, label: "\(title) \(v ? "yes" : "no")", selected: value == v) { value = value == v ? nil : v }
            .accessibilityAddTraits(value == v ? .isSelected : [])
    }
}

/// A 44-point round glass button with a symbol (gold when selected).
struct RoundButton: View {
    let icon: String
    let label: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(selected ? Color.black : .white)
                .frame(width: WatchTheme.minTap, height: WatchTheme.minTap)
                .background(selected ? AnyShapeStyle(WatchTheme.gold) : AnyShapeStyle(Color.white.opacity(0.16)), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Scorecard (A8): just the score against par, big, and "41 strokes · thru 9". No grid. Buttons to score the hole,
/// add a penalty and open the round page, and a big Back.
struct ScorecardPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let n = model.currentHole
        let summary = ScoreSummary(cards: model.sync.cards, course: model.course)
        ScrollView {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    FitText(summary.holes == 0 ? "–" : summary.toParText, size: 52, weight: .heavy,
                            color: summary.toPar < 0 ? WatchTheme.front : summary.toPar > 0 ? WatchTheme.back : .white)
                    Text(summary.holes == 0 ? "No holes yet" : summary.detail)
                        .font(.system(.body, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .glassPanel(radius: 18, padding: 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary.spoken)
                BottomButton(title: model.sync.cards.cards[n] == nil ? "Score hole \(n)" : "Change hole \(n)",
                             systemImage: "pencil") { model.openCard(n) }
                NavButton(title: "Penalty +1", systemImage: "drop.triangle.fill", stacked: false) { model.addPenalty() }
                NavButton(title: "Round", systemImage: "figure.golf", stacked: false) { model.page = .round }
                BackButton { model.page = .main }
            }
            .scenePadding(.horizontal)
        }
        .pageToolbar("Scorecard")
    }
}
