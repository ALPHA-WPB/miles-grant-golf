import Foundation

// Golf swing detection from the wrist, as pure logic so it can be replayed in tests.
//
// The Watch feeds two streams while the round workout runs:
//  - accelerometer (g, gravity included) at 800 Hz from CMBatchedSensorManager on Series 8+ / Ultra, or 100 Hz otherwise
//  - device motion (rotation rate rad/s, gravity unit vector, user acceleration g) at 200 Hz (batched) or 100 Hz
// Following Apple's WWDC23 "What's new in Core Motion" golf example: the swing's start and shape come from rotation about
// gravity in device motion, and the moment of impact from a sharp spike in the high-rate accelerometer.
//
// Phases looked for: address (still, helpful but optional) -> backswing (smooth rotation one way, about 0.7-1.2 s) ->
// top (rotation reverses) -> downswing (very fast; top to impact about 0.23-0.29 s in published wrist-sensor work) ->
// impact (very short shock spike) -> follow-through and finish (deceleration, then still).
// The sign of the rotation flips between lead and trail wrist, so everything is measured relative to the downswing's own
// direction: the logic works on either wrist with the crown either way round.
//
// Every number here is a starting point from published work, to be calibrated on real swings (see SwingFeatureLog).

/// One accelerometer sample (g, gravity included), time in seconds.
public struct AccelSample: Codable, Equatable, Sendable {
    public var t: Double
    public var x, y, z: Double
    public init(t: Double, x: Double, y: Double, z: Double) { self.t = t; self.x = x; self.y = y; self.z = z }
    public var magnitude: Double { (x * x + y * y + z * z).squareRoot() }
}

/// One device-motion sample: rotation rate (rad/s), gravity (unit vector, g), user acceleration (g). Time in seconds.
public struct MotionSample: Codable, Equatable, Sendable {
    public var t: Double
    public var rx, ry, rz: Double
    public var gx, gy, gz: Double
    public var ax, ay, az: Double
    public init(t: Double, rx: Double, ry: Double, rz: Double, gx: Double, gy: Double, gz: Double,
                ax: Double = 0, ay: Double = 0, az: Double = 0) {
        self.t = t; self.rx = rx; self.ry = ry; self.rz = rz; self.gx = gx; self.gy = gy; self.gz = gz
        self.ax = ax; self.ay = ay; self.az = az
    }
    /// Rotation about gravity (rad/s): the swing plane's main turn.
    public var aboutGravity: Double {
        let n = (gx * gx + gy * gy + gz * gz).squareRoot()
        guard n > 0.01 else { return 0 }
        return (rx * gx + ry * gy + rz * gz) / n
    }
    public var rotationSpeed: Double { (rx * rx + ry * ry + rz * rz).squareRoot() }
    public var userAccel: Double { (ax * ax + ay * ay + az * az).squareRoot() }
}

public enum SwingClass: String, Codable, Sendable, CaseIterable {
    case full, partial, putt, notSwing
}

/// How the strike sounded (Sound check, beta). Heuristics, shown only when confident.
public enum StrikeGrade: String, Codable, Sendable, CaseIterable {
    case pure, good, thin, fat, miss
    public var label: String {
        switch self {
        case .pure: "Pure"
        case .good: "Good"
        case .thin: "Thin"
        case .fat: "Fat"
        case .miss: "Miss"
        }
    }
}

/// The numbers measured on one swing (also what is kept, without any raw data, to tune thresholds to the golfer).
public struct SwingFeatures: Codable, Equatable, Sendable {
    /// Peak rotation speed in the downswing (rad/s).
    public var peakRotation: Double
    /// Peak rotation about gravity in the backswing, opposite to the downswing (rad/s).
    public var backswingRotation: Double
    /// Backswing duration (s): from the start of the turn away to the top.
    public var backswingSeconds: Double
    /// Top to impact (or to peak speed when no impact was felt) (s).
    public var downswingSeconds: Double
    /// Biggest jump in acceleration between neighbouring samples near the bottom of the downswing, scaled to g per ms.
    public var impactJerk: Double
    /// Peak acceleration in the impact window (g).
    public var impactPeakG: Double
    /// Seconds from impact (or peak) at which the wrist is nearly still again (nil if it never settled in the window).
    public var settleSeconds: Double?
    /// The wrist was still for at least 0.5 s before the backswing (address).
    public var hadAddress: Bool
    /// Biggest user acceleration (g) in the swing.
    public var peakUserAccel: Double
    /// Samples per second of the accelerometer stream used (800 or 100).
    public var accelRate: Double
    /// Time of impact (or the downswing's peak) in the stream's clock.
    public var impactTime: Double

    public init(peakRotation: Double, backswingRotation: Double, backswingSeconds: Double, downswingSeconds: Double,
                impactJerk: Double, impactPeakG: Double, settleSeconds: Double?, hadAddress: Bool, peakUserAccel: Double,
                accelRate: Double, impactTime: Double) {
        self.peakRotation = peakRotation; self.backswingRotation = backswingRotation; self.backswingSeconds = backswingSeconds
        self.downswingSeconds = downswingSeconds; self.impactJerk = impactJerk; self.impactPeakG = impactPeakG
        self.settleSeconds = settleSeconds; self.hadAddress = hadAddress; self.peakUserAccel = peakUserAccel
        self.accelRate = accelRate; self.impactTime = impactTime
    }
}

public struct SwingDetection: Equatable, Sendable {
    public var swingClass: SwingClass
    /// 0...1.
    public var confidence: Double
    /// A real strike was felt in the motion (sharp jolt lined up with the bottom of the downswing).
    public var impact: Bool
    public var features: SwingFeatures
    /// Stream time of impact (or peak speed).
    public var time: Double { features.impactTime }
}

/// Tunable thresholds (named so they can be calibrated; see SwingFeatureLog for adapting them to a golfer).
public struct SwingThresholds: Codable, Equatable, Sendable {
    /// Downswing peak rotation speed (rad/s) for a full swing. Wrist speeds in full swings reach roughly 15-35 rad/s.
    public var fullPeakRotation = 13.0
    /// ...for a chip or pitch.
    public var partialPeakRotation = 4.5
    /// ...for a putt (a slow pendulum).
    public var puttPeakRotation = 0.9
    /// Above this a "putt" is too fast to be one.
    public var puttMaxRotation = 4.5
    /// Backswing duration range (s) for full and partial swings.
    public var backswingMin = 0.35, backswingMax = 1.6
    /// Top to impact range (s) for a full swing (published 0.23-0.29 s; widened for slower swings and wrist timing).
    public var fullDownswingMin = 0.14, fullDownswingMax = 0.45
    public var partialDownswingMax = 0.7
    /// A putt's back and through strokes each take about this long (s).
    public var puttStrokeMin = 0.25, puttStrokeMax = 1.4
    /// Impact: acceleration change between samples (g per ms) that counts as a strike, at 800 Hz and at 100 Hz.
    public var impactJerk800 = 0.9, impactJerk100 = 0.25
    /// ...and the putt's small tick.
    public var puttTickJerk800 = 0.12, puttTickJerk100 = 0.05
    /// Impact must be this close (s) to the bottom of the downswing (peak rotation speed).
    public var impactWindow = 0.08
    /// The wrist counts as still below this rotation (rad/s) and user acceleration (g).
    public var stillRotation = 0.6, stillAccel = 0.08
    /// Cart bumps and waves: lots of acceleration with little turn about gravity.
    public var minGravityShare = 0.35
    /// More turn reversals than this around the peak is waving or shaking, not a swing.
    public var maxReversals = 3

    public init() {}
}

public enum SwingAnalyzer {
    /// Analyzes a window of motion around a peak in rotation speed. Returns nil when the peak isn't any kind of swing.
    public static func analyze(motion: [MotionSample], accel: [AccelSample], peakIndex p: Int,
                               thresholds th: SwingThresholds = SwingThresholds()) -> SwingDetection? {
        guard motion.indices.contains(p) else { return nil }
        let peak = motion[p]
        let dir = peak.aboutGravity >= 0 ? 1.0 : -1.0
        let peakAbout = abs(peak.aboutGravity)
        let peakRot = peak.rotationSpeed
        guard peakRot >= th.puttPeakRotation else { return nil }

        // Top: walk back from the peak until rotation about gravity turns the other way (the backswing).
        var top = p
        while top > 0, motion[top].aboutGravity * dir > 0 { top -= 1 }
        // Backswing: from the top, back while turning the other way; ends where the wrist was nearly still.
        var bsStart = top
        var bsPeak = 0.0
        while bsStart > 0 {
            let w = motion[bsStart].aboutGravity * dir
            if w > 0.15 { break }                      // turning the downswing way again: before the backswing
            bsPeak = max(bsPeak, -w)
            if -w < 0.15, motion[top].t - motion[bsStart].t > 0.2 { break } // stopped: address
            bsStart -= 1
        }
        let backswingSeconds = motion[top].t - motion[bsStart].t
        // Address: still for 0.5 s before the backswing.
        var hadAddress = false
        if let i0 = motion.firstIndex(where: { $0.t >= motion[bsStart].t - 0.5 }), i0 < bsStart {
            hadAddress = motion[i0..<bsStart].allSatisfy { $0.rotationSpeed < th.stillRotation * 1.5 && $0.userAccel < th.stillAccel * 2 }
        }

        // Impact: biggest jump in acceleration near the bottom of the downswing.
        let rate = accelRate(accel)
        var jerk = 0.0, impactPeak = 0.0, impactT = peak.t
        let lo = peak.t - th.impactWindow, hi = peak.t + th.impactWindow
        if let first = accel.firstIndex(where: { $0.t >= lo }) {
            var i = max(first, 1)
            while i < accel.count, accel[i].t <= hi {
                let a = accel[i], b = accel[i - 1]
                let dt = max(a.t - b.t, 1e-4) * 1000
                let d = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z)).squareRoot() / dt
                if d > jerk { jerk = d; impactT = a.t }
                impactPeak = max(impactPeak, a.magnitude)
                i += 1
            }
        }
        let is800 = rate >= 400
        let impactJerk = is800 ? th.impactJerk800 : th.impactJerk100
        let tickJerk = is800 ? th.puttTickJerk800 : th.puttTickJerk100
        let impact = jerk >= impactJerk
        let tEnd = impact ? impactT : peak.t
        let downswingSeconds = max(0, tEnd - motion[top].t)

        // Finish: nearly still again within 2.5 s.
        var settle: Double?
        var i = p
        var stillSince: Double?
        while i < motion.count, motion[i].t - peak.t < 2.5 {
            let m = motion[i]
            if m.rotationSpeed < th.stillRotation * 2 { stillSince = stillSince ?? m.t } else { stillSince = nil }
            if let s = stillSince, m.t - s >= 0.2 { settle = s - peak.t; break }
            i += 1
        }
        let swingRange = max(0, bsStart - 5)..<min(motion.count, p + 20)
        let peakUser = motion[swingRange].map(\.userAccel).max() ?? 0
        // How much of the turn is about gravity (a swing turns in a plane round the body; cart bumps and waves don't).
        let gravityShare = peakRot > 0 ? peakAbout / peakRot : 0

        let features = SwingFeatures(peakRotation: peakRot, backswingRotation: bsPeak, backswingSeconds: backswingSeconds,
                                     downswingSeconds: downswingSeconds, impactJerk: jerk, impactPeakG: impactPeak,
                                     settleSeconds: settle, hadAddress: hadAddress, peakUserAccel: peakUser,
                                     accelRate: rate, impactTime: tEnd)

        guard gravityShare >= th.minGravityShare else { return nil }
        // Waving, shaking a glove, a club bouncing in the bag: the turn keeps reversing. A swing reverses once
        // (back, then through), maybe twice with a recoil at the finish.
        var reversals = 0
        var lastSign = 0.0
        for m in motion where m.t >= motion[bsStart].t - 1.0 && m.t <= peak.t + 1.5 {
            let w = m.aboutGravity
            guard abs(w) > max(1.0, peakAbout * 0.15) else { continue }
            let sign: Double = w > 0 ? 1 : -1
            if lastSign != 0, sign != lastSign { reversals += 1 }
            lastSign = sign
        }
        guard reversals <= th.maxReversals else { return nil }
        // Every swing, putts included, has a real backswing: a jolt (cart bump, club dropped in the bag) doesn't.
        guard backswingSeconds >= th.puttStrokeMin * 0.8 else { return nil }

        // Score each class: every criterion gives 0...1, the class score is their weighted mean.
        func within(_ v: Double, _ a: Double, _ b: Double, soft: Double) -> Double {
            if v >= a && v <= b { return 1 }
            let d = v < a ? a - v : v - b
            return max(0, 1 - d / soft)
        }
        let backswingOK = within(backswingSeconds, th.backswingMin, th.backswingMax, soft: 0.3)
        let hasBackswing = bsPeak >= max(0.8, peakAbout * 0.08) ? 1.0 : bsPeak / max(0.8, peakAbout * 0.08)
        let settled = settle != nil ? 1.0 : 0.4
        let address = hadAddress ? 1.0 : 0.7

        if peakRot >= th.fullPeakRotation {
            let speed = within(peakRot, th.fullPeakRotation, 60, soft: 5)
            let down = within(downswingSeconds, th.fullDownswingMin, th.fullDownswingMax, soft: 0.15)
            let hit = impact ? 1.0 : 0.6
            let c = (speed * 2 + down * 2 + backswingOK * 1.5 + hasBackswing * 2 + settled + hit + address * 0.5) / 10
                * (settle == nil ? 0.85 : 1)
            guard c >= 0.5 else { return nil }
            return SwingDetection(swingClass: .full, confidence: min(1, c), impact: impact, features: features)
        }
        if peakRot >= th.partialPeakRotation {
            let down = within(downswingSeconds, 0.12, th.partialDownswingMax, soft: 0.2)
            let hit = impact ? 1.0 : 0.6
            let c = (down * 2 + backswingOK * 1.5 + hasBackswing * 2 + settled + hit + address) / 8.5
            guard c >= 0.55, settle != nil else { return nil }
            return SwingDetection(swingClass: .partial, confidence: min(1, c * 0.85), impact: impact, features: features)
        }
        // Putt: slow pendulum, back and through about the same length, very little acceleration.
        guard peakRot <= th.puttMaxRotation else { return nil }
        // A putt is a take-back and a stroke through of similar length: a jolt (cart bump) has neither.
        guard backswingSeconds >= th.puttStrokeMin, downswingSeconds >= th.puttStrokeMin * 0.6, hasBackswing >= 0.5 else { return nil }
        let stroke = within(backswingSeconds, th.puttStrokeMin, th.puttStrokeMax, soft: 0.2)
        let through = within(downswingSeconds, th.puttStrokeMin * 0.6, th.puttStrokeMax, soft: 0.2)
        let gentle = peakUser < 0.6 ? 1.0 : max(0, 1 - (peakUser - 0.6))
        let tick = jerk >= tickJerk ? 1.0 : 0.5
        let c = (stroke * 2 + through * 1.5 + hasBackswing * 2 + gentle * 1.5 + settled + tick + address * 1.5) / 10.5
        guard c >= 0.6, settle != nil else { return nil }
        return SwingDetection(swingClass: .putt, confidence: min(1, c * 0.8), impact: jerk >= tickJerk, features: features)
    }

    static func accelRate(_ a: [AccelSample]) -> Double {
        guard a.count >= 2, let f = a.first, let l = a.last, l.t > f.t else { return 100 }
        return Double(a.count - 1) / (l.t - f.t)
    }
}

/// Streaming swing detection: feed batches of samples as they arrive; it waits until it has seen the follow-through
/// (1.2 s after a peak) before deciding, and never reports two swings within `refractory` seconds.
public struct SwingStream: Sendable {
    public var thresholds = SwingThresholds()
    /// Seconds kept for analysis (backswing + address before the peak).
    public var history = 3.5
    /// Seconds after a peak to wait for the finish.
    public var lookAhead = 1.2
    public var refractory = 1.8

    private var motion: [MotionSample] = []
    private var accel: [AccelSample] = []
    private var candidates: [Double] = []   // peak times waiting for look-ahead
    private var lastSwingTime = -Double.infinity

    public init(thresholds: SwingThresholds = SwingThresholds()) { self.thresholds = thresholds }

    public mutating func reset() { motion = []; accel = []; candidates = []; lastSwingTime = -.infinity }

    /// Adds samples (each list in time order) and returns any swings that are now complete.
    public mutating func feed(motion m: [MotionSample], accel a: [AccelSample] = []) -> [SwingDetection] {
        motion += m
        accel += a
        // Local peaks of rotation speed above the putt floor are candidates.
        let start = max(1, motion.count - m.count - 1)
        if motion.count >= 3 {
            for i in start..<(motion.count - 1) {
                let r = motion[i].rotationSpeed
                if r >= thresholds.puttPeakRotation, r >= motion[i - 1].rotationSpeed, r > motion[i + 1].rotationSpeed {
                    // Keep only the biggest peak within 0.5 s (one swing has one bottom).
                    if let last = candidates.last, motion[i].t - last < 0.5 {
                        if let li = motion.lastIndex(where: { $0.t == last }), motion[li].rotationSpeed < r {
                            candidates[candidates.count - 1] = motion[i].t
                        }
                    } else {
                        candidates.append(motion[i].t)
                    }
                }
            }
        }
        var found: [SwingDetection] = []
        let now = motion.last?.t ?? 0
        while let c = candidates.first, now - c >= lookAhead {
            candidates.removeFirst()
            guard c - lastSwingTime >= refractory, let pi = motion.lastIndex(where: { $0.t == c }) else { continue }
            // A faster turn coming right after this peak means this was the backswing (or a putt's take-back) of that
            // swing: let the bigger peak be judged instead, or the refractory time would swallow the real swing.
            let speed = motion[pi].rotationSpeed
            if motion[(pi + 1)...].contains(where: { $0.t - c <= lookAhead && $0.rotationSpeed > speed * 1.2 }) { continue }
            if let d = SwingAnalyzer.analyze(motion: motion, accel: accel, peakIndex: pi, thresholds: thresholds) {
                found.append(d)
                lastSwingTime = c
            }
        }
        // Drop what is too old to matter.
        let keepFrom = now - history - lookAhead
        if let i = motion.firstIndex(where: { $0.t >= keepFrom }), i > 0 { motion.removeFirst(i) }
        if let i = accel.firstIndex(where: { $0.t >= keepFrom }), i > 0 { accel.removeFirst(i) }
        return found
    }
}

/// Swing features kept on the Watch from confirmed and undone shots (no raw motion, no audio), so the thresholds can
/// move toward this golfer's own swings over time.
public struct SwingFeatureLog: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var features: SwingFeatures
        public var swingClass: SwingClass
        /// true: the golfer kept the shot (or confirmed it); false: undone (it wasn't a shot).
        public var kept: Bool
        public var at: Date
        public init(features: SwingFeatures, swingClass: SwingClass, kept: Bool, at: Date) {
            self.features = features; self.swingClass = swingClass; self.kept = kept; self.at = at
        }
    }

    public var entries: [Entry] = []
    public static let maxEntries = 400

    public init(entries: [Entry] = []) { self.entries = entries }

    public mutating func add(_ e: Entry) {
        entries.append(e)
        if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
    }

    /// Thresholds nudged toward this golfer: the full-swing speed floor sits between the slowest kept full swing and
    /// the fastest undone one, never more than 30% away from the default. Needs at least 8 kept full swings.
    public func tuned(_ base: SwingThresholds = SwingThresholds()) -> SwingThresholds {
        var t = base
        let kept = entries.filter { $0.kept && $0.swingClass == .full }.map(\.features.peakRotation).sorted()
        guard kept.count >= 8 else { return t }
        let slowKept = kept[max(0, kept.count / 10)]          // 10th percentile of real swings
        let undone = entries.filter { !$0.kept && $0.swingClass == .full }.map(\.features.peakRotation)
        var floor = slowKept * 0.85
        if let fastFalse = undone.max(), fastFalse < slowKept { floor = (fastFalse + slowKept) / 2 }
        t.fullPeakRotation = min(base.fullPeakRotation * 1.3, max(base.fullPeakRotation * 0.7, floor))
        return t
    }
}

/// A recorded motion trace (DEBUG capture on the Watch, replayed by tests).
public struct SwingTrace: Codable, Equatable, Sendable {
    public var label: String
    /// What the trace is (the expected class), when known.
    public var expected: SwingClass?
    public var motion: [MotionSample]
    public var accel: [AccelSample]
    public init(label: String, expected: SwingClass?, motion: [MotionSample], accel: [AccelSample]) {
        self.label = label; self.expected = expected; self.motion = motion; self.accel = accel
    }

    /// Feeds the trace through a stream in one-second batches, like CMBatchedSensorManager delivers it.
    public func replay(thresholds: SwingThresholds = SwingThresholds()) -> [SwingDetection] {
        var s = SwingStream(thresholds: thresholds)
        guard let t0 = motion.first?.t, let t1 = motion.last?.t else { return [] }
        var out: [SwingDetection] = []
        var mi = 0, ai = 0
        var t = t0 + 1
        while t <= t1 + 3 {
            var m: [MotionSample] = [], a: [AccelSample] = []
            while mi < motion.count, motion[mi].t < t { m.append(motion[mi]); mi += 1 }
            while ai < accel.count, accel[ai].t < t { a.append(accel[ai]); ai += 1 }
            out += s.feed(motion: m, accel: a)
            t += 1
        }
        // Flush: a still second after the end so the last peak's look-ahead completes.
        let last = motion.last!
        let pad = (1...Int(s.lookAhead * 100 + 10)).map {
            MotionSample(t: last.t + Double($0) / 100, rx: 0, ry: 0, rz: 0, gx: last.gx, gy: last.gy, gz: last.gz)
        }
        out += s.feed(motion: pad)
        return out
    }
}

/// Practice swings: of several swings within about 10 m in a short window, keep the one with a real strike; if none
/// had one, keep the last. (ShotTracker applies the same rule as swings arrive; this is the batch form for tests.)
public enum PracticeFilter {
    public struct Swing: Equatable, Sendable {
        public var time: Date
        public var location: Coordinate
        public var impact: Bool
        public init(time: Date, location: Coordinate, impact: Bool) { self.time = time; self.location = location; self.impact = impact }
    }

    public static func keep(_ swings: [Swing], window: TimeInterval = 45, meters: Double = 10) -> [Swing] {
        var groups: [[Swing]] = []
        for s in swings.sorted(by: { $0.time < $1.time }) {
            if let g = groups.last, let last = g.last, s.time.timeIntervalSince(last.time) <= window,
               Geo.yards(last.location, s.location) / Geo.yardsPerMeter <= meters,
               !(g.contains(where: \.impact) && s.impact) {
                groups[groups.count - 1].append(s)
            } else {
                groups.append([s])
            }
        }
        return groups.map { g in g.last(where: \.impact) ?? g.last! }
    }
}
