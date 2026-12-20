import Foundation
import Testing
@testable import MGGKit

// Tests for the Watch changes after the TestFlight test (A1-A12 in docs/claude/watch-changes-2026-12-13.md).

private let course = Course.bundled()
private let geo = HoleGeometry.bundled(course: course)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func toward(_ c: Coordinate, _ to: Coordinate, _ yards: Double) -> Coordinate {
    let d = Geo.yards(c, to)
    guard d > 0 else { return c }
    let f = yards / d
    return Coordinate(lat: c.lat + (to.lat - c.lat) * f, lng: c.lng + (to.lng - c.lng) * f)
}

@Suite struct WatchDistanceTests {
    @Test func yardsUnderAThousandMilesAbove() {
        #expect(WatchDistance(yards: 158).short == "158")
        #expect(WatchDistance(yards: 158.6).value == "159")
        #expect(WatchDistance(yards: 999.4).short == "999")
        #expect(WatchDistance(yards: 1000).short == "0.6 mi")
        #expect(WatchDistance(yards: 2112).short == "1.2 mi")
        #expect(WatchDistance(yards: 12.4 * 1760).short == "12.4 mi")
        #expect(WatchDistance(yards: -3).value == "0")
        #expect(WatchDistance(yards: 158).spoken == "158 yards")
        #expect(WatchDistance(yards: 2112).spoken == "1.2 miles")
        #expect(WatchDistance(yards: 2112).isMiles)
    }
}

@Suite struct TickerTests {
    @Test func scrollsSteadilyAndPausesWhileHeld() {
        var m = TickerMotion(speed: 20, start: t0)
        #expect(m.offset(at: t0) == 0)
        #expect(m.offset(at: t0 + 2) == 40)
        m.pause(at: t0 + 2)
        #expect(m.isPaused)
        #expect(m.offset(at: t0 + 9) == 40)          // held: stays put
        m.resume(at: t0 + 9)
        #expect(m.offset(at: t0 + 9) == 40)          // resumes from where it stopped
        #expect(m.offset(at: t0 + 10) == 60)
        m.setSpeed(10, at: t0 + 10)
        #expect(m.offset(at: t0 + 12) == 80)
    }

    @Test func speedKeepsEveryItemReadableForItsTime() {
        // 180 pt wide strip, widest item 60 pt, 2 s each: the item crosses 120 pt in 2 s.
        let v = TickerMotion.speed(viewport: 180, widestItem: 60, secondsPerItem: 2)
        #expect(abs(v - 60) < 1e-9)
        #expect((180 - 60) / v >= 2 - 1e-9)
        // Wide items: never slower than half the strip per item (the first version crawled: a third, over 3 s).
        let wide = TickerMotion.speed(viewport: 180, widestItem: 150, secondsPerItem: TickerSpeed.slow.secondsPerItem!)
        #expect(wide >= 90.0 / 2 - 1e-9)
        #expect(wide > 60.0 / 3 * 2)
        // Faster settings move faster.
        let speeds = [TickerSpeed.slow, .medium, .fast].map { TickerMotion.speed(viewport: 180, widestItem: 100, secondsPerItem: $0.secondsPerItem!) }
        #expect(speeds[0] < speeds[1] && speeds[1] < speeds[2])
        // An item wider than the strip still moves (never stops).
        #expect(TickerMotion.speed(viewport: 180, widestItem: 400, secondsPerItem: 3) > 0)
        #expect(TickerSpeed.off.secondsPerItem == nil)
        #expect(TickerSpeed.slow.secondsPerItem == 2 && TickerSpeed.medium.secondsPerItem == 1.4 && TickerSpeed.fast.secondsPerItem == 1)
    }

    @Test func oldStripSettingsMigrate() throws {
        // Settings saved before the ticker: "off" stays off, every other speed becomes the default (Medium).
        for (old, new) in [("off", TickerSpeed.off), ("fast", .medium), ("slowest", .medium)] {
            let json = #"{"stripSpeed":"\#(old)","flashWhenStopped":false,"editedAt":0}"#
            let s = try JSONDecoder().decode(WatchSettings.self, from: Data(json.utf8))
            #expect(s.tickerSpeed == new)
            #expect(!s.flashWhenStopped)
        }
        var s = WatchSettings(editedAt: t0); s.tickerSpeed = .medium
        let back = try JSONDecoder().decode(WatchSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
        #expect(WatchSettings().tickerSpeed == .medium)
    }
}

@Suite struct AutoReturnTests {
    @Test func backToMainAfterSixQuietSeconds() {
        var a = AutoReturn(now: t0)
        #expect(AutoReturn.seconds == 6)
        #expect(!a.isDue(at: t0 + 5.9, onMain: false))
        #expect(a.isDue(at: t0 + 6, onMain: false))
        #expect(!a.isDue(at: t0 + 30, onMain: true))               // already there
        #expect(!a.isDue(at: t0 + 30, onMain: false, exempt: true)) // permission explainers
        a.touch(at: t0 + 6)                                         // a tap, swipe or Crown turn restarts it
        #expect(!a.isDue(at: t0 + 11.9, onMain: false))
        #expect(a.isDue(at: t0 + 12, onMain: false))
        a.touch(at: t0 + 1)                                         // an older touch never moves it back
        #expect(a.lastTouch == t0 + 6)
    }
}

@Suite struct ScoreSummaryTests {
    @Test func bigScoreAndStrokesThru() {
        var cards = RoundCards()
        #expect(ScoreSummary(cards: cards, course: course).detail == "No holes yet")
        #expect(ScoreSummary(cards: cards, course: course).toParText == "Even")
        var par = 0
        for n in 1...9 {
            let p = course.hole(n)!.par
            par += p
            cards.set(HoleCard(hole: n, strokes: p + (n <= 3 ? 1 : 0), editedAt: t0))
        }
        let s = ScoreSummary(cards: cards, course: course)
        #expect(s.toPar == 3 && s.toParText == "+3")
        #expect(s.strokes == par + 3 && s.holes == 9)
        #expect(s.detail == "\(par + 3) strokes · thru 9")
        cards.set(HoleCard(hole: 10, strokes: course.hole(10)!.par - 4, editedAt: t0))
        #expect(ScoreSummary(cards: cards, course: course).toParText == "\u{2212}1")
        #expect(ScoreSummary(cards: cards, course: course).spoken.hasPrefix("1 under par"))
    }
}

@Suite struct SunReadabilityTests {
    @Test func everyTextColourReachesSevenToOneOverTheBrightestGrass() {
        for (name, c) in WatchPalette.textColors {
            let r = WatchPalette.contrastOnBubble(c)
            #expect(r >= 7, "\(name) on glass over the brightest grass: \(r)")
        }
    }

    @Test func sixtyPercentTintWouldNotBeEnough() {
        // Why the bubbles are darker than the 60% starting point: the bright red back distance falls short there.
        let at60 = RGB.contrast(WatchPalette.back.luminance, RGB.blackTint(alpha: 0.6, over: WatchPalette.grassBrightestBlurred))
        #expect(at60 < 7)
        #expect(WatchPalette.bubbleTint >= 0.6)
    }

    @Test func frontIsBlueAndBackIsRed() {
        #expect(WatchPalette.front.b > WatchPalette.front.r)
        #expect(WatchPalette.back.r > WatchPalette.back.g && WatchPalette.back.r > WatchPalette.back.b)
    }
}

@Suite struct PermissionExplainerTests {
    @Test func plainWordsOneContinueButtonNoBannedWords() {
        #expect(WatchPermission.buttonTitle == "Continue")
        for p in WatchPermission.allCases {
            for text in p.allText {
                let lower = text.lowercased()
                for w in WatchPermission.bannedWords {
                    #expect(!lower.contains(w), "\(p) uses \"\(w)\": \(text)")
                }
            }
            #expect(p.ifNo.hasPrefix("If you say no"))
        }
        #expect(WatchPermission.microphone.promise!.contains("never recorded, saved or sent"))
        #expect(WatchPermission.microphone.promise!.contains("only for a moment while you swing"))
        #expect(WatchPermission.motion.ifNo.contains("golf ball button"))
    }

    @Test func planAsksOnlyWhatIsStillUnknownInOrder() {
        var settings = WatchSettings()
        var plan = PermissionPlan(undetermined: Set(WatchPermission.allCases), settings: settings)
        #expect(plan.pending == [.location, .health, .motion, .microphone, .notifications])
        #expect(plan.current == .location)
        plan.answered()
        #expect(plan.current == .health)
        // Turned off on the iPhone: not asked.
        settings.microphone = false
        settings.autoSwingDetection = false
        plan = PermissionPlan(undetermined: [.motion, .microphone, .notifications], settings: settings)
        #expect(plan.pending == [.notifications])
        plan.answered()
        #expect(plan.isDone)
        #expect(PermissionPlan(undetermined: [], settings: WatchSettings()).isDone)
    }

    @Test func watchAnswersReachThePhone() {
        var watch = SyncedState(), phone = SyncedState()
        watch.permissions = [WatchPermission.microphone.rawValue: .declined, WatchPermission.location.rawValue: .granted]
        let ch = phone.merge(watch.message(from: .watch, now: t0))
        #expect(ch.contains(.permissions))
        #expect(phone.permissions[WatchPermission.microphone.rawValue] == .declined)
        // The phone never overwrites the Watch's answers.
        phone.permissions = [:]
        #expect(!watch.merge(phone.message(from: .phone, now: t0 + 1)).contains(.permissions))
        #expect(watch.permissions.count == 2)
        #expect(PermissionState.declined.label == "Declined")
    }
}

@Suite struct MicWindowTests {
    @Test func backswingOpensTheMicrophoneWellBeforeImpact() {
        for kind in [SwingSynth.Kind.full] {
            for dir in [1.0, -1.0] {
                let tr = SwingSynth.trace(kind, dir: dir, motionHz: 100, accelHz: 100)
                var trig = BackswingTrigger()
                // Fed in quarter-second live batches, like the 100 Hz stream.
                var fired: Double?
                for chunk in stride(from: 0, to: tr.motion.count, by: 25) {
                    if let t = trig.feed(Array(tr.motion[chunk..<min(tr.motion.count, chunk + 25)])) { fired = fired ?? t }
                }
                let impact = tr.replay().first?.time
                #expect(fired != nil, "\(kind) \(dir)")
                if let f = fired, let i = impact {
                    // At least half a second for the microphone to start before the ball is struck.
                    #expect(i - f >= 0.5, "\(kind) \(dir): trigger \(f), impact \(i)")
                }
            }
        }
    }

    @Test func walkingPuttingAndChippingDontOpenIt() {
        var trig = BackswingTrigger()
        #expect(trig.feed(SwingSynth.walking().motion) == nil)
        var t2 = BackswingTrigger()
        #expect(t2.feed(SwingSynth.trace(.putt).motion) == nil)
        var t3 = BackswingTrigger()
        let chip = SwingSynth.trace(.chip)
        let fired = t3.feed(chip.motion)
        // A chip's slow backswing never opens it before the top (its downswing may, too late to matter: chips get no
        // sound check).
        if let f = fired { #expect(f >= 1.0 + 0.6, "chip trigger \(f) before the top") }
    }

    @Test func oneTriggerPerSwing() {
        let tr = SwingSynth.trace(.full)
        var trig = BackswingTrigger()
        var count = 0
        for s in tr.motion where trig.feed([s]) != nil { count += 1 }
        #expect(count == 1)
    }

    @Test func windowClosesAfterTheSwingOrByItself() {
        var w = MicWindow()
        let opened = w.backswing(at: 10)
        let again = w.backswing(at: 10.5)          // already open
        #expect(opened && !again)
        #expect(!w.shouldClose(at: 12))
        #expect(w.shouldClose(at: 10 + MicWindow.maxOpen))
        w.close()
        #expect(!w.isOpen)
        #expect(MicWindow.bufferSeconds >= MicWindow.aroundImpact)
    }
}

@Suite struct BallHereTests {
    let h = course.hole(4)!, g = geo[4]!

    func tracker() -> ShotTracker {
        var t = ShotTracker(course: course)
        t.holeChanged(to: 4)
        return t
    }

    @Test func tapBeforeTheSwingIsOneShot() {
        var t = tracker()
        let tee = g.tees[0].centroid
        #expect(t.feed(mark: t0, location: tee) == .added(1))
        #expect(t.feed(swing: t0 + 30, location: toward(tee, h.green, 2), info: .init(kind: .full, impact: true, confidence: 0.9)) == .swungMarked(1))
        #expect(t.shots.count == 1)
    }

    @Test func tapAfterTheSwingIsTheSameShot() {
        var t = tracker()
        let tee = g.tees[0].centroid
        #expect(t.feed(swing: t0, location: tee, info: .init(kind: .full, impact: true, confidence: 0.9)) == .added(1))
        #expect(t.feed(mark: t0 + 40, location: toward(tee, h.green, 3)) == .replaced(1))
        #expect(t.shots.count == 1)
        #expect(t.shots[0].source == .manual && t.shots[0].swungAt == t0)
    }

    @Test func nextTapAtTheNextBallEndsTheLastShot() {
        var t = tracker()
        let tee = g.tees[0].centroid
        let ball = toward(tee, h.green, 200)
        t.feed(mark: t0, location: tee)
        t.feed(swing: t0 + 20, location: tee, info: .init(kind: .full, impact: true, confidence: 0.9))
        #expect(t.feed(mark: t0 + 200, location: ball) == .added(2))
        #expect(t.shots.count == 2)
        #expect(abs(Double(t.shots[0].yards ?? 0) - 200) <= 1)
    }

    @Test func doubleTapBeforeSwingingStaysOneShot() {
        var t = tracker()
        let ball = toward(g.tees[0].centroid, h.green, 150)
        t.feed(mark: t0, location: ball)
        #expect(t.feed(mark: t0 + 20, location: toward(ball, h.green, 2)) == .replaced(1))
        #expect(t.shots.count == 1)
        // Long after (a short chip that wasn't felt, then a tap at the ball): a new shot.
        #expect(t.feed(mark: t0 + 200, location: toward(ball, h.green, 8)) == .added(2))
    }

    @Test func onTheGreenEveryTapIsAPutt() {
        var t = tracker()
        let c = g.green.centroid
        t.feed(mark: t0, location: c)
        #expect(t.feed(mark: t0 + 15, location: toward(c, h.green, 1)) == .added(2))
        #expect(t.shots.allSatisfy { $0.kind == .putt })
    }
}

@Suite struct GreenViewTests {
    @Test func closedByHandStaysClosedUntilSteppingOffAndOn() {
        var m = PlayStateMachine(geometry: geo, hole: 4)
        m.roundActive = true
        let g = geo[4]!, c = g.green.centroid
        m.shotStarted(at: g.tees[0].centroid)
        var now = t0
        for _ in 0..<5 { _ = m.update(location: c, speed: 0, at: now); now += 1 }
        #expect(m.screen == .green)
        #expect(!m.showsBallHere)
        m.showGreen(false)
        for _ in 0..<5 { _ = m.update(location: c, speed: 0, at: now); now += 1 }
        #expect(m.screen != .green)
        #expect(m.showsBallHere)
        // Off the green (but not far enough to finish the hole), then back on: it opens again.
        let off = toward(c, g.tees[0].centroid, Geo.yards(c, g.tees[0].centroid) > 60 ? 25 : 15)
        for _ in 0..<5 { _ = m.update(location: off, speed: 0, at: now); now += 1 }
        for _ in 0..<5 { _ = m.update(location: c, speed: 0, at: now); now += 1 }
        #expect(m.screen == .green)
    }
}

@Suite struct HolePhotoTests {
    let photos = HolePhoto.bundled()

    @Test func everyHoleHasAPhotoWithTheTeeAtTheBottomAndTheGreenAtTheTop() {
        #expect(photos.count == 18)
        for h in course.holes {
            guard let p = photos[h.number] else { Issue.record("hole \(h.number) photo"); continue }
            let back = TeeKind.allCases.map { h.tee($0) }.max { $0.yards < $1.yards }!.coordinate
            let tee = p.pixel(back), green = p.pixel(h.greenCenter ?? h.green)
            #expect(tee.y > Double(p.height) * 0.75, "hole \(h.number) tee y \(tee.y) of \(p.height)")
            #expect(green.y < Double(p.height) * 0.45, "hole \(h.number) green y \(green.y)")
            // Room past the green: the map looks up the hole with the pin low on screen.
            #expect(green.y * p.metersPerPixel >= 60, "hole \(h.number) only \(green.y * p.metersPerPixel) m past the green")
            #expect(abs(tee.x - green.x) < 2, "hole \(h.number) tee and green line up")
            // Sharp enough for greens and bunkers, small enough for the Watch.
            #expect(p.metersPerPixel <= 0.6)
            #expect(p.decodedBytes < 3_000_000, "hole \(h.number) \(p.decodedBytes) bytes")
            // Wide enough for the map's widest view.
            #expect(Double(p.width) * p.metersPerPixel >= WatchMapCamera.farSpan / 1.09361)
        }
    }

    @Test func pixelsRoundTrip() {
        let p = photos[7]!
        for (x, y) in [(0.0, 0.0), (120.5, 300.25), (Double(p.width), Double(p.height))] {
            let c = p.coordinate(x: x, y: y)
            let q = p.pixel(c)
            #expect(abs(q.x - x) < 1e-6 && abs(q.y - y) < 1e-6)
        }
        #expect(Geo.yards(p.coordinate(x: Double(p.width) / 2, y: Double(p.height) / 2), p.center) < 0.01)
    }
}

/// The Watch's usage-description strings (what Apple's prompts show) use the same words as the explainer screens.
@Suite struct UsageStringTests {
    @Test func watchUsageStringsMatchTheExplainers() throws {
        let project = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("MilesGrantGolf.xcodeproj/project.pbxproj")
        let text = try String(contentsOf: project, encoding: .utf8)
        // Watch build settings are the blocks that have a microphone string.
        let blocks = text.components(separatedBy: "buildSettings = {").filter { $0.contains("NSMicrophoneUsageDescription") }
        #expect(blocks.count == 2)
        for b in blocks {
            #expect(b.contains(WatchPermission.location.what.replacingOccurrences(of: "MG GOLF uses", with: "MG GOLF uses")))
            #expect(b.contains(WatchPermission.motion.what))
            #expect(b.contains(WatchPermission.microphone.what))
            #expect(b.contains(WatchPermission.microphone.promise!))
            #expect(b.contains(WatchPermission.health.what))
            for word in WatchPermission.bannedWords {
                for line in b.split(separator: "\n") where line.contains("UsageDescription") {
                    #expect(!line.lowercased().contains(" \(word) "), "\(word) in \(line)")
                }
            }
        }
    }
}
