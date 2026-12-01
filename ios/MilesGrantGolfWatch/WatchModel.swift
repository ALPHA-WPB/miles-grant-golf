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
    let location = LocationTracker()
    let swings = SwingDetector()
    var course = Course.bundled()
    var tee: TeeKind = .mens
    var currentHole = 1 {
        didSet { if oldValue != currentHole { marks = []; swings.reset(); publishComplication() } }
    }
    var scores: [Int: Int] = [:]
    var roundPlayerId: String?
    var token: String?
    var lightningAlert: LightningRule.Alert?
    /// Current wind (shown as a small arrow and mph on the yardage screen).
    var wind: Wind?

    /// Shots marked on this hole (tap where the ball landed / where you hit from).
    var marks: [Coordinate] = []

    private let wc = WatchLink()
    private let lightningNotifier = LightningNotifier()
    /// Last yardage handed to the Watch face complication.
    private var publishedSnapshot = ComplicationSnapshot.load(from: ComplicationSnapshot.sharedDefaults)

    var hole: Hole { course.hole(currentHole) ?? course.holes[0] }

    var yardages: GreenYardages {
        let spot = location.isOnCourse ? location.coordinate! : hole.tee(tee).coordinate
        return course.yardages(from: spot, to: hole)
    }

    /// Distance of the last shot: from the previous mark to where you're standing now.
    var lastShotYards: Int? {
        guard let from = marks.last, let here = location.coordinate else { return nil }
        return Int(Geo.yards(from, here).rounded())
    }

    func start() async {
        location.start()
        wc.onState = { [weak self] s in self?.apply(s) }
        wc.activate()
        if let pins = try? await api().pins() { course.apply(pins: pins) }
        async let lightning: Void = lightningLoop()
        async let wind: Void = windLoop()
        async let complication: Void = complicationLoop()
        _ = await (lightning, wind, complication)
    }

    /// Bearing from where you are (or the tee) to the green: "up" for the wind arrow.
    var bearingToGreen: Double {
        let spot = location.isOnCourse ? location.coordinate! : hole.tee(tee).coordinate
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
                                        live: location.isOnCourse, updated: .now)
        guard ComplicationSnapshot.shouldPublish(snap, over: publishedSnapshot) else { return }
        snap.save(to: ComplicationSnapshot.sharedDefaults)
        publishedSnapshot = snap
        WidgetCenter.shared.reloadTimelines(ofKind: "golf.milesgrant.yardage")
    }

    func apply(_ s: SyncState) {
        token = s.token
        tee = s.tee
        roundPlayerId = s.roundPlayerId
        scores = s.scores
        currentHole = s.currentHole
        // A round is on (started on the phone): now is the time to ask about lightning alerts.
        if s.roundPlayerId != nil || !s.scores.isEmpty { askForAlerts() }
    }

    private func askForAlerts() {
        Task { await lightningNotifier.requestPermission() }
    }

    func step(_ d: Int) { currentHole = (currentHole - 1 + d + 18) % 18 + 1 }

    func markShot() {
        guard let here = location.coordinate else { return }
        marks.append(here)
    }

    func setScore(_ strokes: Int) {
        let s = max(1, min(30, strokes))
        scores[currentHole] = s
        askForAlerts()
        let score = WatchScore(hole: currentHole, strokes: s)
        wc.send(score)
        // If the phone isn't reachable, save straight to the Worker (the phone re-sends when it hears it).
        if let rp = roundPlayerId, token != nil, !wc.isReachable {
            let hole = currentHole
            Task { _ = try? await api().saveScore(roundPlayerId: rp, hole: hole, strokes: s) }
        }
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
    var isReachable: Bool { WCSession.default.isReachable }

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ score: WatchScore) {
        let s = WCSession.default
        if s.isReachable { s.sendMessage(score.dictionary(), replyHandler: nil) { _ in s.transferUserInfo(score.dictionary()) } }
        else { s.transferUserInfo(score.dictionary()) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { deliver(context) }

    private func deliver(_ dict: [String: Any]) {
        guard let s = SyncState(dictionary: dict) else { return }
        Task { @MainActor in self.onState?(s) }
    }
}
