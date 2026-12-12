import Foundation
import Testing
@testable import MGGKit

/// Synthetic wrist traces shaped after published swing timing (backswing ~0.9 s, top-to-impact ~0.26 s), used until
/// real traces from the Watch's DEBUG capture are added to `Traces/`.
enum SwingSynth {
    enum Kind { case full, chip, putt }
    static let gravity = (x: 0.0, y: -1.0, z: 0.0)

    /// `dir` flips the turn (other wrist / crown the other way). `motionHz` 200 with `accelHz` 800 is a Series 8+/Ultra
    /// in a workout; 100/100 is the older fallback.
    static func trace(_ kind: Kind, dir: Double = 1, motionHz: Double = 200, accelHz: Double = 800, impact: Bool = true,
                      startAt t0: Double = 1.0) -> SwingTrace {
        let (bs, bsw, ds, peak, ft, imp): (Double, Double, Double, Double, Double, Double) = switch kind {
        case .full: (0.9, 4, 0.26, 25, 0.54, 10)
        case .chip: (0.6, 2, 0.35, 8, 0.5, 4)
        case .putt: (0.6, 1.5, 0.3, 2, 0.3, 0.5)
        }
        let top = t0 + bs, hit = top + ds, finish = hit + ft, end = finish + 1.5
        func omega(_ t: Double) -> Double {
            if t < t0 { return 0 }
            if t < top { return -dir * bsw * sin(.pi * (t - t0) / bs) }
            if t < hit { return dir * peak * sin(.pi / 2 * (t - top) / ds) }
            if t < finish { return dir * peak * cos(.pi / 2 * (t - hit) / ft) }
            return 0
        }
        func user(_ w: Double) -> Double { kind == .putt ? min(0.3, w * w * 0.05) : min(8, w * w * 0.6 / 9.8) }
        var motion: [MotionSample] = []
        for k in 0..<Int(end * motionHz) {
            let t = Double(k) / motionHz, w = omega(t)
            // Rotation about gravity (0,-1,0) is -ry, so ry = -w; a little off-plane turn too.
            motion.append(MotionSample(t: t, rx: 0.1 * abs(w), ry: -w, rz: 0, gx: 0, gy: -1, gz: 0, ax: user(w)))
        }
        var accel: [AccelSample] = []
        for k in 0..<Int(end * accelHz) {
            let t = Double(k) / accelHz
            var x = user(omega(t))
            if impact, t >= hit, t < hit + 0.02 {
                let dt = t - hit
                x += imp * exp(-dt / 0.004) * cos(2 * .pi * 300 * dt)
            }
            accel.append(AccelSample(t: t, x: x, y: -1, z: 0))
        }
        let expected: SwingClass = switch kind { case .full: .full; case .chip: .partial; case .putt: .putt }
        return SwingTrace(label: "\(kind)", expected: expected, motion: motion, accel: accel)
    }

    /// Ten seconds of walking: arm swing about a horizontal axis, step bumps.
    static func walking() -> SwingTrace {
        var m: [MotionSample] = [], a: [AccelSample] = []
        for k in 0..<2000 {
            let t = Double(k) / 200
            let w = 2.5 * sin(2 * .pi * 0.95 * t)
            m.append(MotionSample(t: t, rx: w, ry: -0.3 * sin(2 * .pi * 1.9 * t), rz: 0, gx: 0, gy: -1, gz: 0,
                                  ax: 0.3 * abs(sin(2 * .pi * 1.9 * t))))
        }
        for k in 0..<8000 { let t = Double(k) / 800; a.append(AccelSample(t: t, x: 0.3 * abs(sin(2 * .pi * 1.9 * t)), y: -1, z: 0)) }
        return SwingTrace(label: "walking", expected: .notSwing, motion: m, accel: a)
    }

    /// Waving: fast back-and-forth turns.
    static func waving() -> SwingTrace {
        var m: [MotionSample] = [], a: [AccelSample] = []
        for k in 0..<1200 {
            let t = Double(k) / 200
            let w = 6 * sin(2 * .pi * 2.5 * t)
            m.append(MotionSample(t: t, rx: 0.5 * w, ry: -0.5 * w, rz: w, gx: 0, gy: -1, gz: 0, ax: 0.5))
        }
        for k in 0..<4800 { a.append(AccelSample(t: Double(k) / 800, x: 0.5, y: -1, z: 0)) }
        return SwingTrace(label: "waving", expected: .notSwing, motion: m, accel: a)
    }

    /// Riding a cart: sharp jolts (bumps) with small, short turns in every direction.
    static func cart() -> SwingTrace {
        var rng = SplitMix(seed: 7)
        var m: [MotionSample] = [], a: [AccelSample] = []
        for k in 0..<3000 {
            let t = Double(k) / 200
            let bump = k % 170 < 8
            let s = bump ? 1.4 : 0.15
            m.append(MotionSample(t: t, rx: s * rng.signed(), ry: s * rng.signed(), rz: s * rng.signed(),
                                  gx: 0, gy: -1, gz: 0, ax: bump ? 1.5 : 0.05))
        }
        for k in 0..<12000 {
            let bump = (k / 4) % 170 < 8
            a.append(AccelSample(t: Double(k) / 800, x: bump ? 2 * rng.signed() : 0.02 * rng.signed(), y: -1, z: 0))
        }
        return SwingTrace(label: "cart", expected: .notSwing, motion: m, accel: a)
    }

    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func signed() -> Double { Double(next() % 2001) / 1000 - 1 }
    }
}

@Suite struct SwingClassifierTests {
    @Test(arguments: [1.0, -1.0])
    func fullSwingWithImpact(dir: Double) {
        for (mhz, ahz) in [(200.0, 800.0), (100.0, 100.0)] {
            let found = SwingSynth.trace(.full, dir: dir, motionHz: mhz, accelHz: ahz).replay()
            #expect(found.count == 1, "\(mhz)/\(ahz) Hz")
            #expect(found.first?.swingClass == .full)
            #expect(found.first?.impact == true)
            #expect((found.first?.confidence ?? 0) > 0.8)
            // Top to impact as shaped (0.26 s).
            #expect(abs((found.first?.features.downswingSeconds ?? 0) - 0.26) < 0.03)
        }
    }

    @Test func practiceSwingHasNoImpact() {
        let found = SwingSynth.trace(.full, impact: false).replay()
        #expect(found.count == 1)
        #expect(found.first?.swingClass == .full)
        #expect(found.first?.impact == false)
    }

    @Test func chipIsPartial() {
        let found = SwingSynth.trace(.chip).replay()
        #expect(found.map(\.swingClass) == [.partial])
        #expect(found.first?.impact == true)
    }

    @Test func puttIsAPutt() {
        for (mhz, ahz) in [(200.0, 800.0), (100.0, 100.0)] {
            let found = SwingSynth.trace(.putt, motionHz: mhz, accelHz: ahz).replay()
            #expect(found.map(\.swingClass) == [.putt], "\(mhz)/\(ahz) Hz")
        }
    }

    @Test func walkingWavingAndCartAreNotSwings() {
        #expect(SwingSynth.walking().replay().isEmpty)
        #expect(SwingSynth.waving().replay().isEmpty)
        #expect(SwingSynth.cart().replay().isEmpty)
    }

    @Test func twoSwingsInATraceAreBothFound() {
        var a = SwingSynth.trace(.full, impact: false)
        let b = SwingSynth.trace(.full, startAt: 1.0)
        let shift = (a.motion.last?.t ?? 0) + 0.005
        a.motion += b.motion.map { var s = $0; s.t += shift; return s }
        a.accel += b.accel.map { var s = $0; s.t += shift; return s }
        let found = a.replay()
        #expect(found.count == 2)
        #expect(found.map(\.impact) == [false, true])
    }

    @Test func traceRoundTripsThroughJSON() throws {
        let t = SwingSynth.trace(.putt, motionHz: 100, accelHz: 100)
        let back = try JSONDecoder().decode(SwingTrace.self, from: JSONEncoder().encode(t))
        #expect(back == t)
        #expect(back.replay().map(\.swingClass) == [.putt])
    }

    /// Real traces from the Watch's DEBUG capture, if any have been added to Tests/MGGKitTests/Traces.
    @Test func recordedTracesReplay() throws {
        guard let dir = Bundle.module.url(forResource: "Traces", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.pathExtension == "json" {
            let trace = try JSONDecoder().decode(SwingTrace.self, from: Data(contentsOf: f))
            guard let expected = trace.expected else { continue }
            let found = trace.replay()
            if expected == .notSwing {
                #expect(found.isEmpty, "\(f.lastPathComponent)")
            } else {
                #expect(found.contains { $0.swingClass == expected }, "\(f.lastPathComponent)")
            }
        }
    }

    @Test func featureLogTunesTheFullSwingFloor() {
        var log = SwingFeatureLog()
        let base = SwingThresholds()
        #expect(log.tuned(base) == base)
        func f(_ peak: Double) -> SwingFeatures {
            SwingFeatures(peakRotation: peak, backswingRotation: 3, backswingSeconds: 0.9, downswingSeconds: 0.26,
                          impactJerk: 2, impactPeakG: 9, settleSeconds: 0.5, hadAddress: true, peakUserAccel: 6,
                          accelRate: 800, impactTime: 0)
        }
        for p in stride(from: 20.0, through: 29.0, by: 1) { log.add(.init(features: f(p), swingClass: .full, kept: true, at: .now)) }
        log.add(.init(features: f(14), swingClass: .full, kept: false, at: .now))
        let tuned = log.tuned(base)
        #expect(tuned.fullPeakRotation > base.fullPeakRotation)
        #expect(tuned.fullPeakRotation <= base.fullPeakRotation * 1.3)
    }

    @Test func practiceFilterKeepsTheStrike() {
        let c = Coordinate(lat: 27.147, lng: -80.179)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let near = Coordinate(lat: c.lat + 0.00002, lng: c.lng)
        // Two practice swings then the real one: keep the real one.
        let kept = PracticeFilter.keep([.init(time: t0, location: c, impact: false),
                                        .init(time: t0 + 8, location: near, impact: false),
                                        .init(time: t0 + 20, location: c, impact: true)])
        #expect(kept.count == 1)
        #expect(kept.first?.impact == true)
        // No strike felt: keep the last.
        let none = PracticeFilter.keep([.init(time: t0, location: c, impact: false), .init(time: t0 + 9, location: near, impact: false)])
        #expect(none.map(\.time) == [t0 + 9])
        // Far apart: two shots.
        let far = Coordinate(lat: c.lat + 0.001, lng: c.lng)
        #expect(PracticeFilter.keep([.init(time: t0, location: c, impact: true), .init(time: t0 + 9, location: far, impact: true)]).count == 2)
    }
}
