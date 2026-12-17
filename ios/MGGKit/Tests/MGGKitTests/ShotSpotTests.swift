import Foundation
import Testing
@testable import MGGKit

@Suite struct SpotRefinerTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let base = Coordinate(lat: 27.2, lng: -80.25)
    func near(_ meters: Double) -> Coordinate { Coordinate(lat: base.lat + meters / 111_320, lng: base.lng) }
    func s(_ m: Double, acc: Double, dt: Double) -> SpotSample { SpotSample(coordinate: near(m), accuracy: acc, time: t0 + dt) }

    @Test func marksAtOnceWithWhateverFixThereIs() {
        // A 20-second-old, 30 m fix still marks the spot right away (no "Waiting for GPS").
        let r = SpotRefiner(tappedAt: t0, candidates: [s(0, acc: 30, dt: -20)])
        #expect(r.spot?.accuracy == 30)
        #expect(r.isPoor)
        // Nothing at all: no spot yet, the first reading within the window takes it.
        var none = SpotRefiner(tappedAt: t0, candidates: [nil])
        #expect(none.spot == nil)
        let took = none.offer(s(0, acc: 40, dt: 2))
        #expect(took && none.spot?.accuracy == 40)
    }

    @Test func picksTheBetterOfWatchAndPhone() {
        let watch = s(0, acc: 25, dt: -1), phone = s(3, acc: 6, dt: -2)
        #expect(SpotRefiner(tappedAt: t0, candidates: [watch, phone]).spot == phone)
        // A much older phone fix loses to a fresh watch fix of similar accuracy.
        let oldPhone = s(3, acc: 8, dt: -30)
        #expect(SpotRefiner(tappedAt: t0, candidates: [s(0, acc: 12, dt: 0), oldPhone]).spot?.accuracy == 12)
    }

    @Test func refinesWithBetterNearbyFixesInsideTheWindowOnly() {
        var r = SpotRefiner(tappedAt: t0, candidates: [s(0, acc: 20, dt: 0)])
        let better = r.offer(s(2, acc: 8, dt: 1.5))
        #expect(better && r.spot?.accuracy == 8)
        let worse = r.offer(s(1, acc: 12, dt: 2))
        #expect(!worse)
        let late = r.offer(s(1, acc: 3, dt: 6))
        #expect(!late)                                     // after 5 s: the golfer may have walked on
        #expect(r.spot?.accuracy == 8)
    }

    @Test func ignoresBetterFixesFarAway() {
        var r = SpotRefiner(tappedAt: t0, candidates: [s(0, acc: 5, dt: 0)])
        let far = r.offer(s(40, acc: 3, dt: 2))            // 40 m away: walking, not the spot
        #expect(!far && r.spot?.accuracy == 5)
        r.close()
        let closed = r.offer(s(0, acc: 2, dt: 3))
        #expect(!closed)
    }
}

@Suite struct WeakGPSWarningTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func warnsOncePerWeakSpellOnlyWhenArmed() {
        var w = WeakGPSWarning()
        #expect(w.update(accuracy: 5, at: t0, armed: true) == nil)
        // Weak, but a shot is in flight: icon only, the warning waits.
        #expect(w.update(accuracy: 30, at: t0 + 1, armed: false) == nil)
        #expect(w.isWeak)
        #expect(w.update(accuracy: 30, at: t0 + 2, armed: true) == .warn)
        #expect(w.update(accuracy: 35, at: t0 + 3, armed: true) == nil)   // not again in the same spell
        // In between (12-15 yd): still weak, no flicker.
        #expect(w.update(accuracy: 12.5, at: t0 + 4, armed: true) == nil)
        #expect(w.isWeak)
        #expect(w.update(accuracy: 6, at: t0 + 5, armed: true) == .cleared)
        #expect(!w.isWeak)
    }

    @Test func quickReturnToWeakDoesNotNag() {
        var w = WeakGPSWarning()
        _ = w.update(accuracy: 30, at: t0, armed: true)                  // warned
        _ = w.update(accuracy: 5, at: t0 + 5, armed: true)               // good for 10 s only
        #expect(w.update(accuracy: 30, at: t0 + 15, armed: true) == nil)
        #expect(w.isWeak)
        _ = w.update(accuracy: 5, at: t0 + 20, armed: true)              // good for 40 s: a new spell may warn
        #expect(w.update(accuracy: 30, at: t0 + 60, armed: true) == .warn)
    }

    @Test func noFixesForTenSecondsCountsAsWeak() {
        var w = WeakGPSWarning()
        _ = w.update(accuracy: 5, at: t0, armed: true)
        #expect(w.tick(at: t0 + 5, armed: true) == nil)
        #expect(w.tick(at: t0 + 11, armed: true) == .warn)
        #expect(w.isWeak)
    }

    @Test func phoneLocationMessageRoundTrips() {
        let s = SpotSample(coordinate: Coordinate(lat: 27.2, lng: -80.2), accuracy: 6, time: t0)
        #expect(PhoneLocationMessage.sample(from: PhoneLocationMessage.reply(s)) == s)
        #expect(PhoneLocationMessage.sample(from: PhoneLocationMessage.reply(nil)) == nil)
        #expect(PhoneLocationMessage.isRequest(PhoneLocationMessage.request))
    }
}

@Suite struct RelocateTests {
    @Test func movesAShotsSpot() throws {
        let course = Course.bundled()
        var tr = ShotTracker(course: course, log: ShotLog(currentHole: 1))
        let tee = course.holes[0].tee(.mens).coordinate
        tr.feed(mark: Date(timeIntervalSince1970: 1_800_000_000), location: tee)
        let id = try #require(tr.shots.first?.id)
        let moved = Coordinate(lat: tee.lat + 0.00005, lng: tee.lng)
        let ok = tr.relocate(shotId: id, to: moved)
        #expect(ok)
        #expect(tr.shots.first?.location == moved)
        let missing = tr.relocate(shotId: "nope", to: moved)
        #expect(!missing)
    }
}
