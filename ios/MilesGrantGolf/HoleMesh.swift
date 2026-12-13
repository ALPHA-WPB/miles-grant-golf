import SceneKit
import UIKit
import MGGKit

/// A mesh with a colour per vertex, so a whole hole's trees (or houses) draw as one geometry with one material:
/// one draw call however many there are. Positions are scene coordinates (x east, y up, z south).
struct ColorMesh {
    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var colors: [SIMD4<Float>] = []
    private(set) var indices: [UInt32] = []

    var triangleCount: Int { indices.count / 3 }
    var isEmpty: Bool { indices.isEmpty }

    mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ c: SIMD4<Float>) -> UInt32 {
        positions.append(p); normals.append(n); colors.append(c)
        return UInt32(positions.count - 1)
    }

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) { indices += [a, b, c] }

    /// A flat-shaded quad a-b-c-d (counter-clockwise seen from the side it faces).
    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ color: SIMD4<Float>) {
        let n = simd_normalize(simd_cross(b - a, d - a))
        let i0 = vertex(a, n, color), i1 = vertex(b, n, color), i2 = vertex(c, n, color), i3 = vertex(d, n, color)
        triangle(i0, i1, i2); triangle(i0, i2, i3)
    }

    func geometry(material: SCNMaterial) -> SCNGeometry? {
        guard !isEmpty else { return nil }
        let v = SCNGeometrySource(data: Data(bytes: positions, count: positions.count * MemoryLayout<SIMD3<Float>>.stride),
                                  semantic: .vertex, vectorCount: positions.count, usesFloatComponents: true,
                                  componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0,
                                  dataStride: MemoryLayout<SIMD3<Float>>.stride)
        let n = SCNGeometrySource(data: Data(bytes: normals, count: normals.count * MemoryLayout<SIMD3<Float>>.stride),
                                  semantic: .normal, vectorCount: normals.count, usesFloatComponents: true,
                                  componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0,
                                  dataStride: MemoryLayout<SIMD3<Float>>.stride)
        let c = SCNGeometrySource(data: Data(bytes: colors, count: colors.count * MemoryLayout<SIMD4<Float>>.stride),
                                  semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
                                  componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0,
                                  dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let e = SCNGeometryElement(data: Data(bytes: indices, count: indices.count * 4), primitiveType: .triangles,
                                   primitiveCount: indices.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [v, n, c], elements: [e])
        g.firstMaterial = material
        return g
    }
}

/// Small deterministic random numbers from a position, so a tree looks the same every time the hole opens.
struct SeededRandom {
    private var state: UInt64
    init(_ a: Double, _ b: Double) {
        state = UInt64(bitPattern: Int64((a * 1_000_003).rounded())) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(bitPattern: Int64((b * 999_983).rounded())) &* 0xC2B2_AE3D_27D4_EB4F
        state |= 1
    }
    mutating func next() -> Float {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Float(state % 1_000_000) / 1_000_000
    }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * next() }
}

enum TreeShapes {
    /// Unit icosphere subdivided once (80 triangles), shared by every oak crown lobe.
    static let blob: (verts: [SIMD3<Float>], tris: [UInt32]) = {
        let t: Float = (1 + Float(5).squareRoot()) / 2
        var v: [SIMD3<Float>] = [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
                                 [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]].map { simd_normalize($0) }
        var f: [UInt32] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                           3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        var cache: [UInt64: UInt32] = [:]
        func mid(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
            if let m = cache[key] { return m }
            v.append(simd_normalize((v[Int(a)] + v[Int(b)]) / 2))
            cache[key] = UInt32(v.count - 1)
            return UInt32(v.count - 1)
        }
        var out: [UInt32] = []
        for i in stride(from: 0, to: f.count, by: 3) {
            let a = f[i], b = f[i + 1], c = f[i + 2]
            let ab = mid(a, b), bc = mid(b, c), ca = mid(c, a)
            out += [a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]
        }
        f = out
        return (v, f)
    }()

    static let bark = SIMD4<Float>(0.40, 0.31, 0.22, 1)
    static let palmTrunk = SIMD4<Float>(0.55, 0.47, 0.36, 1)

    /// A tapered trunk: `sides`-sided, from radius r0 at the base to r1 at the top.
    static func trunk(_ m: inout ColorMesh, base: SIMD3<Float>, top: SIMD3<Float>, r0: Float, r1: Float, sides: Int, color: SIMD4<Float>) {
        for s in 0..<sides {
            let a0 = Float(s) / Float(sides) * 2 * .pi, a1 = Float(s + 1) / Float(sides) * 2 * .pi
            let d0 = SIMD3<Float>(cos(a0), 0, sin(a0)), d1 = SIMD3<Float>(cos(a1), 0, sin(a1))
            let dark = color * SIMD4(0.8, 0.8, 0.8, 1)
            let nA = d0, nB = d1
            let i0 = m.vertex(base + d0 * r0, nA, dark), i1 = m.vertex(base + d1 * r0, nB, dark)
            let i2 = m.vertex(top + d1 * r1, nB, color), i3 = m.vertex(top + d0 * r1, nA, color)
            // Outward faces, counter-clockwise seen from outside.
            m.triangle(i0, i2, i1); m.triangle(i0, i3, i2)
        }
    }

    /// A broadleaf tree (live oak, ficus, ...): short trunk and a wide crown of several lumpy lobes, darker underneath.
    static func oak(_ m: inout ColorMesh, at base: SIMD3<Float>, height h: Float, radius r: Float, far: Bool) {
        var rnd = SeededRandom(Double(base.x), Double(base.z))
        let crownBottom = h * rnd.range(0.32, 0.42)
        let crownH = h - crownBottom
        trunk(&m, base: base, top: base + [0, crownBottom + crownH * 0.3, 0], r0: max(0.18, r * 0.09), r1: max(0.12, r * 0.06),
              sides: far ? 4 : 6, color: bark)
        let hue = rnd.range(-0.035, 0.035)
        let leaf = SIMD4<Float>(0.19 + hue, 0.37 + hue * 1.5 + rnd.range(-0.03, 0.03), 0.14, 1)
        let lobes = far ? 1 : (r > 4 ? 5 : 3)
        let shape = blob
        for k in 0..<lobes {
            let center: SIMD3<Float>
            let lr: SIMD3<Float>
            if k == 0 {
                center = base + [0, crownBottom + crownH * 0.5, 0]
                lr = [r * 0.92, crownH * 0.5, r * 0.92]
            } else {
                let a = Float(k) / Float(lobes - 1) * 2 * .pi + rnd.range(0, 1.2)
                let off = r * rnd.range(0.35, 0.55)
                center = base + [cos(a) * off, crownBottom + crownH * rnd.range(0.45, 0.7), sin(a) * off]
                let s = r * rnd.range(0.45, 0.6)
                lr = [s, min(s, crownH * 0.45), s]
            }
            let shade = rnd.range(0.88, 1.1)
            var first: UInt32 = 0
            for (i, v) in shape.verts.enumerated() {
                // Lumps: push each vertex in or out a little.
                let bump = 1 + 0.12 * sin(v.x * 7 + Float(k) * 3 + base.x) * cos(v.z * 6 + base.z)
                let p = center + v * lr * bump
                let n = simd_normalize(v / lr)
                // Darker underneath and on the inside of the crown, lighter on top: reads as a rounded mass.
                let light = 0.62 + 0.38 * max(0, v.y)
                let c = SIMD4<Float>(leaf.x * light * shade, leaf.y * light * shade, leaf.z * light * shade, 1)
                let idx = m.vertex(p, n, c)
                if i == 0 { first = idx }
            }
            for t in stride(from: 0, to: shape.tris.count, by: 3) {
                // Counter-clockwise seen from outside.
                m.triangle(first + shape.tris[t], first + shape.tris[t + 1], first + shape.tris[t + 2])
            }
        }
    }

    /// A palm: slim, slightly leaning trunk and a crown of arching fronds (both faces drawn, so no culling gaps).
    static func palm(_ m: inout ColorMesh, at base: SIMD3<Float>, height h: Float, radius r: Float, far: Bool) {
        var rnd = SeededRandom(Double(base.x), Double(base.z))
        let lean = SIMD3<Float>(rnd.range(-0.06, 0.06), 0, rnd.range(-0.06, 0.06)) * h
        let top = base + [0, h * 0.9, 0] + lean
        trunk(&m, base: base, top: top, r0: 0.24, r1: 0.15, sides: far ? 4 : 6, color: palmTrunk)
        let fronds = far ? 6 : 11
        let len = max(2.2, min(r * 1.25, 4.5))
        let tint = rnd.range(-0.04, 0.04)
        let green = SIMD4<Float>(0.24 + tint, 0.44 + tint, 0.16, 1)
        let segs = far ? 2 : 4
        for k in 0..<fronds {
            let a = Float(k) / Float(fronds) * 2 * .pi + rnd.range(-0.2, 0.2)
            let dir = SIMD3<Float>(cos(a), 0, sin(a))
            let side = SIMD3<Float>(-dir.z, 0, dir.x)
            let rise = rnd.range(0.25, 0.7)     // how high the frond starts before it droops
            var prevL: UInt32 = 0, prevR: UInt32 = 0, prevLb: UInt32 = 0, prevRb: UInt32 = 0
            for s in 0...segs {
                let t = Float(s) / Float(segs)
                let out = dir * len * t
                let y = (rise * t - 1.5 * t * t) * len * 0.55
                let w = 0.55 * sin(.pi * min(1, t * 1.1 + 0.08)) * (len / 3.5)
                let p = top + out + [0, y, 0]
                let shade = 0.75 + 0.35 * t
                let c = SIMD4<Float>(green.x * shade, green.y * shade, green.z * shade, 1)
                let up = SIMD3<Float>(0, 1, 0)
                let l = m.vertex(p + side * w, up, c), rr = m.vertex(p - side * w, up, c)
                let lb = m.vertex(p + side * w, -up, c * SIMD4(0.8, 0.8, 0.8, 1)), rb = m.vertex(p - side * w, -up, c * SIMD4(0.8, 0.8, 0.8, 1))
                if s > 0 {
                    m.triangle(prevL, l, rr); m.triangle(prevL, rr, prevR)          // upper face
                    m.triangle(prevLb, rb, lb); m.triangle(prevLb, prevRb, rb)      // lower face
                }
                prevL = l; prevR = rr; prevLb = lb; prevRb = rb
            }
        }
    }
}

enum HouseShapes {
    static let walls: [SIMD4<Float>] = [[0.945, 0.922, 0.871, 1], [0.914, 0.863, 0.765, 1], [0.965, 0.953, 0.925, 1], [0.925, 0.839, 0.761, 1]]

    static func color(hex: String?) -> SIMD4<Float> {
        guard let hex, hex.count == 7, hex.first == "#", let v = UInt32(hex.dropFirst(), radix: 16) else { return [0.6, 0.57, 0.55, 1] }
        return [Float((v >> 16) & 255) / 255, Float((v >> 8) & 255) / 255, Float(v & 255) / 255, 1]
    }

    /// Detail on one outside wall from a to b (scene x, z), standing on the ground at height `ground`, with the eave
    /// `eave` high (scene y): a darker band where the wall meets the ground (the soft contact shade real walls have),
    /// and dark window panes at a usual Florida size (1 m wide, 1.1 m tall, sill 1 m up), one every 3.4 m or so on
    /// walls at least 2.2 m long. Drawn 2.5 cm out from the wall so they never flicker into it.
    static func wallDetail(_ m: inout ColorMesh, from a: SIMD3<Float>, to b: SIMD3<Float>, ground: Float, eave: Float,
                           wall: SIMD4<Float>) {
        let along = SIMD3(b.x - a.x, 0, b.z - a.z)
        let len = simd_length(along)
        guard len > 0.3 else { return }
        let out = simd_normalize(simd_cross(along, SIMD3(0, 1, 0))) * 0.025
        func at(_ t: Float, _ y: Float) -> SIMD3<Float> { SIMD3(a.x + along.x * t, y, a.z + along.z * t) + out }
        let n = simd_normalize(out)
        let dark = SIMD4(wall.x * 0.62, wall.y * 0.62, wall.z * 0.62, 1)
        let y1 = ground + 0.06, y2 = min(ground + 0.75, eave - 0.25)
        if y2 > y1 {
            m.quad(at(0, ground - 0.4), at(1, ground - 0.4), at(1, y1), at(0, y1), dark)
            let i0 = m.vertex(at(0, y1), n, dark), i1 = m.vertex(at(1, y1), n, dark)
            let i2 = m.vertex(at(1, y2), n, wall), i3 = m.vertex(at(0, y2), n, wall)
            m.triangle(i0, i1, i2); m.triangle(i0, i2, i3)
        }
        guard len >= 2.2, eave - ground >= 2.5 else { return }
        let glass = SIMD4<Float>(0.17, 0.20, 0.23, 1)
        let count = max(1, Int((len - 0.4) / 3.4)), half = 0.5 / len
        for k in 0..<count {
            let c = (Float(k) + 0.5) / Float(count)
            m.quad(at(c - half, ground + 1.0), at(c + half, ground + 1.0), at(c + half, ground + 2.1), at(c - half, ground + 2.1), glass)
        }
    }

    /// A house: straight walls up from the lowest ground under it, and a flat roof in its measured roof colour.
    static func house(_ m: inout ColorMesh, ring: [SIMD2<Float>], base: Float, height: Float, wall: SIMD4<Float>, roof: SIMD4<Float>) {
        guard ring.count >= 3 else { return }
        let top = base + height
        var pts = ring
        var area: Float = 0
        for i in 0..<pts.count { let a = pts[i], b = pts[(i + 1) % pts.count]; area += a.x * b.y - b.x * a.y }
        if area < 0 { pts.reverse() }   // counter-clockwise in (east, north)
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            // Counter-clockwise (east, north) ring: outward face is a, b, top b, top a (scene z = -north).
            m.quad([a.x, base, -a.y], [b.x, base, -b.y], [b.x, top, -b.y], [a.x, top, -a.y], wall)
            wallDetail(&m, from: [a.x, base, -a.y], to: [b.x, base, -b.y], ground: base, eave: top, wall: wall)
        }
        let tris = Triangulator.triangulate(pts.map { (x: Double($0.x), y: Double($0.y)) })
        var first: UInt32 = 0
        for (i, p) in pts.enumerated() {
            let idx = m.vertex([p.x, top, -p.y], [0, 1, 0], roof)
            if i == 0 { first = idx }
        }
        for t in stride(from: 0, to: tris.count, by: 3) {
            m.triangle(first + UInt32(tris[t]), first + UInt32(tris[t + 1]), first + UInt32(tris[t + 2]))
        }
    }

    /// A house with its real roof shape from the LiDAR roof grid (hips, ridges, flat decks), the way the website
    /// builds it (`buildingsGeometry` in realScene.js): roof cells inside the outline, cut to the outline at its
    /// edge, and walls from just below the ground up to the underside of the roof.
    static func lidarHouse(_ m: inout ColorMesh, feature f: Course3D.Feature, grid g: Course3D.RoofGrid, frame: LocalFrame,
                           base: Double, wall: SIMD4<Float>, roof: SIMD4<Float>) {
        guard let outline = f.rings.first, outline.count >= 3 else { return }
        let a = frame.meters(g.origin), ct = cos(g.angle), st = sin(g.angle), step = g.step
        func toGrid(_ c: Coordinate) -> SIMD2<Double> {
            let p = frame.meters(c), e = p.x - a.x, n = p.y - a.y
            return SIMD2((e * ct + n * st) / step, (-e * st + n * ct) / step)
        }
        func world(_ u: Double, _ v: Double, _ y: Double) -> SIMD3<Float> {
            let e = (u * ct - v * st) * step, n = (u * st + v * ct) * step
            return SIMD3(Float(a.x + e), Float(base + y), Float(-(a.y + n)))
        }
        func roofPoint(_ q: SIMD2<Double>) -> SIMD3<Float> { world(q.x, q.y, g.at(q.x, q.y)) }
        func face(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ c: SIMD4<Float>) {
            var n = simd_cross(p1 - p0, p2 - p0)
            let len = simd_length(n)
            guard len > 1e-6 else { return }
            n /= len
            if n.y < 0 {   // roofs face up
                let i0 = m.vertex(p0, -n, c), i1 = m.vertex(p2, -n, c), i2 = m.vertex(p1, -n, c)
                m.triangle(i0, i1, i2)
            } else {
                let i0 = m.vertex(p0, n, c), i1 = m.vertex(p1, n, c), i2 = m.vertex(p2, n, c)
                m.triangle(i0, i1, i2)
            }
        }
        let ring = outline.map(toGrid)
        func inside(_ x: Double, _ y: Double) -> Bool {
            var c = false
            var j = ring.count - 1
            for i in 0..<ring.count {
                let pi = ring[i], pj = ring[j]
                if (pi.y > y) != (pj.y > y), x < (pj.x - pi.x) * (y - pi.y) / (pj.y - pi.y) + pi.x { c.toggle() }
                j = i
            }
            return c
        }
        let W = g.width, H = g.height
        var ins = [Bool](repeating: false, count: W * H)
        for j in 0..<H { for i in 0..<W { ins[j * W + i] = inside(Double(i), Double(j)) } }
        let cutCells = Set(ring.map { Int($0.y.rounded(.down)) * W + Int($0.x.rounded(.down)) })
        for j in 0..<(H - 1) {
            for i in 0..<(W - 1) {
                let n = [ins[j * W + i], ins[j * W + i + 1], ins[(j + 1) * W + i], ins[(j + 1) * W + i + 1]].filter { $0 }.count
                let cut = cutCells.contains(j * W + i)
                if n == 0 && !cut { continue }
                if n == 4 && !cut {
                    let p00 = roofPoint([Double(i), Double(j)]), p10 = roofPoint([Double(i + 1), Double(j)])
                    let p11 = roofPoint([Double(i + 1), Double(j + 1)]), p01 = roofPoint([Double(i), Double(j + 1)])
                    // Split along the diagonal that bends least, so hips and valleys stay sharp.
                    if abs(p00.y - p11.y) <= abs(p10.y - p01.y) { face(p00, p10, p11, roof); face(p00, p11, p01, roof) }
                    else { face(p00, p10, p01, roof); face(p10, p11, p01, roof) }
                    continue
                }
                let piece = clip(ring, Double(i), Double(j), Double(i + 1), Double(j + 1))
                guard piece.count >= 3 else { continue }
                let tris = Triangulator.triangulate(piece.map { (x: $0.x, y: $0.y) })
                for t in stride(from: 0, to: tris.count, by: 3) {
                    face(roofPoint(piece[tris[t]]), roofPoint(piece[tris[t + 1]]), roofPoint(piece[tris[t + 2]]), roof)
                }
            }
        }
        // Walls along the wall line, a panel per metre so the top follows the roof.
        let wr = (f.wallRing ?? outline).map(toGrid)
        var area = 0.0
        for i in 0..<wr.count { let p = wr[i], q = wr[(i + 1) % wr.count]; area += p.x * q.y - q.x * p.y }
        let shade = wall * SIMD4(0.92, 0.92, 0.92, 1)
        for i in 0..<wr.count {
            var p = wr[i], q = wr[(i + 1) % wr.count]
            if area < 0 { swap(&p, &q) }   // counter-clockwise, so the faces point out
            let len = simd_length(q - p) * step
            let parts = max(1, Int(len.rounded(.up)))
            let k = abs(q.x - p.x) > abs(q.y - p.y) ? wall : shade
            for s in 0..<parts {
                let u0 = p + (q - p) * Double(s) / Double(parts), u1 = p + (q - p) * Double(s + 1) / Double(parts)
                let b0 = world(u0.x, u0.y, -1), b1 = world(u1.x, u1.y, -1)
                let t0 = world(u0.x, u0.y, g.at(u0.x, u0.y) - 0.03), t1 = world(u1.x, u1.y, g.at(u1.x, u1.y) - 0.03)
                m.quad(b0, b1, t1, t0, k)
            }
            let eave = Float(base + min(g.at(p.x, p.y), g.at(q.x, q.y)) - 0.03)
            wallDetail(&m, from: world(p.x, p.y, 0), to: world(q.x, q.y, 0), ground: Float(base), eave: eave, wall: k)
        }
    }

    /// The part of a polygon inside one grid cell (Sutherland-Hodgman against the cell's four sides).
    private static func clip(_ poly: [SIMD2<Double>], _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> [SIMD2<Double>] {
        func pass(_ pts: [SIMD2<Double>], _ axis: Int, _ lim: Double, _ keepGreater: Bool) -> [SIMD2<Double>] {
            var out: [SIMD2<Double>] = []
            for i in 0..<pts.count {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                let ia = keepGreater ? a[axis] >= lim : a[axis] <= lim, ib = keepGreater ? b[axis] >= lim : b[axis] <= lim
                if ia { out.append(a) }
                if ia != ib {
                    let t = (lim - a[axis]) / (b[axis] - a[axis])
                    var q = a + (b - a) * t
                    q[axis] = lim
                    out.append(q)
                }
            }
            return out
        }
        var out = pass(poly, 0, x0, true)
        if !out.isEmpty { out = pass(out, 0, x1, false) }
        if !out.isEmpty { out = pass(out, 1, y0, true) }
        if !out.isEmpty { out = pass(out, 1, y1, false) }
        var clean: [SIMD2<Double>] = []
        for (i, q) in out.enumerated() where simd_length(q - out[(i + 1) % out.count]) > 1e-6 { clean.append(q) }
        return clean
    }
}
