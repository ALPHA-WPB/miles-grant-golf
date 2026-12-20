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
    var sync: SyncedState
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
    /// Ball here is pulsing gold (the golfer stopped away from the last shot).
    var atBallFlashing = false
    /// The shot button's two steps, like the iPhone: false shows "TAP BEFORE SWING", true (after that tap) shows "TAP
    /// AT BALL". Both taps mark the ball where the golfer stands (a repeat tap at the same ball is the same shot), so
    /// a golfer who only ever taps once per shot still gets every distance.
    var shotInFlight = false
    /// The full-screen list of 18 holes (tap "Hole N · Par N" on the main screen).
    var holePickerOpen = false
    private var refineTask: Task<Void, Never>?
    /// The last At ball callout's sound check grade, shown under the result (beta).
    var lastStrike: StrikeGrade?
    var mapStyle: WatchMapStyle = .drawing
    /// The vertical page on screen. Any page but the main one goes back to it after 8 s with no touch (A9).
    var page: WatchPage = .main { didSet { if page != oldValue { touch() } } }
    /// Last tap, swipe or Crown turn anywhere (for the 6-second return to the main screen).
    var autoReturn = AutoReturn(now: .now)
    /// The end-of-hole card's numbers as shown (saved as they are if the card times out).
    var cardDraft: CardDraft?
    /// The plain-words screen before one of Apple's permission prompts (A12). Exempt from the 6-second return.
    var permissionScreen: WatchPermission?
    var permissionPlan: PermissionPlan?
    var permissionDone: CheckedContinuation<Void, Never>?
    /// Swing-triggered microphone: open from the backswing until the swing is checked.
    var micWindow = MicWindow()
    var micGeneration = 0
    /// Demo-only overrides (set by the DEBUG screenshot launch arguments; always nil in release builds).
    /// Kept outside `#if` because the @Observable macro does not handle conditional stored properties.
    var forcedScreen: MainScreen?
    var demoHere: Coordinate?
    var demoWeakGPS = false

    struct CardDraft: Equatable {
        var hole: Int
        var strokes: Int
        var putts: Int
        var penalties: Int
        var fairway: Bool?
        var gir: Bool?
    }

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

    /// Yards from the golfer to today's pin (the website's pin, else the middle of the green), wherever the golfer is
    /// (A1). Nil without a location.
    var pinYards: Double? { here.map { Geo.yards($0, hole.green) } }
    /// The same, as shown: whole yards under 1,000, else miles (A2).
    var pinDistance: WatchDistance? { pinYards.map { WatchDistance(yards: $0) } }
    /// Front and back of the green from the golfer, when on the course.
    var frontBack: GreenYardages? { isOnCourse ? course.yardages(from: spot, to: hole) : nil }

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
        WatchVoice.lookUp()
        #if DEBUG
        if applyDemoIfAsked() { return }
        #endif
        location.onFix = { [weak self] fix in self?.handle(fix) }
        // Yardages need the location from the start (and the round starts by itself on the 1st or 10th tee), so its
        // explainer comes the first time the app opens; the others wait for the first round start.
        if PermissionStatus.isUndetermined(.location) { await explain([.location]) }
        location.start()
        activity.start()
        link.onSync = { [weak self] m in self?.merge(m) }
        link.onLegacy = { [weak self] s in self?.mergeLegacy(s) }
        link.onReachable = { [weak self] r in self?.phoneReachable = r }
        link.activate()
        sensors.onSwing = { [weak self] d, when in self?.swingDetected(d, at: when) }
        sensors.onBackswing = { [weak self] uptime in self?.backswingStarted(at: uptime) }
        workout.onActiveChange = { [weak self] active in self?.workoutChanged(active) }
        if roundActive, !workout.isActive { await workout.recover() }
        async let pins: Void = pinsLoop()
        async let lightning: Void = lightningLoop()
        async let wind: Void = windLoop()
        async let complication: Void = complicationLoop()
        async let uploads: Void = uploadLoop()
        async let autoReturn: Void = autoReturnLoop()
        refreshPermissionStates()
        _ = await (pins, lightning, wind, complication, uploads, autoReturn)
    }

    // MARK: GPS -> main screen

    private var lastGoodFix: LocationTracker.Fix?
    /// The newest fix of any accuracy (a rough spot at a tap beats none).
    private var lastFix: LocationTracker.Fix?
    /// Weak-signal warning before "Tap before swing" (amber icon, one wrist tap per weak spell).
    var weakGPS = WeakGPSWarning()
    var gpsIsWeak: Bool {
        #if DEBUG
        if demoWeakGPS { return true }
        #endif
        return weakGPS.isWeak
    }
    /// Whether a weak-signal warning may go off now: the main screen is up and the golfer is about to tap before the
    /// swing.
    var weakGPSArmed: Bool { page == .main && cardHole == nil && !shotInFlight && !holePickerOpen }

    func handleWeakGPS(_ e: WeakGPSWarning.Event?) {
        guard e == .warn else { return }
        WKInterfaceDevice.current().play(.retry)
        show(Toast(text: "Weak GPS, wait a moment", detail: "You can still tap; the spot is fixed as the signal improves",
                   kind: .info, until: .now.addingTimeInterval(3)))
    }

    private func handle(_ fix: LocationTracker.Fix) {
        lastFix = fix
        handleWeakGPS(weakGPS.update(accuracy: fix.accuracy, at: fix.time, armed: weakGPSArmed))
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
        // Checked: the microphone closes and the sound is erased at once.
        closeMicrophone()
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
        shotInFlight = false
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

    func show(_ t: Toast) {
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

    // MARK: Ball here, Action button

    /// Ball here (A3): one button for every shot, tapped at the ball before or after the swing (both mark the same
    /// spot). A tap at the next ball ends the last shot: shows and says its distance, the pin, front/back and a club.
    func ballHereTapped() async {
        voice.noteInteraction()
        touch()
        // Act at once (owner, 2026-12-16): the button flips to the next step and the wrist ticks right away; the spot
        // is the best reading available now, refined over the next few seconds. Never "Waiting for GPS".
        let tappedAt = Date.now
        let beforeSwing = !shotInFlight
        shotInFlight = beforeSwing
        atBallFlashing = false
        WKInterfaceDevice.current().play(.click)
        var refiner = SpotRefiner(tappedAt: tappedAt, candidates: [currentSample()])
        // The Watch's own reading is missing or rough (worse than 15 m): ask the iPhone too, if it's near, and keep the
        // better of the two. Without the phone this just carries on with the Watch's reading.
        if refiner.isPoor, let phone = await link.askPhoneLocation() {
            refiner = SpotRefiner(tappedAt: tappedAt, candidates: [refiner.spot, phone])
        }
        // No reading at all yet (GPS just starting): wait for the first one, up to 10 s.
        if refiner.spot == nil {
            let deadline = tappedAt.addingTimeInterval(10)
            while refiner.spot == nil, Date.now < deadline {
                try? await Task.sleep(for: .milliseconds(250))
                if let f = lastFix, f.time >= tappedAt { _ = refiner.offer(Self.sampleOf(f)) }
            }
        }
        guard let spot = refiner.spot?.coordinate else {
            WKInterfaceDevice.current().play(.failure)
            show(Toast(text: "No GPS yet", detail: "This tap wasn't measured; try again in the open", kind: .info,
                       until: .now.addingTimeInterval(4)))
            return
        }
        // Works before a round has started: the first tap (on the first tee) starts it.
        if !roundActive { await startRound(hole: play.hole, auto: false) }
        // The two steps are told apart by the button's state, never by distance or time: "Tap at ball" always ends the
        // shot and shows its result full screen (owner's bug report 2026-12-19: a short shot showed "swing away").
        let outcome = beforeSwing ? tracker.feed(beforeSwing: tappedAt, location: spot)
                                  : tracker.feed(atBall: tappedAt, location: spot)
        let n: Int = switch outcome {
        case .added(let k), .replaced(let k), .swungMarked(let k): k
        case .ignored: shots.count
        }
        if n >= 1, shots.count >= n { refine(shotId: shots[n - 1].id, refiner) }
        if beforeSwing {
            play.shotStarted(at: spot)
            show(Toast(text: "Shot \(max(1, n)): swing away", detail: "Then tap at your ball", kind: .info,
                       until: .now.addingTimeInterval(3)))
            shotsChanged()
            return
        }
        toast = nil
        showCallout(ballShot: n, spot: spot, speak: true)
        shotsChanged()
    }

    /// The result of the shot that ended at shot `n`'s spot (on screen, and spoken when `speak`).
    private func showCallout(ballShot n: Int, spot: Coordinate, speak: Bool) {
        // Normally from the "Tap before swing" spot; with no start on this hole, from the tee.
        let previous = n >= 2 && shots.count >= n ? shots[n - 2] : nil
        let from = previous?.location ?? hole.tee(tee).coordinate
        let pl = PlaysLike.compute(from: spot, to: hole.green, terrain: terrain[play.hole]?.hole, wind: wind)
        let callout = ShotCallout.make(shotNumber: max(1, n - 1), from: from, ball: spot, hole: hole,
                                       playsLike: pl?.yards, clubs: clubs, strike: previous?.strike)
        lastStrike = previous?.strike
        play.atBall(callout, at: spot, now: .now)
        if speak {
            WKInterfaceDevice.current().play(.success)
            voice.speak(callout.spoken, settings: settings)
        }
    }

    /// For 5 s after a tap: better nearby fixes quietly move the shot's spot (and update the shot shown, unspoken).
    private func refine(shotId: String, _ start: SpotRefiner) {
        refineTask?.cancel()
        refineTask = Task { [weak self] in
            var r = start
            var seen = Date.distantPast
            while !Task.isCancelled, Date.now.timeIntervalSince(r.tappedAt) <= SpotRefiner.windowSeconds {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, let f = self.lastFix, f.time > seen else { continue }
                seen = f.time
                guard r.offer(Self.sampleOf(f)), let c = r.spot?.coordinate, self.tracker.relocate(shotId: shotId, to: c)
                else { continue }
                if let n = self.shots.firstIndex(where: { $0.id == shotId }).map({ $0 + 1 }), case .atBall = self.play.screen,
                   n == self.shots.count {
                    self.showCallout(ballShot: n, spot: c, speak: false)
                }
                self.shotsChanged()
            }
        }
    }

    /// The Watch's newest fix as a reading (or the demo spot).
    private func currentSample() -> SpotSample? {
        #if DEBUG
        if let demoHere { return SpotSample(coordinate: demoHere, accuracy: 4, time: .now) }
        #endif
        return lastFix.map(Self.sampleOf)
    }

    nonisolated static func sampleOf(_ f: LocationTracker.Fix) -> SpotSample {
        SpotSample(coordinate: f.coordinate, accuracy: f.accuracy, time: f.time)
    }

    /// Done on the full-screen shot result.
    func closeShotResult() {
        play.dismissAtBall()
        touch()
        voice.noteInteraction()
    }

    /// Ultra Action button during a round (MarkShotIntent): the same as Ball here.
    func markShotFromButton() {
        Task { await ballHereTapped() }
    }

    /// The green view's Back: show the main screen until the golfer steps off the green and on again.
    func closeGreen() {
        play.showGreen(false)
        touch()
    }

    // MARK: Holes

    enum HoleChange { case manual, auto, phone }

    func setHole(_ n: Int, by: HoleChange = .manual) {
        let n = (n - 1 + 18) % 18 + 1
        guard n != play.hole else { return }
        play.setHole(n)
        tracker.holeChanged(to: n)
        shotInFlight = false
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
        cardDraft = nil
        page = .main
        touch()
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
            cardDraft = nil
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
        cardDraft = nil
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
        shotInFlight = false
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
        // First round start: a plain-words screen before each of Apple's prompts still to come (A12).
        await explain(WatchPermission.order.filter { $0 != .location })
        if !workout.isActive { await workout.start() }
        // The microphone is never on for the round: it opens for a moment at each full backswing (A12).
        if settings.microphone, StrikeListener.isAllowed { strike.prepare() }
    }

    private func roundSideEffectsOff() {
        sensors.stop()
        closeMicrophone()
        strike.release()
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

    func send(queued: Bool) {
        link.send(sync.message(from: .watch), queued: queued)
    }

    func save() { sync.save() }

    private func merge(_ m: WatchSync) {
        let ch = sync.merge(m)
        guard !ch.isEmpty else { return }
        if ch.contains(.token) {
            if let t = sync.token { TokenStore().save(t) } else { TokenStore().clear() }
        }
        if ch.contains(.settings) {
            play.settings = settings
            tracker.rules.measureToNextSwing = settings.autoMarkOnNextSwing
            if !settings.microphone { closeMicrophone(); strike.release() } else if roundActive, StrikeListener.isAllowed { strike.prepare() }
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
