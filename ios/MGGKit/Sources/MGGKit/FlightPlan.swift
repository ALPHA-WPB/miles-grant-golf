import Foundation
import simd

/// A tree as the fly-through sees it: trunk and crown, with the crown's height band (absolute heights, meters).
public struct FlightTree: Sendable, Equatable {
    public var p: SIMD2<Double>
    public var trunk: Double
    public var crown: Double
    public var crownBottom: Double
    public var top: Double
    public var palm: Bool

    /// Same sizes the 3D view draws: height `max(2, h)`, crown `max(0.8, r)`. Broadleaf crowns start about a third
    /// of the way up; palm fronds spread from the top and droop up to about their length.
    public init(at p: SIMD2<Double>, ground base: Double, height: Double?, radius: Double?, palm: Bool) {
        let h = max(2, height ?? 6), r = max(0.8, radius ?? 2)
        self.p = p
        self.palm = palm
        top = base + h + 0.5
        if palm {
            let frond = max(2.2, min(r * 1.25, 4.5))
            trunk = 0.35
            crown = frond + 0.3
            crownBottom = base + h * 0.9 - frond * 0.9
        } else {
            trunk = max(0.25, r * 0.12)
            crown = r
            crownBottom = base + h * 0.3
        }
    }

    /// As the phone draws it (TreeForms): kind, height and crown from the tree's position and data.
    public init(at p: SIMD2<Double>, ground base: Double, drawn d: TreeForms.Drawn) {
        self.p = p
        palm = d.palm != nil
        trunk = d.trunkRadius
        crown = d.crownRadius
        crownBottom = base + d.crownBottom
        top = base + d.height + (d.palm != nil ? 1.5 * d.size : 0.5)   // palm fronds rise above the trunk top
    }

    public init(p: SIMD2<Double>, trunk: Double, crown: Double, crownBottom: Double, top: Double, palm: Bool) {
        self.p = p; self.trunk = trunk; self.crown = crown; self.crownBottom = crownBottom; self.top = top; self.palm = palm
    }

    /// True when altitude `z` is within the crown's height band (widened by `pad` above and below).
    public func inCrownBand(_ z: Double, pad: Double = 0) -> Bool { z >= crownBottom - pad && z <= top + pad }

    /// The horizontal radius the camera must stay outside at altitude `z`, plus `extra`.
    /// Above the treetop (plus `extra`) there is nothing to miss.
    public func keepOut(at z: Double, extra: Double) -> Double {
        z > top + extra ? 0 : (inCrownBand(z) ? crown : trunk) + extra
    }
}

/// The planned camera track for a hole (owner's change list 3, P4): from behind the tee about 9 m (30 ft) up, down the
/// line you'd hit the ball (between the trees, round the dogleg), to a hover about 30 m (100 ft) from the pin, then one
/// full slow circle round the pin.
public struct FlightPath: Sendable {
    /// Down the hole, local meters (x east, y north) and absolute height.
    public var xy: [SIMD2<Double>]
    public var z: [Double]
    /// Distance along the flight for each sample (0 at the start, behind the farthest tee).
    public var s: [Double]
    /// Round the pin.
    public var orbitXY: [SIMD2<Double>]
    public var orbitZ: [Double]
    public var pin: SIMD2<Double>
    /// Always true now (the line no longer searches for gaps; kept for older callers).
    public var threaded: Bool
    /// Extra height at the start to see past trees behind the tee (0 = none), eased away over the first third.
    public var startLift: Double = 0
}

/// Plans the whole flight ahead of time (owner, change list 4): straight lines from behind the farthest tee to the
/// dogleg's corner and on to the pin, with almost no turning; the height changes instead, climbing over any tree near
/// the line and easing back down. Then a full circle round the green from far enough back to keep all of it in view.
public enum FlightPlan {
    /// Meters kept from every trunk and crown at camera height.
    public static let clearance = 3.0
    public static let sampleCount = 420
    public static let orbitCount = 260
    /// How far round the pin the orbit goes: one full circle.
    public static let orbitSweep = 2 * Double.pi
    /// Seconds for the circle round the pin (owner, 2026-12-14: twice as fast as the first 16 s).
    public static let orbitSeconds = 8.0
    /// The circle flies this much lower than the whole-green view height (owner, 2026-12-14: 25% lower).
    public static let orbitLower = 0.75
    /// Hover distance from the pin while circling (100 ft).
    public static let orbitRadius = 30.0
    /// Room kept over a treetop when the flight climbs over it.
    public static let overTrees = 4.0
    /// Height over the grass down the hole (30 ft).
    public static let cruise = 9.0
    /// Highest the start may rise to see past trees behind the tee.
    public static let maxStartLift = 26.0
    /// How far behind the farthest tee the flight starts.
    public static let startBack = 45.0
    /// The search keeps within this distance of the centre line.
    public static let corridor = 48.0
    static let cell = 1.5

    /// Height over the grass: `cruise` the whole way, plus `startLift` at the start, easing down over the first third.
    public static func eye(progress f: Double, startLift: Double = 0) -> Double {
        cruise + startLift * (1 - smoothstep(0.0, 0.33, f))
    }

    public static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)
    }

    public typealias V = SIMD2<Double>

    public static func plan(tee B: V, green G: V, spine: [V], greenRadius: Double, trees allTrees: [FlightTree],
                            ground: (V) -> Double) -> FlightPath {
        let teeDist = max(1, simd_distance(B, G))
        // 1. Straight lines (owner, list 4): from behind the farthest tee to the dogleg's corner (the spine point
        //    farthest off the straight tee-to-pin line, if it is more than 12 m off), then straight at the pin.
        //    Only the corner itself is rounded, so the view pans gently there and nowhere else.
        let d0 = simd_normalize(G - B)
        var corner: V?
        var bestOff = 12.0
        for p in spine where teeDist > 200 {   // a par 3 is one straight line
            let t = simd_dot(p - B, d0) / teeDist
            guard t > 0.2, t < 0.85 else { continue }
            let q = p - B, off = abs(q.x * d0.y - q.y * d0.x)
            if off > bestOff { bestOff = off; corner = p }
        }
        let firstDir = simd_normalize((corner ?? G) - B)
        let ctrl = [B - firstDir * startBack, B] + (corner.map { [$0] } ?? []) + [G]
        var line = resample(ctrl, step: 1)
        if corner != nil { line = resample(smooth(line, sigma: 14), step: 1) }
        // Ends about 100 ft (30 m) short of the pin, flying straight at it.
        let R = max(orbitRadius, greenRadius + 8)
        let total = length(line)
        let endPoint = point(line, at: max(10, total - R))
        line = Array(line.prefix { simd_distance($0, G) > R }) + [endPoint]
        line = resample(line, count: sampleCount)

        let lo = V(line.map(\.x).min()! - 40, line.map(\.y).min()! - 40)
        let hi = V(line.map(\.x).max()! + 40, line.map(\.y).max()! + 40)
        let trees = allTrees.filter { $0.p.x > lo.x && $0.p.x < hi.x && $0.p.y > lo.y && $0.p.y < hi.y }
        let startLift = startLift(from: line, trees: trees, ground: ground)
        func progress(_ i: Int) -> Double { Double(i) / Double(max(1, line.count - 1)) }

        var cum = [0.0]
        for i in 1..<line.count { cum.append(cum[i - 1] + simd_distance(line[i], line[i - 1])) }
        // 2. Height: 30 ft over the grass, climbing over any tree near the line (never round it) and easing back
        //    down after it. The climb starts well before the tree, so it is a smooth rise, not a hop.
        let gz = smooth(line.map(ground), sigma: 12)
        var z = line.indices.map { i in max(gz[i] + eye(progress: progress(i), startLift: startLift), ground(line[i]) + 2.5) }
        var lift = [Double](repeating: 0, count: line.count)
        for i in line.indices {
            for t in trees where simd_distance(line[i], t.p) < t.crown + clearance {
                lift[i] = max(lift[i], t.top + overTrees - z[i])
            }
        }
        if lift.contains(where: { $0 > 0 }) {
            let step = max(0.5, (cum.last ?? 1) / Double(line.count - 1))
            let r = Int((28 / step).rounded())
            let spread = lift.indices.map { i in (max(0, i - r)...min(lift.count - 1, i + r)).map { lift[$0] }.max() ?? 0 }
            let sm = smooth(spread, sigma: 12 / step)
            for i in z.indices { z[i] += max(sm[i], lift[i]) }
        }

        // 3. Round the green (owner, list 4): back out and up so the WHOLE green stays in view all the way round,
        //    one full circle, then back in to where the flight ended (the flight then plays in reverse to the tee).
        //    A portrait phone sees about 27 degrees across, less the side panels, so the green (radius + 3 m)
        //    needs a view distance of about 5 times that; looked at from 45 degrees up.
        let E = line.last!, zE = z.last!
        let a0 = atan2(E.y - G.y, E.x - G.x), r0 = simd_distance(E, G)
        let gG = ground(G)
        let view = max(42.0, (greenRadius + 3) * 4.6)
        let Ro = view * cos(.pi / 4), Ho = view * sin(.pi / 4) * orbitLower
        var oz = [Double](), angles = [Double](), radius = [Double]()
        for k in 0..<orbitCount {
            let u = Double(k) / Double(orbitCount - 1)
            let out = smoothstep(0, 0.16, u) * (1 - smoothstep(0.84, 1, u))
            let turn = smoothstep(0.08, 0.92, u)
            angles.append(a0 + orbitSweep * turn)
            radius.append(r0 + (Ro - r0) * out)
            oz.append(zE + (gG + Ho - zE) * out)
        }
        var orbitXY = (0..<orbitCount).map { k in G + V(cos(angles[k]), sin(angles[k])) * radius[k] }
        // A tall tree on the circle: rise over it (pulling in would cut the green off).
        var orbitLift = [Double](repeating: 0, count: orbitCount)
        for k in 0..<orbitCount {
            for t in trees where simd_distance(orbitXY[k], t.p) < t.keepOut(at: oz[k], extra: clearance) {
                orbitLift[k] = max(orbitLift[k], t.top + overTrees - oz[k])
            }
        }
        if orbitLift.contains(where: { $0 > 0 }) {
            let spread = orbitLift.indices.map { i in (max(0, i - 15)...min(orbitCount - 1, i + 15)).map { orbitLift[$0] }.max() ?? 0 }
            let sm = smooth(spread, sigma: 6)
            for k in oz.indices { oz[k] += max(sm[k], orbitLift[k]) }
        }
        orbitXY[0] = E
        orbitXY[orbitCount - 1] = E
        oz[0] = zE
        oz[orbitCount - 1] = zE
        return FlightPath(xy: line, z: z, s: cum, orbitXY: orbitXY, orbitZ: oz, pin: G, threaded: true, startLift: startLift)
    }

    /// How much the direction of travel turns (radians): in total, and the most within any 20 m.
    public static func turning(_ path: FlightPath) -> (total: Double, maxIn20m: Double) {
        var turns = [Double](repeating: 0, count: path.xy.count)
        for i in 2..<path.xy.count {
            let a = path.xy[i - 1] - path.xy[i - 2], b = path.xy[i] - path.xy[i - 1]
            guard simd_length(a) > 0.01, simd_length(b) > 0.01 else { continue }
            turns[i] = atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))
        }
        let total = turns.reduce(0) { $0 + abs($1) }
        var worst = 0.0
        for i in path.xy.indices {
            var acc = 0.0, j = i
            while j < path.xy.count && path.s[j] - path.s[i] <= 20 { acc += turns[j]; j += 1 }
            worst = max(worst, abs(acc))
        }
        return (total, worst)
    }

    /// The least room (meters) between the camera and any trunk or crown it passes, over the flight and the orbit.
    public static func leastClearance(_ path: FlightPath, trees: [FlightTree]) -> Double {
        var least = Double.infinity
        for (p, z) in zip(path.xy + path.orbitXY, path.z + path.orbitZ) {
            for t in trees {
                let d = simd_distance(p, t.p)
                guard d < 60 else { continue }
                if z > t.top { least = min(least, max(z - t.top, d - t.crown)) }
                else { least = min(least, d - (t.inCrownBand(z) ? t.crown : t.trunk)) }
            }
        }
        return least
    }

    /// Meters to add to the start height so the view from behind the tee down the hole clears every crown: the sight
    /// line from the start to the ground 60-140 m down the line. 0 when the view is already clear.
    static func startLift(from ref: [V], trees: [FlightTree], ground: (V) -> Double) -> Double {
        guard let a = ref.first else { return 0 }
        let len = length(ref)
        let za = ground(a)
        for lift in stride(from: 0.0, through: maxStartLift, by: 1.0) {
            let eyeZ = za + cruise + lift
            var clear = true
            look: for d in [60.0, 100, 140] where d < len - 20 {
                let b = point(ref, at: d), zb = ground(b) + 1.5
                for k in 1..<40 {
                    let u = Double(k) / 40
                    let p = a + (b - a) * u, z = eyeZ + (zb - eyeZ) * u
                    for t in trees where t.inCrownBand(z) && simd_distance(p, t.p) < t.crown * 0.85 {
                        clear = false; break look
                    }
                }
            }
            if clear { return lift }
        }
        return maxStartLift
    }

    /// Every point where the camera would be inside a trunk or a crown (plus `margin`), for the tests.
    public static func conflicts(_ path: FlightPath, trees: [FlightTree], margin: Double = 1) -> [(point: SIMD3<Double>, tree: FlightTree)] {
        var out: [(SIMD3<Double>, FlightTree)] = []
        let all = zip(path.xy + path.orbitXY, path.z + path.orbitZ)
        for (p, z) in all {
            for t in trees where simd_distance(p, t.p) < t.keepOut(at: z, extra: margin) {
                out.append((SIMD3(p.x, p.y, z), t))
            }
        }
        return out
    }

    // MARK: Helpers

    static func astar(start: Int, goal: Int, nx: Int, ny: Int, blocked: [Bool], center: (Int) -> V, weight: (Int) -> Double) -> [V]? {
        let N = nx * ny
        var g = [Double](repeating: .infinity, count: N)
        var from = [Int32](repeating: -1, count: N)
        var closed = [Bool](repeating: false, count: N)
        let goalP = center(goal)
        var heap = Heap()
        g[start] = 0
        heap.push(simd_distance(center(start), goalP), start)
        let steps: [(Int, Int, Double)] = [(1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1), (1, 1, 2.0.squareRoot()), (1, -1, 2.0.squareRoot()),
                                           (-1, 1, 2.0.squareRoot()), (-1, -1, 2.0.squareRoot())]
        while let (_, k) = heap.pop() {
            if k == goal { break }
            if closed[k] { continue }
            closed[k] = true
            let x = k % nx, y = k / nx
            for (dx, dy, len) in steps {
                let xx = x + dx, yy = y + dy
                guard xx >= 0, xx < nx, yy >= 0, yy < ny else { continue }
                let j = yy * nx + xx
                guard !blocked[j], !closed[j] else { continue }
                let c = g[k] + len * cell * (weight(k) + weight(j)) / 2
                if c < g[j] { g[j] = c; from[j] = Int32(k); heap.push(c + simd_distance(center(j), goalP), j) }
            }
        }
        guard g[goal].isFinite else { return nil }
        var out: [V] = []
        var k = goal
        while k != start { out.append(center(k)); k = Int(from[k]) }
        out.append(center(start))
        return out.reversed()
    }

    /// Binary min-heap of (priority, index).
    struct Heap {
        var items: [(Double, Int)] = []
        mutating func push(_ p: Double, _ v: Int) {
            items.append((p, v))
            var i = items.count - 1
            while i > 0 { let parent = (i - 1) / 2; if items[parent].0 <= items[i].0 { break }; items.swapAt(i, parent); i = parent }
        }
        mutating func pop() -> (Double, Int)? {
            guard !items.isEmpty else { return nil }
            let top = items[0]
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    let l = 2 * i + 1, r = l + 1
                    var m = i
                    if l < items.count && items[l].0 < items[m].0 { m = l }
                    if r < items.count && items[r].0 < items[m].0 { m = r }
                    if m == i { break }
                    items.swapAt(i, m); i = m
                }
            }
            return top
        }
    }

    static func length(_ pts: [V]) -> Double { zip(pts, pts.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } }

    static func point(_ pts: [V], at s: Double) -> V {
        var acc = 0.0
        for (a, b) in zip(pts, pts.dropFirst()) {
            let d = simd_distance(a, b)
            if acc + d >= s { return a + (b - a) * ((s - acc) / max(0.0001, d)) }
            acc += d
        }
        return pts.last!
    }

    static func resample(_ pts: [V], step: Double) -> [V] {
        let total = length(pts)
        let n = max(2, Int((total / step).rounded()) + 1)
        return resample(pts, count: n)
    }

    static func resample(_ pts: [V], count n: Int) -> [V] {
        let total = length(pts)
        guard total > 0 else { return Array(repeating: pts[0], count: n) }
        var out: [V] = []
        var acc = 0.0, i = 0
        for k in 0..<n {
            let s = total * Double(k) / Double(n - 1)
            while i < pts.count - 2 && acc + simd_distance(pts[i], pts[i + 1]) < s { acc += simd_distance(pts[i], pts[i + 1]); i += 1 }
            let d = simd_distance(pts[i], pts[i + 1])
            out.append(pts[i] + (pts[i + 1] - pts[i]) * min(1, max(0, (s - acc) / max(0.0001, d))))
        }
        return out
    }

    /// Gaussian smoothing with the ends held.
    public static func smooth(_ v: [V], sigma: Double) -> [V] {
        guard v.count > 2 else { return v }
        let r = Int((sigma * 3).rounded(.up))
        let k = (-r...r).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        var out = v.indices.map { i -> V in
            var acc = V(0, 0), w = 0.0
            for j in -r...r { let kj = k[j + r]; acc += v[max(0, min(v.count - 1, i + j))] * kj; w += kj }
            return acc / w
        }
        out[0] = v[0]; out[out.count - 1] = v[v.count - 1]
        return out
    }

    public static func smooth(_ v: [Double], sigma: Double) -> [Double] { smooth(v.map { V($0, 0) }, sigma: sigma).map(\.x) }
}

extension FlightPlan {
    /// Every tree of the course, in `frame`'s meters, standing on `ground`.
    public static func trees(in course: Course3D, frame: LocalFrame, ground: (Coordinate) -> Double) -> [FlightTree] {
        course.features.compactMap { f in
            guard f.kind == "tree", let c = f.point else { return nil }
            let m = frame.meters(c)
            let d = TreeForms.drawn(lng: c.lng, lat: c.lat, height: f.height, radius: f.radius, palm: f.treeType == "palm")
            return FlightTree(at: V(m.x, m.y), ground: ground(c), drawn: d)
        }
    }

    /// The green's reach from the pin: the farthest point of its traced outline, else the front/back circle.
    public static func greenRadius(_ hole: Hole, frame: LocalFrame) -> Double {
        let area = GreenArea.all(for: Course(holes: [hole]))[hole.number]
        let pin = frame.meters(hole.green)
        let far = area?.outline.map { c -> Double in let m = frame.meters(c); return hypot(m.x - pin.x, m.y - pin.y) }.max()
        return far ?? (area?.radiusYards ?? 17) * 0.9144
    }

    /// The flight for one hole from the course data (shared by the 3D view and the tests).
    public static func plan(hole: Hole, course: Course3D, terrain: TerrainGrid?, frame: LocalFrame,
                            trees: [FlightTree]? = nil) -> FlightPath {
        let groundC = { (c: Coordinate) -> Double in terrain?.meters(at: c) ?? 0 }
        let m = { (c: Coordinate) -> V in let p = frame.meters(c); return V(p.x, p.y) }
        let G = m(hole.green)
        var B: V?
        for kind in TeeKind.allCases where hole.tees[kind.rawValue] != nil {
            let t = m(hole.tee(kind).coordinate)
            if B == nil || simd_distance(t, G) > simd_distance(B!, G) { B = t }
        }
        let spine = course.features.first { $0.kind == "spine" && $0.hole == hole.number }?.rings.first ?? []
        return plan(tee: B ?? m(hole.tee(.mens).coordinate), green: G, spine: spine.map(m), greenRadius: greenRadius(hole, frame: frame),
                    trees: trees ?? self.trees(in: course, frame: frame, ground: groundC),
                    ground: { p in groundC(frame.coordinate(x: p.x, y: p.y)) })
    }
}
