import Foundation
import simd
import MGGKit

/// The fly-over at the start of each hole, like the website's (walkPath in HoleMap3D.jsx): it starts behind the
/// farthest tee (so every tee box is seen) 10-15 ft above the grass, follows the fairway's centre line ("spine") with a
/// smooth curve, turns toward the flag once the flag is in view (or at the bend on a dogleg), and stops just short of
/// the green. Where the line runs through trees it slips between them, never through a trunk or crown.
/// The whole flight is worked out once, then smoothed, so the camera never jerks or bobs.
struct HoleFlight: Sendable {
    struct Sample: Sendable { var position: SIMD3<Float>; var yaw: Float; var dip: Float }
    let samples: [Sample]
    /// Seconds for the flight.
    let duration: Double

    /// Camera position and orientation (scene axes) at `t` from 0 to 1, eased at both ends.
    func pose(at t: Double) -> (position: SIMD3<Float>, orientation: simd_quatf) {
        let e = Flyover.ease(min(1, max(0, t)))
        let f = e * Double(samples.count - 1)
        let i = min(samples.count - 2, Int(f)), k = Float(f - Double(i))
        let a = samples[i], b = samples[i + 1]
        let p = simd_mix(a.position, b.position, SIMD3(repeating: k))
        return (p, Self.orientation(yaw: a.yaw + (b.yaw - a.yaw) * k, dip: a.dip + (b.dip - a.dip) * k))
    }

    /// Compass heading `yaw` (radians, 0 = north, clockwise) and `dip` below the horizon, as a scene orientation
    /// (the camera looks down -z; scene x east, y up, z south).
    static func orientation(yaw: Float, dip: Float) -> simd_quatf {
        simd_quatf(angle: -yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -dip, axis: SIMD3(1, 0, 0))
    }
}

extension HoleSceneBuilder {
    func flight() -> HoleFlight {
        typealias V = SIMD2<Double>
        let m = { (c: Coordinate) -> V in let p = frame.meters(c); return V(p.x, p.y) }
        let groundAt = { (p: V) -> Double in ground(frame.coordinate(x: p.x, y: p.y)) }
        let G = m(hole.green)
        // The farthest of the three tee boxes.
        var B = m(teeSpot)
        for kind in TeeKind.allCases where hole.tees[kind.rawValue] != nil {
            let t = m(hole.tee(kind).coordinate)
            if simd_distance(t, G) > simd_distance(B, G) { B = t }
        }
        let teeDist = simd_distance(B, G)
        let spine = course.features.first { $0.kind == "spine" && $0.hole == hole.number }?.rings.first ?? []
        let mids = spine.map(m).filter { simd_distance($0, G) < teeDist - 14 && simd_distance($0, G) > 18 }
            .sorted { simd_distance($0, G) > simd_distance($1, G) }
        let ctrl = [B] + mids + [G]

        // Catmull-Rom through the control points.
        var pts: [V] = []
        for i in 0..<(ctrl.count - 1) {
            let p0 = ctrl[max(0, i - 1)], p1 = ctrl[i], p2 = ctrl[i + 1], p3 = ctrl[min(ctrl.count - 1, i + 2)]
            for j in 0..<16 {
                let t = Double(j) / 16, t2 = t * t, t3 = t2 * t
                pts.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (3 * p1 - p0 - 3 * p2 + p3) * t3))
            }
        }
        pts.append(G)
        var cum = [0.0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + simd_distance(pts[i], pts[i - 1])) }
        let total = max(1, cum.last!)
        func at(_ s: Double) -> V {
            if s <= 0 {
                let d = simd_normalize(pts[1] - pts[0])
                return pts[0] + d * s
            }
            if s >= total { return pts.last! }
            var lo = 0, hi = cum.count - 1
            while hi - lo > 1 { let mid = (lo + hi) / 2; if cum[mid] < s { lo = mid } else { hi = mid } }
            let f = (s - cum[lo]) / max(0.001, cum[hi] - cum[lo])
            return pts[lo] + (pts[hi] - pts[lo]) * f
        }

        let s0 = -45.0, s1 = max(total * 0.6, total - 22)
        func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
            let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)
        }
        // 15 ft behind the tees, easing to about 12 ft down the fairway and 10.5 ft at the green.
        func eye(_ s: Double) -> Double { 4.5 - 0.8 * smoothstep(s0, 60, s) - 0.5 * smoothstep(s1 - 120, s1, s) }

        // Trees near the line: crowns and trunks to keep clear of.
        struct Tree { var p: V; var need: Double; var crown: Double; var top: Double; var palm: Bool }
        let lo = V(min(B.x, G.x) - 80, min(B.y, G.y) - 80), hi = V(max(B.x, G.x) + 80, max(B.y, G.y) + 80)
        let trees: [Tree] = course.features.compactMap { f in
            guard f.kind == "tree", let c = f.point else { return nil }
            let p = m(c)
            guard p.x > lo.x, p.x < hi.x, p.y > lo.y, p.y < hi.y else { return nil }
            let palm = f.treeType == "palm", r = f.radius ?? 3, h = f.height ?? 8
            guard h > 2.5 else { return nil }                        // shrubs: fly over them
            let base = f.ground ?? groundAt(p)
            return Tree(p: p, need: palm ? 2.2 : r + 1.4, crown: r, top: base + h, palm: palm)
        }
        func clear(_ p: V) -> V {
            var q = p
            for _ in 0..<3 {
                for t in trees {
                    let d = q - t.p, len = simd_length(d)
                    if len < t.need { q = t.p + (len > 0.01 ? d / len : V(1, 0)) * t.need }
                }
            }
            return q
        }

        let n = 420
        var ss = (0..<n).map { s0 + (s1 - s0) * Double($0) / Double(n - 1) }
        var xy = ss.map { clear(at($0)) }
        xy = Self.smooth(xy, sigma: 7)
        xy = xy.map(clear)
        xy = Self.smooth(xy, sigma: 2)
        let gz = Self.smooth(xy.map(groundAt), sigma: 20)
        // Height: the eye height over smoothed ground, never closer than 2.5 m to the grass right under the camera.
        let z = (0..<n).map { max(gz[$0] + eye(ss[$0]), groundAt(xy[$0]) + 2.5) }

        // Dogleg: where the line bends farthest from the straight tee-to-pin line.
        var sCorner: Double?
        var maxDev = 0.0
        let axis = simd_normalize(G - B)
        for s in stride(from: 0, through: total, by: 3) {
            let v = at(s) - B
            let dev = abs(axis.x * v.y - axis.y * v.x)
            if dev > maxDev { maxDev = dev; sCorner = s }
        }
        if maxDev < 12 { sCorner = nil }
        // Where the flag comes into clear view past the trees' crowns.
        let pinAlt = groundAt(G) + 1.3
        var lastBlocked = -Double.infinity
        for i in stride(from: 0, to: n, by: 4) where ss[i] <= s1 {
            let a = xy[i], dx = G - a, l2 = max(1, simd_length_squared(dx))
            let hit = trees.contains { t in
                guard !t.palm else { return false }
                let tt = simd_dot(t.p - a, dx) / l2
                guard tt > 0.04, tt < 0.96 else { return false }
                return simd_distance(a + dx * tt, t.p) < t.crown * 0.85 && t.top > z[i] + (pinAlt - z[i]) * tt
            }
            if hit { lastBlocked = ss[i] }
        }
        let sClear = lastBlocked == -.infinity ? -1e9 : lastBlocked + 6
        let panStart = sCorner.map { $0 - 80 } ?? (sClear - 40)
        let panEnd = min(panStart + (sCorner == nil ? 110 : 150), s1 - 10)
        func pinWeight(_ s: Double) -> Double {
            max(1 - smoothstep(s0 + 25, s0 + 140, s), smoothstep(panStart, panEnd, s), smoothstep(s1 - 60, s1 - 5, s))
        }
        func lookAhead(_ s: Double) -> V {
            if let c = sCorner, s < c - 100 { return at(c) }
            var acc = V(0, 0)
            for d in [50.0, 75, 100, 125] { acc += at(min(s + d, total)) / 4 }
            if let c = sCorner, s < c { let f = smoothstep(c - 100, c, s); return at(c) + (acc - at(c)) * f }
            return acc
        }

        var yaw = [Double](), dip = [Double]()
        for i in 0..<n {
            let s = ss[i], w = pinWeight(s), A = lookAhead(s)
            let T = A + (G - A) * w
            let tAlt = groundAt(A) + (pinAlt - groundAt(A)) * w
            let d = T - xy[i]
            yaw.append(atan2(d.x, d.y))
            dip.append(atan2(z[i] - tAlt, max(5, simd_length(d))))
        }
        for i in 1..<n {                                   // unwrap, so smoothing never spins the long way round
            var d = yaw[i] - yaw[i - 1]
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            yaw[i] = yaw[i - 1] + d
        }
        yaw = Self.smooth(yaw, sigma: 36)
        dip = Self.smooth(dip, sigma: 28)
        // Over the last stretch aim exactly at the flag from where the camera really is.
        for i in 0..<n {
            let e = smoothstep(s1 - 50, s1 - 5, ss[i])
            guard e > 0 else { continue }
            let d = G - xy[i]
            var y = atan2(d.x, d.y)
            while y - yaw[i] > .pi { y -= 2 * .pi }
            while y - yaw[i] < -.pi { y += 2 * .pi }
            yaw[i] += (y - yaw[i]) * e
            dip[i] += (atan2(z[i] - pinAlt, max(5, simd_length(d))) - dip[i]) * e
        }
        ss.removeAll()
        let samples = (0..<n).map { i in
            HoleFlight.Sample(position: SIMD3(Float(xy[i].x), Float(z[i]), Float(-xy[i].y)), yaw: Float(yaw[i]), dip: Float(dip[i]))
        }
        return HoleFlight(samples: samples, duration: min(15, max(7, (s1 - s0) / 36)))
    }

    /// Gaussian smoothing of a sampled track (ends held).
    static func smooth<T: SIMD>(_ v: [T], sigma: Double) -> [T] where T.Scalar == Double {
        let r = Int((sigma * 3).rounded(.up))
        let k = (-r...r).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        return v.indices.map { i in
            var acc = T(repeating: 0), w = 0.0
            for j in -r...r { let kj = k[j + r]; acc += v[max(0, min(v.count - 1, i + j))] * kj; w += kj }
            return acc / w
        }
    }

    static func smooth(_ v: [Double], sigma: Double) -> [Double] {
        smooth(v.map { SIMD2($0, 0) }, sigma: sigma).map(\.x)
    }
}
