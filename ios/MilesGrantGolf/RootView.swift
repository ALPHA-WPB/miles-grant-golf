import SwiftUI
import MGGKit

/// The app's frame, laid out like the website: sign-in first, the "How it works" guide once, then the
/// Play screen with the tab bar along the bottom: Play, Keep score / Scorecard, Weather, More, Me.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("guest") private var guest = false
    @AppStorage("seenHelp") private var seenHelp = false
    @State private var tab: Tab = .play
    @State private var playPage: PlayPage = .hole
    @State private var showHelp = false
    @AppStorage(AppMode.key) private var appMode = "pro"
    @State private var tourAsk = false
    /// The menu was opened from Help (no "Don't ask again").
    @State private var tourFromHelp = false
    /// The steps being shown (nil: no tour running).
    @State private var tourSteps: [TourStep]?
    /// The day the daily opening screen was last shown (list 4 item 1).
    @AppStorage("dailyOpenDay") private var dailyOpenDay = ""
    @State private var showDaily = false
    @Environment(\.scenePhase) private var scenePhase

    enum Tab { case play, weather, more, me }
    enum PlayPage { case hole, complete, grid, scorecard }

    var body: some View {
        @Bindable var model = model
        Group {
            // 1.0 (owner, change list 11): no guest play; everyone signs in with Apple, Google or email. A guest from
            // an older build lands here to sign in (their phone-only rounds stay on the phone).
            if model.user == nil && !model.api.isSignedIn {
                AuthScreen(onHelp: { showHelp = true })
                    // Whatever tab was open before signing out (often Me), the app comes back on Play after any
                    // sign-in (owner, 2026-12-15: a real sign-in on 0.8 still landed on Me).
                    .onAppear { tab = .play; playPage = .hole; guest = false }
            } else if !seenHelp {
                HelpScreen { seenHelp = true }
            } else if showDaily {
                DailyOpeningScreen { showDaily = false; tab = .play; playPage = .hole }
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    content.frame(maxHeight: .infinity)
                    // Out of the way while slope mode fills the screen (owner, 2026-12-14): the green goes edge to edge.
                    if !model.fullScreenSlope && !model.fullScreenFly && !model.fullScreenView { tabBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
                .overlayPreferenceValue(TourTargetKey.self) { anchors in
                    if let steps = tourSteps {
                        TourOverlay(steps: steps, anchors: anchors,
                                    onTopics: { tourSteps = nil; tourFromHelp = true; tourAsk = true },
                                    onDone: { tourSteps = nil; model.usageEvent("tour_done") })
                            .id(steps.map(\.id).joined())
                            .transition(.opacity)
                    } else if tourAsk {
                        TourMenu(onPick: { steps in
                                     Tour.markAsked(never: false); tourAsk = false
                                     tab = .play; playPage = .hole
                                     model.usageEvent("tour_start")
                                     tourSteps = steps
                                 },
                                 onNo: { never in Tour.markAsked(never: never); tourAsk = false },
                                 asked: !tourFromHelp)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: tourSteps?.first?.id)
                .animation(.easeInOut(duration: 0.25), value: tourAsk)
                // Offer the tour once a day, a moment after the Play screen opens.
                .task(id: model.onHoleScreen && tab == .play) {
                    guard model.onHoleScreen, tab == .play, Tour.shouldAsk, appMode != "simple" else { return }
                    try? await Task.sleep(for: .seconds(2.5))
                    if !Task.isCancelled, model.onHoleScreen, model.shotFlash == nil, !model.fullScreenFly { tourFromHelp = false; tourAsk = true }
                }
                // Help > Take the tour: the topic menu first.
                .onReceive(NotificationCenter.default.publisher(for: .mggStartTour)) { _ in
                    tab = .play; playPage = .hole
                    Task { try? await Task.sleep(for: .seconds(0.6)); tourFromHelp = true; tourAsk = true }
                }
            }
        }
        .fullScreenCover(isPresented: $showHelp) { HelpScreen { showHelp = false } }
        #if DEBUG
        .modifier(DemoSheetHost())
        .overlay { if UserDefaults.standard.string(forKey: "MGGDemoSheet") == "pdf" { DemoPDFMaker().background(.white).font(.largeTitle) } }
        .task {
            // Simulator checks only: `-MGGOpenHole N` opens the Play screen on hole N.
            let n = UserDefaults.standard.integer(forKey: "MGGOpenHole")
            if n > 0 { try? await Task.sleep(for: .seconds(1)); model.goToHole(n); model.onHoleScreen = true; tab = .play; playPage = .hole }
        }
        #endif
        .sheet(item: $model.finishedRound) { RoundSummaryView(round: $0) }
        .sheet(isPresented: $model.askPlayerType) { PlayerTypeSheet() }
        // Taps on the Home / Lock Screen widgets (milesgrant://play, scorecard, leaders, me, round/last).
        .onOpenURL { url in
            // A friend's code or a round's code (mggolf://friend/…, mggolf://join/…, or the https invite link), from a QR or the invite page.
            let invite = url.host?.lowercased().hasSuffix("milesgrant.golf") == true && url.path.hasPrefix("/api/invite/")
            if url.scheme?.lowercased() == "mggolf" || invite, let target = FriendLinkTarget.parse(url.absoluteString) {
                Task { model.message = await FriendActions.handle(target, model: model) }
                return
            }
            // The sign-in callback (milesgrant://auth?token=…) normally comes back through the sign-in sheet. If iOS
            // hands it to the app as an ordinary link instead, finish the sign-in here too (it then opens Play).
            if url.scheme?.lowercased() == APIClient.callbackScheme, url.host?.lowercased() == "auth", !model.api.isSignedIn {
                Task { await model.signedIn(callback: url) }
                return
            }
            #if DEBUG
            // Simulator checks only: milesgrant://debug-signin finishes a sign-in through the app's own path
            // (model.signedIn), with the stand-in account from refreshUser.
            if url.host == "debug-signin" {
                UserDefaults.standard.set(true, forKey: "MGGDebugFakeUser")
                Task { await model.signedIn(callback: URL(string: "milesgrant://auth?token=debug-token")!) }
                return
            }
            #endif
            guard let link = DeepLink(url: url) else { return }
            switch link.tab {
            case 0: tab = .play; playPage = .hole
            case 1: tab = .play; playPage = model.playing ? .scorecard : .hole
            case 2: tab = .more
            default: tab = .me
            }
            switch link {
            case .play(let hole?) where model.playing && hole != model.currentHole: model.moveTo(hole)
            case .lastRound: model.finishedRound = model.lastFinishedRound
            default: break
            }
        }
        .onChange(of: model.user) { _, u in if u != nil { guest = false } }
        // Signing in (on the opening screen or from Me as a guest) or tapping Guest always lands on Play, never Me
        // (owner, change list 9).
        .onChange(of: model.user?.id) { was, now in if was == nil && now != nil { tab = .play; playPage = .hole } }
        .onChange(of: guest) { was, now in if !was && now { tab = .play; playPage = .hole } }
        // Every finished sign-in (opening screen, Me, Face ID, email) says so directly, so Play never depends on
        // SwiftUI noticing the account change (owner, 2026-12-15).
        .onReceive(NotificationCenter.default.publisher(for: .mggSignedIn)) { _ in tab = .play; playPage = .hole }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            let today = Date().formatted(.iso8601.year().month().day())
            guard dailyOpenDay != today else { return }
            dailyOpenDay = today
            // A moment later, once the saved round has been loaded at launch. Never in the middle of a round being
            // played (a paused one is fine).
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                let signedIn = model.user != nil || model.api.isSignedIn
                if signedIn && seenHelp && !(model.playing && !model.paused) { showDaily = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mggShowOpening)) { _ in
            withAnimation(.easeInOut(duration: 0.35)) { showDaily = true }
        }
        .alert("You have a paused round", isPresented: Binding(get: { model.askPausedRound && !showDaily }, set: { model.askPausedRound = $0 })) {
            Button("Continue this round") { model.resumeRound(); tab = .play; playPage = .hole }
            Button("Start a new round") { Task { await model.discardPausedRound(); tab = .play; playPage = .hole } }
        } message: {
            Text("Hole \(model.currentHole), \(model.scores.count) \(model.scores.count == 1 ? "hole" : "holes") scored. Starting a new round saves this one to your history.")
        }
        .alert("MG GOLF", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .play:
            switch playPage {
            case .hole:
                if model.onHoleScreen {
                    if appMode == "simple" {
                        SimplePlayScreen(onFinish: { playPage = .complete })
                    } else {
                        PlayScreen(onFinish: { playPage = .complete }, onHelp: { showHelp = true })
                    }
                } else {
                    StartScreen()
                }
            case .complete:
                RoundCompleteScreen(onKeepPlaying: { playPage = .hole }, onScorecard: { playPage = .scorecard },
                                    onAllHoles: { playPage = .grid }, onFinished: { playPage = .hole })
            case .grid:
                HoleGridScreen { playPage = .hole }
            case .scorecard:
                ScorecardView().onAppear { model.usageEvent("scorecard") }
            }
        case .weather:
            WeatherScreen().onAppear { model.usageEvent("weather_tab") }
        case .more:
            MoreScreen(onFinish: { tab = .play; playPage = .complete },
                       onShowLastRound: { model.finishedRound = model.lastFinishedRound })
        case .me:
            ProfileView()
        }
    }

    /// The website's bottom bar.
    private var tabBar: some View {
        // Play in the middle, a little bigger than the others (owner, list 4 item 7).
        HStack(alignment: .bottom, spacing: 0) {
            tabButton("list.clipboard.fill", model.playing ? "Scorecard" : "Keep score",
                      active: tab == .play && playPage == .scorecard) {
                if model.playing { tab = .play; playPage = .scorecard }
                else { Task { await model.startScoring() }; tab = .play; playPage = .hole }
            }
            .tourTarget("scorecard")
            tabButton("cloud.sun.fill", "Weather", active: tab == .weather) { tab = .weather }.tourTarget("weather")
            playButton
            tabButton("line.3.horizontal", "More", active: tab == .more) { tab = .more }
            tabButton("person.fill", "Me", active: tab == .me) { tab = .me }.tourTarget("me")
        }
        .padding(.top, 8)
        .background(Color(red: 0.035, green: 0.082, blue: 0.055).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(MG.gold.opacity(0.25)).frame(height: 1) }
    }

    private var playButton: some View {
        let active = tab == .play && playPage == .hole
        return Button {
            if tab == .play && playPage == .hole && model.onHoleScreen == false { return }
            tab = .play; playPage = .hole
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle().fill(active ? MG.gold : Color(red: 0.07, green: 0.16, blue: 0.10))
                    Circle().stroke(MG.gold, lineWidth: 2)
                    Image(systemName: "flag.fill").font(.system(size: 24, weight: .bold))
                        .foregroundStyle(active ? Color(red: 0.035, green: 0.082, blue: 0.055) : MG.gold)
                }
                .frame(width: 50, height: 50)
                .offset(y: -4)
                Text("Play").font(.system(size: 15, weight: .heavy)).foregroundStyle(active ? MG.gold : MG.mist)
            }
            .frame(maxWidth: .infinity)
        }
        .tapSound(.tab)
        .accessibilityLabel("Play")
    }

    private func tabButton(_ icon: String, _ label: String, active: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 22)).frame(height: 26)
                Text(label).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(active ? MG.gold : MG.mist)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) { if active { Rectangle().fill(MG.gold).frame(height: 3).offset(y: -8) } }
        }
        .tapSound(.tab)
    }
}

struct LightningBanner: View {
    let alert: LightningRule.Alert

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            HStack(spacing: 10) {
                Image(systemName: "cloud.bolt.fill").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lightning \(alert.miles, specifier: "%.0f") mi \(alert.direction)").font(.headline)
                    Text("Take shelter. All clear \(alert.allClearAt, style: .relative) from now if no more strikes.")
                        .font(.caption)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .foregroundStyle(.black)
            .background(.yellow, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("Lightning warning. \(alert.miles, specifier: "%.0f") miles \(alert.direction). Take shelter.")
        }
    }
}
