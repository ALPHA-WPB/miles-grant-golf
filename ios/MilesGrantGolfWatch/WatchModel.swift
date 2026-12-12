import Foundation
import Observation
import WatchKit
import WidgetKit
import MGGKit

/// The Watch app's brain. Runs a whole round on its own (yardages, shot marking, at-ball distances, green view, map,
/// scoring, lightning) and keeps in step with the iPhone when it's around. All decisions live in MGGKit (pure,
/// tested): PlayStateMachine (main screen), SwingStream (swings), ShotTracker (shots), AutoScore/RoundCards (scores),
/// SyncedState (phone sync), LightningDisplay (lightning). This class wires them to the sensors and the screen.
@MainActor
@Observable
final class WatchModel {
    /// One model for the app, its Siri intents and the Action button.
    static let shared = WatchModel()

    // MARK: Data

    var course: Course
    let geometry: [Int: HoleGeometry]
    let terrain: [Int: HoleTerrain.Pair]
    private(set) var sync: SyncedState
    private(set) var play: PlayStateMachine
    private(set) var tracker: ShotTracker
    /// Penalties entered for holes not yet saved ("+1 penalty").
    private(set) var penalties: [Int: Int]
    private var swingLog: SwingFeatureLog
    /// Swing features of recent auto shots, until they're kept or undone (for tuning; no raw data).
    private var featuresByShot: [String: (SwingFeatures, SwingClass)] = [:]

    // MARK: Devices

    let location = LocationTracker()
    let workout = RoundWorkout.shared
    let sensors = SwingSensors()
    let strike = StrikeListener()
    let voice = VoiceOut()
    let activity = ActivityWatcher()
    private let link = WatchLink()

    // MARK: What the screens show

    var lightning = LightningDisplay()
    var lightningAlert: LightningRule.Alert?
    var wind: Wind?
    var phoneReachable = false
    /// "Shot 2 marked · Undo" and friends.
    var toast: Toast?
    /// The scoring card for this hole is up.
    var cardHole: Int?
    /// At ball is pulsing gold (the golfer stopped away from the last shot).
    var atBallFlashing = false
    /// The last At ball callout's sound check grade, shown under the result (beta).
    var lastStrike: StrikeGrade?
    var mapStyle: WatchMapStyle = .drawing
    /// The vertical page on screen.
    var page: WatchPage = .main
    /// Demo-only overrides (set by the DEBUG screenshot launch arguments; always nil in release builds).
    /// Kept outside `#if` because the @Observable macro does not handle conditional stored properties.
    var forcedScreen: MainScreen?
    var demoHere: Coordinate?

    struct Toast: Equatable, Identifiable {
        enum Kind: Equatable { case shot(String), pending(String), roundStarted, info }
        var id = UUID()
        var text: String
        var detail: String?
        var kind: Kind
        var until: Date
    }

    private init() {
        let c = Course.bundled()
        let geo = HoleGeometry.bundled(course: c)
        var saved = SyncedState.load()
        if let token = TokenStore().read() { saved.token = token }
        var p = PlayStateMachine(geometry: geo, hole: saved.currentHole, settings: saved.settings)
        p.roundActive = saved.round?.isActive == true
        var t = ShotTracker(course: c, log: saved.shots)
        t.rules.practiceWindow = 45
        t.rules.measureToNextSwing = saved.settings.autoMarkOnNextSwing
        p.shotSpot = t.shots.last?.location
        let log = Self.loadSwingLog()
        course = c
        geometry = geo
        terrain = HoleTerrain.bundled()
        sync = saved
        play = p
        tracker = t
        penalties = Self.loadPenalties()
        swingLog = log
        sensors.setThresholds(log.tuned())
    }

    // MARK: Derived

    var settings: WatchSettings { sync.settings }
    var clubs: ClubDistances { sync.clubs }
    var tee: TeeKind { sync.tee }
    var token: String? { sync.token }
    var roundActive: Bool { sync.round?.isActive == true }
    var roundPlayerId: String? { sync.round?.roundPlayerId }
    var currentHole: Int {
        get { play.hole }
        set { setHole(newValue) }
    }
    var hole: Hole { course.hole(play.hole) ?? course.holes[0] }
    var holeGeometry: HoleGeometry? { geometry[play.hole] }
    var screen: MainScreen {
        #if DEBUG
        if let forcedScreen { return forcedScreen }
        #endif
        return play.screen
    }

    /// Where the golfer is: GPS (or a fixed spot in DEBUG demo mode).
    var here: Coordinate? {
        #if DEBUG
        if let demoHere { return demoHere }
        #endif
        return location.coordinate
    }

    var isOnCourse: Bool { here.map(Course.isOnCourse) ?? false }

    /// Where yardages are measured from: GPS on the course, else the tee.
    var spot: Coordinate { here.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? hole.tee(tee).coordinate }

    var yardages: GreenYardages { course.yardages(from: spot, to: hole) }

    var playsLike: PlaysLike? {
        PlaysLike.compute(from: spot, to: hole.green, terrain: terrain[play.hole]?.hole, wind: wind)
    }

    var bearingToGreen: Double { Geo.bearing(spot, hole.green) }

    /// Shots on the current hole.
    var shots: [TrackedShot] { tracker.shots }
    /// The shot the golfer is about to hit (1 = tee shot).
    var shotNumber: Int { shots.count + (penalties[play.hole] ?? 0) + 1 }

    /// Live distance from the last shot spot.
    var fromLastShot: Int? {
        guard let from = play.shotSpot, let here else { return nil }
        return Int(Geo.yards(from, here).rounded())
    }

    var scores: [Int: Int] { sync.cards.strokes }
    var toPar: Int? { sync.cards.toPar(course: course) }

    /// The hole's score so far from what was tracked (and what the card will suggest).
    func guess(for n: Int) -> AutoScore.Guess? {
        guard let h = course.hole(n) else { return nil }
        return AutoScore.guess(shots: tracker.log.shots(hole: n),
                               penalties: penalties[n] ?? 0, hole: h, geometry: geometry[n])
    }

    // MARK: Start

    func start() async {
        #if DEBUG
        if applyDemoIfAsked() { return }
        #endif
        location.onFix = { [weak self] fix in self?.handle(fix) }
        location.start()
        activity.start()
        link.onSync = { [weak self] m in self?.merge(m) }
        link.onLegacy = { [weak self] s in self?.mergeLegacy(s) }
        link.onReachable = { [weak self] r in self?.phoneReachable = r }
        link.activate()
        sensors.onSwing = { [weak self] d, when in self?.swingDetected(d, at: when) }
        workout.onActiveChange = { [weak self] active in self?.workoutChanged(active) }
        if roundActive, !workout.isActive { await workout.recover() }
        async let pins: Void = pinsLoop()
        async let lightning: Void = lightningLoop()
        async let wind: Void = windLoop()
        async let complication: Void = complicationLoop()
        async let uploads: Void = uploadLoop()
        _ = await (pins, lightning, wind, complication, uploads)
    }

    // MARK: GPS -> main screen

    private var lastGoodFix: LocationTracker.Fix?

    private func handle(_ fix: LocationTracker.Fix) {
        guard FixQuality.isUsable(accuracy: fix.accuracy) else { return }
        lastGoodFix = fix
        let events = play.update(location: fix.coordinate, speed: fix.speed, activityMoving: activity.moving, at: fix.time)
        for e in events { handle(e) }
        if case .stopped = play.screen {} else { atBallFlashing = false }
    }

    private func handle(_ e: PlayStateMachine.Event) {
        switch e {
        case .flashAtBall:
            atBallFlashing = true
            WKInterfaceDevice.current().play(.directionUp)
        case .enteredGreen:
            if settings.autoGreenView { page = .main }
        case .holeFinished(let n):
            openCard(n)
        case .advance(let n):
            setHole(n, by: .auto)
        case .autoStartRound(let n):
            Task { await startRound(hole: n, auto: true) }
        }
    }

    /// A good spot to mark a shot: the current fix if it's good and fresh, else wait up to 3 s for one.
    func bestSpot() async -> Coordinate? {
        #if DEBUG
        if let demoHere { return demoHere }
        #endif
        func fresh() -> Coordinate? {
            guard let f = lastGoodFix, Date.now.timeIntervalSince(f.time) < 2.5 else { return nil }
            return f.coordinate
        }
        if let c = fresh() { return c }
        let deadline = Date.now.addingTimeInterval(FixQuality.waitSeconds)
        while Date.now < deadline {
            try? await Task.sleep(for: .milliseconds(250))
            if let c = fresh() { return c }
        }
        // Still nothing good: a good fix from the last 10 s, else none (never a bad fix).
        if let f = lastGoodFix, Date.now.timeIntervalSince(f.time) < 10 { return f.coordinate }
        return nil
    }

    // MARK: Swings

    private func swingDetected(_ d: SwingDetection, at when: Date) {
        guard roundActive, settings.autoSwingDetection, !play.movement.inCart else { return }
        Task { await recordSwing(d, at: when) }
    }

    private func recordSwing(_ d: SwingDetection, at when: Date) async {
        guard let spot = await bestSpot() else { return }
        var heard: StrikeSound.Result?
        if settings.microphone, d.swingClass == .full {
            heard = strike.check(impactUptime: d.time, fullSwing: true)
        }
        let impact = d.impact || heard?.hit == true
        let kind: TrackedShot.Kind = switch d.swingClass {
        case .full: .full
        case .partial: .chip
        case .putt: .putt
        case .notSwing: .full
        }
        let grade = heard.flatMap { StrikeSound.shownGrade($0) }
        let pending = d.swingClass != .full
        let info = ShotTracker.SwingInfo(kind: kind, impact: heard == nil ? d.impact : impact, confidence: d.confidence,
                                         strike: grade, pending: pending)
        let outcome = tracker.feed(swing: when, location: spot, info: info)
        switch outcome {
        case .added(let n), .replaced(let n):
            play.shotStarted(at: spot)
            atBallFlashing = false
            if let last = shots.last { featuresByShot[last.id] = (d.features, d.swingClass) }
            let isPutt = shots.last?.kind == .putt
            if pending {
                WKInterfaceDevice.current().play(.click)
                show(Toast(text: isPutt ? "Putt?" : "Chip?", detail: "Shot \(n)", kind: .pending(shots.last?.id ?? ""),
                           until: .now.addingTimeInterval(8)))
            } else {
                WKInterfaceDevice.current().play(.click)
                show(Toast(text: "Shot \(n) marked", detail: grade.map { "Sound check (beta): \($0.label)" },
                           kind: .shot(shots.last?.id ?? ""), until: .now.addingTimeInterval(5)))
            }
        case .swungMarked:
            if let grade { lastStrike = grade }
        case .ignored:
            break
        }
        shotsChanged()
    }

    /// Undo on the "Shot 2 marked" / "Chip?" toast: it wasn't a shot.
    func undoShot(_ id: String) {
        if let (f, c) = featuresByShot.removeValue(forKey: id) {
            swingLog.add(.init(features: f, swingClass: c, kept: false, at: .now))
            saveSwingLog()
        }
        tracker.delete(shotId: id)
        play.shotSpot = shots.last?.location
        toast = nil
        voice.noteInteraction()
        shotsChanged()
    }

    /// Confirm on the "Chip?" / "Putt?" toast.
    func confirmShot(_ id: String) {
        tracker.confirm(shotId: id)
        keepFeatures(id)
        toast = nil
        voice.noteInteraction()
        shotsChanged()
    }

    private func keepFeatures(_ id: String) {
        guard let (f, c) = featuresByShot.removeValue(forKey: id) else { return }
        swingLog.add(.init(features: f, swingClass: c, kept: true, at: .now))
        saveSwingLog()
        sensors.setThresholds(swingLog.tuned())
    }

    private func show(_ t: Toast) {
        toast = t
        let id = t.id
        Task {
            try? await Task.sleep(for: .seconds(max(0, t.until.timeIntervalSinceNow)))
            guard toast?.id == id else { return }
            // Not undone: the shot stays, its features help tune the thresholds.
            if case .shot(let shotId) = t.kind { keepFeatures(shotId) }
            toast = nil
        }
    }

    // MARK: At ball, tee mark, Action button

    /// The main button: "Tap at ball" on the tee (marks the tee shot), "At ball" elsewhere (measures the last shot,
    /// shows and says the result, and starts the next shot here).
    func atBallTapped() async {
        voice.noteInteraction()
        guard let spot = await bestSpot() else {
            WKInterfaceDevice.current().play(.failure)
            show(Toast(text: "Waiting for GPS", detail: nil, kind: .info, until: .now.addingTimeInterval(3)))
            return
        }
        if !roundActive { await startRound(hole: play.hole, auto: false) }
        let previous = shots.last
        let number = shots.count
        tracker.feed(mark: .now, location: spot)
        atBallFlashing = false
        guard let previous else {
            // Tee shot marked by hand.
            play.shotStarted(at: spot)
            WKInterfaceDevice.current().play(.click)
            show(Toast(text: "Shot 1 marked", detail: nil, kind: .info, until: .now.addingTimeInterval(3)))
            shotsChanged()
            return
        }
        let pl = PlaysLike.compute(from: spot, to: hole.green, terrain: terrain[play.hole]?.hole, wind: wind)
        let callout = ShotCallout.make(shotNumber: number, from: previous.location, ball: spot, hole: hole,
                                       playsLike: pl?.yards, clubs: clubs, strike: previous.strike)
        lastStrike = previous.strike
        play.atBall(callout, at: spot, now: .now)
        WKInterfaceDevice.current().play(.success)
        voice.speak(callout.spoken, settings: settings)
        shotsChanged()
    }

    /// Ultra Action button during a round (MarkShotIntent).
    func markShotFromButton() {
        Task { await atBallTapped() }
    }

    // MARK: Holes

    enum HoleChange { case manual, auto, phone }

    func setHole(_ n: Int, by: HoleChange = .manual) {
        let n = (n - 1 + 18) % 18 + 1
        guard n != play.hole else { return }
        play.setHole(n)
        tracker.holeChanged(to: n)
        play.shotSpot = tracker.shots.last?.location
        atBallFlashing = false
        if by != .phone { sync.setHole(n) }
        if by == .manual { WKInterfaceDevice.current().play(.click) }
        publishComplication()
        shotsChanged()
    }

    func step(_ d: Int) { setHole(play.hole + d) }

    // MARK: Scoring

    func openCard(_ n: Int) {
        cardHole = n
        page = .main
        WKInterfaceDevice.current().play(.notification)
    }

    func addPenalty(hole n: Int? = nil) {
        let h = n ?? play.hole
        penalties[h, default: 0] += 1
        savePenalties()
        voice.noteInteraction()
        WKInterfaceDevice.current().play(.click)
    }

    func removePenalty(hole n: Int? = nil) {
        let h = n ?? play.hole
        guard let p = penalties[h], p > 0 else { return }
        penalties[h] = p - 1
        savePenalties()
    }

    /// Save a hole's card (from the end-of-hole card or the Scorecard page).
    func saveCard(hole n: Int, strokes: Int, putts: Int?, penalties pen: Int, fairwayHit: Bool?, gir: Bool?) {
        let card = HoleCard(hole: n, strokes: max(1, min(HoleCard.maxStrokes, strokes)),
                            putts: putts.map { max(0, min(strokes, $0)) }, penalties: max(0, pen),
                            fairwayHit: fairwayHit, greenInRegulation: gir, editedAt: .now)
        sync.setCard(card)
        penalties[n] = pen
        savePenalties()
        save(); send(queued: true)
        Task { await postScores() }
        if cardHole == n {
            cardHole = nil
            play.cardClosed()
            if n == play.hole { setHole(n % 18 + 1, by: .auto) }
        }
        // The round is over once the hole before the start hole is saved (the 18th of the loop).
        if let r = sync.round, r.isActive {
            let last = (r.startHole + 16) % 18 + 1
            if n == last || sync.cards.cards.count >= 18 { Task { await endRound() } }
        }
    }

    /// Siri "I made a 5": strokes for the current hole.
    func setScore(_ strokes: Int) {
        let g = guess(for: play.hole)
        saveCard(hole: play.hole, strokes: strokes, putts: g?.putts, penalties: penalties[play.hole] ?? 0,
                 fairwayHit: g?.fairwayHit, gir: g?.greenInRegulation)
    }

    func dismissCard() {
        cardHole = nil
        play.cardClosed()
    }

    // MARK: Round

    func startRound(hole n: Int, auto: Bool) async {
        guard !roundActive else { return }
        _ = sync.startRound(hole: n)
        tracker = ShotTracker(course: course, log: sync.shots)
        tracker.rules.practiceWindow = 45
        tracker.rules.measureToNextSwing = settings.autoMarkOnNextSwing
        penalties = [:]; savePenalties()
        play.newRound()
        play.roundActive = true
        if n != play.hole { play.setHole(n) }
        save(); send(queued: true)
        if auto {
            WKInterfaceDevice.current().play(.start)
            show(Toast(text: "Round started", detail: "Hole \(n)", kind: .roundStarted, until: .now.addingTimeInterval(8)))
        }
        await roundSideEffectsOn()
    }

    /// The Action button's first press, or the iPhone asking the Watch to start the workout.
    func startRoundWorkout() async {
        if roundActive {
            if !workout.isActive { await workout.start() }
        } else {
            await startRound(hole: play.hole, auto: false)
        }
    }

    /// Undo on "Round started · Hole 1": no round after all (the workout is thrown away, not saved).
    func undoRoundStart() {
        sync.endRound()
        play.roundActive = false
        toast = nil
        workout.discard()
        roundSideEffectsOff()
        save(); send(queued: true)
    }

    func endRound() async {
        guard roundActive else { return }
        sync.endRound()
        play.roundActive = false
        save(); send(queued: true)
        await postScores()
        workout.end()
        roundSideEffectsOff()
    }

    private func roundSideEffectsOn() async {
        if !workout.isActive { await workout.start() }
        // Microphone: asked at the first round start; denied means motion only.
        if settings.microphone, await StrikeListener.requestPermission() { strike.start() }
        await LightningNotifier().requestPermission()
    }

    private func roundSideEffectsOff() {
        sensors.stop()
        strike.stop()
    }

    private func workoutChanged(_ active: Bool) {
        if active, settings.autoSwingDetection { sensors.start() }
        if !active { sensors.stop() }
    }

    /// Round page quick toggles.
    func setVoiceMuted(_ on: Bool) {
        sync.settings.setQuickToggles(voiceMuted: on)
        if on { voice.stop() }
        settingsChanged()
    }

    func setAutoSwing(_ on: Bool) {
        sync.settings.setQuickToggles(autoSwingDetection: on)
        if on, workout.isActive { sensors.start() } else if !on { sensors.stop() }
        settingsChanged()
    }

    private func settingsChanged() {
        play.settings = settings
        tracker.rules.measureToNextSwing = settings.autoMarkOnNextSwing
        save(); send(queued: false)
    }

    // MARK: Sync

    private func shotsChanged() {
        sync.setShots(tracker.log)
        save()
        send(queued: true)
    }

    private func send(queued: Bool) {
        link.send(sync.message(from: .watch), queued: queued)
    }

    private func save() { sync.save() }

    private func merge(_ m: WatchSync) {
        let ch = sync.merge(m)
        guard !ch.isEmpty else { return }
        if ch.contains(.token) {
            if let t = sync.token { TokenStore().save(t) } else { TokenStore().clear() }
        }
        if ch.contains(.settings) {
            play.settings = settings
            tracker.rules.measureToNextSwing = settings.autoMarkOnNextSwing
            if !settings.microphone { strike.stop() } else if roundActive { strike.start() }
            if !settings.autoSwingDetection { sensors.stop() } else if workout.isActive { sensors.start() }
        }
        if ch.contains(.shots) || ch.contains(.roundStarted) {
            tracker = ShotTracker(course: course, log: sync.shots)
            tracker.rules.practiceWindow = 45
            tracker.rules.measureToNextSwing = settings.autoMarkOnNextSwing
        }
        if ch.contains(.roundStarted) {
            penalties = [:]; savePenalties()
            play.newRound()
            play.roundActive = true
            Task { await roundSideEffectsOn() }
        }
        if ch.contains(.hole) { setHole(sync.currentHole, by: .phone) }
        if ch.contains(.roundEnded) {
            play.roundActive = false
            workout.end()
            roundSideEffectsOff()
        }
        save()
    }

    /// An iPhone app from before this build sends only the older context.
    private var legacyTrigger = RoundWorkoutTrigger.load()

    private func mergeLegacy(_ s: SyncState) {
        if s.token != sync.token {
            sync.token = s.token
            if let t = s.token { TokenStore().save(t) } else { TokenStore().clear() }
        }
        sync.tee = s.tee
        if let rp = s.roundPlayerId, roundActive, roundPlayerId == nil { sync.setRoundPlayerId(rp) }
        switch legacyTrigger.update(with: s, workoutActive: workout.isActive) {
        case .start: Task { await startRound(hole: s.currentHole, auto: false) }
        case .end: Task { await endRound() }
        case .none: break
        }
        legacyTrigger.save()
        save()
    }

    // MARK: Server (direct from the Watch on Wi-Fi/LTE)

    private func api() -> APIClient { APIClient(tokens: TokenStore()) }

    /// Posts holes not yet on the server (strokes only). The phone does this when it's reachable; the Watch does it
    /// itself when the phone isn't. Each hole's strokes are posted once by whichever gets there first.
    func postScores() async {
        guard !phoneReachable, token != nil, let rp = roundPlayerId else { return }
        for card in sync.cards.toPost(roundPlayerId: rp) {
            guard (try? await api().saveScore(roundPlayerId: rp, hole: card.hole, strokes: card.strokes)) != nil else { break }
            sync.cards.markPosted(roundPlayerId: rp, hole: card.hole, strokes: card.strokes)
        }
        save(); send(queued: true)
    }

    private func uploadLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(45))
            await postScores()
        }
    }

    private func pinsLoop() async {
        while !Task.isCancelled {
            if let pins = try? await api().pins() { course.apply(pins: pins); tracker.update(course: course) }
            try? await Task.sleep(for: .seconds(900))
        }
    }

    /// Lightning every minute, fetched by the Watch itself (through the phone when it's near, else Wi-Fi/LTE).
    private func lightningLoop() async {
        while !Task.isCancelled {
            if let r = try? await api().lightning(), r.ok {
                updateLightning(LightningRule.alert(from: r.strikes ?? []))
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func updateLightning(_ alert: LightningRule.Alert?) {
        lightningAlert = alert
        let events = lightning.update(alert)
        // One standard alert at most: the glow's alert covers the first tap if both come at once.
        if events.contains(.glow) {
            WKInterfaceDevice.current().play(.notification)
        } else if events.contains(.tap) {
            WKInterfaceDevice.current().play(.click)
        }
    }

    func dismissLightningGlow() {
        lightning.dismissGlow()
        voice.noteInteraction()
    }

    private func windLoop() async {
        while !Task.isCancelled {
            if let w = try? await Wind.fetch() { wind = w }
            try? await Task.sleep(for: .seconds(600))
        }
    }

    // MARK: Complication

    private var publishedSnapshot = ComplicationSnapshot.load(from: ComplicationSnapshot.sharedDefaults)

    private func complicationLoop() async {
        while !Task.isCancelled {
            publishComplication()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func publishComplication() {
        let snap = ComplicationSnapshot(hole: hole.number, par: hole.par, yardages: yardages, live: isOnCourse, updated: .now)
        guard ComplicationSnapshot.shouldPublish(snap, over: publishedSnapshot) else { return }
        snap.save(to: ComplicationSnapshot.sharedDefaults)
        publishedSnapshot = snap
        WidgetCenter.shared.reloadTimelines(ofKind: "golf.milesgrant.yardage")
    }

    // MARK: Saved bits

    private static let penaltiesKey = "watchPenalties.v1"
    private static func loadPenalties() -> [Int: Int] {
        guard let d = UserDefaults.standard.data(forKey: penaltiesKey),
              let p = try? JSONDecoder().decode([Int: Int].self, from: d) else { return [:] }
        return p
    }
    private func savePenalties() {
        if let d = try? JSONEncoder().encode(penalties) { UserDefaults.standard.set(d, forKey: Self.penaltiesKey) }
    }

    private static let swingLogKey = "swingFeatures.v1"
    private static func loadSwingLog() -> SwingFeatureLog {
        guard let d = UserDefaults.standard.data(forKey: swingLogKey),
              let l = try? JSONDecoder().decode(SwingFeatureLog.self, from: d) else { return SwingFeatureLog() }
        return l
    }
    private func saveSwingLog() {
        if let d = try? JSONEncoder().encode(swingLog) { UserDefaults.standard.set(d, forKey: Self.swingLogKey) }
    }

    #if DEBUG
    /// Demo-only: put the model into a given state for screenshots.
    func demoSet(sync s: SyncedState, tracker t: ShotTracker, penalties p: [Int: Int] = [:]) {
        sync = s; tracker = t; penalties = p
        play = PlayStateMachine(geometry: geometry, hole: s.currentHole, settings: s.settings)
        play.roundActive = s.round?.isActive == true
        play.shotSpot = t.shots.last?.location
    }
    #endif
}

enum WatchPage: Hashable { case main, scorecard, map, round }
