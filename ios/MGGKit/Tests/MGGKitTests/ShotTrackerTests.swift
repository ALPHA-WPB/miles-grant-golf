import Foundation
import Testing
@testable import MGGKit

@Suite struct ShotTrackerTests {
    let course = Course.bundled()
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// A spot `yards` north of `c`.
    func north(_ c: Coordinate, _ yards: Double) -> Coordinate {
        Coordinate(lat: c.lat + yards * 0.9144 / 111_195, lng: c.lng)
    }

    func tracker(hole: Int = 3) -> ShotTracker {
        ShotTracker(course: course, log: ShotLog(currentHole: hole))
    }

    var hole3: Hole { course.hole(3)! }
    var tee: Coordinate { hole3.tee(.mens).coordinate }
    var mid: Coordinate {
        let t = tee, g = hole3.green
        return Coordinate(lat: t.lat + (g.lat - t.lat) * 0.6, lng: t.lng + (g.lng - t.lng) * 0.6)
    }

    @Test func everyGreenOutlineHoldsItsMiddle() {
        let greens = GreenArea.all(for: course)
        #expect(greens.count == 18)
        for h in course.holes {
            let g = greens[h.number]!
            #expect(g.outline.count >= 3, "hole \(h.number) has an outline")
            #expect(g.contains(h.greenCenter ?? h.green), "hole \(h.number) middle is on its green")
            #expect(!g.contains(h.tee(.mens).coordinate), "hole \(h.number) tee is not on the green")
        }
    }

    @Test func radiusFallbackWithoutOutline() {
        let g = GreenArea(center: tee, radiusYards: 10)
        #expect(g.contains(north(tee, 9)))
        #expect(!g.contains(north(tee, 11)))
    }

    @Test func swingsBecomeShotsWithDistanceToTheNext() {
        var t = tracker()
        let first = t.feed(swing: t0, location: tee)
        #expect(first == .added(1))
        #expect(t.shots[0].yards == nil)
        let r1 = t.feed(swing: t0 + 120, location: mid)
        #expect(r1 == .added(2))
        let expected = Int(Geo.yards(tee, mid).rounded())
        #expect(t.shots[0].yards == expected)
        #expect(t.shots[1].yards == nil)
        #expect(t.shots.allSatisfy { $0.source == .auto && $0.kind == .full && $0.club == nil })
    }

    @Test func practiceSwingIsReplacedByTheLaterOne() {
        var t = tracker()
        t.feed(swing: t0, location: tee)
        let r2 = t.feed(swing: t0 + 8, location: north(tee, 3))
        #expect(r2 == .replaced(1))
        #expect(t.shots.count == 1)
        #expect(t.shots[0].time == t0 + 8)
        // Too late, or too far away, to be a practice swing.
        let r3 = t.feed(swing: t0 + 30, location: north(tee, 3))
        #expect(r3 == .added(2))
        let r4 = t.feed(swing: t0 + 35, location: north(tee, 60))
        #expect(r4 == .added(3))
    }

    @Test func practiceSwingKeepsAPickedClub() {
        var t = tracker()
        t.feed(swing: t0, location: tee)
        t.setClub(.driver, shotId: t.shots[0].id, at: t0 + 2)
        t.feed(swing: t0 + 10, location: tee)
        #expect(t.shots.count == 1 && t.shots[0].club == .driver)
    }

    @Test func swingsOnTheGreenArePutts() {
        var t = tracker()
        t.feed(swing: t0, location: tee)
        t.feed(swing: t0 + 200, location: north(hole3.green, 2))
        #expect(t.shots[1].kind == .putt)
        #expect(t.shots[1].club == .putter)
        #expect(t.shots[0].kind == .full)
    }

    @Test func manualMarkReplacesANearbyAutoShot() {
        var t = tracker()
        t.feed(swing: t0, location: tee)
        let r5 = t.feed(mark: t0 + 6, location: north(tee, 1))
        #expect(r5 == .replaced(1))
        #expect(t.shots.count == 1)
        #expect(t.shots[0].source == .manual)
        // A swing right after a mark is the same shot.
        let r6 = t.feed(swing: t0 + 9, location: north(tee, 1))
        #expect(r6 == .ignored)
        // Marks away from any auto shot are new shots.
        let r7 = t.feed(mark: t0 + 100, location: mid)
        #expect(r7 == .added(2))
        // Ball here tapped twice at the same ball before swinging is still one shot (A3).
        let r8 = t.feed(mark: t0 + 105, location: mid)
        #expect(r8 == .replaced(2))
        #expect(t.shots.map(\.source) == [.manual, .manual])
    }

    @Test func holeChangeMeasuresTheLastShotToThePin() {
        var t = tracker()
        t.feed(swing: t0, location: tee)
        t.feed(swing: t0 + 150, location: mid)
        t.holeChanged(to: 4)
        let last = t.log.shots(hole: 3)[1]
        #expect(last.yards == Int(Geo.yards(mid, hole3.green).rounded()))
        #expect(t.log.closed == [3])
        #expect(t.shots.isEmpty)
        #expect(t.log.previousHole == 3)
        // Shots now land on hole 4.
        t.feed(swing: t0 + 400, location: course.hole(4)!.tee(.mens).coordinate)
        #expect(t.log.shots(hole: 4).count == 1)
        // Going back opens hole 3 again.
        t.holeChanged(to: 3)
        #expect(t.log.shots(hole: 3)[1].yards == nil)
        #expect(t.log.closed == [4])
    }

    @Test func browsingEmptyHolesClosesNothing() {
        var t = tracker()
        t.holeChanged(to: 5)
        t.holeChanged(to: 6)
        #expect(t.log.closed.isEmpty)
    }

    @Test func deleteRemeasures() {
        var t = tracker()
        t.feed(mark: t0, location: tee)
        t.feed(mark: t0 + 100, location: north(tee, 50))
        t.feed(mark: t0 + 200, location: north(tee, 150))
        t.delete(shotId: t.shots[1].id)
        #expect(t.shots.count == 2)
        #expect(t.shots[0].yards == 150)
    }

    @Test func clubPicksNewestWins() {
        var log = ShotLog(holes: [3: [TrackedShot(id: "a", hole: 3, time: t0, location: tee, source: .auto, kind: .full,
                                                   club: .iron7, clubSetAt: t0 + 10)]], currentHole: 3)
        let older = log.apply(picks: [ClubPick(shotId: "a", club: .iron6, at: t0 + 5)])
        #expect(!older)
        #expect(log.shots(hole: 3)[0].club == .iron7)
        let newer = log.apply(picks: [ClubPick(shotId: "a", club: nil, at: t0 + 20)])
        #expect(newer)
        #expect(log.shots(hole: 3)[0].club == nil)

        let watch = [TrackedShot(id: "a", hole: 3, time: t0, location: tee, source: .auto, kind: .full, club: .iron7, clubSetAt: t0 + 10)]
        let phone = [TrackedShot(id: "a", hole: 3, time: t0, location: tee, source: .auto, kind: .full, club: .iron8, clubSetAt: t0 + 30)]
        #expect(watch.mergingClubs(from: phone)[0].club == .iron8)
        #expect(phone.mergingClubs(from: watch)[0].club == .iron8)
        #expect(phone.clubPicks == [ClubPick(shotId: "a", club: .iron8, at: t0 + 30)])
    }

    @Test func staleLog() {
        var t = tracker()
        #expect(!t.log.isStale(now: t0))
        t.feed(swing: t0, location: tee)
        #expect(!t.log.isStale(now: t0 + 3600))
        #expect(t.log.isStale(now: t0 + 13 * 3600))
    }

    @Test func summaryText() {
        let shots = [TrackedShot(hole: 1, time: t0, location: tee, source: .auto, kind: .full, club: .driver, yards: 245),
                     TrackedShot(hole: 1, time: t0, location: tee, source: .auto, kind: .full, yards: 150),
                     TrackedShot(hole: 1, time: t0, location: tee, source: .auto, kind: .putt, club: .putter)]
        #expect(shots.summaryText == "Driver 245 · Shot 150 · Putter")
    }

    @Test func watchShotsMessageRoundTripAndOldPhonesIgnoreIt() {
        let m = WatchShots(hole: 3, shots: [TrackedShot(id: "x", hole: 3, time: t0, location: tee, source: .manual, kind: .full,
                                                        club: .wood3, clubSetAt: t0, yards: 210)])
        let d = m.dictionary()
        #expect(WatchShots(dictionary: d) == m)
        #expect(WatchScore(dictionary: d) == nil)
        #expect(WatchShots(dictionary: WatchScore(hole: 3, strokes: 4).dictionary()) == nil)
    }

    @Test func syncStateClubPicksAreOptional() throws {
        let s = SyncState(token: nil, tee: .mens, roundPlayerId: nil, roundId: nil, currentHole: 2, scores: [1: 4],
                          clubPicks: [ClubPick(shotId: "x", club: .pw, at: t0)])
        #expect(SyncState(dictionary: s.dictionary()) == s)
        // A state from an older phone (no clubPicks key) still decodes.
        let old = #"{"tee":"mens","currentHole":2,"scores":{"1":4}}"#.data(using: .utf8)!
        let decoded = try #require(SyncState(dictionary: ["state": old]))
        #expect(decoded.clubPicks == nil && decoded.currentHole == 2)
    }

    @Test func finishedRoundWithoutShotsStillDecodes() throws {
        let r = FinishedRound(type: .all18, tee: .mens, strokes: [1: 4], putts: [:], handicapIndex: nil)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as! [String: Any]
        json["shots"] = nil
        let back = try JSONDecoder().decode(FinishedRound.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.shots == nil && back.strokes == [1: 4])
    }
}
