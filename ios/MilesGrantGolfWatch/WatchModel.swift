import Foundation
import Observation
import WatchConnectivity
import WatchKit
import WidgetKit
import MGGKit

/// Watch side: GPS yardages to the green, score entry, tap-to-mark shots and swing counting. Gets the
/// sign-in token, tee, hole and round from the iPhone; works on its own if the phone is out of reach.
@MainActor
@Observable
final class WatchModel: NSObject {
    /// One model for the app and its App Intents (the Action button marks shots through it).
    static let shared = WatchModel()

    let location = LocationTracker()
    /// The round as a golf workout: keeps GPS and swing counting going with the wrist down.
    let workout = RoundWorkout.shared
    /// Starts/ends the workout when the phone starts/finishes a round (once per round).
    private var workoutTrigger = RoundWorkoutTrigger.load()
    /// Swing counting was turned on by the workout (so ending the workout turns it back off).
    private var swingsStartedByWorkout = false
    let swings = SwingDetector()
    var course = Course.bundled()
    var tee: TeeKind = .mens
    var currentHole = 1 {
        didSet {
            guard oldValue != currentHole else { return }
            marks = []; swings.reset(); publishComplication()
            round.currentHole = currentHole; round.save()
        }
    }
    /// Scores, putts and unsent holes, kept across launches (see WatchRoundStore).
    private(set) var round = WatchRoundStore.load()
    var scores: [Int: Int] { round.scores }
    var putts: [Int: Int] { round.putts }
    /// Holes entered here that the phone hasn't confirmed yet ("waiting to send").
    var pendingHoles: Set<Int> { round.pending }
    var roundPlayerId: String?
    var token: String?
    var lightningAlert: LightningRule.Alert?
    /// Current wind (shown as a small arrow and mph on the yardage screen).
    var wind: Wind?

    /// Shots marked on this hole (tap where the ball landed / where you hit from).
    var marks: [Coordinate] = []

    /// Brief on-screen confirmation after the Action button (or the Mark shot button) is pressed.
    struct ShotToast: Equatable { var text: String; var ok: Bool; var id = UUID() }
    var shotToast: ShotToast?

    private let wc = WatchLink()
    private let lightningNotifier = LightningNotifier()
    /// Last yardage handed to the Watch face complication.
    private var publishedSnapshot = ComplicationSnapshot.load(from: ComplicationSnapshot.sharedDefaults)

    /// Where you are: GPS, or a fixed spot in DEBUG demo mode (screenshots without the location prompt).
    var here: Coordinate? { demoHere ?? location.coordinate }
    var isOnCourse: Bool { here.map(Course.isOnCourse) ?? false }
    private var demoHere: Coordinate?

    var hole: Hole { course.hole(currentHole) ?? course.holes[0] }

    var yardages: GreenYardages {
        let spot = here.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? hole.tee(tee).coordinate
        return course.yardages(from: spot, to: hole)
    }

    /// Distance of the last shot: from the previous mark to where you're standing now.
    var lastShotYards: Int? {
        guard let from = marks.last, let here else { return nil }
        return Int(Geo.yards(from, here).rounded())
    }

    override init() {
        super.init()
        currentHole = round.currentHole
        workout.onActiveChange = { [weak self] active in self?.workoutChanged(active) }
    }

    func start() async {
        #if DEBUG
        if applyDemoIfAsked() { return }
        #endif
        location.start()
        wc.onState = { [weak self] s in self?.apply(s) }
        wc.onDelivered = { [weak self] score in self?.confirm(score) }
        wc.onActivated = { [weak self] in self?.resendLost() }
        wc.activate()
        if let pins = try? await api().pins() { course.apply(pins: pins) }
        async let lightning: Void = lightningLoop()
        async let wind: Void = windLoop()
        async let complication: Void = complicationLoop()
        _ = await (lightning, wind, complication)
    }

    /// Bearing from where you are (or the tee) to the green: "up" for the wind arrow.
    var bearingToGreen: Double {
        let spot = here.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? hole.tee(tee).coordinate
        return Geo.bearing(spot, hole.green)
    }

    /// Wind every 10 minutes, fetched by the Watch itself so it works without the phone.
    private func windLoop() async {
        while !Task.isCancelled {
            if let w = try? await Wind.fetch() { wind = w }
            try? await Task.sleep(for: .seconds(600))
        }
    }

    /// Keeps the Watch face complication's hole and yardage current while the app runs. Checks every
    /// few seconds but only writes (and reloads the complication) when it changed enough to matter.
    private func complicationLoop() async {
        while !Task.isCancelled {
            publishComplication()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func publishComplication() {
        let snap = ComplicationSnapshot(hole: hole.number, par: hole.par, yardages: yardages,
                                        live: isOnCourse, updated: .now)
        guard ComplicationSnapshot.shouldPublish(snap, over: publishedSnapshot) else { return }
        snap.save(to: ComplicationSnapshot.sharedDefaults)
        publishedSnapshot = snap
        WidgetCenter.shared.reloadTimelines(ofKind: "golf.milesgrant.yardage")
    }

    func apply(_ s: SyncState) {
        token = s.token
        tee = s.tee
        roundPlayerId = s.roundPlayerId
        round.merge(phoneScores: s.scores, roundPlayerId: s.roundPlayerId)
        round.save()
        currentHole = s.currentHole
        // A round is on (started on the phone): now is the time to ask about lightning alerts.
        if s.roundPlayerId != nil || !s.scores.isEmpty { askForAlerts() }
        switch workoutTrigger.update(with: s, workoutActive: workout.isActive) {
        case .start: Task { await startRoundWorkout() }
        case .end: workout.end()
        case .none: break
        }
        workoutTrigger.save()
    }

    // MARK: Round workout

    /// Start button, the phone starting a round, or the Action button's first press.
    func startRoundWorkout() async {
        await workout.start()
        if workout.isActive { askForAlerts() }
    }

    func endRoundWorkout() { workout.end() }

    private func workoutChanged(_ active: Bool) {
        if active, !swings.isRunning, swings.isAvailable {
            swings.start(); swingsStartedByWorkout = true
        } else if !active, swingsStartedByWorkout {
            swings.stop(); swingsStartedByWorkout = false
        }
    }

    private func askForAlerts() {
        Task { await lightningNotifier.requestPermission() }
    }

    func step(_ d: Int) {
        currentHole = (currentHole - 1 + d + 18) % 18 + 1
        WKInterfaceDevice.current().play(.click)
    }

    func markShot() {
        guard let here else { return }
        marks.append(here)
    }

    /// Action button during a round (MarkShotIntent): mark, buzz, and show what happened.
    func markShotFromButton() {
        guard here != nil else {
            WKInterfaceDevice.current().play(.failure)
            shotToast = ShotToast(text: "No GPS yet", ok: false)
            return
        }
        markShot()
        WKInterfaceDevice.current().play(.click)
        shotToast = ShotToast(text: "Shot \(marks.count) marked", ok: true)
    }

    static let maxStrokes = 20

    /// Strokes for the current hole (1–20). Putts already entered are kept, but never more than the strokes.
    func setScore(_ strokes: Int) {
        let s = max(1, min(Self.maxStrokes, strokes))
        guard round.scores[currentHole] != s else { return }
        round.scores[currentHole] = s
        if let p = round.putts[currentHole], p > s { round.putts[currentHole] = s }
        askForAlerts()
        send(hole: currentHole)
    }

    /// Putts for the current hole (optional, 0…strokes); nil clears them. Needs strokes first.
    func setPutts(_ putts: Int?) {
        guard let strokes = round.scores[currentHole] else { return }
        let p = putts.map { max(0, min(strokes, $0)) }
        guard round.putts[currentHole] != p else { return }
        round.putts[currentHole] = p
        send(hole: currentHole)
    }

    /// Hands the hole's score to WatchConnectivity (queued by the system if the phone is away, even
    /// across relaunches) and marks it "waiting to send" until the phone or the Worker confirms it.
    private func send(hole: Int) {
        guard let strokes = round.scores[hole] else { return }
        let score = WatchScore(hole: hole, strokes: strokes, putts: round.putts[hole])
        round.pending.insert(hole)
        round.save()
        wc.send(score)
        // If the phone isn't reachable, save straight to the Worker (the phone re-sends when it hears it).
        if let rp = roundPlayerId, token != nil, !wc.isReachable {
            Task {
                if (try? await api().saveScore(roundPlayerId: rp, hole: hole, strokes: strokes)) != nil {
                    confirm(WatchScore(hole: hole, strokes: strokes))
                }
            }
        }
    }

    /// A score reached the phone (or the Worker): drop its marker if it is still the latest for that hole.
    func confirm(_ score: WatchScore) {
        guard round.scores[score.hole] == score.strokes, round.pending.contains(score.hole) else { return }
        round.pending.remove(score.hole)
        round.save()
    }

    /// After a relaunch: anything still marked unsent that the system no longer has queued goes again.
    private func resendLost() {
        let queued = wc.queuedHoles()
        for hole in round.pending.sorted() where !queued.contains(hole) { send(hole: hole) }
    }

    private func api() -> APIClient {
        let store = TokenStore()
        if let token { store.save(token) }
        return APIClient(tokens: store)
    }

    private func lightningLoop() async {
        // No permission prompt at launch: it is asked once a round is under way.
        lightningNotifier.attach()
        while !Task.isCancelled {
            if let r = try? await api().lightning(), r.ok {
                lightningAlert = LightningRule.alert(from: r.strikes ?? [])
                if let event = lightningNotifier.update(lightningAlert) {
                    WKInterfaceDevice.current().play(event == .allClear ? .success : .notification)
                }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }
}

/// WatchConnectivity on the Watch side.
final class WatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onState: (@MainActor (SyncState) -> Void)?
    var onDelivered: (@MainActor (WatchScore) -> Void)?
    var onActivated: (@MainActor () -> Void)?
    var isReachable: Bool { WCSession.default.isReachable }

    /// Holes with a score still sitting in the system's transferUserInfo queue.
    func queuedHoles() -> Set<Int> {
        Set(WCSession.default.outstandingUserInfoTransfers.compactMap { WatchScore(dictionary: $0.userInfo)?.hole })
    }

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ score: WatchScore) {
        let s = WCSession.default
        guard s.activationState == .activated else { return } // resent by resendLost() once activated
        // Older queued transfers for the same hole are out of date: only the latest needs to arrive.
        for t in s.outstandingUserInfoTransfers where WatchScore(dictionary: t.userInfo)?.hole == score.hole { t.cancel() }
        if s.isReachable {
            // No reply handler (the phone doesn't send one); the phone's next state confirms delivery.
            s.sendMessage(score.dictionary(), replyHandler: nil) { _ in s.transferUserInfo(score.dictionary()) }
        } else {
            s.transferUserInfo(score.dictionary())
        }
    }

    func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error == nil, let score = WatchScore(dictionary: userInfoTransfer.userInfo) else { return }
        Task { @MainActor in self.onDelivered?(score) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        deliver(session.receivedApplicationContext)
        Task { @MainActor in self.onActivated?() }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { deliver(context) }

    private func deliver(_ dict: [String: Any]) {
        guard let s = SyncState(dictionary: dict) else { return }
        Task { @MainActor in self.onState?(s) }
    }
}

#if DEBUG
extension WatchModel {
    /// Launch with `-watchDemo YES` (and optionally `-watchPage 1|2`, `-watchLightning YES`, `-watchDemoEmpty YES`,
    /// `-watchWorkoutDemo YES` for a running round workout, `-watchShotToast YES` for the Action button confirmation) to fill the
    /// screens with a sample round for layout screenshots, without GPS or the phone.
    func applyDemoIfAsked() -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "watchDemo") else { return false }
        if d.bool(forKey: "watchDemoEmpty") {
            // Empty states: no scores yet, no GPS fix.
            round = WatchRoundStore()
            currentHole = 1
            return true
        }
        round = WatchRoundStore(roundPlayerId: nil, currentHole: 3,
                                scores: [1: 5, 2: 4, 3: 6], putts: [1: 2, 2: 1, 3: 3], pending: [3])
        currentHole = 3
        let h = hole
        // About two thirds of the way from the tee to the green.
        let t = h.tee(tee).coordinate
        demoHere = Coordinate(lat: t.lat + (h.green.lat - t.lat) * 0.65, lng: t.lng + (h.green.lng - t.lng) * 0.65)
        marks = [t]
        wind = Wind(mph: 9, fromDegrees: 120)
        if d.bool(forKey: "watchWorkoutDemo") { workout.applyDemo() }
        if d.bool(forKey: "watchShotToast") { markShotFromButton() }
        if d.bool(forKey: "watchLightning"),
           let data = try? JSONEncoder().encode([["t": Date.now.timeIntervalSince1970 * 1000, "mi": 12, "brg": 225]]),
           let strikes = try? JSONDecoder().decode([Strike].self, from: data) {
            lightningAlert = LightningRule.alert(from: strikes)
        }
        return true
    }
}
#endif
