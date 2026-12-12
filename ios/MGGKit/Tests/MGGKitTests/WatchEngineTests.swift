import Foundation
import Testing
@testable import MGGKit

private let course = Course.bundled()
private let geo = HoleGeometry.bundled(course: course)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

/// `yards` from `c` toward `to`.
private func toward(_ c: Coordinate, _ to: Coordinate, _ yards: Double) -> Coordinate {
    let d = Geo.yards(c, to)
    guard d > 0 else { return c }
    let f = yards / d
    return Coordinate(lat: c.lat + (to.lat - c.lat) * f, lng: c.lng + (to.lng - c.lng) * f)
}

@Suite struct HoleGeometryTests {
    @Test func everyHoleHasItsShapes() {
        #expect(geo.count == 18)
        for h in course.holes {
            let g = geo[h.number]!
            #expect(!g.tees.isEmpty, "hole \(h.number) tees")
            #expect(g.green.points.count >= 3)
            #expect(g.spine.count >= 2)
            // The traced green holds the middle of the green; the spine ends near it.
            #expect(g.isOnGreen(h.greenCenter ?? h.green, bufferYards: 3), "hole \(h.number) green middle")
            #expect(Geo.yards(g.spine.last!, h.greenCenter ?? h.green) < 1, "hole \(h.number) spine end")
            // The white tee point is in (or right by) a traced tee box.
            #expect(g.isOnTee(h.tee(.mens).coordinate, bufferYards: 12), "hole \(h.number) tee box")
            // Centerline about as long as the card says (doglegs run a little longer).
            let card = Double(TeeKind.allCases.map { h.tee($0).yards }.max()!)
            #expect(g.spineYards > card * 0.85 && g.spineYards < card * 1.25, "hole \(h.number) spine \(g.spineYards) vs \(card)")
        }
    }

    @Test func alongSpineRoundTrips() {
        let g = geo[1]!
        for y in [0.0, 50, 150, 250] {
            let p = g.pointAlongSpine(y)
            #expect(abs(g.yardsAlongSpine(p) - y) < 1)
        }
        #expect(g.pointAlongSpine(-10) == g.spine.first)
        #expect(Geo.yards(g.pointAlongSpine(10_000), g.spine.last!) < 0.5)
    }

    @Test func holeWithoutTracedSpineRunsTeeToGreen() {
        let g = geo[2]!
        #expect(g.spine.count == 2)
        #expect(geo[1]!.spine.count == 11)   // back tee + 9 traced points + green
    }

    @Test func ringDistances() {
        let g = geo[5]!
        let mid = g.green.centroid
        #expect(g.green.yardsOutside(mid) == 0)
        let away = toward(mid, course.hole(5)!.tee(.mens).coordinate, 60)
        let d = g.green.yardsOutside(away)
        #expect(d > 30 && d < 60)
    }

    @Test func terrainPatchesMatchTheGreens() {
        let t = HoleTerrain.bundled()
        #expect(t.count == 18)
        for (n, pair) in t {
            let g = geo[n]!
            #expect(pair.green.metersIfInside(at: g.green.centroid) != nil, "hole \(n) green patch")
            #expect(pair.hole.width * pair.hole.height < 65_000, "hole \(n) 3D grid fits 16-bit indices")
            // True scale: a green's own height range is a few feet at most.
            let read = GreenRead(terrain: pair.green, green: g.green)
            #expect(read.dropInches >= 0 && read.dropInches < 60, "hole \(n) drop \(read.dropInches) in")
        }
    }
}

@Suite struct ClubAndSettingsTests {
    @Test func suggestsTheNearestClub() {
        let c = ClubDistances()
        #expect(c.suggestion(forPlaysLike: 152) == .iron5)
        #expect(c.suggestion(forPlaysLike: 135) == .iron6)   // tie 140/130: the longer club
        #expect(c.suggestion(forPlaysLike: 230) == .driver)
        #expect(c.suggestion(forPlaysLike: 60) == .lw)
        #expect(c.suggestion(forPlaysLike: 20) == nil)        // inside chip range
        var d = c
        d.set(.iron5, enabled: false)
        #expect(d.suggestion(forPlaysLike: 151) == .iron4)
        d.set(.iron4, yards: 999)
        #expect(d.yards(.iron4) == ClubDistances.maxYards)
    }

    @Test func averagesAreHintsOnly() {
        let loc = Coordinate(lat: 27.147, lng: -80.179)
        let shots = [TrackedShot(hole: 1, time: t0, location: loc, source: .auto, kind: .full, club: .iron7, yards: 128),
                     TrackedShot(hole: 2, time: t0, location: loc, source: .auto, kind: .full, club: .iron7, yards: 136),
                     TrackedShot(hole: 2, time: t0, location: loc, source: .auto, kind: .putt, club: .putter, yards: 9)]
        let avg = ClubDistances.averages(from: shots)
        #expect(avg[.iron7]?.yards == 132)
        #expect(avg[.iron7]?.count == 2)
        #expect(avg[.putter] == nil)
    }

    @Test func settingsMergeAndDefaults() throws {
        let s = WatchSettings()
        #expect(s.flashWhenStopped && !s.alwaysShowAtBall && s.autoMarkOnNextSwing && !s.flashOncePerShot)
        #expect(s.voiceOn && s.muteWhenWristDown && s.microphone && s.autoSwingDetection && s.autoGreenView)
        #expect(s.stripSpeed.seconds == 1.75)
        var w = s
        w.setQuickToggles(voiceMuted: true, at: t0)
        #expect(s.merged(with: w).voiceMuted)
        #expect(!w.shouldSpeak(wristRaised: true, justTapped: true))
        var p = WatchSettings(editedAt: t0 + 1)
        p.muteWhenWristDown = true
        #expect(!p.shouldSpeak(wristRaised: false, justTapped: false))
        #expect(p.shouldSpeak(wristRaised: true, justTapped: false))
        // Older saved settings without newer keys still load.
        let old = try JSONDecoder().decode(WatchSettings.self, from: Data(#"{"voiceOn":false}"#.utf8))
        #expect(!old.voiceOn && old.flashWhenStopped)
    }
}

@Suite struct PlayStateTests {
    var hole4: Hole { course.hole(4)! }
    var g4: HoleGeometry { geo[4]! }

    func machine(round: Bool = true) -> PlayStateMachine {
        var m = PlayStateMachine(geometry: geo, hole: 4)
        m.roundActive = round
        return m
    }

    @Test func movementNeedsThreeSeconds() {
        var d = MovementDetector()
        #expect(d.update(speed: 1.2, at: t0) == false)
        #expect(d.update(speed: 1.2, at: t0 + 2) == false)
        #expect(d.update(speed: 1.2, at: t0 + 3) == true)
        #expect(d.update(speed: 0.1, at: t0 + 4) == true)   // still moving: not stopped for 3 s yet
        #expect(d.update(speed: 0.1, at: t0 + 7) == false)
        #expect(!d.inCart)
        d.update(speed: 4, at: t0 + 8); d.update(speed: 4, at: t0 + 10.5)
        #expect(d.inCart)
    }

    @Test func teeToMovingToStoppedToAtBallToGreenToDone() {
        var m = machine()
        let tee = g4.tees[0].centroid
        var now = t0
        _ = m.update(location: tee, speed: 0, at: now)
        #expect(m.screen == .tee)
        #expect(m.showsAtBall)
        // Tee shot.
        m.shotStarted(at: tee)
        #expect(m.screen == .moving)
        // Walk 200 yd down the hole.
        let ball = g4.pointAlongSpine(200)
        for s in 1...10 {
            now += 1
            _ = m.update(location: g4.pointAlongSpine(Double(s) * 20), speed: 1.4, at: now)
        }
        #expect(m.screen == .moving)
        var flashed = false
        for _ in 0..<5 {
            now += 1
            if m.update(location: ball, speed: 0, at: now).contains(.flashAtBall) { flashed = true }
        }
        #expect(m.screen == .stopped)
        #expect(flashed)
        // At ball.
        let callout = ShotCallout.make(shotNumber: 1, from: tee, ball: ball, hole: hole4, playsLike: nil, clubs: ClubDistances())
        m.atBall(callout, at: ball, now: now)
        #expect(m.screen == .atBall(callout))
        #expect(callout.isDrive == (hole4.par >= 4))
        // Next shot, then walk onto the green.
        m.shotStarted(at: ball)
        let green = g4.green.centroid
        var entered = false
        for _ in 0..<5 {
            now += 1
            if m.update(location: green, speed: 0.2, at: now).contains(.enteredGreen) { entered = true }
        }
        #expect(entered)
        #expect(m.screen == .green)
        // Walk off toward the next tee: hole done.
        let nextTee = course.hole(5)!.tee(.mens).coordinate
        var done = false
        for k in 1...12 {
            now += 1
            let p = toward(green, nextTee, Double(k) * 6)
            if m.update(location: p, speed: 1.3, at: now).contains(.holeFinished(4)) { done = true; break }
        }
        #expect(done)
        #expect(m.screen == .holeDone(4))
        m.cardClosed()
        m.setHole(5)
        #expect(m.hole == 5)
    }

    @Test func flashOnlyOncePerShotWhenAsked() {
        var s = WatchSettings(); s.flashOncePerShot = true
        var m = PlayStateMachine(geometry: geo, hole: 4, settings: s)
        m.roundActive = true
        m.shotStarted(at: g4.tees[0].centroid)
        let ball = g4.pointAlongSpine(180)
        var now = t0, flashes = 0
        for round in 0..<2 {
            for _ in 0..<5 { now += 1; _ = m.update(location: g4.pointAlongSpine(Double(100 + round * 20)), speed: 1.5, at: now) }
            for _ in 0..<5 { now += 1; flashes += m.update(location: ball, speed: 0, at: now).filter { $0 == .flashAtBall }.count }
        }
        #expect(flashes == 1)
    }

    @Test func noFlashWhenSettingOff() {
        var s = WatchSettings(); s.flashWhenStopped = false
        var m = PlayStateMachine(geometry: geo, hole: 4, settings: s)
        m.shotStarted(at: g4.tees[0].centroid)
        var now = t0, flashes = 0
        for _ in 0..<6 { now += 1; flashes += m.update(location: g4.pointAlongSpine(150), speed: 0, at: now).count }
        #expect(m.screen == .stopped)
        #expect(flashes == 0)
    }

    @Test func nextTeeBoxAdvances() {
        var m = machine()
        m.shotStarted(at: g4.tees[0].centroid)
        let next = geo[5]!.tees[0].centroid
        var events: [PlayStateMachine.Event] = []
        for k in 0..<5 { events += m.update(location: next, speed: 0, at: t0 + Double(k)) }
        #expect(events.contains(.holeFinished(4)))
        #expect(events.contains(.advance(to: 5)))
    }

    @Test func roundAutoStartsOnTheFirstOrTenthTee() {
        for start in [1, 10] {
            var m = PlayStateMachine(geometry: geo, hole: start)
            let tee = geo[start]!.tees[0].centroid
            var events: [PlayStateMachine.Event] = []
            for k in 0...21 { events += m.update(location: tee, speed: 0, at: t0 + Double(k)) }
            #expect(events.contains(.autoStartRound(hole: start)))
        }
        // Not on another tee, and not with a round going.
        var other = PlayStateMachine(geometry: geo, hole: 4)
        var e: [PlayStateMachine.Event] = []
        for k in 0...25 { e += other.update(location: g4.tees[0].centroid, speed: 0, at: t0 + Double(k)) }
        #expect(!e.contains { if case .autoStartRound = $0 { true } else { false } })
    }

    @Test func calloutWordsAndClub() {
        let h = hole4
        let ball = toward(h.green, h.tee(.mens).coordinate, 150)
        let c = ShotCallout.make(shotNumber: 2, from: toward(ball, h.tee(.mens).coordinate, 162), ball: ball, hole: h,
                                 playsLike: 152, clubs: ClubDistances())
        #expect(c.title == "Shot 2, 162 yards")
        #expect(c.club == .iron5)
        #expect(c.spoken.contains("150 to the pin, plays 152"))
        #expect(c.spoken.hasSuffix("5 iron."))
        let drive = ShotCallout.make(shotNumber: 1, from: h.tee(.mens).coordinate, ball: ball, hole: h, playsLike: nil,
                                     clubs: ClubDistances())
        #expect(drive.title.hasPrefix(h.par >= 4 ? "Drive, " : "Shot 1, "))
    }

    @Test func stripRotatesAndPausesOnSwipe() {
        var r = StripRotator(count: 3, interval: 1.75, start: t0)
        #expect(r.index(at: t0) == 0)
        #expect(r.index(at: t0 + 1.8) == 1)
        #expect(r.index(at: t0 + 3.6) == 2)
        #expect(r.index(at: t0 + 5.3) == 0)
        r.swipe(to: 2, at: t0 + 6)
        #expect(r.index(at: t0 + 15) == 2)          // paused 10 s
        #expect(r.index(at: t0 + 16.1) == 2)
        #expect(r.index(at: t0 + 17.8) == 0)
        var off = StripRotator(count: 3, interval: nil, start: t0)
        #expect(off.index(at: t0 + 100) == 0)
        off.swipe(to: 1, at: t0)
        #expect(off.index(at: t0 + 100) == 1)
    }

    @Test func fixQuality() {
        #expect(FixQuality.isUsable(accuracy: 5))
        #expect(!FixQuality.isUsable(accuracy: 16))
        #expect(!FixQuality.isUsable(accuracy: nil))
        #expect(!FixQuality.isUsable(accuracy: -1))
    }
}

@Suite struct ScoringTests2 {
    let hole4 = course.hole(4)!
    var g4: HoleGeometry { geo[4]! }

    func shot(_ c: Coordinate, _ kind: TrackedShot.Kind, _ i: Int) -> TrackedShot {
        TrackedShot(hole: 4, time: t0 + Double(i) * 60, location: c, source: .auto, kind: kind)
    }

    @Test func autoCountFairwayAndGIR() {
        let tee = g4.tees[0].centroid
        let fairwaySpot = g4.fairway[0].centroid
        let onGreen = g4.green.centroid
        #expect(g4.isOnFairway(fairwaySpot))
        // Par 4: drive to the fairway, approach to the green, two putts = 4, FIR, GIR.
        let shots = [shot(tee, .full, 0), shot(fairwaySpot, .full, 1), shot(onGreen, .putt, 2), shot(onGreen, .putt, 3)]
        let g = AutoScore.guess(shots: shots, penalties: 0, hole: hole4, geometry: g4)
        #expect(hole4.par == 4)
        #expect(g.strokes == 4 && g.putts == 2 && g.fullShots == 2)
        #expect(g.fairwayHit == true)
        #expect(g.greenInRegulation == true)
        #expect(g.breakdown == "2 shots + 2 putts")
        // A penalty: 5, and the green is no longer in regulation.
        let p = AutoScore.guess(shots: shots, penalties: 1, hole: hole4, geometry: g4)
        #expect(p.strokes == 5 && p.greenInRegulation == false)
        #expect(p.breakdown == "2 shots + 2 putts + 1 penalty")
        // Missed fairway: second shot from outside the fairway and green.
        let rough = toward(fairwaySpot, g4.outline!.points[0], 200)
        let miss = AutoScore.guess(shots: [shot(tee, .full, 0), shot(rough, .full, 1), shot(onGreen, .putt, 2)],
                                   penalties: 0, hole: hole4, geometry: g4)
        #expect(miss.fairwayHit == (g4.isOnFairway(rough) || g4.isOnGreen(rough)))
    }

    @Test func parThreeHasNoFairway() {
        let par3 = course.holes.first { $0.par == 3 }!
        let g = geo[par3.number]!
        let s = [TrackedShot(hole: par3.number, time: t0, location: g.tees[0].centroid, source: .auto, kind: .full),
                 TrackedShot(hole: par3.number, time: t0 + 60, location: g.green.centroid, source: .auto, kind: .putt)]
        let guess = AutoScore.guess(shots: s, penalties: 0, hole: par3, geometry: g)
        #expect(guess.fairwayHit == nil)
        #expect(guess.greenInRegulation == true)
    }

    @Test func cardsNewestEditWinsAndNoDoublePost() {
        var watch = RoundCards(roundKey: "rp1")
        var phone = RoundCards(roundKey: "rp1")
        watch.set(HoleCard(hole: 1, strokes: 5, putts: 2, editedAt: t0))
        phone.set(HoleCard(hole: 1, strokes: 4, putts: 2, editedAt: t0 + 10))
        phone.set(HoleCard(hole: 2, strokes: 3, editedAt: t0 + 20))
        watch.set(HoleCard(hole: 1, strokes: 6, editedAt: t0 - 5))   // older edit ignored
        #expect(watch.cards[1]?.strokes == 5)
        let changed = watch.merge(phone)
        #expect(changed)
        #expect(watch.cards[1]?.strokes == 4)
        #expect(watch.cards[2]?.strokes == 3)
        // The phone posts both; the Watch learns it and has nothing left to post.
        #expect(phone.toPost(roundPlayerId: "rp1").map(\.hole) == [1, 2])
        phone.markPosted(roundPlayerId: "rp1", hole: 1, strokes: 4)
        phone.markPosted(roundPlayerId: "rp1", hole: 2, strokes: 3)
        watch.merge(phone)
        #expect(watch.toPost(roundPlayerId: "rp1").isEmpty)
        // A later edit on the Watch needs posting again (once).
        watch.set(HoleCard(hole: 2, strokes: 4, editedAt: t0 + 30))
        #expect(watch.toPost(roundPlayerId: "rp1").map(\.hole) == [2])
        #expect(watch.toPost(roundPlayerId: nil).isEmpty)
        // Merging the same thing twice changes nothing.
        let changedAgain = watch.merge(phone)
        #expect(!changedAgain || watch.cards[2]?.strokes == 4)
    }

    @Test func pendingChipCountsAndCanBeConfirmed() {
        var t = ShotTracker(course: course, log: ShotLog(currentHole: 4))
        let tee = g4.tees[0].centroid
        t.feed(swing: t0, location: tee, info: .init(kind: .full, impact: true, confidence: 0.9))
        let near = g4.pointAlongSpine(Double(hole4.tee(.mens).yards) - 25)
        t.feed(swing: t0 + 300, location: near, info: .init(kind: .chip, impact: true,
                                                              confidence: 0.6, pending: true))
        #expect(t.shots.count == 2)
        #expect(t.pendingShot != nil)
        t.confirm(shotId: t.pendingShot!.id)
        #expect(t.pendingShot == nil)
    }

    @Test func atBallMarkThenSwingIsOneShot() {
        var t = ShotTracker(course: course, log: ShotLog(currentHole: 4))
        let spot = g4.pointAlongSpine(150)
        t.feed(mark: t0, location: spot)
        let r = t.feed(swing: t0 + 70, location: toward(spot, g4.green.centroid, 2), info: .init(kind: .full, impact: true, confidence: 0.9))
        #expect(r == .swungMarked(1))
        #expect(t.shots.count == 1)
        // The next swing far away is a new shot.
        let r2 = t.feed(swing: t0 + 300, location: g4.pointAlongSpine(300), info: .init(kind: .full, impact: true, confidence: 0.9))
        #expect(r2 == .added(2))
    }

    @Test func practiceSwingsKeepTheRealStrike() {
        var t = ShotTracker(course: course, log: ShotLog(currentHole: 4))
        let spot = g4.pointAlongSpine(120)
        t.feed(swing: t0, location: spot, info: .init(kind: .full, impact: false, confidence: 0.9))
        t.feed(swing: t0 + 6, location: spot, info: .init(kind: .full, impact: true, confidence: 0.9))
        // A rehearsal swing right after the real one doesn't replace it.
        let r = t.feed(swing: t0 + 12, location: spot, info: .init(kind: .full, impact: false, confidence: 0.9))
        #expect(r == .ignored)
        #expect(t.shots.count == 1)
        #expect(t.shots[0].impactFelt == true)
    }

    @Test func measureToNextSwingOff() {
        var t = ShotTracker(course: course, log: ShotLog(currentHole: 4))
        t.rules.measureToNextSwing = false
        t.feed(swing: t0, location: g4.tees[0].centroid)
        t.feed(swing: t0 + 300, location: g4.pointAlongSpine(200))
        #expect(t.shots[0].yards == nil)
        t.rules.measureToNextSwing = true
        t.feed(mark: t0 + 600, location: g4.pointAlongSpine(300))
        #expect(t.shots[1].yards != nil)
    }
}

@Suite struct LightningDisplayTests {
    func alert(_ mi: Double) -> LightningRule.Alert { .init(lastStrike: t0, miles: mi, bearing: 225, count: 1) }

    @Test func tiersAndEvents() {
        var d = LightningDisplay()
        #expect(d.tier == .none)
        #expect(d.update(alert(15)) == [.tap])
        #expect(d.tier == .within20 && !d.glowing)
        #expect(d.label == "15 mi SW")
        #expect(d.update(alert(14)) == [])
        #expect(d.update(alert(9)) == [.glow])
        #expect(d.glowing && d.tier == .within10)
        #expect(d.update(alert(8)) == [])
        #expect(d.update(nil) == [.cleared])
        #expect(d.tier == .none && !d.glowing)
    }

    @Test func dismissAndComeBack() {
        var d = LightningDisplay()
        _ = d.update(alert(9))
        d.dismissGlow()
        #expect(!d.glowing && d.tier == .within10)
        #expect(d.update(alert(7)) == [])            // only 2 mi closer
        #expect(d.update(alert(6)) == [.glow])       // 3 mi closer than at dismissal
        d.dismissGlow()
        #expect(d.update(alert(5.5)) == [])
        #expect(d.update(alert(4.8)) == [.glow])     // within 5 mi
    }

    @Test func dismissedWithinFiveStaysDismissedUntilThreeCloser() {
        var d = LightningDisplay()
        _ = d.update(alert(4.5))
        d.dismissGlow()
        #expect(d.update(alert(3)) == [])
        #expect(d.update(alert(1.4)) == [.glow])
    }
}

@Suite struct WatchSyncTests {
    @Test func roundStartAndEndMirror() throws {
        var watch = SyncedState(), phone = SyncedState()
        let r = watch.startRound(hole: 1, at: t0)
        let ch = phone.merge(watch.message(from: .watch, now: t0))
        #expect(ch.contains(.roundStarted))
        #expect(phone.round?.id == r.id && phone.currentHole == 1)
        // The phone signs the round in on the server.
        phone.setRoundPlayerId("rp9", at: t0 + 5)
        let ch2 = watch.merge(phone.message(from: .phone, now: t0 + 5))
        #expect(ch2.contains(.roundId))
        #expect(watch.round?.roundPlayerId == "rp9" && watch.cards.roundKey == "rp9")
        // The phone ends it.
        phone.endRound(at: t0 + 3600)
        let ended = watch.merge(phone.message(from: .phone, now: t0 + 3600))
        #expect(ended.contains(.roundEnded))
        #expect(watch.round?.isActive == false)
    }

    @Test func tokenOnlyFromThePhoneAndNeverSaved() throws {
        var watch = SyncedState()
        var phone = SyncedState(); phone.token = "abc"
        watch.merge(phone.message(from: .phone))
        #expect(watch.token == "abc")
        var w2 = SyncedState(); w2.token = "evil"
        var p2 = SyncedState(); p2.token = "abc"
        p2.merge(w2.message(from: .watch))
        #expect(p2.token == "abc")
        let data = try JSONEncoder().encode(watch)
        #expect(!String(decoding: data, as: UTF8.self).contains("abc"))
    }

    @Test func messageRoundTripsThroughADictionary() {
        var s = SyncedState()
        _ = s.startRound(hole: 10, at: t0)
        s.setCard(HoleCard(hole: 10, strokes: 5, putts: 2, penalties: 1, fairwayHit: true, greenInRegulation: false, editedAt: t0 + 60))
        let m = s.message(from: .watch, now: t0 + 61)
        let back = WatchSync(dictionary: m.dictionary())
        #expect(back == m)
        #expect(WatchSync(dictionary: ["state": Data()]) == nil)
    }

    @Test func newestHoleAndSettingsWin() {
        var a = SyncedState(), b = SyncedState()
        a.setHole(7, at: t0 + 10)
        b.setHole(6, at: t0 + 5)
        let toPhone = b.merge(a.message(from: .watch))
        #expect(toPhone.contains(.hole))
        #expect(b.currentHole == 7)
        let back = a.merge(b.message(from: .phone))
        #expect(!back.contains(.hole))
        var s = WatchSettings(editedAt: t0 + 100); s.stripSpeed = .slow
        b.settings = s
        a.merge(b.message(from: .phone))
        #expect(a.settings.stripSpeed == .slow)
    }

    @Test func aLaterRoundReplacesAnOlderOne() {
        var watch = SyncedState(), phone = SyncedState()
        _ = watch.startRound(hole: 1, at: t0)
        watch.setCard(HoleCard(hole: 1, strokes: 5, editedAt: t0 + 60))
        _ = phone.startRound(hole: 10, at: t0 + 86_400)
        let ch = watch.merge(phone.message(from: .phone))
        #expect(ch.contains(.roundStarted))
        #expect(watch.cards.cards.isEmpty)
        #expect(watch.round?.startHole == 10)
    }
}

@Suite struct GreenMapTests {
    /// A perfectly flat green and one tilted 2% down to the east.
    func grid(tilt: Double) -> TerrainGrid {
        let c = Coordinate(lat: 27.147, lng: -80.179)
        let w = 61, h = 61
        let mPerLng = LocalFrame.metersPerDegree * cos(c.lat * .pi / 180)
        let west = c.lng - 30 / mPerLng, east = c.lng + 30 / mPerLng
        let south = c.lat - 30 / LocalFrame.metersPerDegree, north = c.lat + 30 / LocalFrame.metersPerDegree
        var cm: [Int16] = []
        for _ in 0..<h { for i in 0..<w { cm.append(Int16((300 - tilt * Double(i - 30)).rounded())) } }
        return TerrainGrid(west: west, south: south, east: east, north: north, width: w, height: h, centimeters: cm)
    }

    func circle(r: Double) -> Ring {
        let c = Coordinate(lat: 27.147, lng: -80.179)
        let f = LocalFrame(origin: c)
        return Ring((0..<36).map { k in
            let a = Double(k) * 10 * .pi / 180
            return f.coordinate(x: r * cos(a), y: r * sin(a))
        })
    }

    @Test func flatGreenLooksFlat() {
        let read = GreenRead(terrain: grid(tilt: 0), green: circle(r: 12))
        #expect(Set(read.cells.map(\.band)) == [0])
        #expect(read.dropInches < 0.5)
        #expect(read.arrows.allSatisfy { $0.slopePercent < 0.1 })
    }

    @Test func tiltedGreenBandsAndArrows() {
        let read = GreenRead(terrain: grid(tilt: 2), green: circle(r: 12))   // 2 cm per meter = 2%
        // 24 m across at 2% = 48 cm = about 19 in: 6 bands of 3 in, not stretched to all 8.
        #expect(abs(read.dropInches - 18.9) < 1.5)
        #expect((read.cells.map(\.band).max() ?? 0) == 6)
        for a in read.arrows {
            #expect(abs(a.slopePercent - 2) < 0.2)
            #expect(abs(a.downhillBearing - 90) < 3)            // drains east
        }
        // Putting north (across the slope): ground falls to the right, so it breaks right; level.
        let f = read.frame
        let p = read.putt(from: f.coordinate(x: 0, y: -6), to: f.coordinate(x: 0, y: 4))
        #expect(p.breakInches > 0)
        #expect(p.breakText.hasPrefix("Breaks right"))
        #expect(abs(p.uphillInches) < 1)
        #expect(p.distanceFeet == 33)
        // Putting west is uphill.
        let up = read.putt(from: f.coordinate(x: 5, y: 0), to: f.coordinate(x: -5, y: 0))
        #expect(up.slopeText.hasPrefix("Uphill"))
        #expect(abs(up.breakInches) < 1)
    }

    @Test func crownRunsFromGolferToPin() {
        let g = geo[9]!
        let pin = course.hole(9)!.green
        let golfer = g.pointAlongSpine(100)
        let cam = WatchMapCamera(geometry: g, golfer: golfer, pin: pin)
        #expect(Geo.yards(cam.target(crown: 0), golfer) < 15)
        #expect(cam.target(crown: 1) == pin)
        let mid = cam.target(crown: 0.5)
        #expect(g.yardsAlongSpine(mid) > 100)
        let v = cam.view(crown: 0, golfer: golfer)
        #expect(v.center == golfer && v.spanYards == WatchMapCamera.nearSpan)
        let d = WatchMapCamera.distances(golfer: golfer, target: mid, pin: pin)
        #expect((d.toTarget ?? 0) > 0 && d.toPin > 0)
    }

    @Test func lowPolyMeshesFitTheCapOnEveryHole() {
        let t = HoleTerrain.bundled()
        var biggest = 0
        for n in 1...18 {
            let mesh = LowPolyHole(terrain: t[n]!.hole, geometry: geo[n]!)
            #expect(mesh != nil, "hole \(n)")
            biggest = max(biggest, mesh?.byteSize ?? 0)
            // True scale: heights stay within the course's few meters.
            let ys = stride(from: 1, to: mesh?.positions.count ?? 0, by: 3).map { mesh!.positions[$0] }
            #expect((ys.max() ?? 0) < 15, "hole \(n)")
            #expect(mesh?.surfaces.contains(.green) == true, "hole \(n) has green")
        }
        #expect(biggest < LowPolyHole.memoryCap)
    }
}

@Suite struct StrikeSoundTests {
    static let rate = 16_000.0

    /// 1.5 s of quiet wind noise with an optional strike at `at` s.
    func buffer(strikeAt at: Double?, decay: Double = 0.006, bright: Bool = true, second: Double? = nil,
                level: Float = 0.6) -> [Float] {
        var rng = SwingSynth.SplitMix(seed: 3)
        var s = (0..<Int(1.5 * Self.rate)).map { _ in Float(rng.signed() * 0.004) }
        func add(_ t0: Double, _ amp: Float) {
            let f = bright ? 5200.0 : 900.0
            for i in 0..<Int(0.08 * Self.rate) {
                let k = Int(t0 * Self.rate) + i
                guard k < s.count else { break }
                let t = Double(i) / Self.rate
                s[k] += amp * Float(exp(-t / decay) * sin(2 * .pi * f * t))
            }
        }
        if let at { add(at, level) }
        if let second { add(second, level * 0.8) }
        return s
    }

    @Test func realHitLinesUpWithMotion() {
        let r = StrikeSound.analyze(buffer(strikeAt: 0.75), sampleRate: Self.rate, impactAt: 0.76, fullSwing: true)
        #expect(r.hit)
        #expect(abs(r.offset ?? 1) < 0.02)
        #expect(r.grade == .pure)
        #expect(StrikeSound.shownGrade(r) == .pure)
    }

    @Test func someoneElsesHitIsIgnored() {
        let r = StrikeSound.analyze(buffer(strikeAt: 0.3), sampleRate: Self.rate, impactAt: 0.9, fullSwing: true)
        #expect(!r.hit)
    }

    @Test func practiceSwingHasNoTransient() {
        let r = StrikeSound.analyze(buffer(strikeAt: nil), sampleRate: Self.rate, impactAt: 0.75, fullSwing: true)
        #expect(!r.hit)
        #expect(r.grade == .miss)
        let putt = StrikeSound.analyze(buffer(strikeAt: nil), sampleRate: Self.rate, impactAt: 0.75, fullSwing: false)
        #expect(putt.grade == nil)
    }

    @Test func dullTwoPartIsFat() {
        let r = StrikeSound.analyze(buffer(strikeAt: 0.75, decay: 0.01, bright: false, second: 0.765),
                                    sampleRate: Self.rate, impactAt: 0.75, fullSwing: true)
        #expect(r.hit)
        #expect(r.grade == .fat)
    }

    @Test func ringingIsOffCentre() {
        let r = StrikeSound.analyze(buffer(strikeAt: 0.75, decay: 0.02), sampleRate: Self.rate, impactAt: 0.75, fullSwing: true)
        #expect(r.hit)
        #expect(r.grade == .good)
    }
}
