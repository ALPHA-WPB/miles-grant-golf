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
    /// False when no gap was found and the line had to rise over a tree.
    public var threaded: Bool
    /// Extra height at the start to see past trees behind the tee (0 = none), eased away over the first third.
    public var startLift: Double = 0
}

/// Plans the whole flight ahead of time (owner, 2026-12-13): no flying over the treetops and no swerving round a tree
/// at the last moment. A grid search finds the cheapest route that stays close to the hole's centre line ("spine")
/// while keeping `clearance` meters from every trunk, and from every crown the camera's height passes through; the
/// route is then smoothed and checked again.
public enum FlightPlan {
    /// Meters kept from every trunk and crown at camera height.
    public static let clearance = 3.0
    public static let sampleCount = 420
    public static let orbitCount = 260
    /// How far round the pin the orbit goes: one full circle.
    public static let orbitSweep = 2 * Double.pi
    /// Seconds for the circle round the pin.
    public static let orbitSeconds = 10.0
    /// Hover distance from the pin while circling (100 ft).
    public static let orbitRadius = 30.0
    /// Height over the grass down the hole (30 ft).
    public static let cruise = 9.0
    /// Highest the start may rise to see past trees behind the tee.
    public static let maxStartLift = 26.0
    /// How far behind the farthest tee the flight starts.
    public static let startBack = 30.0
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
        // 1. The reference line: behind the tees, along the spine, to the pin (Catmull-Rom through the control points).
        let mids = spine.filter { simd_distance($0, G) < teeDist - 14 && simd_distance($0, G) > 18 }
            .sorted { simd_distance($0, G) > simd_distance($1, G) }
        var ctrl = [B] + mids + [G]
        let first = simd_normalize(ctrl[1] - ctrl[0])
        ctrl.insert(B - first * startBack, at: 0)
        var refRaw: [V] = []
        for i in 0..<(ctrl.count - 1) {
            let p0 = ctrl[max(0, i - 1)], p1 = ctrl[i], p2 = ctrl[i + 1], p3 = ctrl[min(ctrl.count - 1, i + 2)]
            for j in 0..<16 {
                let t = Double(j) / 16, t2 = t * t, t3 = t2 * t
                refRaw.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (3 * p1 - p0 - 3 * p2 + p3) * t3))
            }
        }
        refRaw.append(G)
        let ref = resample(refRaw, step: 2)
        // Hover about 100 ft from the pin; a huge green pushes it out so the whole green still shows.
        let R = max(orbitRadius, greenRadius + 8)
        // The flight ends on the orbit circle, coming in along the line.
        let refLen = length(ref)
        let goalPoint = point(ref, at: max(0, refLen - R))

        // Trees that matter: near the corridor, tall enough to reach the camera.
        let lo = V(ref.map(\.x).min()! - corridor - 10, ref.map(\.y).min()! - corridor - 10)
        let hi = V(ref.map(\.x).max()! + corridor + 10, ref.map(\.y).max()! + corridor + 10)
        let trees = allTrees.filter { $0.p.x > lo.x - 20 && $0.p.x < hi.x + 20 && $0.p.y > lo.y - 20 && $0.p.y < hi.y + 20 }
        // Trees blocking the view down the hole from the start: start higher, just over them, and come down.
        let startLift = startLift(from: ref, trees: trees, ground: ground)
        func camZ(_ p: V, _ f: Double) -> Double { ground(p) + eye(progress: f, startLift: startLift) }

        // 2. Grid search.
        let nx = Int(((hi.x - lo.x) / cell).rounded(.up)) + 1, ny = Int(((hi.y - lo.y) / cell).rounded(.up)) + 1
        let N = nx * ny
        func center(_ i: Int) -> V { V(lo.x + Double(i % nx) * cell, lo.y + Double(i / nx) * cell) }
        func index(_ p: V) -> Int {
            let ix = min(nx - 1, max(0, Int(((p.x - lo.x) / cell).rounded()))), iy = min(ny - 1, max(0, Int(((p.y - lo.y) / cell).rounded())))
            return iy * nx + ix
        }
        var dref = [Double](repeating: .infinity, count: N)
        let span = Int((corridor / cell).rounded(.up))
        for q in ref {
            let c = index(q), cx = c % nx, cy = c / nx
            for yy in max(0, cy - span)...min(ny - 1, cy + span) {
                for xx in max(0, cx - span)...min(nx - 1, cx + span) {
                    let k = yy * nx + xx
                    let d = simd_distance(center(k), q)
                    if d < dref[k] { dref[k] = d }
                }
            }
        }
        var blocked = dref.map { $0 > corridor }
        for t in trees {
            let gz = ground(t.p)
            // Camera heights over this spot range over the eye heights; a crown counts if any of them meets it.
            let crownActive = t.inCrownBand(gz + cruise, pad: 1.0)
            let rr = (crownActive ? t.crown : t.trunk) + clearance + 0.8
            let c = index(t.p), cx = c % nx, cy = c / nx, sp = Int((rr / cell).rounded(.up))
            for yy in max(0, cy - sp)...min(ny - 1, cy + sp) {
                for xx in max(0, cx - sp)...min(nx - 1, cx + sp) {
                    let k = yy * nx + xx
                    if simd_distance(center(k), t.p) < rr { blocked[k] = true }
                }
            }
        }
        func nearestFree(_ p: V) -> Int? {
            let c = index(p)
            if !blocked[c] { return c }
            let cx = c % nx, cy = c / nx
            for r in 1...40 {
                var best: (Int, Double)?
                for yy in max(0, cy - r)...min(ny - 1, cy + r) {
                    for xx in max(0, cx - r)...min(nx - 1, cx + r) where abs(xx - cx) == r || abs(yy - cy) == r {
                        let k = yy * nx + xx
                        guard !blocked[k] else { continue }
                        let d = simd_distance(center(k), p)
                        if best == nil || d < best!.1 { best = (k, d) }
                    }
                }
                if let best { return best.0 }
            }
            return nil
        }
        var route: [V]?
        if let start = nearestFree(ref[0]), let goal = nearestFree(goalPoint) {
            route = astar(start: start, goal: goal, nx: nx, ny: ny, blocked: blocked, center: center) { k in
                let d = dref[k]; return 1 + 0.03 * d + (d / 18) * (d / 18)
            }
        }
        let threaded = route != nil
        var line = route.map { [ref[0]] + $0 + [goalPoint] } ?? Array(ref.prefix { simd_distance($0, G) > R - 1 } + [goalPoint])

        // 3. Smooth, then keep clear: push any point that crept toward a tree back out and smooth lightly again.
        line = resample(line, step: 1)
        line = smooth(line, sigma: 7)
        func progress(_ i: Int, _ count: Int) -> Double { Double(i) / Double(max(1, count - 1)) }
        // Every push is followed by a smoothing pass, so a nudge round one tree never leaves a kink in the line.
        for _ in 0..<40 {
            var moved = false
            for i in line.indices {
                let z = camZ(line[i], progress(i, line.count))
                for t in trees {
                    // Below the crown, 1.5 m more room from a bare trunk, so a passing trunk never fills the screen.
                    let base = t.keepOut(at: z, extra: clearance + 0.3)
                    let need = base > 0 && !t.inCrownBand(z) ? base + 1.5 : base
                    let d = line[i] - t.p, len = simd_length(d)
                    if len < need { line[i] = t.p + (len > 0.01 ? d / len : V(1, 0)) * (need + 0.4); moved = true }
                }
            }
            if !moved { break }
            line = smooth(line, sigma: 3)
        }
        line = resample(line, count: sampleCount)
        var cum = [0.0]
        for i in 1..<line.count { cum.append(cum[i - 1] + simd_distance(line[i], line[i - 1])) }
        let gz = smooth(line.map(ground), sigma: 12)
        var z = line.indices.map { i in max(gz[i] + eye(progress: progress(i, line.count), startLift: startLift), ground(line[i]) + 2.5) }
        // Where no gap could be found (rare), rise just over the tree, smoothly.
        do {
            var lift = [Double](repeating: 0, count: line.count)
            for i in line.indices {
                for t in trees where simd_distance(line[i], t.p) < t.keepOut(at: z[i], extra: 1.0) {
                    lift[i] = max(lift[i], t.top + 2 - z[i])
                }
            }
            if lift.contains(where: { $0 > 0 }) {
                let r = 20
                let spread = lift.indices.map { i in (max(0, i - r)...min(lift.count - 1, i + r)).map { lift[$0] }.max() ?? 0 }
                let sm = smooth(spread, sigma: 8)
                for i in z.indices { z[i] += max(sm[i], lift[i]) }
            }
        }

        // 4. The orbit round the pin: from where the flight ends, round the green at a radius that takes it all in.
        let E = line.last!, zE = z.last!
        let a0 = atan2(E.y - G.y, E.x - G.x), r0 = simd_distance(E, G)
        let gG = ground(G)
        let orbitHeight = gG + cruise
        var radius = [Double](), oz = [Double](), angles = [Double]()
        for k in 0..<orbitCount {
            let u = Double(k) / Double(orbitCount - 1)
            let a = a0 + orbitSweep * (0.5 - 0.5 * cos(.pi * u))
            angles.append(a)
            radius.append(r0 + (R - r0) * smoothstep(0, 0.15, u))
            oz.append(zE + (orbitHeight - zE) * smoothstep(0, 0.2, u))
        }
        func orbitPoint(_ k: Int) -> V { G + V(cos(angles[k]), sin(angles[k])) * radius[k] }
        // Pull in where a tree stands on the circle (the green itself is open); rise over it only as a last resort.
        for k in 0..<orbitCount {
            var r = radius[k]
            func conflict(_ rr: Double) -> Bool {
                let p = G + V(cos(angles[k]), sin(angles[k])) * rr
                return trees.contains { simd_distance(p, $0.p) < $0.keepOut(at: oz[k], extra: clearance + 0.3) }
            }
            while conflict(r) && r > max(6, greenRadius * 0.5) { r -= 0.5 }
            radius[k] = r
        }
        // Smooth, never letting the smoothing push the circle back out into a tree.
        for _ in 0..<3 {
            let raw = radius
            radius = zip(smooth(raw, sigma: 6), raw).map { min($0, $1) }
        }
        var orbitXY = (0..<orbitCount).map(orbitPoint)
        var orbitLift = [Double](repeating: 0, count: orbitCount)
        for k in 0..<orbitCount {
            for t in trees where simd_distance(orbitXY[k], t.p) < t.keepOut(at: oz[k], extra: 1.0) {
                orbitLift[k] = max(orbitLift[k], t.top + 2 - oz[k])
            }
        }
        if orbitLift.contains(where: { $0 > 0 }) {
            let spread = orbitLift.indices.map { i in (max(0, i - 15)...min(orbitCount - 1, i + 15)).map { orbitLift[$0] }.max() ?? 0 }
            let sm = smooth(spread, sigma: 6)
            for k in oz.indices { oz[k] += max(sm[k], orbitLift[k]) }
        }
        orbitXY[0] = E
        return FlightPath(xy: line, z: z, s: cum, orbitXY: orbitXY, orbitZ: oz, pin: G, threaded: threaded, startLift: startLift)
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
