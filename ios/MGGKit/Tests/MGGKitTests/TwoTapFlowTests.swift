import Foundation
import Testing
@testable import MGGKit

/// The shot button's two steps (owner's bug report 2026-12-19): "Tap before swing" marks the start, "Tap at ball"
/// always ends the shot and gives its distance, however short the shot or long the wait.
@Suite struct TwoTapFlowTests {
    let course = Course.bundled()
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var hole: Hole { course.holes[0] }
    var tee: Coordinate { hole.tee(.mens).coordinate }
    func ahead(_ yards: Double) -> Coordinate {
        // Toward the green.
        let g = hole.green, d = Geo.yards(tee, g)
        let f = yards / d
        return Coordinate(lat: tee.lat + (g.lat - tee.lat) * f, lng: tee.lng + (g.lng - tee.lng) * f)
    }

    @Test func shortShotStillGetsItsDistance() {
        // The bug: a 10-yard test shot tapped 20 s later was taken for a repeat tap ("swing away"), no result.
        var tr = ShotTracker(course: course, log: ShotLog(currentHole: 1))
        let start = tr.feed(beforeSwing: t0, location: tee)
        #expect(start == .added(1))
        let ball = ahead(10)
        let end = tr.feed(atBall: t0 + 20, location: ball)
        #expect(end == .added(2))
        let c = ShotCallout.make(shotNumber: 1, from: tr.shots[0].location, ball: tr.shots[1].location, hole: hole,
                                 playsLike: nil, clubs: ClubDistances())
        #expect(c.shotYards == 10)
    }

    @Test func longShotAfterAnAutoSwingIsMeasured() {
        var tr = ShotTracker(course: course, log: ShotLog(currentHole: 1))
        tr.feed(beforeSwing: t0, location: tee)
        tr.feed(swing: t0 + 30, location: tee)                 // the swing is absorbed by the marked shot
        let end = tr.feed(atBall: t0 + 200, location: ahead(240))
        #expect(end == .added(2))
        #expect(tr.shots.count == 2)
        #expect(Int(Geo.yards(tr.shots[0].location, tr.shots[1].location).rounded()) == 240)
    }

    @Test func tapBeforeSwingAtTheBallIsTheSameShotEvenMuchLater() {
        var tr = ShotTracker(course: course, log: ShotLog(currentHole: 1))
        tr.feed(beforeSwing: t0, location: tee)
        tr.feed(atBall: t0 + 200, location: ahead(240))
        // Five minutes waiting for the group ahead: still no extra zero-yard shot.
        let next = tr.feed(beforeSwing: t0 + 500, location: ahead(242))
        #expect(next == .replaced(2))
        #expect(tr.shots.count == 2)
        let end = tr.feed(atBall: t0 + 600, location: ahead(380))
        #expect(end == .added(3))
    }

    @Test func resultShowsUntilDoneThenTheMainScreen() {
        var p = PlayStateMachine(geometry: HoleGeometry.bundled(course: course), hole: 1)
        let c = ShotCallout.make(shotNumber: 1, from: tee, ball: ahead(200), hole: hole, playsLike: nil, clubs: ClubDistances())
        p.atBall(c, at: ahead(200), now: t0)
        #expect(p.screen == .atBall(c))
        #expect(c.title == "Drive, 200 yards")
        p.dismissAtBall()
        #expect(p.screen == .moving)
        #expect(p.shotSpot == ahead(200))
    }
}
