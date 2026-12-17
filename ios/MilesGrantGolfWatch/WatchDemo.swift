#if DEBUG
import Foundation
import MGGKit

/// Screenshot mode (DEBUG builds only), no GPS or phone needed:
/// `-watchDemo YES -watchScreen <tee|moving|stopped|atball|green|card|scorecard|map|map-sat|map-3d|round|round-idle|
/// offcourse|permission-<location|health|motion|microphone|notifications>>`
/// plus optional `-watchLightning <miles>` (e.g. 15 or 8) and `-watchToast <shot|pending|round|saved>`.
/// Used by ios/tools/watch_matrix.sh for the screenshot matrix on every watch size and text size.
extension WatchModel {
    func applyDemoIfAsked() -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: "watchDemo") else { return false }
        let screen = d.string(forKey: "watchScreen") ?? "tee"
        let n = 4
        guard let g = geometry[n], let h = course.hole(n) else { return true }
        let t0 = Date.now.addingTimeInterval(-3600)

        var s = SyncedState()
        _ = s.startRound(hole: 1, at: t0)
        s.setCard(HoleCard(hole: 1, strokes: 6, putts: 2, editedAt: t0 + 600))
        s.setCard(HoleCard(hole: 2, strokes: 3, putts: 1, editedAt: t0 + 1200))
        s.setCard(HoleCard(hole: 3, strokes: 4, putts: 2, editedAt: t0 + 1800))
        s.setHole(n, at: t0 + 1900)
        var tr = ShotTracker(course: course, log: ShotLog(currentHole: n))
        let tee = g.tees.first?.centroid ?? h.tee(.mens).coordinate
        let drive = g.pointAlongSpine(232)
        if screen != "tee" {
            tr.feed(swing: .now.addingTimeInterval(-240), location: tee,
                    info: .init(kind: .full, impact: true, confidence: 0.94, strike: .pure))
        }
        if ["green", "card", "scorecard", "map", "map-sat", "map-3d"].contains(screen) {
            tr.feed(mark: .now.addingTimeInterval(-120), location: drive)
            tr.feed(swing: .now.addingTimeInterval(-60), location: toward(g.green.centroid, drive, 4),
                    info: .init(kind: .putt, impact: true, confidence: 0.8))
        }
        s.setShots(tr.log)
        demoSet(sync: s, tracker: tr)
        wind = Wind(mph: 9, fromDegrees: 120, temperatureF: 81)

        switch screen {
        case "tee":
            demoHere = tee
            forcedScreen = .tee
        case "moving":
            demoHere = g.pointAlongSpine(143)
            forcedScreen = .moving
        case "stopped":
            demoHere = drive
            forcedScreen = .stopped
            atBallFlashing = true
        case "atball":
            demoHere = drive
            let pl = PlaysLike.compute(from: drive, to: h.green, terrain: terrain[n]?.hole, wind: wind)
            lastStrike = .pure
            forcedScreen = .atBall(ShotCallout.make(shotNumber: 1, from: tee, ball: drive, hole: h, playsLike: pl?.yards,
                                                    clubs: clubs, strike: .pure))
        case "green":
            demoHere = toward(g.green.centroid, drive, 6)
            forcedScreen = .green
        case "card":
            demoHere = toward(g.green.centroid, drive, 3)
            forcedScreen = .moving
            cardHole = n
        case "scorecard":
            demoHere = drive
            forcedScreen = .moving
            page = .scorecard
        case "map", "map-sat", "map-3d":
            demoHere = drive
            forcedScreen = .moving
            mapStyle = screen == "map" ? .drawing : screen == "map-sat" ? .satellite : .threeD
            page = .map
        case "round":
            demoHere = drive
            forcedScreen = .moving
            workout.applyDemo()
            page = .round
        case "offcourse":
            // About 2 miles from the course: the pin distance shows in miles.
            demoHere = Coordinate(lat: h.green.lat + 0.029, lng: h.green.lng)
            forcedScreen = .moving
        case let p where p.hasPrefix("permission-"):
            demoHere = tee
            forcedScreen = .tee
            permissionScreen = WatchPermission(rawValue: String(p.dropFirst("permission-".count)))
        case "holes":
            demoHere = drive
            forcedScreen = .moving
            holePickerOpen = true
        case "round-idle":
            demoSet(sync: SyncedState(), tracker: ShotTracker(course: course, log: ShotLog(currentHole: 1)))
            page = .round
        default:
            demoHere = tee
            forcedScreen = .tee
        }

        // `-watchMapWalk YES` (with -watchScreen map-3d): step through all 18 holes, 6 s each, and log the 3D map's
        // memory per hole (footprint, and what is left before the system limit: 0 in the simulator).
        if d.bool(forKey: "watchMapWalk") {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                for n in 1...18 {
                    setHole(n)
                    try? await Task.sleep(for: .seconds(6))
                    print(String(format: "MGG3D hole %d footprint %.1f MB available %.1f MB", n,
                                 MemoryProbe.footprintMB(), MemoryProbe.availableMB()))
                }
                print("MGG3D walk done")
            }
        }

        // `-watchInFlight YES`: the shot button's second step ("TAP AT BALL").
        shotInFlight = d.bool(forKey: "watchInFlight")
        // `-watchWeakGPS YES`: the amber weak-signal icon (add `-watchToast weakgps` for its message).
        demoWeakGPS = d.bool(forKey: "watchWeakGPS")

        let miles = d.double(forKey: "watchLightning")
        if miles > 0 {
            updateLightning(LightningRule.Alert(lastStrike: .now, miles: miles, bearing: 225, count: 3))
        }
        switch d.string(forKey: "watchToast") {
        case "shot"?:
            toast = Toast(text: "Shot 2 marked", detail: "Sound check (beta): Pure", kind: .shot(tr.shots.last?.id ?? ""),
                          until: .now.addingTimeInterval(3600))
        case "pending"?:
            toast = Toast(text: "Chip?", detail: "Shot 3", kind: .pending(tr.shots.last?.id ?? ""), until: .now.addingTimeInterval(3600))
        case "round"?:
            toast = Toast(text: "Round started", detail: "Hole 1", kind: .roundStarted, until: .now.addingTimeInterval(3600))
        case "weakgps"?:
            toast = Toast(text: "Weak GPS, wait a moment", detail: "You can still tap; the spot is fixed as the signal improves",
                          kind: .info, until: .now.addingTimeInterval(3600))
        case "gps"?:
            toast = Toast(text: "Waiting for GPS", detail: nil, kind: .info, until: .now.addingTimeInterval(3600))
        case "ready"?:
            toast = Toast(text: "Shot 2: swing away", detail: "Then tap at your ball", kind: .info, until: .now.addingTimeInterval(3600))
        case "saved"?:
            toast = Toast(text: "Hole 3: 4 saved", detail: "Change it on your iPhone", kind: .info, until: .now.addingTimeInterval(3600))
        default:
            break
        }
        return true
    }

    private func toward(_ c: Coordinate, _ to: Coordinate, _ yards: Double) -> Coordinate {
        let d = Geo.yards(c, to)
        guard d > 0 else { return c }
        let f = yards / d
        return Coordinate(lat: c.lat + (to.lat - c.lat) * f, lng: c.lng + (to.lng - c.lng) * f)
    }
}
#endif
