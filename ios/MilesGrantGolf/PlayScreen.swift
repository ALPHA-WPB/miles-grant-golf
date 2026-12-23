import SwiftUI
import CoreLocation
import MGGKit

/// The Play screen, laid out like the website's: the hole fills the whole phone (3D first, or the satellite
/// map), with everything floating on top. Hole bar and Help along the top, To Pin and Shots on the left,
/// a slim button strip on the right (Temp, Wind, Rain, Radar, Sat, 3D, Card), the 3D controls bottom left,
/// the gold swing button bottom right, and the score dock above the tab bar while keeping score.
/// Tap the map to hide everything for 5 seconds.
struct PlayScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mapMode") private var mapMode = "3d"
    @State private var view3D = Hole3DController()
    @AppStorage("showPerformance") private var showPerformance = false
    @State private var askPause = false
    @State private var topHeight: CGFloat = 70
    /// Bottom of the To pin / Shots cards, in screen points.
    @State private var topBottom: CGFloat = 280
    @State private var dockHeight: CGFloat = 90
    @State private var recenter = 0
    @State private var focused = false
    @State private var focusTask: Task<Void, Never>?
    @State private var showPicker = false
    @State private var showForecast = false
    /// The wind button opens a compass overlay (owner, change list 12), not the forecast.
    @State private var showWindCompass = false
    /// Where the tour's demo tap landed on the 3D hole (screen points), for the pulsing tap ring.
    @State private var tourTap: CGPoint?
    /// The tour's pin step shows the "Pin moved?" button even off the green, so it can point at it.
    @State private var tourShowPin = false
    @State private var showRadar = false
    @State private var askClubs = false
    @State private var showPinRequest = false
    @AppStorage("slopeAuto") private var slopeAuto = true
    @AppStorage("tournamentMode") private var tournamentMode = false
    @AppStorage(ClubSuggest.key) private var clubSuggestOn = true
    @State private var slopeOn = Self.debugSlope
    /// Simulator checks only: `-MGGSlope YES` opens Play with slope mode on.
    #if DEBUG
    private static var debugSlope: Bool { UserDefaults.standard.bool(forKey: "MGGSlope") }
    #else
    private static let debugSlope = false
    #endif
    @State private var slopeHiddenHole: Int?
    @State private var slopeMaps: [Int: SlopeMap] = [:]
    private static let greens = GreenArea.all(for: Course.bundled())

    /// Shown when switched on, or automatically within about 40 yards of the green (unless closed on this hole).
    private var slopeShown: Bool {
        // Slope always works, Tournament mode or not (owner, 2026-12-14).
        guard slopeHiddenHole != model.currentHole else { return false }
        if slopeOn3D { return slopeOn || (slopeAuto && onGreen) }
        return slopeOn || (slopeAuto && (model.yardsToPin ?? 999) <= 40)
    }
    /// In the 3D view the slope is painted on the green itself, and comes on by itself once you're standing on the
    /// green. Hole 1 trial (owner's P8), on all 18 holes from change list 12 (owner, 2026-12-22).
    private var slopeOn3D: Bool { is3D }
    /// Slope painted on the 3D green: the full-screen view.
    private var slopeFullScreen: Bool { slopeOn3D && slopeShown && slopeReady }
    /// The fly-through plays on a clean screen: every panel and the tab bar go away, with only the stop button
    /// at the top (owner, change list 8).
    /// Also while the hole is still loading when its automatic fly-through is about to play (owner, change list 9):
    /// no buttons may show, not even for a moment, before the flight starts.
    private var flyFullScreen: Bool { is3D && (view3D.flying || view3D.autoFlyPending) }
    /// "Don't show again", ticked on the stop-flyby overlay; it takes effect when the flight ends or is stopped.
    @State private var dontShowFly = false
    /// Either full-screen view: hide every panel and button on Play.
    private var cleanScreen: Bool { slopeFullScreen || flyFullScreen || viewFullScreen }
    /// View from here plays on a clean screen too (owner, change list 11): only a "Close view" button; 5 s without a
    /// touch goes back to the normal screen with every icon and distance.
    private var viewFullScreen: Bool { is3D && view3D.viewing }
    /// The hole is built and the slope colours can go on it (the 10 s clock and the full screen wait for this).
    private var slopeReady: Bool {
        slopeMaps[model.currentHole] != nil && view3D.scene != nil && view3D.loadedHole == model.currentHole
    }
    private var onGreen: Bool { model.gps.map { Self.greens[model.currentHole]?.contains($0) ?? false } ?? false }
    @State private var showScorecard = false
    @State private var showPlaysLike = false
    @State private var showPinSetter = false
    @State private var confirmPickUp = false
    /// Press and hold on the map: every panel hides until the finger lifts.
    @State private var holding = false
    @State private var barBottom: CGFloat = 130
    @State private var bottomTop: CGFloat = 600
    /// Top of the full-width cards at the bottom (next hole, score), in screen points.
    @State private var dockTop: CGFloat = 700
    @State private var compass = Compass()
    @AppStorage("soundOn") private var soundOn = true
    var onFinish: () -> Void = {}
    var onHelp: () -> Void = {}

    private var is3D: Bool { mapMode == "3d" && !model.radarOn }

    var body: some View {
        let hole = model.hole
        ZStack {
            stage(hole)
                .ignoresSafeArea()

            overlays(hole)
                .opacity(focused || holding || cleanScreen ? 0 : 1)
                .allowsHitTesting(!focused && !holding && !cleanScreen)
                .animation(.easeInOut(duration: holding ? 0.15 : 0.3), value: focused || holding || cleanScreen)

            // Slope mode fills the screen (owner, 2026-12-14): only the green and its colours, and one big button out.
            // It still ends by itself after 10 s without a touch.
            if viewFullScreen && !slopeFullScreen {
                VStack {
                    Spacer()
                    Button {
                        view3D.endView()
                    } label: {
                        Label("Close view", systemImage: "xmark.circle.fill")
                            .font(.system(size: 22, weight: .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 28).frame(height: 64)
                            .background(MG.gold, in: Capsule())
                            .overlay(Capsule().stroke(.white, lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    }
                    .tapSound(.click)
                    .accessibilityHint("Goes back to the whole hole")
                    .padding(.bottom, 28)
                }
                .transition(.opacity)
                .zIndex(4)
            }
            if slopeFullScreen {
                VStack {
                    Spacer()
                    Button {
                        slopeOn = false; slopeHiddenHole = model.currentHole
                        view3D.endView(goBack: false); view3D.rangefinder = nil
                        view3D.holeView(duration: 1.2)
                    } label: {
                        Label("Exit green slope", systemImage: "xmark.circle.fill")
                            .font(.system(size: 22, weight: .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 28).frame(height: 64)
                            .background(MG.gold, in: Capsule())
                            .overlay(Capsule().stroke(.white, lineWidth: 1.5))
                            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    }
                    .tapSound(.click)
                    .accessibilityHint("Goes back to the whole hole")
                    .padding(.bottom, 28)
                }
                .transition(.opacity)
                .zIndex(4)
            }

            // The fly-through's only control (owner, change list 8): a big stop button at the top, inside the safe area
            // below the status bar and Dynamic Island, above everything else, for the whole flight.
            if flyFullScreen {
                VStack {
                    FlyStopButton { view3D.skipFly() }
                        .padding(.top, 10)
                    DontShowAgainBox(on: $dontShowFly)
                        .padding(.top, 6)
                    Spacer()
                }
                .transition(.opacity)
                .zIndex(20)
            }

            if let flash = model.shotFlash {
                ShotFlashView(info: flash) { model.shotFlash = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .zIndex(5)
            }
            if model.clubPickIndex != nil, model.shotFlash == nil {
                ClubPicker(suggested: model.clubPickSuggested) { model.setClub($0) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(5)
            }
            if showScorecard {
                ScorecardPopup { showScorecard = false }
                    .transition(.opacity)
                    .zIndex(6)
            }
            if let next = model.holePrompt, model.shotFlash == nil, !showPicker {
                HolePromptSheet(next: next, onPick: { showPicker = true })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(7)
            }
            if showPicker {
                HolePickerSheet { showPicker = false }
                    .transition(.opacity)
                    .zIndex(8)
            }
            if showForecast {
                ForecastPanel { showForecast = false }
                    .transition(.opacity)
                    .zIndex(9)
            }
            if showWindCompass, let w = model.weather {
                WindCompassOverlay(weather: w, heading: compass.heading) { showWindCompass = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .zIndex(9)
            }
        }
        .animation(.snappy, value: model.holePrompt)
        .animation(.snappy, value: showPicker)
        .animation(.easeInOut(duration: 0.25), value: showWindCompass)
        .animation(.snappy, value: model.shotFlash)
        .sheet(isPresented: $showPinSetter) { PinSetterView() }
        .sheet(isPresented: $showRadar) { RadarSheet() }
        .animation(.snappy, value: model.clubPickIndex)
        .sheet(isPresented: Binding(get: { model.askSaveRound }, set: { model.askSaveRound = $0 })) { SaveRoundSheet() }
        .sheet(isPresented: $showPinRequest) { PinRequestSheet() }
        .task(id: "\(model.currentHole)-\(slopeShown)-\(model.terrain != nil)-\(is3D)") {
            // Also ready in 3D for the fly-through's circle round the green (owner, 2026-12-14).
            let n = model.currentHole
            guard slopeShown || is3D, slopeMaps[n] == nil, let t = model.terrain, let g = Self.greens[n] else {
                view3D.greenSlope = slopeMaps[model.currentHole]; return
            }
            if let m = await Task.detached(priority: .userInitiated, operation: { SlopeMap.compute(green: g, terrain: t) }).value { slopeMaps[n] = m }
            if model.currentHole == n { view3D.greenSlope = slopeMaps[n] }
        }
        .onChange(of: model.currentHole) { _, _ in slopeHiddenHole = nil }
        // Decided as soon as the hole changes, before it starts loading, so no button shows even for a moment.
        .onChange(of: "\(model.currentHole)-\(is3D)", initial: true) { _, _ in
            if is3D { view3D.planAutoFly(hole: model.currentHole, user: FlyPolicy.user(model.user), reduceMotion: reduceMotion) }
        }
        .onChange(of: viewFullScreen) { _, on in withAnimation(.easeInOut(duration: 0.3)) { model.fullScreenView = on } }
        .onChange(of: slopeFullScreen, initial: true) { _, on in
            // Entering slope mode closes any measure or View from here first (0.9.1 fix: they trapped the screen).
            if on { view3D.endView(goBack: false); view3D.rangefinder = nil }
            withAnimation(.easeInOut(duration: 0.3)) { model.fullScreenSlope = on }
        }
        .onChange(of: flyFullScreen, initial: true) { _, on in
            withAnimation(.easeInOut(duration: 0.3)) { model.fullScreenFly = on }
            // Ticked when the flight ends or is stopped: no more automatic fly-throughs for this user.
            if !on && dontShowFly { FlyPolicy.setOn(false, user: FlyPolicy.user(model.user)); dontShowFly = false }
        }
        .onDisappear { model.fullScreenSlope = false; model.fullScreenFly = false; model.fullScreenView = false }
        .task(id: "\(slopeOn3D)-\(slopeShown)-\(model.currentHole)-\(slopeReady)") {
            // Slope mode turns itself off after 10 s with no touch on the 3D view (owner, list 4), so nobody gets
            // stuck in it. Touching the green keeps it on.
            guard slopeOn3D, slopeShown, slopeReady else { return }
            let shownAt = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Date().timeIntervalSince(max(shownAt, view3D.lastTouch)) >= 10 {
                    slopeOn = false; slopeHiddenHole = model.currentHole
                    view3D.holeView(duration: 1.2)
                    return
                }
            }
        }
        .task(id: "\(slopeOn3D)-\(slopeShown)-\(slopeMaps[model.currentHole] != nil)-\(view3D.loadedHole ?? 0)-\(view3D.scene != nil)") {
            view3D.showSlope(slopeOn3D && slopeShown ? slopeMaps[model.currentHole] : nil)
        }
        // Club tracking is off by default; ask once, after the tour question has been answered.
        .task {
            let d = UserDefaults.standard
            guard FeatureFlags.clubSelection, !d.bool(forKey: "clubAsked") else { return }
            try? await Task.sleep(for: .seconds(4))
            while Tour.shouldAsk && !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
            if !Task.isCancelled && !d.bool(forKey: "clubAsked") { askClubs = true }
        }
        .alert("Track your clubs?", isPresented: $askClubs) {
            Button("Yes, track clubs") { UserDefaults.standard.set(true, forKey: "clubTracking"); UserDefaults.standard.set(true, forKey: "clubAsked") }
            Button("Not now", role: .cancel) { UserDefaults.standard.set(true, forKey: "clubAsked") }
        } message: {
            Text("After each measured shot you can tap the club you hit. The app then suggests a club for the distance you have left. You can change this on the Me tab.")
        }
        // After the first drive (change list 10): club suggestions on or off, asked once, after any club pick.
        .alert("Club suggestions?", isPresented: Binding(get: { model.askClubSuggest && model.clubPickIndex == nil },
                                                         set: { if !$0 { model.askClubSuggest = false } })) {
            Button("Turn on") { clubSuggestOn = true; UserDefaults.standard.set(true, forKey: ClubSuggest.askedKey) }
            Button("Turn off") { clubSuggestOn = false; UserDefaults.standard.set(true, forKey: ClubSuggest.askedKey) }
        } message: {
            Text("Would you like club suggestions on or off? The app suggests a club for the distance you have left, shown under To pin and said after Tap at ball.\n\nSet your own yardage for each club in Me > Settings > Club distances. You can turn suggestions on or off there any time.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .mggTourAction)) { n in
            tourAction(n.object as? String ?? "none", hole: model.hole)
        }
        .task(id: model.shotFlash?.id) {
            guard model.shotFlash != nil else { return }
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { model.shotFlash = nil }
        }
        .task(id: "\(hole.number)-\(model.tee.rawValue)-\(hole.green.lat)-\(is3D)") {
            guard is3D else { return }
            view3D.planAutoFly(hole: hole.number, user: FlyPolicy.user(model.user), reduceMotion: reduceMotion)
            await view3D.load(hole: hole, tee: model.tee, wind: model.wind, reduceMotion: reduceMotion)
            view3D.update(me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom)
        }
        .onChange(of: model.wind) { _, w in view3D.setWind(w) }
        .onChange(of: overlayKey) { _, _ in view3D.update(me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom) }
        .task(id: "\(hole.number)-\(is3D)") {
            HoleDrawingStore.pruneStale()
            guard !is3D else { return }
            while !Task.isCancelled {
                await MapConnectivity.shared.check(hole: hole)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; compass.start() }   // website keeps the screen awake too
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; compass.stop() }
        .onChange(of: barBottom) { _, _ in updateCover() }
        .onChange(of: bottomTop) { _, _ in updateCover() }
        .onChange(of: dockTop) { _, _ in updateCover() }
    }

    /// The 3D hole is still being built (the loading screen shows).
    private var loading3D: Bool { is3D && view3D.scene == nil && !view3D.failed }

    /// Tells the 3D view how much of the screen the panels cover, so the whole-hole view fits between them: the hole
    /// bar at the top, the button columns down each side, and the full-width cards at the bottom (owner's P2).
    private func updateCover() {
        let h = UIScreen.main.bounds.height
        view3D.cover = UIEdgeInsets(top: barBottom + 8, left: 66, bottom: max(60, h - dockTop + 8), right: 66)
    }

    private var overlayKey: String {
        let g = model.gps.map { "\(Int($0.lat * 1e5)),\(Int($0.lng * 1e5))" } ?? "-"
        return "\(g)-\(model.holeShots.count)-\(model.shotFrom != nil)-\(view3D.loadedHole ?? 0)"
    }

    // MARK: The hole, edge to edge

    @ViewBuilder private func stage(_ hole: Hole) -> some View {
        if is3D {
            ZStack {
                Color(red: 0.62, green: 0.79, blue: 0.92)
                if let p = tourTap {
                    TourTapRing().position(p).zIndex(3).allowsHitTesting(false)
                }
                if view3D.scene != nil {
                    Hole3DSceneView(controller: view3D,
                                    onHold: { holding = $0 },
                                    onTap: { p in
                                        // Like the website: a touch during the fly-over skips to the whole hole.
                                        if view3D.flying { view3D.skipFly(); return }
                                        // Slope mode (0.9.1 fix): a tap on the green measures nothing and never opens
                                        // View from here, so the Exit button always stays and always works.
                                        if slopeFullScreen { return }
                                        if view3D.gliding || view3D.viewing { return }
                                        if measure3D(at: p, hole: hole) { return }
                                        if view3D.rangefinder != nil { view3D.rangefinder = nil } else { tapMap() }
                                    })
                } else if view3D.failed {
                    VStack(spacing: 10) {
                        Image(systemName: "cube.transparent").font(.largeTitle)
                        Text("3D view unavailable for this hole").font(.headline)
                        Button("Show the satellite map") { mapMode = "2d" }.buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(MG.deep)
                } else {
                    HoleLoadingView(hole: hole, tee: model.tee, openTop: topBottom + 6, openBottom: dockTop - 6,
                                    flyNext: view3D.autoFlyPending)
                }
                if showPerformance && view3D.scene != nil && !view3D.flying && !view3D.viewing {
                    // Me > Admin > Show performance: just above the bottom bar, between the corner buttons.
                    VStack {
                        Spacer()
                        PerfOverlay().padding(.bottom, 8).offset(x: -45)
                        Color.clear.frame(height: max(0, UIScreen.main.bounds.height - dockTop))
                    }
                    .ignoresSafeArea()
                    .zIndex(4)
                }
            }
        } else if !MapConnectivity.shared.online || MapConnectivity.shared.tiles == .failed {
            // No signal: the hole drawn from the app's own course data (an app extra the website doesn't have).
            HoleDrawingView(hole: hole, tee: model.tee, me: model.gps, heading: .constant(0))
                .safeAreaPadding(.top, topHeight + 20)
                .safeAreaPadding(.bottom, dockHeight + 40)
                .onTapGesture(perform: tapMap)
        } else {
            SatelliteHoleMap(hole: hole, tee: model.tee, me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom,
                             radar: model.radarOn ? model.radar : nil,
                             padding: UIEdgeInsets(top: topHeight + 20, left: 24, bottom: dockHeight + 40, right: 24),
                             recenter: recenter, onTap: tapMap, onHold: { holding = $0 })
        }
    }

    /// A tour step asks to show something on the hole (GuidedTour).
    private func tourAction(_ action: String, hole: Hole) {
        switch action {
        case "overview":
            tourReset()
            if !is3D { mapMode = "3d" }
            view3D.holeView(duration: 1, overhead: true)
        case "measure":
            showForecast = false
            if !is3D { mapMode = "3d" }
            // A spot on the fairway a bit past halfway from the tee to the green.
            let t = hole.tee(model.tee).coordinate
            let spot = Coordinate(lat: t.lat + (hole.green.lat - t.lat) * 0.58, lng: t.lng + (hole.green.lng - t.lng) * 0.58)
            if view3D.viewing { view3D.endView() }
            // From the tee, so it shows both: from the tee and to the pin.
            tourTap = view3D.measure(spot: spot, me: nil, hole: hole, tee: model.tee) { from, to in
                tournamentMode ? nil : PlaysLike.compute(from: from, to: to, terrain: model.terrain, wind: model.wind)?.yards
            }
        case "viewFrom":
            tourTap = nil
            if view3D.rangefinder == nil { tourAction("measure", hole: hole); tourTap = nil }
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                if let r = view3D.rangefinder, !view3D.viewing { view3D.lookFrom(r.spot, green: hole.green) }
            }
        case "forecast":
            tourReset()
            showForecast = true
        case "pin":
            tourReset()
            tourShowPin = true
        default:
            tourReset()
        }
    }

    private func tourReset() {
        // A still screen for the tour (taps on its buttons were lost while the fly-over ran).
        if view3D.flying { view3D.skipFly() }
        tourTap = nil
        tourShowPin = false
        showForecast = false
        if view3D.viewing { view3D.endView() }
        view3D.rangefinder = nil
    }

    /// Tap rangefinder in 3D. False when the tap wasn't on the ground (sky), so the tap does its usual job.
    @discardableResult
    private func measure3D(at p: CGPoint, hole: Hole) -> Bool {
        view3D.measure(at: p, me: model.gps, hole: hole, tee: model.tee) { from, to in
            tournamentMode ? nil : PlaysLike.compute(from: from, to: to, terrain: model.terrain, wind: model.wind)?.yards
        }
    }

    private func tapMap() {
        focusTask?.cancel()
        if focused { focused = false; recenter += 1; return }
        focused = true
        focusTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { focused = false; recenter += 1 }
        }
    }

    // MARK: Floating controls

    /// Top block (hole bar, boxes, strip) pinned to the top and bottom block (3D pad, swing button, score dock)
    /// pinned to the bottom as two layers, so on a short phone they can't push each other off the screen.
    private func overlays(_ hole: Hole) -> some View {
        ZStack {
            // Where the tour points for "tap to measure": the open middle of the hole.
            Color.clear.frame(width: 220, height: 150).tourTarget("map").allowsHitTesting(false)
            VStack(spacing: 0) {
                topBlock(hole)
                Spacer(minLength: 0)
            }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                bottomBlock(hole)
            }
        }
    }

    /// Hole bar across the top; under it, To pin and Shots on the left, the button strip (Help first) on the right,
    /// and the measure readout between them, so nothing overlaps on any 6.1-6.9" phone.
    @ViewBuilder private func topBlock(_ hole: Hole) -> some View {
        VStack(spacing: 8) {
            HoleBar(hole: hole, onPick: { showPicker = true })
                .tourTarget("holebar")
                .background(GeometryReader { g in Color.clear.onAppear { barBottom = g.frame(in: .global).maxY }
                    .onChange(of: g.frame(in: .global).maxY) { _, y in barBottom = y } })
            if let alert = model.lightningAlert { LightningBanner(alert: alert) }
            HStack(alignment: .top, spacing: 8) {
                sideBoxes(hole)
                    .background(GeometryReader { g in Color.clear.onAppear { topBottom = g.frame(in: .global).maxY }
                        .onChange(of: g.frame(in: .global).maxY) { _, y in topBottom = y } })
                VStack(spacing: 8) {
                    // 3D tap-to-measure result, between the panels where it can't be covered.
                    if is3D, let r = view3D.rangefinder {
                        RangefinderBadge(result: r, viewing: view3D.viewing,
                                         onView: { view3D.lookFrom(r.spot, green: hole.green) },
                                         onCloseView: { view3D.endView() },
                                         onClose: { view3D.rangefinder = nil })
                        .tourTarget("rangefinder")
                    }
                    if slopeShown, slopeOn3D, slopeMaps[hole.number] != nil {
                        SlopeLegend { slopeOn = false; slopeHiddenHole = hole.number }
                    } else if slopeShown, let map = slopeMaps[hole.number] {
                        GreenSlopeCard(map: map, facing: Geo.bearing(model.location.isOnCourse ? model.gps! : hole.tee(model.tee).coordinate, hole.green)) {
                            slopeOn = false; slopeHiddenHole = hole.number
                        }
                    }
                    if model.longestToday > 0 { LongestPill(yards: model.longestToday) }
                    // On the green: anyone can ask for the pin to be moved to where they stand.
                    if !model.isAdmin, tourShowPin || (model.location.isOnCourse && (model.yardsToPin ?? 999) <= 25) {
                        Button { showPinRequest = true } label: {
                            Label("Pin moved? Request new pin", systemImage: "flag.badge.ellipsis")
                                .font(.system(size: 13, weight: .heavy)).foregroundStyle(MG.cream)
                                .padding(.horizontal, 10).padding(.vertical, 6).mgPanel(radius: 12)
                        }
                        .tapSound(.click)
                        .tourTarget("pinrequest")
                    }
                }
                .frame(maxWidth: .infinity)
                edgeStrip
                    // While the hole loads, the map's buttons wait, dimmed (owner's P9).
                    .opacity(loading3D ? 0.35 : 1)
                    .allowsHitTesting(!loading3D)
            }
        }
        .padding(.horizontal, 10)
        .background(GeometryReader { g in Color.clear.onAppear { topHeight = g.size.height }
            .onChange(of: g.size.height) { _, h in topHeight = h } })
    }

    @ViewBuilder private func bottomBlock(_ hole: Hole) -> some View {
            Group {
                if is3D, view3D.scene != nil || loading3D {
                    Hole3DControls(controller: view3D, dimmed: loading3D) {
                        if !model.holeComplete { SwingButton().tourTarget("swing") }
                    }
                } else {
                    HStack(alignment: .bottom) {
                        if !is3D { recenterButton }
                        Spacer(minLength: 6)
                        if !model.holeComplete { SwingButton().tourTarget("swing") }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .background(GeometryReader { g in Color.clear.onAppear { bottomTop = g.frame(in: .global).minY }
                .onChange(of: g.frame(in: .global).minY) { _, y in bottomTop = y } })

            dock(hole)
    }

    /// Satellite map only: frame the hole again.
    private var recenterButton: some View {
                        Button { recenter += 1 } label: {
                            Image(systemName: "scope").font(.system(size: 20, weight: .bold)).foregroundStyle(MG.gold)
                                .frame(width: 52, height: 52).mgPanel(radius: 26, border: MG.gold)
                        }
                        .tapSound(.mapbutton)
                        .accessibilityLabel("Recenter the hole")
    }

    private func sideBoxes(_ hole: Hole) -> some View {
        VStack(spacing: 8) {
            // To pin
            VStack(spacing: 2) {
                MGLabel(text: "⛳ To pin")
                if let d = model.yardsToPin {
                    let t = Dist.parts(d)
                    Text(t.value).font(.system(size: 44, weight: .heavy, design: .rounded)).foregroundStyle(MG.gold)
                        .minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText()).animation(.snappy, value: d)
                    Text(t.unit).font(.system(size: 14, weight: .semibold)).foregroundStyle(MG.cream)
                        .tourTarget("topinnum")
                } else {
                    Text("—").font(.system(size: 36, weight: .heavy)).foregroundStyle(MG.muted)
                    Text("No GPS")
                        .font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
                        .foregroundStyle(MG.mist)
                }
                if model.yardsToFront != nil || model.yardsToBack != nil {
                    HStack(spacing: 4) {
                        Text("F \(model.yardsToFront.map { Dist.bareShort($0) } ?? "—")").foregroundStyle(MG.player)
                        Text("·").foregroundStyle(MG.mist.opacity(0.5))
                        Text("B \(model.yardsToBack.map { Dist.bareShort($0) } ?? "—")").foregroundStyle(MG.mist)
                    }
                    .font(.system(size: 14, weight: .bold))
                    .tourTarget("frontback")
                }
                // Plays-like right under the real distance when wind, slope or heat change it (owner's P5); tap for why.
                if let p = model.playsLike, model.yardsToPin != nil, abs(p.adjustment) >= 2 {
                    Button { showPlaysLike.toggle() } label: {
                        HStack(spacing: 3) {
                            Text("Plays").font(.system(size: 12, weight: .bold))
                            Text(Dist.bareShort(p.yards)).font(.system(size: 18, weight: .heavy, design: .rounded)).fixedSize()
                            Image(systemName: "info.circle").font(.system(size: 10, weight: .bold))
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(MG.amber)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(MG.amber.opacity(0.14), in: Capsule())
                    }
                    .tapSound(.click)
                    .popover(isPresented: $showPlaysLike) { PlaysLikeDetail(p: p).presentationCompactAdaptation(.popover) }
                    .accessibilityLabel("Plays like \(Dist.spoken(p.yards)). Tap for the breakdown")
                    .tourTarget("playslike")
                }
                // Club suggestion (change list 10), like the Watch: always shown, updates as you walk.
                if clubSuggestOn, !tournamentMode, let c = model.clubSuggestionHere {
                    VStack(spacing: 0) {
                        Text("Suggested").font(.system(size: 9, weight: .heavy)).foregroundStyle(MG.mist).textCase(.uppercase)
                        Text(c.label).font(.system(size: 16, weight: .heavy)).foregroundStyle(MG.cream)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(MG.gold.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Suggested club: \(c.spokenName)")
                    .tourTarget("clubsuggest")
                }
                if let age = model.pinAge {
                    Text("Pin \(age)").font(.system(size: 10, weight: .bold)).foregroundStyle(MG.mist.opacity(0.7))
                }
            }
            .padding(.vertical, 7).padding(.horizontal, 6)
            .frame(width: 118)
            .mgPanel(radius: 16)
            .accessibilityElement(children: .combine)
            .tourTarget("topin")

            // Shots
            VStack(spacing: 4) {
                MGLabel(text: model.holeShots.isEmpty ? "Shots" : "Shots · \(model.holeShots.count)")
                if model.holeShots.isEmpty {
                    Capsule().fill(MG.muted).frame(width: 34, height: 3).padding(.vertical, 10)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(model.holeShots.enumerated()), id: \.offset) { i, s in
                                HStack {
                                    Text("#\(i + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist.opacity(0.6))
                                    Spacer()
                                    Text(Dist.parts(s.yards).value).font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.player)
                                    Text(Dist.parts(s.yards).short).font(.system(size: 10)).foregroundStyle(MG.mist.opacity(0.5))
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .frame(maxHeight: 96)
                }
            }
            .padding(.vertical, 7).padding(.horizontal, 8)
            .frame(width: 118)
            .mgPanel(radius: 16)

            if model.playing {
                Button { askPause = true } label: {
                    Label(model.paused ? "Paused" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 13, weight: .heavy)).foregroundStyle(MG.cream)
                        .frame(width: 118, height: 34).mgPanel(radius: 12)
                }
                .tapSound(.click)
                .accessibilityLabel(model.paused ? "Round paused. Tap to continue or end it" : "Pause or end this round")
                .confirmationDialog(model.paused ? "This round is paused" : "Pause or end this round?", isPresented: $askPause, titleVisibility: .visible) {
                    if model.paused {
                        Button("Continue this round") { model.resumeRound() }
                    } else {
                        Button("Pause this round") { model.pauseRound() }
                    }
                    Button("End round", role: .destructive) { onFinish() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(model.paused ? "Your scores are saved." : "Pause keeps your scores and shots for later, even another day.")
                }
            }

            if model.isAdmin {
                Button { showPinSetter = true } label: {
                    Text("📍 Set pin").font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.gold)
                        .frame(width: 118, height: 40).mgPanel(radius: 14)
                }
                .tapSound(.click)
                .accessibilityLabel("Set today's pin on hole \(hole.number)")
                .tourTarget("setpin")
            }
        }
    }

    private var edgeStrip: some View {
        VStack(spacing: 4) {
            stripButton(label: "Help", value: "?", valueColor: MG.gold, action: onHelp)
                .accessibilityLabel("How this app works")
                .tourTarget("help")
            if let w = model.weather {
                let t = w.feelsLikeF ?? w.tempF
                TempButton(temp: t) { showForecast = true }.tourTarget("temp")
            }
            if let wind = model.wind {
                // The arrow points where the wind really blows as the phone turns (compass); the hole's line without one.
                let heading = compass.heading ?? Geo.bearing(model.hole.tee(model.tee).coordinate, model.hole.green)
                stripButton(label: nil, value: "\(Int(wind.mph.rounded()))", icon: AnyView(
                    Image(systemName: "location.north.fill").font(.system(size: 13))
                        .rotationEffect(.degrees(wind.arrowDegrees(heading: heading)))
                        .animation(.easeOut(duration: 0.25), value: heading)
                        .foregroundStyle(MG.blue))) { if model.weather != nil { showWindCompass = true } else { showForecast = true } }
                    .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour")
                    .accessibilityHint("Shows the wind compass")
                    .tourTarget("wind")
            }
            if let w = model.weather {
                stripButton(label: "Rain", value: rainText(w.rainMinutes), valueColor: rainColor(w.rainMinutes)) { showForecast = true }
                    .tourTarget("rain")
            }
            // Opens the animated radar panel (owner, 2026-12-12) instead of tinting the Sat map.
            stripButton(label: "Radar", value: nil, icon: AnyView(Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 15)).foregroundStyle(MG.cream))) {
                showRadar = true
            }
            .tourTarget("radar")
            // One map button: shows the view you'd switch to.
            stripButton(label: is3D ? "Sat" : "3D", value: nil, icon: AnyView(Image(systemName: is3D ? "globe.americas.fill" : "cube.fill")
                .font(.system(size: 15)).foregroundStyle(MG.cream))) {
                model.radarOn = false
                if is3D { model.usageEvent("sat_view", hole: model.currentHole) }
                mapMode = is3D ? "2d" : "3d"
            }
            .accessibilityLabel(is3D ? "Show the satellite map" : "Show the 3D hole")
            .tourTarget("sat")
            stripButton(label: "Sound", value: nil, icon: AnyView(Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 14)).foregroundStyle(soundOn ? MG.cream : MG.muted))) {
                soundOn.toggle()
                if !soundOn { Speech.shared.stop() }
            }
            .accessibilityLabel(soundOn ? "Sound on. Tap to turn off" : "Sound off. Tap to turn on")
            .tourTarget("sound")
            // Simple moved off Play to More > Accessibility and Me (owner, 2026-12-14).
            // Slope always shows on the strip and always works, Tournament mode or not (owner, 2026-12-14).
            stripButton(label: "Slope", value: nil, icon: AnyView(Image(systemName: "chart.line.downtrend.xyaxis")
                .font(.system(size: 14)).foregroundStyle(slopeShown ? MG.gold : MG.cream)), on: slopeShown) {
                if slopeShown { slopeOn = false; slopeHiddenHole = model.currentHole } else {
                    slopeOn = true; slopeHiddenHole = nil; model.usageEvent("green_slope", hole: model.currentHole)
                }
            }
            .accessibilityLabel(slopeShown ? "Hide green slope" : "Show approximate green slope")
            .tourTarget("slope")
        }
        .frame(width: 54)
    }

    private func rainText(_ m: Int?) -> String {
        guard let m else { return "48h+" }
        if m == 0 { return "Now" }
        return m < 60 ? "\(m)m" : "\(Int((Double(m) / 60).rounded()))h"
    }

    private func rainColor(_ m: Int?) -> Color {
        guard let m else { return MG.mist }
        return m == 0 ? MG.red : m < 60 ? MG.amber : MG.mist
    }

    private func stripButton(label: String?, value: String?, valueColor: Color = MG.cream, icon: AnyView? = nil,
                             on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let icon { icon }
                if let label { MGLabel(text: label, color: on ? .black : MG.mist, size: 10) }
                if let value {
                    Text(value).font(.system(size: 16, weight: .heavy)).foregroundStyle(on ? .black : valueColor)
                        .minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            .frame(width: 54, height: 38)
            .mgPanel(radius: 12, border: on ? MG.gold : MG.gold.opacity(0.55), fill: on ? MG.gold : MG.deep.opacity(0.86))
        }
        .tapSound(.mapbutton)
    }

    // MARK: Score dock (while keeping score)

    @ViewBuilder private func dock(_ hole: Hole) -> some View {
        VStack(spacing: 6) {
            if model.scoring && model.holeComplete {
                if model.currentHole < model.roundHoles.upperBound {
                    Button { model.nextHole() } label: { Text("Hole \(model.currentHole + 1) →") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                } else {
                    Button(action: onFinish) { Text("🏁 Finish round") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                }
            }
            if model.scoring { scorePanel(hole) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .background(GeometryReader { g in Color.clear.onAppear { dockHeight = g.size.height + 60; dockTop = g.frame(in: .global).minY }
            .onChange(of: g.size.height) { _, h in dockHeight = h + 60 }
            .onChange(of: g.frame(in: .global).minY) { _, y in dockTop = y } })
    }

    private func scorePanel(_ hole: Hole) -> some View {
        let skipped = model.skipped.contains(hole.number)
        let score = model.displayScore
        let diff = score.map { $0 - hole.par }
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(MG.player).frame(width: 8, height: 8)
                Text("Score").font(.system(size: 16, weight: .bold)).foregroundStyle(MG.cream)
                if let d = diff, !skipped {
                    Text(RoundSummary.toParText(d)).font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(MG.scoreColor(d).opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(MG.scoreColor(d))
                }
                if skipped {
                    Text("picked up").font(.system(size: 14).italic()).foregroundStyle(MG.muted)
                } else if !confirmPickUp {
                    Button("pick up") { confirmPickUp = true }.font(.system(size: 13)).foregroundStyle(MG.mist)
                }
                Spacer(minLength: 0)
                if skipped {
                    Button("undo") { model.unskipHole() }.font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                } else {
                    HStack(spacing: 0) {
                        stepButton("minus") { model.adjustScore(-1) }.accessibilityLabel("Remove a stroke")
                        Text(score.map(String.init) ?? "·").font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.cream)
                            .frame(width: 40, height: 38).background(MG.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(MG.line, lineWidth: 0.5))
                        stepButton("plus") { model.adjustScore(1) }.accessibilityLabel("Add a stroke")
                    }
                }
            }
            if !skipped {
                Button { model.cupIn() } label: {
                    HStack(spacing: 6) {
                        Text("⛳ In the hole").font(.system(size: 16, weight: .heavy))
                        Text("\(model.scores[hole.number] ?? model.shotBasedScore)").font(.system(size: 20, weight: .black))
                            .padding(.horizontal, 7).background(.black.opacity(0.15), in: Capsule())
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 48)
                    .background(MG.gold, in: RoundedRectangle(cornerRadius: 12))
                }
                .tapSound(.click)
                .tourTarget("inhole")
                .accessibilityLabel("In the hole, score \(model.scores[hole.number] ?? model.shotBasedScore)")
            }
            if confirmPickUp {
                HStack(spacing: 8) {
                    Text("Pick up this hole?").font(.system(size: 15)).foregroundStyle(MG.mist)
                    Spacer()
                    Button("Pick up") { model.skipHole(); confirmPickUp = false }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(MG.red)
                    Button("Cancel") { confirmPickUp = false }.font(.system(size: 15)).foregroundStyle(MG.mist)
                }
            }
            if model.scores[hole.number] != nil { PuttsRow(hole: hole) }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .mgPanel(radius: 14, border: MG.line)
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(MG.gold)
                .frame(width: 38, height: 38)
        }
        .tapSound(.click)
    }
}

/// Optional putts under the score (an app extra the website doesn't have yet).
struct PuttsRow: View {
    @Environment(AppModel.self) private var model
    let hole: Hole
    var body: some View {
        let putts = model.putts[hole.number]
        let strokes = model.scores[hole.number]
        HStack {
            Text("Putts").font(.system(size: 14)).foregroundStyle(MG.mist)
            Text("optional").font(.system(size: 11)).foregroundStyle(MG.muted)
            Spacer()
            Button { model.setPutts(hole: hole.number, putts: putts.flatMap { $0 == 0 ? nil : $0 - 1 }) } label: {
                Image(systemName: "minus.circle").font(.system(size: 20))
            }
            .disabled(putts == nil)
            .accessibilityLabel("Remove a putt")
            Text(putts.map(String.init) ?? "–").font(.system(size: 17, weight: .bold)).frame(minWidth: 24).foregroundStyle(MG.cream)
            Button { model.setPutts(hole: hole.number, putts: (putts ?? 1) + 1) } label: {
                Image(systemName: "plus.circle").font(.system(size: 20))
            }
            .disabled((putts ?? 0) >= (strokes ?? 0))
            .accessibilityLabel("Add a putt")
        }
        .foregroundStyle(MG.gold)
    }
}

/// "‹  Hole 1 · Par 5 / 491 yds · Change ▾  ›" across the top. The arrows flash gently in turn every 1.5 s
/// (inverse colours) so it's clear you can step between holes.
struct HoleBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let hole: Hole
    var onPick: () -> Void
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.5)) { t in
            let tick = Int(t.date.timeIntervalSinceReferenceDate / 1.5) % 2
            HStack(spacing: 0) {
                arrow("chevron.left", enabled: model.currentHole > model.roundHoles.lowerBound, lit: !reduceMotion && tick == 0) { model.previousHole() }
                    .accessibilityLabel("Previous hole")
                    .tourTarget("holeprev")
                Button(action: onPick) {
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Text("Hole \(hole.number)").foregroundStyle(MG.gold)
                            Text("· Par \(hole.par)").foregroundStyle(MG.cream).font(MG.title(17))
                        }
                        .font(MG.title(21))
                        Text("\(hole.tee(model.tee).yards) yds · Change ▾").font(.system(size: 13, weight: .semibold)).foregroundStyle(MG.cream)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .tapSound(.click)
                .accessibilityLabel("Hole \(hole.number), par \(hole.par), \(hole.tee(model.tee).yards) yards. Change hole")
                .tourTarget("holechange")
                arrow("chevron.right", enabled: model.currentHole < model.roundHoles.upperBound, lit: !reduceMotion && tick == 1) { model.nextHole() }
                    .accessibilityLabel("Next hole")
                    .tourTarget("holenext")
            }
            .padding(4)
            .frame(height: 54)
            .mgPanel(radius: 18, border: MG.gold)
        }
    }

    private func arrow(_ icon: String, enabled: Bool, lit: Bool, _ action: @escaping () -> Void) -> some View {
        let on = enabled && lit
        return Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .heavy))
                .foregroundStyle(!enabled ? MG.muted.opacity(0.5) : on ? MG.deep : MG.cream)
                .frame(width: 46, height: 46)
                .background(on ? MG.cream : MG.deep.opacity(0.0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(MG.gold.opacity(enabled ? 0.5 : 0.15), lineWidth: 1))
                .animation(.easeInOut(duration: 0.5), value: on)
        }
        .tapSound(.click)
        .disabled(!enabled)
    }
}

/// Feels-like temperature on the strip: below 70 blue, 70-79 normal, 80-89 orange, 90+ red with a slow flash and a
/// "Stay hydrated" hint.
struct TempButton: View {
    let temp: Int
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static func color(_ t: Int) -> Color {
        t >= 90 ? Color(red: 1, green: 0.32, blue: 0.29) : t >= 80 ? Color(red: 1, green: 0.62, blue: 0.2)
            : t < 70 ? MG.blue : MG.cream
    }
    var body: some View {
        Button(action: action) {
            TimelineView(.periodic(from: .now, by: 0.9)) { tl in
                let dim = temp >= 90 && !reduceMotion && Int(tl.date.timeIntervalSinceReferenceDate / 0.9) % 2 == 1
                VStack(spacing: 0) {
                    MGLabel(text: "Feels", color: MG.mist, size: 9)
                    Text("\(temp)°").font(.system(size: 17, weight: .heavy)).foregroundStyle(Self.color(temp))
                        .opacity(dim ? 0.35 : 1).animation(.easeInOut(duration: 0.8), value: dim)
                    if temp >= 90 { Text("Stay hydrated").font(.system(size: 6.5, weight: .heavy)).foregroundStyle(MG.cream).lineLimit(1) }
                }
                .frame(width: 54, height: 44)
                .mgPanel(radius: 13, border: temp >= 90 ? Self.color(temp) : MG.gold.opacity(0.55))
            }
        }
        .tapSound(.click)
        .accessibilityLabel("Feels like \(temp) degrees" + (temp >= 90 ? ". Very hot, stay hydrated" : ""))
    }
}

/// Distances: whole yards up to 999, then miles with one decimal ("1.4 mi").
typealias Dist = DistanceText

/// Compass heading for the wind arrow (true north when available).
@MainActor
@Observable
final class Compass: NSObject, CLLocationManagerDelegate {
    private(set) var heading: Double?
    private let manager = CLLocationManager()
    func start() {
        guard CLLocationManager.headingAvailable() else { return }
        manager.delegate = self
        manager.headingFilter = 3
        manager.startUpdatingHeading()
    }
    func stop() { manager.stopUpdatingHeading() }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) {
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        Task { @MainActor in self.heading = v }
    }
}

/// "🏆 LONGEST TODAY 247 yds"
struct LongestPill: View {
    let yards: Int
    var body: some View {
        VStack(spacing: 0) {
            Text("🏆 LONGEST TODAY").font(.system(size: 10, weight: .heavy)).foregroundStyle(MG.cream)
            Text(Dist.parts(yards).value).font(.system(size: 20, weight: .black)).foregroundStyle(MG.gold)
            + Text(" " + Dist.parts(yards).short).font(.system(size: 12)).foregroundStyle(MG.cream)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .mgPanel(radius: 14)
    }
}

/// The big gold ball: "Tap before swing", then "Tap at ball".
struct SwingButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let hasGPS = model.gps != nil
        let active = model.shotFrom != nil
        Button { model.markShot() } label: {
            ZStack {
                if hasGPS && !active {
                    // Website "swing-idle": every 0.6 s it swaps between gold "TAP BEFORE SWING" and the
                    // Miles Grant 1972 golf ball on dark green.
                    TimelineView(.periodic(from: .now, by: 0.6)) { t in
                        let ball = Int(t.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 1
                        ZStack {
                            Circle().fill(MG.gold)
                            Text("TAP\nBEFORE\nSWING").font(.system(size: 18, weight: .black)).foregroundStyle(.black)
                                .multilineTextAlignment(.center)
                            if ball {
                                // The other frame of the flash is yellow in both states (owner's P12, 2026-12-13).
                                Circle().fill(RadialGradient(colors: [Color(red: 0.96, green: 0.86, blue: 0.51), MG.gold],
                                                             center: .center, startRadius: 0, endRadius: 56))
                                GolfBallView(logo: true).frame(width: 96, height: 96)
                            }
                        }
                    }
                } else if active {
                    // After the first tap it keeps flashing: TAP AT BALL, then the ball, every 0.6 s.
                    TimelineView(.periodic(from: .now, by: 0.6)) { t in
                        let ball = Int(t.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 1
                        ZStack {
                            Circle().fill(MG.player)
                            Text("TAP AT\nBALL").font(.system(size: 19, weight: .black)).foregroundStyle(.black)
                                .multilineTextAlignment(.center)
                            if ball {
                                // The other frame of the flash is yellow in both states (owner's P12, 2026-12-13).
                                Circle().fill(RadialGradient(colors: [Color(red: 0.96, green: 0.86, blue: 0.51), MG.gold],
                                                             center: .center, startRadius: 0, endRadius: 56))
                                GolfBallView(logo: true).frame(width: 96, height: 96)
                            }
                        }
                    }
                } else {
                    Circle().fill(MG.deep)
                    GolfBallView(logo: false).frame(width: 96, height: 96)
                    Text(model.location.coordinate == nil ? "Finding GPS…" : "No GPS")
                        .font(.system(size: 15, weight: .black)).foregroundStyle(Color(red: 0.753, green: 0.149, blue: 0.176))
                        .shadow(color: .white, radius: 1.5)
                }
            }
            .frame(width: 112, height: 112)
            .clipShape(Circle())
            .overlay(Circle().stroke(active ? .white : MG.gold, lineWidth: 4))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        }
        .tapSound(.click)
        .disabled(!hasGPS)
        .accessibilityLabel(active ? "Tap at your ball" : "Tap before swing")
    }
}

/// The website's Miles Grant golf ball (GolfBall.jsx): a dimpled white ball with "Miles Grant" and "1972"
/// (the year the course opened), drawn in code so it stays sharp at any size.
struct GolfBallView: View {
    var logo = true
    private static let dimples: [(x: Double, y: Double, r: Double, z: Double, ang: Double)] = {
        var out: [(Double, Double, Double, Double, Double)] = []
        let n = 420, golden = Double.pi * (3 - 5.0.squareRoot())
        for i in 0..<n {
            let y = 1 - Double(i) / Double(n - 1) * 2, r = (1 - y * y).squareRoot(), th = golden * Double(i)
            let x = cos(th) * r, z = sin(th) * r
            guard z >= 0.08 else { continue }
            let px = x * 0.94, py = -y * 0.94
            out.append((px, py, 0.066 * (0.9 + 0.1 * Double((i * 7) % 3)), z, atan2(py, px) + .pi / 2))
        }
        return out
    }()

    var body: some View {
        Canvas { ctx, size in
            let R = min(size.width, size.height) / 2 * 0.96
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let ball = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R))
            ctx.fill(ball, with: .radialGradient(Gradient(stops: [
                .init(color: .white, location: 0), .init(color: Color(white: 0.965), location: 0.45),
                .init(color: Color(white: 0.87), location: 0.78), .init(color: Color(white: 0.67), location: 1)]),
                center: CGPoint(x: c.x - 0.36 * R, y: c.y - 0.42 * R), startRadius: 0, endRadius: 2.2 * R))
            var inner = ctx
            inner.clip(to: ball)
            for d in Self.dimples {
                var dc = inner
                dc.translateBy(x: c.x + d.x * R, y: c.y + d.y * R)
                dc.rotate(by: .radians(d.ang))
                let rx = d.r * R, ry = d.r * R * d.z
                dc.opacity = 0.35 + 0.65 * d.z
                dc.fill(Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry)), with: .color(Color(white: 0.6).opacity(0.45)))
            }
            if logo {
                let k = R / 100
                ctx.draw(Text("MG GOLF").font(.system(size: 27 * k, weight: .bold, design: .serif).italic())
                            .foregroundColor(Color(red: 0.059, green: 0.231, blue: 0.133)),
                         at: CGPoint(x: c.x, y: c.y - 24 * k))
                var line = Path(); line.move(to: CGPoint(x: c.x - 46 * k, y: c.y - 4 * k)); line.addLine(to: CGPoint(x: c.x + 46 * k, y: c.y - 4 * k))
                ctx.stroke(line, with: .color(Color(red: 0.722, green: 0.576, blue: 0.184)), lineWidth: 2.2 * k)
                ctx.draw(Text("1972").font(.system(size: 40 * k, weight: .heavy)).foregroundColor(Color(red: 0.753, green: 0.149, blue: 0.176)),
                         at: CGPoint(x: c.x, y: c.y + 26 * k))
            }
            ctx.fill(ball, with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.82), .init(color: Color.black.opacity(0.3), location: 1)]),
                                                  center: c, startRadius: 0, endRadius: R))
            var shine = ctx
            shine.translateBy(x: c.x - 0.36 * R, y: c.y - 0.44 * R)
            shine.rotate(by: .degrees(-35))
            shine.opacity = 0.55
            shine.fill(Path(ellipseIn: CGRect(x: -0.22 * R, y: -0.13 * R, width: 0.44 * R, height: 0.26 * R)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}

/// The shot result after TAP AT BALL (closes itself after 7 seconds, or on a tap): real grass behind big numbers,
/// a cheer that grows with the distance, and at most one bit of praise ("Longest shot today!").
struct ShotFlashView: View {
    let info: ShotFlashInfo
    var onClose: () -> Void
    @State private var shown = false

    private var cheer: String {
        guard info.toPin != nil else { return "Shot measured" }
        switch info.yards {
        case 250...: return "What a bomb!"
        case 200..<250: return "Huge shot!"
        case 150..<200: return "Great strike!"
        case 100..<150: return "Nice shot!"
        case 30..<100: return "Good one!"
        default: return "Nice touch!"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 4) {
                Text("SHOT \(info.shotNumber)").font(.system(size: 13, weight: .heavy)).tracking(2).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 4).background(MG.gold, in: Capsule())
                Text(cheer).font(MG.title(30)).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                    .padding(.top, 4)
                if info.toPin != nil {
                    Text(Dist.parts(info.yards).value)
                        .font(.system(size: 112, weight: .black, design: .rounded)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
                        .scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(Dist.parts(info.yards).unit.uppercased()).font(.system(size: 18, weight: .heavy)).tracking(3)
                        .foregroundStyle(MG.cream).padding(.top, -10)
                } else {
                    Text("Not on the course").font(.system(size: 30, weight: .black)).foregroundStyle(.white).padding(.vertical, 20)
                }
                if let c = info.callout {
                    Label(c, systemImage: c.contains("ever") ? "star.fill" : "trophy.fill")
                        .font(.system(size: 19, weight: .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(LinearGradient(colors: [MG.amber, MG.gold], startPoint: .top, endPoint: .bottom), in: Capsule())
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        .padding(.top, 6)
                        .scaleEffect(shown ? 1 : 0.4)
                }
                if let toPin = info.toPin {
                    Text("\(Dist.text(toPin)) to the pin").font(.system(size: 22, weight: .heavy)).foregroundStyle(MG.gold)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(.top, 10)
                }
                Text("Tap anywhere to close").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
            }
            .padding(.vertical, 26).padding(.horizontal, 22)
            .frame(maxWidth: 340)
            .background { GrassBackground(scrim: 0.12) }
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(LinearGradient(colors: [MG.amber, MG.gold.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 3))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 20, y: 8)
            .onTapGesture(perform: onClose)
            if info.callout != nil { ConfettiView().ignoresSafeArea() }
        }
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { shown = true } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }
}

/// Plays-like breakdown ("+4 uphill · +6 into the wind").
struct PlaysLikeDetail: View {
    let p: PlaysLike
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Plays like \(Dist.bareShort(p.yards))").font(.headline).foregroundStyle(MG.gold)
            Text("\(Dist.text(p.actualYards)) actual").font(.subheadline).foregroundStyle(.secondary)
            ForEach(p.breakdown + (p.aimHint.map { [$0] } ?? []), id: \.self) { Text($0).font(.body) }
            Text("Counts slope, wind and temperature.").font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(minWidth: 220)
    }
}

/// The 3D tap-to-measure readout, stacked to fit between the side panels: "152 from you", "148 to pin · plays 155",
/// and a "View from here" button that flashes every 1.25 s. While viewing, the button becomes ✕ to close the view.
struct RangefinderBadge: View {
    let result: Hole3DController.Rangefinder
    var viewing: Bool
    var onView: () -> Void
    var onCloseView: () -> Void
    var onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Dist.parts(result.fromYou).value).font(.system(size: 22, weight: .heavy)).foregroundStyle(MG.amber)
                        Text(result.fromTee ? "from tee" : "from you").font(.system(size: 11, weight: .semibold)).foregroundStyle(MG.mist)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(result.toPin)").font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.player)
                        Text("to pin").font(.system(size: 11, weight: .semibold)).foregroundStyle(MG.mist)
                    }
                    if let p = result.playsLike {
                        Text("plays \(p)").font(.system(size: 12, weight: .heavy)).foregroundStyle(MG.amber)
                    }
                }
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(MG.mist)
                        .frame(width: 26, height: 26)
                }
                .tapSound(.click)
                .accessibilityLabel("Clear the measurement")
            }
            if viewing {
                Button(action: onCloseView) {
                    Label("Close view", systemImage: "xmark.circle.fill").font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(MG.cream).frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(MG.deep, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(MG.gold, lineWidth: 1))
                }
                .tapSound(.click)
                .accessibilityLabel("Close the view and go back above the hole")
                .tourTarget("viewfrom")
            } else {
                Button(action: onView) {
                    TimelineView(.periodic(from: .now, by: 1.25)) { t in
                        let off = !reduceMotion && Int(t.date.timeIntervalSinceReferenceDate / 1.25) % 2 == 1
                        Label("View from here", systemImage: "eye.fill").font(.system(size: 13, weight: .heavy))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(off ? MG.goldSoft : .black).frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(off ? MG.deep : MG.goldSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(MG.goldSoft, lineWidth: 1))
                            .animation(.easeInOut(duration: 0.3), value: off)
                    }
                }
                .tapSound(.whoosh)
                .accessibilityLabel("View from this spot toward the flag")
                .tourTarget("viewfrom")
            }
        }
        .padding(.leading, 10).padding(.trailing, 4).padding(.top, 6).padding(.bottom, 8)
        .frame(maxWidth: 190)
        .mgPanel(radius: 14, border: MG.gold)
        .accessibilityElement(children: .contain)
    }
}

/// Quick club picker after TAP AT BALL (club tracking on).
struct ClubPicker: View {
    /// The suggested club for this shot, shown picked out (change list 10).
    var suggested: Club? = nil
    var onPick: (Club?) -> Void
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 12) {
                Text("Which club?").font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.cream)
                if let s = suggested {
                    Text("Suggested: \(s.label)").font(.system(size: 14, weight: .bold)).foregroundStyle(MG.mist)
                }
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(ClubLog.picker) { c in
                        let pick = c == suggested
                        Button { onPick(c) } label: {
                            Text(c == .driver ? "Dr" : c == .hybrid ? "Hy" : c == .putter ? "Putt" : c.label)
                                .font(.system(size: 17, weight: .heavy)).foregroundStyle(pick ? MG.deep : .black)
                                .frame(maxWidth: .infinity).frame(height: 46)
                                .background(pick ? MG.cream : MG.gold, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(pick ? .white : .clear, lineWidth: 3))
                                .overlay(alignment: .topTrailing) {
                                    if pick { Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(.green).offset(x: 4, y: -4) }
                                }
                        }
                        .tapSound(.click)
                        .accessibilityLabel(pick ? "\(c.label), suggested" : c.label)
                    }
                }
                Button("Skip") { onPick(nil) }.font(.system(size: 16, weight: .bold)).foregroundStyle(MG.mist)
            }
            .padding(16)
            .mgPanel(radius: 20, border: MG.gold, fill: MG.deep.opacity(0.96))
            .padding(.horizontal, 12).padding(.bottom, 90)
        }
    }
}

/// "Don't show again" under the stop button (owner, change list 9). Its own big hit area: ticking it never stops
/// the flight.
struct DontShowAgainBox: View {
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(on ? MG.gold : .white)
                Text("Don't show again").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 18).frame(minHeight: 48)
            .background(.black.opacity(0.55), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .tapSound(.click)
        .accessibilityLabel("Don't show the fly-through again")
        .accessibilityValue(on ? "Ticked" : "Not ticked")
        .accessibilityHint("Turns off the automatic fly-through when a hole opens. Me, Settings turns it back on.")
    }
}

/// The only control while a fly-through plays (owner, change list 8): one big "Tap to stop flyby" button, centred at
/// the top of the screen for the whole flight. Play hides every other button while it shows. It replaces the
/// one-second see-through layer from change list 6.
struct FlyStopButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Tap to stop flyby", systemImage: "stop.fill")
                .font(.system(size: 20, weight: .heavy)).foregroundStyle(.black)
                .padding(.horizontal, 28).frame(minHeight: 58)
                .background(MG.gold, in: Capsule())
                .overlay(Capsule().stroke(.white, lineWidth: 1.5))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .tapSound(.click)
        .accessibilityLabel("Stop the flyby")
        .accessibilityHint("Goes to the whole hole")
    }
}

/// The wind compass over the hole (owner, change list 12): the Weather tab's dial that turns with the phone, big in the
/// middle of the screen. Tap anywhere to close; it closes by itself after 5 seconds.
struct WindCompassOverlay: View {
    let weather: CourseWeather
    let heading: Double?
    var onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                WindDial(mph: weather.windMph, gust: weather.gustMph, from: weather.windFrom, heading: heading)
                    .frame(width: 150, height: 150)   // the dial is drawn for 150 pt
                    .scaleEffect(260 / 150)
                    .frame(width: 260, height: 260)
                Text("Wind from the \(LightningRule.cardinal(weather.windFrom))").font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.cream)
                Text("Tap to close").font(.system(size: 13, weight: .semibold)).foregroundStyle(MG.mist)
            }
            .padding(24)
            .mgPanel(radius: 28, border: MG.gold)
        }
        .contentShape(Rectangle())
        .onTapGesture { onClose() }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Close") { onClose() }
        .task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { onClose() }
        }
    }
}
