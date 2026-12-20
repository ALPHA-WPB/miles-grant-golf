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
                Text("\(label) · MG GOLF").font(.system(size: 14)).foregroundStyle(MG.muted)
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
        .tapSound(.click)
    }
}

/// More tab (website): This round (shots on this hole, finish), History, Leaders, About.
struct MoreScreen: View {
    @Environment(AppModel.self) private var model
    @State private var section: String?
    var onFinish: () -> Void
    var onShowLastRound: () -> Void

    var body: some View {
        // Big picture tiles instead of the old segmented bar (owner, list 4 item 10).
        VStack(spacing: 0) {
            if let current = section {
                TileBackBar(title: Self.titles[current] ?? "", back: "More") { section = nil }
                Group {
                    switch current {
                    case "round": thisRound
                    case "history": NavigationStack { HistoryList(onShowLastRound: onShowLastRound).toolbar(.hidden, for: .navigationBar)
                        .onAppear { AppModel.shared.usageEvent("history") } }
                    case "leaders": LeaderboardView()
                    case "friends": NavigationStack { FriendsHome().toolbar(.hidden, for: .navigationBar)
                        .onAppear { AppModel.shared.usageEvent("friends") } }
                    case "learn": NavigationStack { LearnList().toolbar(.hidden, for: .navigationBar) }
                    case "access": AccessibilitySettingsView()
                    default: AboutView()
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("More").font(.system(size: 34, weight: .black, design: .serif)).foregroundStyle(MG.gold)
                            .padding(.top, 8)
                        TileGrid {
                            if model.onHoleScreen {
                                tile("round", "This round", "Shots and finish", "flag.checkered", .green, .top)
                            }
                            tile("history", "Round history", "Every round", "clock.arrow.circlepath", MG.gold, .bottomLeading)
                            tile("leaders", "Leaderboard", "Best rounds", "trophy.fill", .yellow, .topTrailing)
                            tile("friends", "Friends", "Add and play together", "person.2.fill", .cyan, .bottom)
                            tile("learn", "Learn", "Tips for each hole", "book.fill", .orange, .leading)
                            tile("access", "Accessibility", "Simple or Pro mode", "accessibility", .purple, .center)
                            tile("about", "About", "The app and the course", "info.circle.fill", .mint, .trailing)
                            // Back to the opening screen, staying signed in (change list 10).
                            Button { NotificationCenter.default.post(name: .mggShowOpening, object: nil) } label: {
                                MGTile(title: "Opening screen", subtitle: "Back to the start", icon: "house.fill", tint: MG.gold, photo: .bottomTrailing)
                            }
                            .tapSound(.click)
                        }
                    }
                    .padding(14)
                }
            }
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
    }

    static let titles = ["round": "This round", "history": "Round history", "leaders": "Leaderboard", "friends": "Friends",
                         "learn": "Learn", "access": "Accessibility", "about": "About"]

    private func tile(_ key: String, _ title: String, _ sub: String, _ icon: String, _ tint: Color, _ photo: UnitPoint) -> some View {
        Button { section = key } label: { MGTile(title: title, subtitle: sub, icon: icon, tint: tint, photo: photo) }
            .tapSound(.click)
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
                            (Text("Shot \(i + 1): ").foregroundStyle(MG.mist) + Text(Dist.text(s.yards)).bold().foregroundStyle(MG.player)
                             + Text(" · \(Dist.bareShort(toPin)) to pin").foregroundStyle(MG.mist))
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
                // What's new in this version, in plain words (owner, 2026-12-14), then the one before.
                ForEach(WhatsNew.notes.prefix(2), id: \.version) { n in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(n.version == WhatsNew.notes.first?.version ? "What's new in \(n.version)" : "Before that, in \(n.version)")
                            .font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.gold)
                        ForEach(n.changes, id: \.self) { c in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").foregroundStyle(MG.gold)
                                Text(c).font(.system(size: 15)).foregroundStyle(MG.cream)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(MG.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                }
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

/// The public-facing changes in each version (owner, 2026-12-14). Each "recode" raises the middle number (0.5, 0.6),
/// fix builds in between raise the last one (0.4.1). Newest first; add an entry with every version.
enum WhatsNew {
    struct Note { let version: String; let changes: [String] }
    static let notes: [Note] = [
        Note(version: "1.0", changes: [
            "Ready for launch.",
            "View from here fills the screen: one Close view button, and 5 seconds without a touch goes back to the hole with every icon and distance.",
            "The opening screen shows the weather: temperature, hours until the next rain and since the last.",
            "Sign in with Apple, Google or email to play (no guest play).",
        ]),
        Note(version: "0.9.1", changes: [
            "Distances over 999 yards now shown and spoken in miles (one decimal), on the iPhone, Watch, Live Activity and watch face. Up to 999 it's whole yards.",
            "Slope mode no longer gets stuck in View from here.",
            "No sounds when the app isn't on screen.",
            "Background location and the Lock Screen activity stop after 10 minutes without use.",
        ]),
        Note(version: "0.9", changes: ["Club suggestions, like on the Watch: under To pin, said after Tap at ball, picked out when you choose a club. They learn your real distance for each club. Switch them in Settings or Me; off in Tournament mode.",
                                       "Reset view on the 3D hole, and a steadier camera that can't wander off the hole.",
                                       "Opening screen button in More and Me."]),
        Note(version: "0.8.1", changes: [
            "Signing in always opens Play.",
        ]),
        Note(version: "0.8", changes: [
            "Signing in or tapping Guest opens Play straight away.",
            "When a hole opens with its fly-through, no buttons show until the flyby ends or you stop it; then they fade in.",
            "The fly-through plays by itself at most once a week on each hole. The FLY button still plays it any time.",
            "New \"Don't show again\" box under Tap to stop flyby. Turn it back on in Me > Settings.",
        ]),
        Note(version: "0.7.4", changes: [
            "Every hole checked against the satellite photo. The concrete cart paths off both ends of the 18th bridge are drawn.",
            "Dark photo patches by the condos on 6, 11, 14 and 15 are now grass.",
            "Roofs match the photo better: clay tile and shingle no longer look washed out.",
        ]),
        Note(version: "0.7.3", changes: [
            "The cart bridge on the 18th now stands over the lake in 3D: plank deck at its measured height, railings and pilings. The docks along the river are drawn too.",
            "Wind streaks are soft wisps instead of hard white lines.",
        ]),
        Note(version: "0.7.2", changes: [
            "Tee boxes redrawn from the satellite photos on all 18 holes: real shapes, with the tee markers inside.",
        ]),
        Note(version: "0.7.1", changes: [
            "Tee boxes on the 3D map redrawn on all 18 holes: every pair of tee markers sits inside a tee box shaped like the real one.",
        ]),
        Note(version: "0.7", changes: [
            "The fly-through plays on a clean screen: no buttons in the way, just one big Tap to stop flyby button at the top.",
        ]),
        Note(version: "0.6", changes: [
            "Green slope fills the screen: just the green and its colours, with one big Exit green slope button.",
            "It still closes by itself after 10 seconds without a touch.",
        ]),
        Note(version: "0.5", changes: [
            "The fly-through ends lower at the green, circles it twice as fast with the slope colours on, then heads back.",
            "Tap to stop the first fly-through on a hole.",
            "Your golf code, Scan and Add nearby all fit on one screen.",
            "Simple or Pro moved to More > Accessibility and Me. Tournament mode is explained in Me.",
            "The Lock Screen round card goes away when the round ends, or 15 minutes after you last used the app.",
            "This list of what's new, and version numbers that go up with each update.",
        ]),
        Note(version: "0.4.1", changes: [
            "Slope zooms in smoothly, with no flicker.",
            "Drag to circle the green in slope mode, pinch to zoom.",
            "Smooth slope colours with no squares; smaller arrows.",
            "Slope always works, Tournament mode or not.",
        ]),
        Note(version: "0.4", changes: [
            "QR golf code on the opening screen; friend invite links open the app.",
            "Simple mode, round PDF by email, handicap estimate, shared scorecards with friends.",
            "Radar centred on the course; grass backgrounds match the Watch.",
        ]),
    ]
}
