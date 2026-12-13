import SwiftUI
import MGGKit

/// The app's frame, laid out like the website: sign-in (or guest) first, the "How it works" guide once, then the
/// Play screen with the tab bar along the bottom: Play, Keep score / Scorecard, Weather, More, Me.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("guest") private var guest = false
    @AppStorage("seenHelp") private var seenHelp = false
    @State private var tab: Tab = .play
    @State private var playPage: PlayPage = .hole
    @State private var showHelp = false
    @State private var tourAsk = false
    /// The menu was opened from Help (no "Don't ask again").
    @State private var tourFromHelp = false
    /// The steps being shown (nil: no tour running).
    @State private var tourSteps: [TourStep]?

    enum Tab { case play, weather, more, me }
    enum PlayPage { case hole, complete, grid, scorecard }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.user == nil && !guest && !model.api.isSignedIn {
                AuthScreen(onGuest: { guest = true }, onHelp: { showHelp = true })
                    #if DEBUG
                    .modifier(DemoSheetHost())
                    #endif
            } else if !seenHelp {
                HelpScreen { seenHelp = true }
            } else {
                VStack(spacing: 0) {
                    content.frame(maxHeight: .infinity)
                    tabBar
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
                    guard model.onHoleScreen, tab == .play, Tour.shouldAsk else { return }
                    try? await Task.sleep(for: .seconds(2.5))
                    if !Task.isCancelled, model.onHoleScreen, model.shotFlash == nil { tourFromHelp = false; tourAsk = true }
                }
                // Help > Take the tour: the topic menu first.
                .onReceive(NotificationCenter.default.publisher(for: .mggStartTour)) { _ in
                    tab = .play; playPage = .hole
                    Task { try? await Task.sleep(for: .seconds(0.6)); tourFromHelp = true; tourAsk = true }
                }
            }
        }
        .fullScreenCover(isPresented: $showHelp) { HelpScreen { showHelp = false } }
        .sheet(item: $model.finishedRound) { RoundSummaryView(round: $0) }
        .sheet(isPresented: $model.askPlayerType) { PlayerTypeSheet() }
        // Taps on the Home / Lock Screen widgets (milesgrant://play, scorecard, leaders, me, round/last).
        .onOpenURL { url in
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
        .alert("Miles Grant Golf", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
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
                    PlayScreen(onFinish: { playPage = .complete }, onHelp: { showHelp = true })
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
        HStack(spacing: 0) {
            tabButton("flag.fill", "Play", active: tab == .play && playPage == .hole) {
                if tab == .play && playPage == .hole && model.onHoleScreen == false { return }
                tab = .play; playPage = .hole
            }
            if model.onHoleScreen || model.playing {
                tabButton("list.clipboard.fill", model.playing ? "Scorecard" : "Keep score",
                          active: tab == .play && playPage == .scorecard) {
                    if model.playing { tab = .play; playPage = .scorecard }
                    else { Task { await model.startScoring() }; tab = .play; playPage = .hole }
                }
                .tourTarget("scorecard")
            }
            tabButton("cloud.sun.fill", "Weather", active: tab == .weather) { tab = .weather }.tourTarget("weather")
            tabButton("line.3.horizontal", "More", active: tab == .more) { tab = .more }
            tabButton("person.fill", "Me", active: tab == .me) { tab = .me }.tourTarget("me")
        }
        .padding(.top, 8)
        .background(Color(red: 0.035, green: 0.082, blue: 0.055).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(MG.gold.opacity(0.25)).frame(height: 1) }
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
        .buttonStyle(.plain)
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
