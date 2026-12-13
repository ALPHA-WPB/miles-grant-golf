import Foundation
import simd
import MGGKit

/// The fly-through at the start of each hole (owner's change list 3, P4): planned ahead of time by `FlightPlan` from
/// behind the tee about 30 ft (9 m) up, along the line you'd hit the ball (round a dogleg's bend, turning smoothly
/// toward the pin) and through real gaps between the trees, to a hover about 100 ft from the pin; then one full slow
/// circle round the pin (10 s), before the view glides up to the whole hole from overhead. Every move eases in and out.
struct HoleFlight: Sendable {
    struct Sample: Sendable { var position: SIMD3<Float>; var yaw: Float; var dip: Float }
    let samples: [Sample]
    /// Seconds for the flight down the hole.
    let duration: Double
    /// Round the pin, played after the flight.
    let orbit: [Sample]
    static let orbitDuration = FlightPlan.orbitSeconds

    /// Camera position and orientation (scene axes) at `t` from 0 to 1, eased at both ends.
    func pose(at t: Double) -> (position: SIMD3<Float>, orientation: simd_quatf) {
        Self.pose(samples, at: Flyover.ease(min(1, max(0, t))))
    }

    /// The orbit at `t` from 0 to 1 (the orbit's own angles are already eased).
    func orbitPose(at t: Double) -> (position: SIMD3<Float>, orientation: simd_quatf) {
        orbit.count > 1 ? Self.pose(orbit, at: min(1, max(0, t))) : pose(at: 1)
    }

    private static func pose(_ samples: [Sample], at e: Double) -> (position: SIMD3<Float>, orientation: simd_quatf) {
        let f = e * Double(samples.count - 1)
        let i = min(samples.count - 2, Int(f)), k = Float(f - Double(i))
        let a = samples[i], b = samples[i + 1]
        let p = simd_mix(a.position, b.position, SIMD3(repeating: k))
        return (p, orientation(yaw: a.yaw + (b.yaw - a.yaw) * k, dip: a.dip + (b.dip - a.dip) * k))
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
        let path = FlightPlan.plan(hole: hole, course: course, terrain: terrain, frame: frame)
        let groundAt = { (p: V) -> Double in ground(frame.coordinate(x: p.x, y: p.y)) }
        let xy = path.xy, z = path.z, ss = path.s
        let n = xy.count, total = max(1, ss.last ?? 1)
        let G = path.pin
        let pinAlt = groundAt(G) + 1.3
        func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double { FlightPlan.smoothstep(a, b, x) }
        func at(_ s: Double) -> V {
            if s >= total { return xy[n - 1] }
            var lo = 0, hi = n - 1
            while hi - lo > 1 { let mid = (lo + hi) / 2; if ss[mid] < s { lo = mid } else { hi = mid } }
            let f = (s - ss[lo]) / max(0.001, ss[hi] - ss[lo])
            return xy[lo] + (xy[hi] - xy[lo]) * f
        }
        // Look down the planned line (so the view turns with the dogleg), toward the flag at the start and the end.
        var yaw = [Double](), dip = [Double]()
        for i in 0..<n {
            let s = ss[i]
            var A = V(0, 0)
            for d in [35.0, 55, 75] { A += at(min(s + d, total)) / 3 }
            let w = max(1 - smoothstep(15, 110, s), smoothstep(total - 150, total - 40, s))
            let T = A + (G - A) * w
            let tAlt = groundAt(A) + 1 + (pinAlt - groundAt(A) - 1) * w
            let d = T - xy[i]
            yaw.append(atan2(d.x, d.y))
            dip.append(atan2(z[i] - tAlt, max(5, simd_length(d))))
        }
        func unwrap(_ v: inout [Double]) {
            for i in v.indices.dropFirst() {
                var d = v[i] - v[i - 1]
                while d > .pi { d -= 2 * .pi }
                while d < -.pi { d += 2 * .pi }
                v[i] = v[i - 1] + d
            }
        }
        unwrap(&yaw)
        yaw = Self.smooth(yaw, sigma: 30)
        dip = Self.smooth(dip, sigma: 24)
        // Over the last stretch aim exactly at the flag from where the camera really is.
        for i in 0..<n {
            let e = smoothstep(total - 45, total - 2, ss[i])
            guard e > 0 else { continue }
            let d = G - xy[i]
            var y = atan2(d.x, d.y)
            while y - yaw[i] > .pi { y -= 2 * .pi }
            while y - yaw[i] < -.pi { y += 2 * .pi }
            yaw[i] += (y - yaw[i]) * e
            dip[i] += (atan2(z[i] - pinAlt, max(5, simd_length(d))) - dip[i]) * e
        }
        let samples = (0..<n).map { i in
            HoleFlight.Sample(position: SIMD3(Float(xy[i].x), Float(z[i]), Float(-xy[i].y)), yaw: Float(yaw[i]), dip: Float(dip[i]))
        }
        // The orbit always looks at the pin (a little above the cup), continuing the flight's last heading.
        var oyaw = path.orbitXY.map { p -> Double in let d = G - p; return atan2(d.x, d.y) }
        if let last = yaw.last, !oyaw.isEmpty {
            var y0 = oyaw[0]
            while y0 - last > .pi { y0 -= 2 * .pi }
            while y0 - last < -.pi { y0 += 2 * .pi }
            oyaw[0] = y0
        }
        unwrap(&oyaw)
        let orbitAim = groundAt(G) + 0.8
        let orbit = path.orbitXY.indices.map { k in
            let p = path.orbitXY[k], zz = path.orbitZ[k]
            return HoleFlight.Sample(position: SIMD3(Float(p.x), Float(zz), Float(-p.y)), yaw: Float(oyaw[k]),
                                     dip: Float(atan2(zz - orbitAim, max(4, simd_distance(p, G)))))
        }
        return HoleFlight(samples: samples, duration: min(16, max(7, total / 34)), orbit: orbit)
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
