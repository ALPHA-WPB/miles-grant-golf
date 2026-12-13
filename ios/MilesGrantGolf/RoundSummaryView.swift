import SwiftUI
import UIKit
import MGGKit

/// Shown when a round is finished (and from the Scorecard tab afterwards). Festive and easy to read (owner,
/// 2026-12-12): real grass behind a big score, the front and back nines, the best hole, the longest shot, the score
/// mix, putts, the weather and the round time, a personal-best badge, every hole, and "Text or email my round".
struct RoundSummaryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let round: FinishedRound
    @State private var share: [Any]?
    @State private var making = false
    @State private var mailPDF: URL?

    /// List 4 item 9: build the PDF on the phone, then Mail with it attached (the share sheet when Mail isn't set up).
    private func emailRound(_ r: RoundReport) async {
        making = true
        defer { making = false }
        AppModel.shared.usageEvent("email_round")
        guard let url = await RoundPDF.make(for: r, course: model.course) else { return }
        if MailComposer.canSend { mailPDF = url } else { share = [url] }
    }

    var body: some View {
        let r = RoundReport(round: round, course: model.course)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    hero(r)
                    nines(r)
                    mix(r)
                    highlights(r)
                    holeTable(r)
                    details(r)
                    if r.summary.total.holesPlayed >= 1 {
                        Button { Task { await emailRound(r) } } label: {
                            Label(making ? "Making your PDF…" : "Email round", systemImage: "envelope.fill")
                        }
                        .buttonStyle(MGGoldButtonStyle(size: 18))
                        .disabled(making)
                        .accessibilityHint("Makes a PDF with your score and a map of every hole with your shots, then opens Mail")
                        Button { share = RoundShare.items(for: r); AppModel.shared.usageEvent("share_report") } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(MGOutlineButtonStyle())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
            .background(GrassBackground(scrim: 0.55).ignoresSafeArea())
            .navigationTitle("Round summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.tint(MG.gold) } }
            .sheet(isPresented: Binding(get: { mailPDF != nil }, set: { if !$0 { mailPDF = nil } })) {
                if let url = mailPDF {
                    MailComposer(subject: "My round at Miles Grant", body: "Here's my round from the MG GOLF app: \(r.summary.total.gross) (\(RoundSummary.toParText(r.summary.total.toPar))).",
                                 attachment: url) { mailPDF = nil }
                        .ignoresSafeArea()
                }
            }
            .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) {
                ShareSheet(items: share ?? []).presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: Sections

    private func hero(_ r: RoundReport) -> some View {
        let s = r.summary.total
        return ZStack {
            VStack(spacing: 6) {
                Text(r.headline).font(MG.title(30)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                Text(r.subtitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(MG.cream.opacity(0.9))
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(s.gross)").font(.system(size: 92, weight: .black, design: .rounded)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                    Text(RoundSummary.toParText(s.toPar)).font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 4)
                        .background(MG.scoreColor(s.toPar).opacity(0.95), in: Capsule())
                }
                Text("\(s.holesPlayed) holes · par \(s.par)").font(.system(size: 13, weight: .bold)).foregroundStyle(MG.mist)
                if round.personalBest == true {
                    Label("Personal best!", systemImage: "medal.fill").font(.system(size: 17, weight: .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(LinearGradient(colors: [MG.amber, MG.gold], startPoint: .top, endPoint: .bottom), in: Capsule())
                        .padding(.top, 4)
                }
            }
            .padding(.vertical, 22).frame(maxWidth: .infinity)
            .background { GrassBackground(scrim: 0.1) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(MG.gold, lineWidth: 2))
            ConfettiView(count: 50).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func nines(_ r: RoundReport) -> some View {
        let parts = [("Front 9", r.summary.front), ("Back 9", r.summary.back)].compactMap { p in p.1.map { (p.0, $0) } }
        if parts.count > 1 {
            HStack(spacing: 10) {
                ForEach(parts, id: \.0) { name, p in
                    VStack(spacing: 2) {
                        MGLabel(text: name)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(p.gross)").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(MG.cream)
                            Text(RoundSummary.toParText(p.toPar)).font(.system(size: 16, weight: .heavy)).foregroundStyle(MG.scoreColor(p.toPar))
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10).mgPanel(radius: 16)
                }
            }
        }
    }

    private func highlights(_ r: RoundReport) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            if let b = r.bestHole {
                tile(icon: "star.fill", color: MG.amber, title: "Best hole", value: "Hole \(b.hole)", detail: b.name)
            }
            if let l = r.longestShot {
                tile(icon: "figure.golf", color: MG.player, title: "Longest shot", value: Dist.text(l.yards), detail: "Hole \(l.hole)")
            }
            if let p = r.summary.total.putts {
                tile(icon: "flag.fill", color: MG.cream, title: "Putts", value: "\(p)",
                     detail: r.summary.total.puttsHoles > 0 ? String(format: "%.1f a hole", Double(p) / Double(r.summary.total.puttsHoles)) : "")
            }
            if let t = r.roundTime {
                tile(icon: "clock.fill", color: MG.blue, title: "Round time", value: t, detail: r.startText ?? "")
            }
            if let w = round.weather {
                tile(icon: "sun.max.fill", color: MG.amber, title: "Weather", value: w.components(separatedBy: " · ").first ?? w,
                     detail: w.components(separatedBy: " · ").dropFirst().joined(separator: " · "))
            }
            if let n = r.shotsTracked, n > 0 {
                tile(icon: "scope", color: MG.player, title: "Shots tracked", value: "\(n)", detail: "with the swing button")
            }
        }
    }

    private func mix(_ r: RoundReport) -> some View {
        HStack(spacing: 0) {
            ForEach(r.mix, id: \.name) { m in
                VStack(spacing: 2) {
                    Text("\(m.count)").font(.system(size: 26, weight: .black, design: .rounded)).foregroundStyle(m.color)
                    Text(m.name).font(.system(size: 11, weight: .heavy)).foregroundStyle(MG.mist).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12).mgPanel(radius: 16)
        .accessibilityElement(children: .combine)
    }

    private func tile(icon: String, color: Color, title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title.uppercased(), systemImage: icon).font(.system(size: 11, weight: .heavy)).foregroundStyle(color)
            Text(value).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 12, weight: .semibold)).foregroundStyle(MG.mist).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .mgPanel(radius: 16)
        .accessibilityElement(children: .combine)
    }

    private func holeTable(_ r: RoundReport) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Hole").frame(width: 44, alignment: .leading)
                Text("Par").frame(maxWidth: .infinity)
                Text("Score").frame(maxWidth: .infinity)
                Text("Putts").frame(maxWidth: .infinity)
                Text("Shots").frame(maxWidth: .infinity)
            }
            .font(.system(size: 12, weight: .heavy)).foregroundStyle(MG.mist).padding(.vertical, 8)
            ForEach(r.rows, id: \.hole) { row in
                Divider().overlay(MG.line)
                HStack {
                    Text("\(row.hole)").font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.gold).frame(width: 44, alignment: .leading)
                    Text("\(row.par)").frame(maxWidth: .infinity).foregroundStyle(MG.mist)
                    Text(row.strokes.map(String.init) ?? "–").font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(row.strokes.map { MG.scoreColor($0 - row.par) } ?? MG.muted)
                        .frame(maxWidth: .infinity)
                    Text(row.putts.map(String.init) ?? "–").frame(maxWidth: .infinity).foregroundStyle(MG.cream)
                    Text(row.shots.isEmpty ? "–" : "\(row.shots.count)").frame(maxWidth: .infinity).foregroundStyle(MG.cream)
                }
                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .padding(.vertical, 7)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .mgPanel(radius: 16)
    }

    private func details(_ r: RoundReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let h = r.summary.playingHandicap, let net = r.summary.total.net, let ntp = r.summary.total.netToPar {
                LabeledContent("Net score", value: "\(net) (\(RoundSummary.toParText(ntp)))")
                LabeledContent("Handicap strokes", value: "\(h)")
            } else {
                Text("Add your handicap index in the Me tab to see net scores.").font(.footnote).foregroundStyle(MG.mist)
            }
            LabeledContent("Tees", value: round.tee.label)
        }
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(MG.cream)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .mgPanel(radius: 16)
    }
}

/// Everything the summary, the share card and the PDF show, worked out once from a finished round.
struct RoundReport {
    struct Row { var hole: Int; var par: Int; var yards: Int; var strokes: Int?; var putts: Int?; var shots: [Int] }
    struct Mix { var name: String; var count: Int; var color: Color }

    let round: FinishedRound
    let summary: RoundSummary
    let rows: [Row]

    init(round: FinishedRound, course: Course) {
        self.round = round
        let summary = round.summary(course: course)
        self.summary = summary
        let holes = course.holes.filter { round.strokes[$0.number] != nil || summary.holesInPlay.contains($0.number) }
        rows = holes.map { h in
            Row(hole: h.number, par: h.par, yards: h.tee(round.tee).yards, strokes: round.strokes[h.number], putts: round.putts[h.number],
                shots: (round.shots?[h.number] ?? []).compactMap(\.yards))
        }
    }

    var headline: String {
        let t = summary.total.toPar, n = summary.total.holesPlayed
        if round.personalBest == true { return "New personal best!" }
        if n >= 9 && t <= 0 { return "Brilliant round!" }
        if n >= 9 && Double(t) <= Double(n) * 0.5 { return "Great round!" }
        return n >= 9 ? "Round complete!" : "Nice golf!"
    }

    var subtitle: String {
        let kind = switch summary.roundType {
        case .all18: "18 holes"
        case .front9: "Front 9"
        case .back9: "Back 9"
        default: summary.total.holesPlayed == 1 ? "1 hole" : "\(summary.total.holesPlayed) holes"
        }
        return "Miles Grant · \(kind) · \(round.finishedAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
    }

    /// Best score against par (the earliest hole when tied).
    var bestHole: (hole: Int, name: String)? {
        let played = rows.compactMap { r in r.strokes.map { (r.hole, $0 - r.par) } }
        guard let best = played.min(by: { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 < $1.0) }) else { return nil }
        return (best.0, Self.name(best.1))
    }

    static func name(_ d: Int) -> String {
        switch d {
        case ...(-3): "Albatross!"
        case -2: "Eagle!"
        case -1: "Birdie"
        case 0: "Par"
        case 1: "Bogey"
        case 2: "Double bogey"
        default: "+\(d)"
        }
    }

    var longestShot: (hole: Int, yards: Int)? {
        rows.flatMap { r in r.shots.map { (hole: r.hole, yards: $0) } }.filter { $0.yards <= 600 }.max { $0.yards < $1.yards }
    }

    var shotsTracked: Int? { round.shots.map { $0.values.reduce(0) { $0 + $1.count } } }

    var mix: [Mix] {
        let d = rows.compactMap { r in r.strokes.map { $0 - r.par } }
        var out: [Mix] = []
        let eagles = d.filter { $0 <= -2 }.count
        if eagles > 0 { out.append(Mix(name: "Eagles", count: eagles, color: MG.amber)) }
        out.append(Mix(name: "Birdies", count: d.filter { $0 == -1 }.count, color: MG.player))
        out.append(Mix(name: "Pars", count: d.filter { $0 == 0 }.count, color: MG.cream))
        out.append(Mix(name: "Bogeys", count: d.filter { $0 == 1 }.count, color: MG.orange))
        out.append(Mix(name: "Doubles+", count: d.filter { $0 >= 2 }.count, color: MG.red))
        return out
    }

    var roundTime: String? {
        guard let s = round.startedAt else { return nil }
        let m = Int(round.finishedAt.timeIntervalSince(s) / 60)
        guard m > 0, m < 12 * 60 else { return nil }
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
    }

    var startText: String? { round.startedAt.map { "Teed off \($0.formatted(date: .omitted, time: .shortened))" } }
}

/// The share report: a picture of the round (for Messages) and a PDF with every hole's score, putts and shots.
enum RoundShare {
    @MainActor
    static func items(for r: RoundReport) -> [Any] {
        var items: [Any] = []
        let card = ImageRenderer(content: RoundShareCard(r: r))
        card.scale = 3
        if let img = card.uiImage { items.append(img) }
        if let pdf = pdf(for: r) { items.append(pdf) }
        items.append("My round at Miles Grant: \(r.summary.total.gross) (\(RoundSummary.toParText(r.summary.total.toPar))). Scored with the MG GOLF app.")
        return items
    }

    @MainActor
    static func pdf(for r: RoundReport) -> URL? {
        let day = r.round.finishedAt.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Miles Grant round \(day).pdf")
        let page = ImageRenderer(content: RoundReportPage(r: r).frame(width: 612, height: 792))
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        page.render { _, draw in
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }
}

/// The picture for Messages: playful and clean.
struct RoundShareCard: View {
    let r: RoundReport
    var body: some View {
        let s = r.summary.total
        VStack(spacing: 10) {
            Text("⛳ MG GOLF").font(.system(size: 14, weight: .heavy)).tracking(3).foregroundStyle(MG.gold)
            Text(r.headline).font(MG.title(30)).foregroundStyle(.white)
            Text(r.subtitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(MG.cream)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(s.gross)").font(.system(size: 96, weight: .black, design: .rounded)).foregroundStyle(.white)
                Text(RoundSummary.toParText(s.toPar)).font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 4).background(MG.scoreColor(s.toPar), in: Capsule())
            }
            HStack(spacing: 8) {
                if let b = r.bestHole { chip("Best", "Hole \(b.hole) · \(b.name)") }
                if let l = r.longestShot { chip("Longest", Dist.text(l.yards)) }
                if let p = s.putts { chip("Putts", "\(p)") }
            }
            VStack(spacing: 3) {
                ForEach(Array(stride(from: 0, to: r.rows.count, by: 9)), id: \.self) { start in
                    HStack(spacing: 3) {
                        ForEach(r.rows[start..<min(r.rows.count, start + 9)], id: \.hole) { row in
                            VStack(spacing: 1) {
                                Text("\(row.hole)").font(.system(size: 9, weight: .bold)).foregroundStyle(MG.mist)
                                Text(row.strokes.map(String.init) ?? "–").font(.system(size: 15, weight: .heavy))
                                    .foregroundStyle(row.strokes.map { MG.scoreColor($0 - row.par) } ?? MG.muted)
                            }
                            .frame(width: 30, height: 36).background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            if r.round.personalBest == true {
                Label("Personal best!", systemImage: "medal.fill").font(.system(size: 15, weight: .heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(MG.gold, in: Capsule())
            }
        }
        .padding(24)
        .frame(width: 360, height: 480)
        .background { GrassBackground(scrim: 0.25) }
        .overlay(Rectangle().stroke(MG.gold, lineWidth: 6))
        .environment(\.colorScheme, .dark)
    }

    private func chip(_ t: String, _ v: String) -> some View {
        VStack(spacing: 0) {
            Text(t.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundStyle(MG.gold)
            Text(v).font(.system(size: 13, weight: .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 8).padding(.vertical, 5).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// One US-letter page: header, score, highlights and every hole with par, yards, score, putts and shots.
struct RoundReportPage: View {
    let r: RoundReport
    private let ink = Color(red: 0.06, green: 0.18, blue: 0.11)
    var body: some View {
        let s = r.summary.total
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MG GOLF · ROUND REPORT").font(.system(size: 11, weight: .heavy)).tracking(2)
                        .foregroundStyle(Color(red: 0.6, green: 0.48, blue: 0.1))
                    Text(r.headline).font(.system(size: 26, weight: .bold, design: .serif)).foregroundStyle(ink)
                    Text(r.subtitle).font(.system(size: 12)).foregroundStyle(.gray)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(s.gross)").font(.system(size: 48, weight: .black, design: .rounded)).foregroundStyle(ink)
                    Text("\(RoundSummary.toParText(s.toPar)) · par \(s.par)").font(.system(size: 12, weight: .bold)).foregroundStyle(.gray)
                }
            }
            HStack(spacing: 16) {
                if let f = r.summary.front { item("Front 9", "\(f.gross) (\(RoundSummary.toParText(f.toPar)))") }
                if let b = r.summary.back { item("Back 9", "\(b.gross) (\(RoundSummary.toParText(b.toPar)))") }
                if let p = s.putts { item("Putts", "\(p)") }
                if let b = r.bestHole { item("Best hole", "\(b.hole) · \(b.name)") }
                if let l = r.longestShot { item("Longest shot", Dist.text(l.yards)) }
                if let t = r.roundTime { item("Round time", t) }
            }
            if let w = r.round.weather { Text("Weather: \(w)").font(.system(size: 10)).foregroundStyle(.gray) }
            Divider()
            HStack {
                ForEach(["Hole", "Par", "Yards", "Score", "Putts", "Shots (yards)"], id: \.self) { h in
                    Text(h).font(.system(size: 10, weight: .heavy)).foregroundStyle(.gray)
                        .frame(maxWidth: h.hasPrefix("Shots") ? .infinity : 52, alignment: .leading)
                }
            }
            ForEach(r.rows, id: \.hole) { row in
                HStack {
                    Text("\(row.hole)").fontWeight(.heavy).frame(width: 52, alignment: .leading)
                    Text("\(row.par)").frame(width: 52, alignment: .leading)
                    Text("\(row.yards)").frame(width: 52, alignment: .leading)
                    Text(row.strokes.map(String.init) ?? "–").fontWeight(.heavy)
                        .foregroundStyle(row.strokes.map { $0 < row.par ? Color.green : $0 > row.par + 1 ? Color.red : ink } ?? .gray)
                        .frame(width: 52, alignment: .leading)
                    Text(row.putts.map(String.init) ?? "–").frame(width: 52, alignment: .leading)
                    Text(row.shots.isEmpty ? "–" : row.shots.map(String.init).joined(separator: ", "))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 11)).foregroundStyle(ink)
            }
            Spacer(minLength: 0)
            Text("Made with the MG GOLF app. Independent app; no affiliation with Miles Grant Country Club.")
                .font(.system(size: 8)).foregroundStyle(.gray)
        }
        .padding(36)
        .background(Color.white)
    }

    private func item(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(t.uppercased()).font(.system(size: 8, weight: .heavy)).foregroundStyle(.gray)
            Text(v).font(.system(size: 12, weight: .bold)).foregroundStyle(ink)
        }
    }
}

/// iOS share sheet (Messages, Mail, AirDrop, Files...).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
