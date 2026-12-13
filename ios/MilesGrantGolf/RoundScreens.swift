import SwiftUI
import MGGKit

/// "Round Complete" (website): total and score against par, then Keep playing, Scorecard, All Holes, and
/// Save & finish (which opens the round summary with gross, net and putts).
struct RoundCompleteScreen: View {
    @Environment(AppModel.self) private var model
    var onKeepPlaying: () -> Void
    var onScorecard: () -> Void
    var onAllHoles: () -> Void
    var onFinished: () -> Void

    var body: some View {
        let played = model.scores.keys.filter { !model.skipped.contains($0) }
        let total = played.reduce(0) { $0 + (model.scores[$1] ?? 0) }
        let par = played.compactMap { model.course.hole($0)?.par }.reduce(0, +)
        let d = total - par
        let label = played.count == 18 ? "18 holes" : played.count == 9 && played.allSatisfy({ $0 <= 9 }) ? "Front 9"
            : played.count == 9 && played.allSatisfy({ $0 >= 10 }) ? "Back 9" : "\(played.count) hole\(played.count == 1 ? "" : "s")"
        ScrollView {
            VStack(spacing: 14) {
                Text("🏁").font(.system(size: 40))
                Text("Round Complete").font(MG.title(30)).foregroundStyle(MG.goldSoft)
                Text("\(label) · Miles Grant").font(.system(size: 14)).foregroundStyle(MG.muted)
                VStack(spacing: 6) {
                    Text("\(total)").font(.system(size: 56, weight: .bold)).foregroundStyle(MG.cream)
                    Text("Total score · Par \(par)").font(.system(size: 14)).foregroundStyle(MG.muted)
                    Text(d == 0 ? "Even" : d > 0 ? "+\(d)" : "\(d)").font(.system(size: 22, weight: .bold))
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(MG.scoreColor(d).opacity(0.2), in: Capsule())
                        .foregroundStyle(MG.scoreColor(d))
                }
                .frame(maxWidth: .infinity).padding(20)
                .mgPanel(radius: 18)
                Button("← Keep playing", action: onKeepPlaying).buttonStyle(MGOutlineButtonStyle(color: MG.gold))
                HStack(spacing: 10) {
                    Button("📋 Scorecard", action: onScorecard).buttonStyle(MGOutlineButtonStyle())
                    Button("🗺 All Holes", action: onAllHoles).buttonStyle(MGOutlineButtonStyle())
                }
                Button { Task { await model.finishRound(); onFinished() } } label: { Text("Save & finish round") }
                    .buttonStyle(MGGoldButtonStyle(size: 19))
                if model.user == nil {
                    Text("You're playing as a guest, so this round stays on this phone.").font(.system(size: 13))
                        .foregroundStyle(MG.muted).multilineTextAlignment(.center)
                }
            }
            .padding(20)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
    }
}

/// "All 18 Holes": tap any hole to jump to it; scores coloured against par.
struct HoleGridScreen: View {
    @Environment(AppModel.self) private var model
    var onPick: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("All 18 Holes").font(MG.title(26)).foregroundStyle(MG.goldSoft)
                Text("Tap any hole to jump to it").font(.system(size: 15)).foregroundStyle(MG.muted)
                ForEach([("Front Nine · 1–9", 1...9), ("Back Nine · 10–18", 10...18)], id: \.0) { title, range in
                    VStack(alignment: .leading, spacing: 8) {
                        MGLabel(text: title, color: MG.muted, size: 13)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(Array(range), id: \.self) { n in cell(n) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
    }

    private func cell(_ n: Int) -> some View {
        let h = model.course.hole(n)!
        let s = model.scores[n]
        let skip = model.skipped.contains(n)
        let current = n == model.currentHole
        return Button { model.moveTo(n); onPick() } label: {
            VStack(spacing: 2) {
                Text("Hole").font(.system(size: 13)).foregroundStyle(MG.muted)
                Text("\(n)").font(.system(size: 24, weight: .bold)).foregroundStyle(current ? MG.goldSoft : MG.cream)
                Text("Par \(h.par)").font(.system(size: 13)).foregroundStyle(MG.muted)
                Text(skip ? "—" : s.map(String.init) ?? "·").font(.system(size: 17, weight: .bold))
                    .foregroundStyle(skip ? MG.line : MG.scoreColor(s.map { $0 - h.par }))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .mgPanel(radius: 14, border: current ? MG.gold : MG.line, fill: MG.panel.opacity(0.9))
        }
        .buttonStyle(.plain)
    }
}

/// More tab (website): This round (shots on this hole, finish), History, Leaders, About.
struct MoreScreen: View {
    @Environment(AppModel.self) private var model
    @State private var section: String?
    var onFinish: () -> Void
    var onShowLastRound: () -> Void

    var body: some View {
        let current = section ?? (model.onHoleScreen ? "round" : "history")
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if model.onHoleScreen { seg("This round", "round", current) }
                seg("History", "history", current)
                seg("Leaders", "leaders", current)
                seg("Learn", "learn", current)
                seg("About", "about", current)
            }
            .padding(10)
            switch current {
            case "round": thisRound
            case "history": NavigationStack { HistoryList(onShowLastRound: onShowLastRound).toolbar(.hidden, for: .navigationBar)
                .onAppear { AppModel.shared.usageEvent("history") } }
            case "leaders": LeaderboardView()
            case "learn": NavigationStack { LearnList().toolbar(.hidden, for: .navigationBar) }
            default: AboutView()
            }
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
    }

    private func seg(_ title: String, _ key: String, _ current: String) -> some View {
        Button { section = key } label: {
            Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(current == key ? .black : MG.mist)
                .frame(maxWidth: .infinity).padding(.vertical, 9)
                .background(current == key ? MG.gold : MG.panel, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var thisRound: some View {
        ScrollView {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        MGLabel(text: "Shots · Hole \(model.currentHole)", size: 14)
                        Spacer()
                        if !model.holeShots.isEmpty { Button("Clear") { model.clearShots() }.foregroundStyle(MG.mist) }
                    }
                    if model.holeShots.isEmpty {
                        Text("No shots marked on this hole yet.").foregroundStyle(MG.muted)
                    } else {
                        ForEach(Array(model.holeShots.enumerated()), id: \.offset) { i, s in
                            let toPin = Int(Geo.yards(s.to, model.hole.green).rounded())
                            (Text("Shot \(i + 1): ").foregroundStyle(MG.mist) + Text("\(s.yards) yds").bold().foregroundStyle(MG.player)
                             + Text(" · \(toPin) to pin").foregroundStyle(MG.mist))
                                .font(.system(size: 18))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(MG.panel, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(12)
                .mgPanel(radius: 14, border: MG.line)
                if model.scoring {
                    Button("🏁 Finish round", action: onFinish).buttonStyle(MGOutlineButtonStyle())
                }
            }
            .padding(12)
        }
    }
}

/// Round history from the account (same list as the website's History), plus the last round's summary.
struct HistoryList: View {
    @Environment(AppModel.self) private var model
    @State private var rounds: [HistoryRound] = []
    @State private var loading = true
    @State private var problem: String?
    var onShowLastRound: () -> Void

    var body: some View {
        List { Group {
            if model.lastFinishedRound != nil {
                Button(action: onShowLastRound) { Label("Last round summary", systemImage: "chart.bar.doc.horizontal") }
                    .foregroundStyle(MG.gold)
            }
            if model.user == nil {
                Text("Create a free account to save your rounds here and join the leaderboard.").foregroundStyle(MG.mist)
            } else if loading {
                ProgressView()
            } else if let problem {
                Text(problem).foregroundStyle(MG.red)
            } else if rounds.isEmpty {
                Text("No completed rounds yet.").foregroundStyle(MG.mist)
            } else {
                ForEach(rounds) { r in
                    NavigationLink { RoundDetailView(round: r) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.typeLabel(r.round_type)).font(.headline).foregroundStyle(MG.cream)
                                Text(Self.date(r.end_time ?? r.start_time)).font(.subheadline).foregroundStyle(MG.mist)
                            }
                            Spacer()
                            Text("\(r.total)").font(.title3.bold()).foregroundStyle(MG.gold).monospacedDigit()
                        }
                    }
                }
            }
        }
            .listRowBackground(MG.panel)
            }
            .mgList()
        .scrollContentBackground(.hidden)
        .task {
            guard model.user != nil else { loading = false; return }
            do { rounds = try await model.api.roundHistoryDetail() } catch { problem = NetworkProblem(error).message }
            loading = false
        }
    }

    static func typeLabel(_ t: String) -> String {
        switch t { case "all18": "18 holes"; case "front9": "Front 9"; case "back9": "Back 9"; case "nine": "9 holes"; default: "Round" }
    }

    static func date(_ s: String?) -> String {
        guard let s else { return "" }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
            ?? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; f.timeZone = .gmt; return f.date(from: s) }()
        return d?.formatted(date: .abbreviated, time: .shortened) ?? s
    }
}

/// About: version and the unofficial-app note.
struct AboutView: View {
    var body: some View {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        ScrollView {
            VStack(spacing: 12) {
                MGLabel(text: "You are on", size: 14)
                Text("Version \(v)").font(MG.title(38)).foregroundStyle(MG.gold)
                Text("Build \(b)").foregroundStyle(MG.muted)
                Text("MG GOLF: same course, same accounts and same leaderboard as www.milesgrant.golf, built natively for iPhone.")
                    .font(.system(size: 17)).foregroundStyle(MG.cream).multilineTextAlignment(.center)
                Text("Created by a member's son. Free for all members and guests. Independent app. No affiliation with Miles Grant Country Club.")
                    .font(.system(size: 14)).foregroundStyle(MG.muted).multilineTextAlignment(.center).padding(.top, 8)
                // Data credits (owner's P7: kept here, not on the slope display).
                Text("Ground heights and green slopes: LiDAR from the USGS 3D Elevation Program and the Florida Division of Emergency Management (Martin County, 2018-19), public domain. Greens change over time, so read the putt too. Weather: Open-Meteo. Radar: RainViewer. Lightning: Blitzortung community network.")
                    .font(.system(size: 12)).foregroundStyle(MG.muted).multilineTextAlignment(.center).padding(.top, 8)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .mgPanel(radius: 18)
            .padding(12)
        }
    }
}
