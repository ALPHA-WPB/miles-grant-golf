import Testing
import Foundation
@testable import MGGKit

@Test func bundledCourseHas18Holes() {
    let course = Course.bundled()
    #expect(course.holes.count == 18)
    #expect(course.holes.map(\.number) == Array(1...18))
    #expect(course.totalPar == 64)
}

@Test func teeYardsMatchGPSWithinReason() {
    // Card yardage vs GPS distance tee→green on par 3s. Loose (25%): hole 7 red tee is ~17% off in the web data.
    let course = Course.bundled()
    for hole in course.holes {
        for kind in TeeKind.allCases {
            let tee = hole.tee(kind)
            let gps = Geo.yards(tee.coordinate, hole.green)
            #expect(abs(gps - Double(tee.yards)) / Double(tee.yards) < 0.25 || hole.par >= 4,
                    "hole \(hole.number) \(kind): card \(tee.yards) vs gps \(Int(gps))")
        }
    }
}

@Test func pinsMoveGreenOnlyWhenNearIt() {
    var course = Course.bundled()
    let h1 = course.holes[0]
    let near = Pin(hole: 1, lat: h1.green.lat + 0.00005, lng: h1.green.lng, accuracy_m: 3, set_at: "2026-11-28T12:00:00Z")
    let far = Pin(hole: 2, lat: 27.15, lng: -80.17, accuracy_m: 3, set_at: nil)
    course.apply(pins: [near, far])
    #expect(course.holes[0].green == near.coordinate)
    #expect(course.holes[0].greenCenter == h1.green)
    #expect(course.holes[1].green == course.holes[1].greenCenter)
}

@Test func lightningAlertRule() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let ms = now.timeIntervalSince1970 * 1000
    let strikes = [Strike(t: ms - 60_000, mi: 12, brg: 90), Strike(t: ms - 120_000, mi: 8, brg: 180), Strike(t: ms - 30_000, mi: 25, brg: 0)]
    let alert = LightningRule.alert(from: strikes, now: now)
    #expect(alert?.miles == 8)
    #expect(alert?.direction == "S")
    #expect(LightningRule.alert(from: strikes, now: now.addingTimeInterval(31 * 60)) == nil)
}

@Test func roundTypeClassification() {
    #expect(RoundType.classify(playedHoles: 1...18) == .all18)
    #expect(RoundType.classify(playedHoles: [1,2,3,4,5,6,7,8,9]) == .front9)
    #expect(RoundType.classify(playedHoles: 10...18) == .back9)
    #expect(RoundType.classify(playedHoles: [1,2,3]) == .partial)
    // A nine that straddles front and back is partial, not front9/back9.
    #expect(RoundType.classify(playedHoles: [1,2,3,4,5,10,11,12,13]) == .partial)
    // Eight of the front nine isn't a clean front nine.
    #expect(RoundType.classify(playedHoles: 1...8) == .partial)
    #expect(RoundType.classify(playedHoles: []) == .partial)
    // Order and duplicates don't matter.
    #expect(RoundType.classify(playedHoles: [9,8,7,6,5,4,3,2,1,1]) == .front9)
}

@Test func signInCallbackStoresToken() {
    let api = APIClient(tokens: TokenStore(accessGroup: nil))
    #expect(!api.completeSignIn(callback: URL(string: "milesgrant://auth")!))
    #expect(api.signInURL(provider: "google").absoluteString == "https://www.milesgrant.golf/api/auth/google?native=1")
}

@Test func lightningWatcherEvents() {
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    func a(_ mi: Double) -> LightningRule.Alert { .init(lastStrike: t, miles: mi, bearing: 270, count: 1) }
    var w = LightningWatcher()
    #expect(w.update(nil) == nil)
    #expect(w.update(a(15)) == .started(a(15)))
    #expect(w.update(a(14)) == nil)
    #expect(w.update(a(8)) == .closer(a(8)))
    #expect(w.update(a(9)) == nil)
    #expect(w.update(a(3)) == .closer(a(3)))
    #expect(w.update(a(2)) == nil)
    #expect(w.update(nil) == .allClear)
    #expect(w.update(nil) == nil)
    #expect(w.update(a(4)) == .started(a(4)))
    #expect(LightningWatcher.Event.started(a(4)).title == "Lightning 4 mi W")
}

@Test func networkProblemWording() {
    #expect(NetworkProblem(URLError(.notConnectedToInternet)) == .offline)
    #expect(NetworkProblem(URLError(.timedOut)) == .offline)
    #expect(NetworkProblem(APIError(status: 401, message: "Unauthorized")) == .signedOut)
    #expect(NetworkProblem(APIError(status: 503, message: "x")) == .server)
    #expect(NetworkProblem(APIError(status: 404, message: "Round not found")) == .other("Round not found"))
    #expect(NetworkProblem.offline.title == "You're offline")
}

@Test func roundDisplayTitleAndDate() {
    let r = Round(id: "1", creator_id: nil, status: "completed", round_type: "back9", join_code: nil,
                  start_time: "2026-11-28T14:00:00.000Z", end_time: "2026-11-28T16:05:30.123Z")
    #expect(r.displayTitle == "Back 9")
    #expect(abs(r.playedAt!.timeIntervalSince1970 - 1_795_881_930.123) < 0.001)
    var noFraction = r
    noFraction.end_time = nil
    noFraction.start_time = "2026-11-28T14:00:00Z"
    #expect(noFraction.playedAt == Date(timeIntervalSince1970: 1_795_874_400))
    noFraction.round_type = "weird"
    #expect(noFraction.displayTitle == "Round")
}
