import SceneKit
import Foundation
import UIKit
import MGGKit
import simd

/// The course's trees on the phone (owner, 2026-12-13: "as good as or better than the website"): the website's nine
/// palms (textured fronds that arch, fold and droop, fan leaves, ringed or booted trunks, crownshafts, fruit, dead
/// fronds) and nine broadleaf forms (live oak, spreading oak, banyan with prop roots, mahogany, gumbo limbo, black
/// olive, sea grape, pine, laurel oak) built from bark limbs and leaf-spray cards round a dark inner mass. Kind and
/// size come from TreeForms (shared with the fly-through planner). Detail drops with distance from the hole, and the
/// leaves sway with the live wind.
struct LeafMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    /// rgb = tint (linear), a = how freely the point sways (0 = fixed).
    var colors: [SIMD4<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt32] = []

    var triangleCount: Int { indices.count / 3 }

    mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float>, _ c: SIMD3<Float>, sway: Float = 0) -> UInt32 {
        positions.append(p); normals.append(n); uvs.append(uv); colors.append(SIMD4(c, sway))
        return UInt32(positions.count - 1)
    }

    mutating func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { indices += [a, b, c, a, c, d] }
    mutating func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) { indices += [a, b, c] }

    /// Adds `other` moved by `m` (rotation/scale/translation), its colours multiplied by `tint`, sway scaled by `sway`.
    mutating func append(_ other: LeafMesh, _ m: simd_float4x4, tint: SIMD3<Float> = .one, sway: Float = 1) {
        let base = UInt32(positions.count)
        let nm = simd_float3x3(SIMD3(m.columns.0.x, m.columns.0.y, m.columns.0.z), SIMD3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
                               SIMD3(m.columns.2.x, m.columns.2.y, m.columns.2.z))
        for i in other.positions.indices {
            let p = m * SIMD4(other.positions[i], 1)
            positions.append(SIMD3(p.x, p.y, p.z))
            normals.append(simd_normalize(nm * other.normals[i]))
            let c = other.colors[i]
            colors.append(SIMD4(c.x * tint.x, c.y * tint.y, c.z * tint.z, c.w * sway))
            uvs.append(other.uvs[i])
        }
        indices += other.indices.map { $0 + base }
    }

    func geometry(material: SCNMaterial) -> SCNGeometry? {
        guard !indices.isEmpty else { return nil }
        func source<T>(_ arr: [T], _ semantic: SCNGeometrySource.Semantic, _ comps: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: arr.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: arr.count, usesFloatComponents: true,
                              componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let e = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                   primitiveCount: indices.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [source(positions, .vertex, 3), source(normals, .normal, 3), source(colors, .color, 4),
                                      source(uvs, .texcoord, 2)], elements: [e])
        g.firstMaterial = material
        return g
    }
}

enum TreeKit {
    typealias V = SIMD3<Float>
    static let up = V(0, 1, 0)

    // MARK: Colour helpers

    /// sRGB 0..1 to the linear light SceneKit shades in.
    static func linear(_ c: V) -> V { V(pow(max(0, c.x), 2.2), pow(max(0, c.y), 2.2), pow(max(0, c.z), 2.2)) }

    static func hsl(_ h: Float, _ s: Float, _ l: Float) -> V {
        let l = min(1, max(0, l)), s = min(1, max(0, s))
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func f(_ t0: Float) -> Float {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return linear(V(f(h + 1 / 3), f(h), f(h - 1 / 3)))
    }

    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
    static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    /// Leaf shading as one rounded mass: part the leaf's own facing, part away from the crown's middle, part up.
    static func softNormal(_ face: V, _ p: V, _ mid: V) -> V {
        let away = simd_length(p - mid) > 1e-4 ? simd_normalize(p - mid) : up
        return simd_normalize(face * 0.3 + away * 0.45 + up * 0.6)
    }

    struct LCG {
        var s: UInt32
        init(_ seed: Int) { s = UInt32(truncatingIfNeeded: seed); if s == 0 { s = 1 } }
        mutating func next() -> Float { s = s &* 1_664_525 &+ 1_013_904_223; return Float(Double(s) / 4_294_967_296) }
    }

    // MARK: Palm crowns (the website's PALMS table)

    struct Fruit { var n: Int; var r, at: Float; var col: V }

    struct Crown {
        var fan = false
        var n = 20, dead = 0
        // feather
        var L: Float = 4, W: Float = 1.1, g: (Float, Float) = (0.3, 0.6), fold: (Float, Float) = (0.2, -0.3), plume = 0
        var tex = TreeTextures.FrondKind.regular
        // fan
        var D: Float = 1.5, stalk: Float = 1.2, tip: (Float, Float) = (0.2, 0.7), fanFold: Float = 0.2, curl: Float = 0.25, skirt: Float = 0.4
        // both
        var elev: (Float, Float) = (1.3, -0.4), pow: Float = 1, hue: Float = 0.28, sat: Float = 0.5, lit: Float = 0.35, core: Float = 0.1
        var fruit: Fruit?
        var seed = 1
    }

    struct Trunk {
        var seed = 1
        var rad: (Float) -> Float
        var lean: (Float) -> SIMD2<Float> = { _ in .zero }
        var col: (Float) -> V
        var vRep: Float = 6
        var boots: (from: Float, to: Float, rings: Int, per: Int, rise: Float, out: Float, w: Float, col: V)?
    }

    static func taper(_ base: Float, _ low: Float, _ top: Float, _ flareTo: Float = 0.08) -> (Float) -> Float {
        { y in y < flareTo ? lerp(base, low, Foundation.pow(y / flareTo, 0.6)) : lerp(low, top, (y - flareTo) / (1 - flareTo)) }
    }
    static let GREY = V(0.74, 0.71, 0.66), TAN = V(0.68, 0.6, 0.5), PALE = V(0.9, 0.88, 0.84), BROWN = V(0.5, 0.4, 0.3), FIBRE = V(0.46, 0.36, 0.25)
    static func shaft(_ trunk: V, _ from: Float, _ green: V) -> (Float) -> V {
        { y in y < from ? trunk : y < from + 0.02 ? simd_mix(trunk, green, V(repeating: (y - from) / 0.02)) : green }
    }
    static func fibreTop(_ trunk: V, _ from: Float) -> (Float) -> V {
        { y in y < from ? trunk : simd_mix(trunk, FIBRE, V(repeating: (y - from) / (1 - from))) }
    }

    /// Each palm kind's crowns (variations) and trunks, as on the website.
    static func palmParts(_ p: TreeForms.Palm) -> (crowns: [Crown], trunks: [Trunk]) {
        switch p {
        case .sabal:
            let b = Crown(fan: true, n: 34, dead: 9, D: 1.55, stalk: 1.25, tip: (0.25, 0.85), fanFold: 0.22, curl: 0.3, skirt: 0.5,
                          elev: (1.45, -0.75), hue: 0.275, sat: 0.4, lit: 0.34, core: 0.14)
            var c2 = b; c2.seed = 102; c2.n = 40; c2.D = 1.7; c2.dead = 14; c2.lit = 0.31
            var c3 = b; c3.seed = 103; c3.n = 22; c3.elev = (1.45, 0.1); c3.dead = 0; c3.lit = 0.37
            var c4 = b; c4.seed = 104; c4.n = 28; c4.D = 1.35; c4.stalk = 1.0; c4.dead = 5; c4.hue = 0.29
            var c1 = b; c1.seed = 101
            return ([c1, c2, c3, c4], [
                Trunk(seed: 1, rad: taper(0.25, 0.19, 0.2), col: fibreTop(BROWN, 0.5),
                      boots: (0.38, 0.98, 15, 7, 0.035, 0.13, 0.07, V(0.55, 0.45, 0.33))),
                Trunk(seed: 2, rad: taper(0.24, 0.17, 0.16), lean: { y in SIMD2(0.25 * y * y, 0) }, col: fibreTop(GREY, 0.86)),
            ])
        case .coconut:
            let b = Crown(n: 26, dead: 3, L: 4.6, W: 1.2, g: (0.25, 0.6), fold: (0.25, -0.95), tex: .regular, elev: (1.35, -0.55),
                          hue: 0.262, sat: 0.6, lit: 0.36, core: 0.1, fruit: Fruit(n: 7, r: 0.13, at: 0.22, col: V(0.5, 0.52, 0.2)), seed: 201)
            var c2 = b; c2.seed = 202; c2.n = 30; c2.L = 5.1; c2.g = (0.3, 0.7); c2.dead = 5
            var c3 = b; c3.seed = 203; c3.n = 18; c3.L = 4.0; c3.elev = (1.4, -0.2); c3.lit = 0.4; c3.hue = 0.25; c3.fruit = nil
            var c4 = b; c4.seed = 204; c4.n = 28; c4.L = 4.8; c4.fold = (0.1, -1.1); c4.lit = 0.33; c4.hue = 0.275
            c4.fruit = Fruit(n: 10, r: 0.13, at: 0.22, col: V(0.62, 0.5, 0.18))
            return ([b, c2, c3, c4], [
                Trunk(seed: 1, rad: taper(0.3, 0.17, 0.13), lean: { y in SIMD2(1.1 * y * y, 0) }, col: { _ in TAN }, vRep: 9),
                Trunk(seed: 2, rad: taper(0.32, 0.18, 0.13), lean: { y in SIMD2(2.3 * Foundation.pow(y, 1.5) - 0.7 * y * y * y, 0.3 * sin(y * 3)) },
                      col: { _ in TAN }, vRep: 9),
                Trunk(seed: 3, rad: taper(0.28, 0.16, 0.12), lean: { y in SIMD2(0.5 * sin(y * 2.6) + 0.4 * y * y, 0) }, col: { _ in GREY }, vRep: 9),
            ])
        case .queen:
            let b = Crown(n: 18, dead: 4, L: 4.2, W: 1.15, g: (0.5, 0.95), fold: (0.15, -0.35), plume: 1, tex: .fine, elev: (1.3, -0.35),
                          hue: 0.29, sat: 0.6, lit: 0.31, core: 0.09, fruit: Fruit(n: 5, r: 0.09, at: 0.2, col: V(0.85, 0.5, 0.12)), seed: 301)
            var c2 = b; c2.seed = 302; c2.n = 22; c2.L = 4.6; c2.g = (0.6, 1.1); c2.dead = 6
            var c3 = b; c3.seed = 303; c3.n = 14; c3.L = 3.6; c3.elev = (1.35, 0); c3.lit = 0.35; c3.fruit = nil
            let r1 = taper(0.26, 0.18, 0.15)
            return ([b, c2, c3], [
                Trunk(seed: 1, rad: { y in r1(y) + 0.02 * sin(.pi * y) }, col: { _ in GREY }, vRep: 11),
                Trunk(seed: 2, rad: taper(0.27, 0.19, 0.16), lean: { y in SIMD2(0.3 * y * y, 0) }, col: { _ in V(0.8, 0.78, 0.74) }, vRep: 11),
            ])
        case .royal:
            let b = Crown(n: 16, dead: 1, L: 4.0, W: 1.25, g: (0.3, 0.6), fold: (0.3, -0.3), plume: 1, tex: .regular, elev: (1.25, -0.4),
                          hue: 0.295, sat: 0.62, lit: 0.32, core: 0.12, seed: 401)
            var c2 = b; c2.seed = 402; c2.n = 19; c2.L = 4.3; c2.g = (0.35, 0.7)
            var c3 = b; c3.seed = 403; c3.n = 13; c3.elev = (1.3, -0.1); c3.lit = 0.36
            let t1 = taper(0.42, 0.29, 0.24), t2 = taper(0.4, 0.27, 0.23)
            return ([b, c2, c3], [
                Trunk(seed: 1, rad: { y in y > 0.8 ? lerp(0.2, 0.12, (y - 0.8) / 0.2) : t1(y) + 0.07 * exp(-Foundation.pow((y - 0.42) / 0.16, 2)) },
                      col: shaft(PALE, 0.8, V(0.42, 0.62, 0.26)), vRep: 7),
                Trunk(seed: 2, rad: { y in y > 0.83 ? lerp(0.19, 0.12, (y - 0.83) / 0.17) : t2(y) + 0.05 * exp(-Foundation.pow((y - 0.3) / 0.14, 2)) },
                      col: shaft(V(0.84, 0.82, 0.77), 0.83, V(0.38, 0.58, 0.24)), vRep: 7),
            ])
        case .washingtonia:
            let b = Crown(fan: true, n: 26, dead: 22, D: 1.3, stalk: 1.15, tip: (0.2, 0.7), fanFold: 0.15, curl: 0.25, skirt: 1.6,
                          elev: (1.45, -0.3), hue: 0.29, sat: 0.55, lit: 0.36, core: 0.12, seed: 501)
            var c2 = b; c2.seed = 502; c2.n = 30; c2.dead = 34; c2.skirt = 2.4
            var c3 = b; c3.seed = 503; c3.n = 20; c3.dead = 6; c3.skirt = 0.5; c3.elev = (1.45, 0.05)
            return ([b, c2, c3], [
                Trunk(seed: 1, rad: taper(0.4, 0.2, 0.15, 0.06), lean: { y in SIMD2(0.35 * y * y, 0) }, col: fibreTop(V(0.62, 0.52, 0.45), 0.9), vRep: 14),
                Trunk(seed: 2, rad: taper(0.42, 0.21, 0.16, 0.06), lean: { y in SIMD2(0.9 * y * y - 0.3 * y, 0.2 * y * y) }, col: fibreTop(GREY, 0.9), vRep: 14),
            ])
        case .date:
            let b = Crown(n: 58, dead: 0, L: 3.0, W: 0.95, g: (0.04, 0.3), fold: (0.4, 0.3), tex: .stiff, elev: (1.5, -0.6), pow: 1.15,
                          hue: 0.31, sat: 0.3, lit: 0.4, core: 0.3, fruit: Fruit(n: 9, r: 0.11, at: 0.42, col: V(0.9, 0.5, 0.1)), seed: 601)
            var c2 = b; c2.seed = 602; c2.n = 70; c2.L = 3.4; c2.W = 1.05; c2.hue = 0.29; c2.sat = 0.55; c2.lit = 0.33
            var c3 = b; c3.seed = 603; c3.n = 46; c3.L = 2.6; c3.elev = (1.5, -0.25); c3.hue = 0.35; c3.sat = 0.2; c3.lit = 0.46; c3.fruit = nil
            let t1 = taper(0.4, 0.31, 0.3), t2 = taper(0.34, 0.26, 0.25)
            return ([b, c2, c3], [
                Trunk(seed: 1, rad: { y in t1(y) + 0.2 * smooth(0.84, 0.97, y) }, col: { _ in BROWN }, vRep: 10,
                      boots: (0.04, 0.97, 26, 9, 0.02, 0.07, 0.1, V(0.56, 0.44, 0.32))),
                Trunk(seed: 2, rad: { y in t2(y) + 0.16 * smooth(0.86, 0.97, y) }, lean: { y in SIMD2(0.2 * y * y, 0) },
                      col: { _ in V(0.56, 0.48, 0.4) }, vRep: 10, boots: (0.04, 0.97, 22, 8, 0.02, 0.06, 0.09, V(0.6, 0.5, 0.38))),
            ])
        case .foxtail:
            let b = Crown(n: 11, dead: 0, L: 3.0, W: 1.0, g: (0.45, 0.8), fold: (0.5, 0.2), plume: 2, tex: .fine, elev: (1.2, -0.25),
                          hue: 0.285, sat: 0.62, lit: 0.4, core: 0.09, fruit: Fruit(n: 6, r: 0.08, at: 0.16, col: V(0.85, 0.3, 0.12)), seed: 701)
            var c2 = b; c2.seed = 702; c2.n = 13; c2.L = 3.3; c2.g = (0.55, 0.95); c2.fruit = nil
            let t1 = taper(0.24, 0.15, 0.13)
            return ([b, c2], [Trunk(seed: 1, rad: { y in y > 0.82 ? lerp(0.15, 0.09, (y - 0.82) / 0.18) : t1(y) },
                                    col: shaft(V(0.78, 0.76, 0.72), 0.82, V(0.5, 0.64, 0.36)), vRep: 16)])
        case .bismarck:
            let b = Crown(fan: true, n: 24, dead: 3, D: 2.3, stalk: 1.7, tip: (0.1, 0.45), fanFold: 0.3, curl: 0.12, skirt: 0.3,
                          elev: (1.4, -0.35), hue: 0.42, sat: 0.14, lit: 0.52, core: 0.2, seed: 801)
            var c2 = b; c2.seed = 802; c2.n = 19; c2.D = 2.0; c2.hue = 0.38; c2.sat = 0.2; c2.lit = 0.47; c2.dead = 0
            return ([b, c2], [Trunk(seed: 1, rad: taper(0.32, 0.25, 0.24), col: fibreTop(V(0.56, 0.5, 0.44), 0.7), vRep: 8,
                                    boots: (0.6, 0.97, 7, 7, 0.05, 0.16, 0.1, V(0.6, 0.55, 0.45)))])
        case .christmas:
            let b = Crown(n: 10, dead: 0, L: 1.9, W: 0.8, g: (0.3, 0.6), fold: (0.45, 0.1), tex: .regular, elev: (1.25, -0.2),
                          hue: 0.285, sat: 0.6, lit: 0.38, core: 0.06, fruit: Fruit(n: 8, r: 0.06, at: 0.1, col: V(0.85, 0.12, 0.08)), seed: 901)
            var c2 = b; c2.seed = 902; c2.n = 12; c2.L = 2.1; c2.g = (0.4, 0.7); c2.fruit = nil
            let t1 = taper(0.16, 0.1, 0.085)
            return ([b, c2], [Trunk(seed: 1, rad: { y in y > 0.78 ? lerp(0.1, 0.06, (y - 0.78) / 0.22) : t1(y) },
                                    lean: { y in SIMD2(0.15 * y * y, 0) }, col: shaft(V(0.76, 0.74, 0.7), 0.78, V(0.45, 0.62, 0.3)), vRep: 20)])
        }
    }

    static let palmLight: Float = 1.25

    /// A feather palm's crown at the origin (top of the trunk), y up. Fronds are frond-picture strips folded along the
    /// stalk; bushy kinds add a second pair of strips. lod 0 near, 1 middle, 2 far.
    static func featherCrown(_ P: Crown, lod: Int, solid: inout LeafMesh) -> LeafMesh {
        var r = LCG(P.seed), B = LeafMesh()
        let mid = V(0, 0.4, 0)
        let K = [8, 5, 3][lod], nLive = max(6, Int((Float(P.n) * [1, 0.85, 0.6][lod]).rounded()))
        let nDead = Int((Float(P.dead) * [1, 0.6, 0.35][lod]).rounded()), pairs = lod >= 2 ? 0 : P.plume
        let wide: Float = lod >= 2 && P.plume > 0 ? 1.2 : 1
        func strip(_ pts: [V], _ tans: [V], _ sideH: V, _ W: Float, _ f0: Float, _ f1: Float, _ colAt: (Float) -> V) {
            for sd in [-1.0, 1.0] as [Float] {
                var rows: [(UInt32, UInt32)] = []
                for j in 0...K {
                    let s = Float(j) / Float(K), t = tans[j], n = simd_normalize(simd_cross(sideH, t)), f = lerp(f0, f1, s)
                    let out = sideH * (sd * cos(f)) + n * sin(f)
                    let edge = pts[j] + out * (W / 2)
                    var face = simd_normalize(simd_cross(out, t) * sd)
                    if simd_dot(face, n) < 0 { face = -face }
                    let c = colAt(s), sway = 0.1 + 0.9 * s
                    rows.append((B.vertex(pts[j], softNormal(face, pts[j], mid), SIMD2(0.5, 1 - s), c, sway: sway),
                                 B.vertex(edge, softNormal(face, edge, mid), SIMD2(sd < 0 ? 0 : 1, 1 - s), c, sway: sway)))
                }
                for j in 0..<K { B.quad(rows[j].0, rows[j].1, rows[j + 1].1, rows[j + 1].0) }
            }
        }
        for f in 0..<(nLive + nDead) {
            let dead = f >= nLive, u = dead ? 1 : (Float(f) + r.next() * 0.6) / Float(nLive)
            let az = Float(f) * 2.39996 + (r.next() - 0.5) * 0.5
            let elev = dead ? -1.15 - r.next() * 0.3 : lerp(P.elev.0, P.elev.1, Foundation.pow(u, P.pow)) + (r.next() - 0.5) * 0.16
            let L = (dead ? 0.6 + 0.2 * r.next() : lerp(0.72, 1, smooth(0, 0.35, u)) * (0.9 + 0.2 * r.next())) * P.L
            let g = dead ? 0.15 : lerp(P.g.0, P.g.1, u) * (0.8 + 0.4 * r.next())
            let dirH = V(cos(az), 0, sin(az)), sideH = V(-sin(az), 0, cos(az))
            let sway = (r.next() - 0.5) * 0.25 * L
            let start = V(0, dead ? -0.25 - 0.3 * r.next() : -0.12 * u, 0) + dirH * P.core
            var pts: [V] = [], tans: [V] = []
            for j in 0...K {
                let q = Float(j) / Float(K), s = q * L
                pts.append(start + dirH * (cos(elev) * s) + up * (sin(elev) * s - g * L * q * q) + sideH * (sway * q * q))
            }
            for j in 0...K { tans.append(simd_normalize(pts[min(K, j + 1)] - pts[max(0, j - 1)])) }
            let k = 0.86 + 0.28 * r.next(), young = 1 - smooth(0, 0.3, u)
            let base = dead ? linear(V(0.62 * k, 0.5 * k, 0.3 * k))
                : hsl(P.hue + young * 0.025 + (r.next() - 0.5) * 0.02, P.sat * (0.9 + 0.2 * r.next()),
                      palmLight * P.lit * k * (1 + 0.22 * young - 0.16 * smooth(0.6, 1, u)))
            let colAt = { (s: Float) in base * lerp(0.62, 1.05, smooth(0, 0.55, s)) }
            let W = (dead ? 0.7 : 1) * P.W * wide * (0.9 + 0.2 * r.next())
            strip(pts, tans, sideH, W, dead ? -0.9 : P.fold.0, dead ? -1.2 : P.fold.1, colAt)
            if !dead {
                for p in 0..<pairs {
                    strip(pts, tans, sideH, W * 0.8, P.fold.0 + (p > 0 ? -1.0 : 1.05), P.fold.1 + (p > 0 ? -0.9 : 1.15), colAt)
                }
            }
        }
        if let fr = P.fruit, lod <= 1 {
            for _ in 0..<fr.n {
                let a = r.next() * 2 * .pi
                let c = V(cos(a) * fr.at, -0.25 - 0.35 * r.next(), sin(a) * fr.at), rad = fr.r * (0.8 + 0.4 * r.next())
                ball(&solid, at: c, radius: rad, color: linear(fr.col * (0.8 + 0.4 * r.next())), sway: 0.1)
            }
        }
        return B
    }

    /// A fan palm's crown: fan-picture cards bent down at the end of stalks, dead leaves hanging below as a skirt.
    static func fanCrown(_ P: Crown, lod: Int, solid: inout LeafMesh) -> LeafMesh {
        var r = LCG(P.seed), B = LeafMesh()
        let mid = V(0, 0.2, 0)
        let nLive = max(7, Int((Float(P.n) * [1, 0.85, 0.55][lod]).rounded())), nDead = Int((Float(P.dead) * [1, 0.7, 0.4][lod]).rounded())
        let big: Float = lod >= 2 ? 1.25 : 1
        let solidUV = TreeTextures.solidUV(256, 256)
        for f in 0..<(nLive + nDead) {
            let dead = f >= nLive, u = dead ? 1 : (Float(f) + r.next() * 0.6) / Float(nLive)
            let az = Float(f) * 2.39996 + (r.next() - 0.5) * 0.5
            let elev = dead ? -1.0 - r.next() * 0.45 : lerp(P.elev.0, P.elev.1, Foundation.pow(u, P.pow)) + (r.next() - 0.5) * 0.2
            let dirH = V(cos(az), 0, sin(az)), sideH = V(-sin(az), 0, cos(az))
            let stalk = P.stalk * (dead ? 0.55 : 0.8 + 0.4 * r.next()), D = P.D * big * (dead ? 0.85 : 0.85 + 0.3 * r.next())
            let start = V(0, dead ? -0.2 - P.skirt * r.next() : -0.1 * u, 0) + dirH * P.core
            let dir = dirH * cos(elev) + up * sin(elev)
            let hub = start + dir * stalk
            let tip = elev - (dead ? 0.5 : lerp(P.tip.0, P.tip.1, u)), m = dirH * cos(tip) + up * sin(tip)
            let n = simd_normalize(simd_cross(sideH, m))
            let k = 0.84 + 0.3 * r.next(), young = 1 - smooth(0, 0.3, u)
            let col = dead ? linear(V(0.6 * k, 0.48 * k, 0.3 * k))
                : hsl(P.hue + young * 0.02 + (r.next() - 0.5) * 0.02, P.sat * (0.9 + 0.2 * r.next()),
                      palmLight * P.lit * k * (1 + 0.18 * young - 0.15 * smooth(0.6, 1, u)))
            if lod <= 1 {   // the stalk: a thin strip painted from the solid corner
                let w = sideH * 0.035, sc = dead ? col : hsl(P.hue + 0.02, P.sat * 0.8, P.lit * 1.25)
                let a = B.vertex(start - w, up, solidUV, sc, sway: 0.1), b = B.vertex(start + w, up, solidUV, sc, sway: 0.1)
                let c = B.vertex(hub + w, up, solidUV, sc, sway: 0.5), d = B.vertex(hub - w, up, solidUV, sc, sway: 0.5)
                B.quad(a, b, c, d)
            }
            let rows: [Float] = lod >= 2 ? [0, 1] : [0, 0.5, 1], cols: [Float] = lod >= 2 ? [0, 1] : [0, 0.5, 1]
            var grid: [[UInt32]] = []
            for v in rows {
                var row: [UInt32] = []
                for uu in cols {
                    let p = hub + m * ((v - 0.2) * D) + sideH * ((uu - 0.5) * D) + n * (-P.fanFold * abs(uu - 0.5) * D - P.curl * v * v * D)
                    row.append(B.vertex(p, softNormal(n, p, mid), SIMD2(uu, 1 - v), col * lerp(0.7, 1.05, v), sway: 0.4 + 0.6 * v))
                }
                grid.append(row)
            }
            for a in 0..<(rows.count - 1) { for b in 0..<(cols.count - 1) { B.quad(grid[a][b], grid[a][b + 1], grid[a + 1][b + 1], grid[a + 1][b]) } }
        }
        return B
    }

    /// A palm trunk of unit height (scaled to each palm), textured with ringed bark, plus leaf-stalk boots.
    /// Returns the mesh and the top point and lean slope (for tipping the crown).
    static func palmTrunk(_ T: Trunk, lod: Int, boots: inout LeafMesh) -> (mesh: LeafMesh, top: V, tilt: SIMD2<Float>) {
        var r = LCG(T.seed), B = LeafMesh()
        let S = [10, 7, 5][lod], R = [16, 9, 5][lod]
        func ringY(_ i: Int) -> Float { let t = Float(i) / Float(R); return t < 0.5 ? 0.5 * Foundation.pow(2 * t, 1.5) : 1 - 0.5 * Foundation.pow(2 * (1 - t), 1.25) }
        for i in 0...R {
            let y = ringY(i), l = T.lean(y), rad = T.rad(y), c = linear(T.col(y))
            for j in 0...S {
                let a = Float(j) / Float(S) * 2 * .pi, nx = cos(a), nz = sin(a)
                _ = B.vertex(V(l.x + nx * rad, y, l.y + nz * rad), V(nx, 0, nz), SIMD2(Float(j) / Float(S), y * T.vRep), c)
            }
        }
        for i in 0..<R { for j in 0..<S { let a = UInt32(i * (S + 1) + j); B.quad(a, a + UInt32(S) + 1, a + UInt32(S) + 2, a + 1) } }
        if let b = T.boots, lod <= 1 {
            let rings = lod > 0 ? b.rings / 2 : b.rings, per = lod > 0 ? max(4, b.per - 2) : b.per
            for i in 0..<rings {
                for j in 0..<per {
                    let y0 = lerp(b.from, b.to, (Float(i) + 0.5 * Float(j % 2)) / Float(rings))
                    let a = (Float(j) + 0.5 * Float(i % 2)) / Float(per) * 2 * .pi + r.next() * 0.2
                    let l = T.lean(y0), rad = T.rad(y0), dir = V(cos(a), 0, sin(a)), side = V(-sin(a), 0, cos(a)) * (b.w * (0.8 + 0.4 * r.next()))
                    let p0 = V(l.x, y0, l.y) + dir * (rad * 0.92), p1 = V(l.x, y0 + b.rise, l.y) + dir * (rad + b.out * (0.7 + 0.6 * r.next()))
                    let k = 0.75 + 0.5 * r.next(), c = linear(b.col * k), n = simd_normalize(dir + up * 0.4)
                    // Stored in trunk units (y 0..1); scaled with the trunk later.
                    boots.quad(boots.vertex(p0 - side, n, .zero, c), boots.vertex(p0 + side, n, .zero, c),
                               boots.vertex(p1 + side * 0.55, n, .zero, c), boots.vertex(p1 - side * 0.55, n, .zero, c))
                }
            }
        }
        let t = T.lean(1), u = T.lean(0.9)
        return (B, V(t.x, 1, t.y), (t - u) / 0.1)
    }

    /// A small round ball (fruit), into a vertex-coloured mesh.
    static func ball(_ m: inout LeafMesh, at c: V, radius: Float, color: V, sway: Float) {
        let ico = icosahedron
        let first = UInt32(m.positions.count)
        for v in ico.verts { _ = m.vertex(c + v * radius, v, .zero, color, sway: sway) }
        for t in stride(from: 0, to: ico.tris.count, by: 3) { m.tri(first + ico.tris[t], first + ico.tris[t + 1], first + ico.tris[t + 2]) }
    }

    /// The icosahedron split once (80 faces, on the unit sphere): rounder leaf masses for near and middle trees.
    static let icosphere: (verts: [V], tris: [UInt32]) = {
        var verts = icosahedron.verts
        var mid: [Int: UInt32] = [:]
        func m(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let key = Int(min(a, b)) << 16 | Int(max(a, b))
            if let i = mid[key] { return i }
            verts.append(simd_normalize(verts[Int(a)] + verts[Int(b)]))
            let i = UInt32(verts.count - 1); mid[key] = i; return i
        }
        var tris: [UInt32] = []
        let t = icosahedron.tris
        for k in stride(from: 0, to: t.count, by: 3) {
            let a = t[k], b = t[k + 1], c = t[k + 2]
            let ab = m(a, b), bc = m(b, c), ca = m(c, a)
            tris += [a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]
        }
        return (verts, tris)
    }()

    /// Unit icosahedron (20 faces), counter-clockwise seen from outside.
    static let icosahedron: (verts: [V], tris: [UInt32]) = {
        let t: Float = (1 + Float(5).squareRoot()) / 2
        let v = [V(-1, t, 0), V(1, t, 0), V(-1, -t, 0), V(1, -t, 0), V(0, -1, t), V(0, 1, t), V(0, -1, -t), V(0, 1, -t),
                 V(t, 0, -1), V(t, 0, 1), V(-t, 0, -1), V(-t, 0, 1)].map(simd_normalize)
        let f: [UInt32] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
                           3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
        return (v, f)
    }()

    // MARK: Broadleaf trees

    struct Form {
        var sprig: TreeTextures.Sprig
        var tint: V
        var bark: V
        /// Crown shape: width of the leafy mass at each height (0 = crown bottom, 1 = top), as a share of the radius.
        var profile: (Float) -> Float
        /// Main limbs, how upright they are (0 flat, 1 straight up), extra trunks (sea grape) and prop roots (banyan).
        var limbs: Int, limbRise: Float, stems = 1, props = 0
        /// Pine: needles in separate tiers.
        var tiers = 0
        /// Bigger or smaller sprays than usual.
        var cardScale: Float = 1
    }

    static func form(_ f: TreeForms.Broadleaf) -> Form {
        switch f {
        case .oak_round: Form(sprig: .liveoak, tint: V(1, 1, 1), bark: V(0.75, 0.72, 0.68), profile: { y in sqrt(max(0, 1 - Foundation.pow(2 * y - 1.1, 2))) }, limbs: 5, limbRise: 0.55)
        case .oak_spread: Form(sprig: .liveoak, tint: V(0.95, 1, 0.92), bark: V(0.68, 0.66, 0.63), profile: { y in sqrt(max(0, 1 - Foundation.pow(2 * y - 0.8, 2))) * 1.02 }, limbs: 7, limbRise: 0.3)
        case .banyan: Form(sprig: .ficus, tint: V(0.92, 1, 0.92), bark: V(0.78, 0.76, 0.72), profile: { y in sqrt(max(0, 1 - Foundation.pow(1.6 * y - 0.6, 2))) }, limbs: 9, limbRise: 0.3, props: 9, cardScale: 1.1)
        case .upright: Form(sprig: .fine, tint: V(1, 1, 0.95), bark: V(0.62, 0.56, 0.52), profile: { y in 0.85 * sqrt(max(0, 1 - Foundation.pow(2 * y - 1, 2))) + 0.1 }, limbs: 5, limbRise: 0.75)
        case .vase: Form(sprig: .round, tint: V(0.95, 1, 0.9), bark: V(0.86, 0.6, 0.48), profile: { y in min(1, 0.45 + 0.9 * y) * sqrt(max(0, 1 - Foundation.pow(1.4 * y - 0.45, 2))) }, limbs: 4, limbRise: 0.7)
        case .ball: Form(sprig: .liveoak, tint: V(0.82, 0.95, 0.8), bark: V(0.6, 0.58, 0.55), profile: { y in sqrt(max(0, 1 - Foundation.pow(2 * y - 1, 2))) }, limbs: 4, limbRise: 0.6, cardScale: 0.75)
        case .seagrape: Form(sprig: .round, tint: V(1, 1, 0.92), bark: V(0.7, 0.62, 0.55), profile: { y in sqrt(max(0, 1 - Foundation.pow(1.3 * y - 0.3, 2))) }, limbs: 6, limbRise: 0.35, stems: 4, cardScale: 0.85)
        case .pine: Form(sprig: .pine, tint: V(1, 1, 1), bark: V(0.72, 0.52, 0.42), profile: { y in 0.35 + 0.65 * sin(.pi * min(1, y * 1.15)) }, limbs: 8, limbRise: 0.15, tiers: 5, cardScale: 1.2)
        case .oak_tall: Form(sprig: .liveoak, tint: V(0.77, 0.83, 0.66), bark: V(0.7, 0.67, 0.63), profile: { y in sqrt(max(0, 1 - Foundation.pow(2 * y - 1.05, 2))) }, limbs: 6, limbRise: 0.6)
        }
    }

    /// A tapered bark limb from a to b (5-7 sided), into the bark mesh. Sways a little toward its tip.
    static func limb(_ m: inout LeafMesh, from a: V, to b: V, r0: Float, r1: Float, sides: Int, color: V, sway: (Float, Float) = (0, 0)) {
        let d = b - a, len = simd_length(d)
        guard len > 0.01 else { return }
        let axis = d / len
        let ref = abs(axis.y) < 0.9 ? up : V(1, 0, 0)
        let s1 = simd_normalize(simd_cross(axis, ref)), s2 = simd_cross(s1, axis)
        let first = UInt32(m.positions.count)
        for (k, (p, rad, sw)) in [(a, r0, sway.0), (b, r1, sway.1)].enumerated() {
            for j in 0...sides {
                let ang = Float(j) / Float(sides) * 2 * .pi
                let n = s1 * cos(ang) + s2 * sin(ang)
                _ = m.vertex(p + n * rad, n, SIMD2(Float(j) / Float(sides), Float(k) * len / 2), color, sway: sw)
            }
        }
        for j in 0..<sides {
            let a0 = first + UInt32(j), b0 = a0 + UInt32(sides + 1)
            m.quad(a0, b0, b0 + 1, a0 + 1)
        }
    }

    // MARK: Building a whole set of trees

    struct Builder {
        var fronds: [TreeTextures.FrondKind: LeafMesh] = [:]
        var fans = LeafMesh()
        var palmBark = LeafMesh()
        var bark = LeafMesh()
        var sprigs: [TreeTextures.Sprig: LeafMesh] = [:]
        /// Fruit, boots and the dark inner masses of crowns (vertex colour only).
        var solid = LeafMesh()
        var masses = LeafMesh()

        private var crownCache: [String: (LeafMesh, LeafMesh)] = [:]
        private var trunkCache: [String: (LeafMesh, LeafMesh, V, SIMD2<Float>)] = [:]

        /// A palm standing at `base` (scene axes). lod 0 near the hole, 1 middle, 2 far.
        mutating func palm(at base: V, lng: Double, lat: Double, drawn d: TreeForms.Drawn, lod: Int) {
            guard let kind = d.palm else { return }
            func R(_ s: Int) -> Float { Float(TreeForms.rand(lng, lat, s)) }
            let parts = TreeKit.palmParts(kind)
            let v = Int(R(33) * 12)
            let ti = v % parts.trunks.count
            let ci = lod >= 2 ? 0 : min(parts.crowns.count - 1, Int(R(38) * Float(parts.crowns.count)))
            let tKey = "\(kind.rawValue)|\(ti)|\(lod)"
            if trunkCache[tKey] == nil {
                var boots = LeafMesh()
                let t = TreeKit.palmTrunk(parts.trunks[ti], lod: lod, boots: &boots)
                trunkCache[tKey] = (t.mesh, boots, t.top, t.tilt)
            }
            let (trunk, boots, top, tilt) = trunkCache[tKey]!
            let cKey = "\(kind.rawValue)|\(ci)|\(lod)"
            if crownCache[cKey] == nil {
                var fruit = LeafMesh()
                let P = parts.crowns[ci]
                let crown = P.fan ? TreeKit.fanCrown(P, lod: lod, solid: &fruit) : TreeKit.featherCrown(P, lod: lod, solid: &fruit)
                crownCache[cKey] = (crown, fruit)
            }
            let (crown, fruit) = crownCache[cKey]!
            let rot = R(35) * 2 * .pi, thick = 0.85 + 0.35 * R(36), h = Float(d.height), size = Float(d.size)
            let place = simd_float4x4(translation: base - V(0, 0.2, 0)) * simd_float4x4(rotationY: rot) * simd_float4x4(scale: V(thick, h, thick))
            let kb = 0.85 + 0.3 * R(39)
            palmBark.append(trunk, place, tint: V(kb, kb * (0.97 + 0.06 * R(40)), kb * 0.96), sway: 0)
            solid.append(boots, place, sway: 0)
            // The crown sits on the end of the trunk and tips the way the trunk leans there.
            let topW = place * SIMD4(top, 1)
            let c = cos(rot), sn = sin(rot)
            let dx = tilt.x * c + tilt.y * sn, dz = -tilt.x * sn + tilt.y * c, dl = hypot(dx, dz)
            var orient = simd_quatf(angle: rot + (R(42) - 0.5), axis: up)
            if dl > 1e-4 { orient = simd_quatf(angle: atan2(dl * thick, h) * 0.7, axis: V(dz / dl, 0, -dx / dl)) * orient }
            let crownM = simd_float4x4(translation: V(topW.x, topW.y, topW.z)) * simd_float4x4(orient) * simd_float4x4(scale: V(repeating: size))
            let kc = 0.82 + 0.36 * R(43)
            let tint = V(kc * (0.94 + 0.14 * R(44)), kc, kc * (0.88 + 0.2 * R(45)))
            let P = parts.crowns[ci]
            if P.fan { fans.append(crown, crownM, tint: tint) } else {
                var m = fronds.removeValue(forKey: P.tex) ?? LeafMesh()
                m.append(crown, crownM, tint: tint)
                fronds[P.tex] = m
            }
            solid.append(fruit, crownM)
        }

        /// A broadleaf tree: bark trunk and limbs, a dark inner mass, and leaf-spray cards over its surface.
        mutating func broadleaf(at base: V, lng: Double, lat: Double, drawn d: TreeForms.Drawn, lod: Int) {
            guard let kind = d.form else { return }
            let F = TreeKit.form(kind)
            var rnd = LCG(Int(TreeForms.rand(lng, lat, 52) * 4_000_000_000))
            func R(_ s: Int) -> Float { Float(TreeForms.rand(lng, lat, s)) }
            let h = Float(d.height), rad = Float(d.crownRadius), cb = Float(d.crownBottom)
            let ch = max(0.8, h - cb)
            let rot = R(47) * 2 * .pi
            let kb = 0.85 + 0.3 * R(48)
            let barkCol = TreeKit.linear(F.bark * kb)
            let k = 0.84 + 0.3 * R(49)
            let leafTint = V(F.tint.x * k * (0.92 + 0.14 * R(50)), F.tint.y * k, F.tint.z * k * (0.84 + 0.16 * R(51)))
            let trunkR = kind == .banyan ? max(0.35, rad * 0.09) : max(0.12, Float(d.trunkRadius) * 0.8)
            let sides = [7, 6, 4][lod]
            // Trunk(s).
            let mainTop = base + V(0, cb + ch * 0.35, 0)
            for s in 0..<F.stems {
                let a = rot + Float(s) * 2.1
                let off = s == 0 ? V.zero : V(cos(a), 0, sin(a)) * rad * 0.18
                let lean = s == 0 ? V.zero : V(cos(a), 0, sin(a)) * rad * 0.25
                TreeKit.limb(&bark, from: base + off - V(0, 0.3, 0), to: mainTop + off + lean, r0: trunkR * (s == 0 ? 1.25 : 0.8),
                             r1: trunkR * 0.55, sides: sides, color: barkCol)
            }
            // Lobes: where the leaf masses sit, spread through the crown's shape.
            let lobeCount = lod >= 2 ? 1 : max(F.tiers > 0 ? F.tiers * 2 : 6, min(lod == 0 ? 20 : 10, Int(rad * rad * 0.55)))
            var lobes: [(c: V, r: V)] = []
            if lod >= 2 {
                lobes.append((base + V(0, cb + ch * 0.5, 0), V(rad * 0.92, ch * 0.5, rad * 0.92)))
            } else {
                for i in 0..<lobeCount {
                    let y: Float
                    if F.tiers > 0 { y = (Float(i / 2) + 0.5) / Float(F.tiers) } else { y = Float(i) / Float(lobeCount - 1) * 0.8 + 0.1 + (rnd.next() - 0.5) * 0.1 }
                    let w = F.profile(min(1, max(0, y))) * rad
                    let a = Float(i) * 2.39996 + rot + rnd.next() * 0.6
                    let off = w * (i == 0 && F.tiers == 0 ? 0 : 0.45 + 0.25 * rnd.next())
                    let c = base + V(cos(a) * off, cb + ch * y, sin(a) * off)
                    let lr = max(0.6, min(rad * 0.62, w * 0.75 + 0.3))
                    lobes.append((c, V(lr, F.tiers > 0 ? min(lr * 0.45, ch * 0.12) : min(lr * 0.85, ch * 0.42), lr)))
                }
                // Limbs from the trunk out to the lobes.
                for (i, l) in lobes.enumerated() where i < F.limbs {
                    let from = base + V(0, cb * (0.7 + 0.25 * Float(i) / Float(max(1, F.limbs))) + (F.tiers > 0 ? ch * (l.c.y - base.y - cb) / ch : 0), 0)
                    let to = l.c - V(0, l.r.y * 0.3, 0)
                    let rise = F.limbRise
                    let mid = simd_mix(from, to, V(repeating: 0.5)) + V(0, simd_distance(from, to) * (rise - 0.4) * 0.3, 0)
                    TreeKit.limb(&bark, from: from, to: mid, r0: trunkR * 0.55, r1: trunkR * 0.35, sides: max(4, sides - 2), color: barkCol, sway: (0, 0.1))
                    TreeKit.limb(&bark, from: mid, to: to, r0: trunkR * 0.35, r1: trunkR * 0.15, sides: max(4, sides - 2), color: barkCol, sway: (0.1, 0.25))
                }
                // Banyan prop roots: thin trunks dropping from the big limbs to the ground under the dome.
                if F.props > 0 {
                    let n = lod == 0 ? F.props : (F.props + 1) / 2
                    for q in 0..<n {
                        let a = Float(q) / Float(n) * 2 * .pi + rnd.next() * 0.5, dist = rad * (0.2 + 0.28 * rnd.next())
                        let topY = cb * (0.9 + 0.3 * rnd.next())
                        let p = base + V(cos(a) * dist, 0, sin(a) * dist)
                        TreeKit.limb(&bark, from: p - V(0, 0.2, 0), to: p + V((rnd.next() - 0.5) * 0.6, topY, (rnd.next() - 0.5) * 0.6),
                                     r0: max(0.08, rad * 0.018), r1: max(0.05, rad * 0.01), sides: 5, color: barkCol)
                    }
                }
            }
            // The dark inner mass (always) and leaf cards round it (near and middle).
            let spr = TreeTextures.sprigSpec(F.sprig)
            // A little lighter than before, so crowns read as leaves in shade rather than black lumps.
            let inner = TreeKit.linear(V(Float(TreeKit.hexValue(spr.cols[2]).x) * 0.68, Float(TreeKit.hexValue(spr.cols[2]).y) * 0.68,
                                         Float(TreeKit.hexValue(spr.cols[2]).z) * 0.68)) * leafTint
            let crownMid = base + V(0, cb + ch * 0.45, 0)
            let ico = lod <= 1 ? TreeKit.icosphere : TreeKit.icosahedron
            for (li, l) in lobes.enumerated() {
                let first = UInt32(masses.positions.count)
                for v in ico.verts {
                    let bump: Float = 1 + 0.1 * sin(v.x * 5 + Float(li) * 2.1 + base.x) * cos(v.z * 4 + base.z)
                    let p = l.c + v * l.r * (lod >= 2 ? 1 : 0.82) * bump
                    let light = 0.6 + 0.4 * max(0, v.y)
                    _ = masses.vertex(p, TreeKit.softNormal(v, p, crownMid), .zero,
                                      lod >= 2 ? TreeKit.linear(V(0.19, 0.37, 0.14)) * leafTint * light * 1.6 : inner * light,
                                      sway: 0.15 + 0.35 * (p.y - base.y) / max(1, h))
                }
                for t in stride(from: 0, to: ico.tris.count, by: 3) { masses.tri(first + ico.tris[t], first + ico.tris[t + 1], first + ico.tris[t + 2]) }
            }
            guard lod <= 1 else { return }
            let lobeArea = lobes.reduce(Float(0)) { $0 + $1.r.x * $1.r.z + $1.r.x * $1.r.y }
            // Larger cards (x1.25) cover the dark inner mass better for the same number of triangles.
            let cardSize = min(3.2, max(1.1, rad * 0.52)) * F.cardScale
            let countSize = min(2.6, max(0.9, rad * 0.42)) * F.cardScale   // count as before, so the bigger cards add cover
            let cards = min(lod == 0 ? 310 : 120, max(16, Int(lobeArea * 3.4 / (countSize * countSize) * (lod == 0 ? 1 : 0.45))))
            var mesh = sprigs.removeValue(forKey: F.sprig) ?? LeafMesh()   // moved out, so adding to it never copies
            for _ in 0..<cards {
                let l = lobes[Int(rnd.next() * Float(lobes.count)) % lobes.count]
                // A point on the lobe's surface, more on top and outside than underneath.
                var dir = simd_normalize(V(rnd.next() * 2 - 1, rnd.next() * 1.6 - 0.5, rnd.next() * 2 - 1) + V(0, 0.15, 0))
                if simd_length(dir) < 0.01 { dir = up }
                let p = l.c + dir * l.r * (0.85 + 0.25 * rnd.next())
                let s = cardSize * (0.75 + 0.5 * rnd.next())
                // Facing mostly outward and a bit up, turned randomly about that.
                let face = simd_normalize(dir * 0.7 + up * 0.3 + V(rnd.next() - 0.5, 0, rnd.next() - 0.5) * 0.6)
                let ref = abs(face.y) < 0.95 ? up : V(1, 0, 0)
                var ax = simd_normalize(simd_cross(ref, face))
                var ay = simd_cross(face, ax)
                let spin = (rnd.next() - 0.5) * 1.2
                (ax, ay) = (ax * cos(spin) + ay * sin(spin), ay * cos(spin) - ax * sin(spin))
                let depth = min(1, simd_length((p - crownMid) / V(rad, ch * 0.55, rad)))
                let shade = (0.9 + 0.2 * rnd.next()) * TreeKit.lerp(0.55, 1.06, depth * depth)
                    * TreeKit.lerp(0.78, 1.04, min(1, max(0, (p.y - base.y - cb) / ch)))
                let warm = rnd.next()
                let col = leafTint * V(shade * (0.94 + 0.14 * warm), shade, shade * (1 - 0.14 * warm))
                let n = TreeKit.softNormal(face, p, crownMid)
                let sw = 0.3 + 0.7 * min(1, (p.y - base.y) / max(1, h))
                // The card hangs from its twig end (bottom middle of the picture) near the lobe surface.
                let c0 = p - ay * (s * 0.45)
                let i0 = mesh.vertex(c0 - ax * (s / 2), n, SIMD2(0, 1), col, sway: sw)
                let i1 = mesh.vertex(c0 + ax * (s / 2), n, SIMD2(1, 1), col, sway: sw)
                let i2 = mesh.vertex(c0 + ax * (s / 2) + ay * s, n, SIMD2(1, 0), col, sway: sw)
                let i3 = mesh.vertex(c0 - ax * (s / 2) + ay * s, n, SIMD2(0, 0), col, sway: sw)
                mesh.quad(i0, i1, i2, i3)
            }
            sprigs[F.sprig] = mesh
        }

        /// All of it as one node (one draw call per material), with every foliage material named "foliage" so the
        /// wind can reach it.
        func node() -> (node: SCNNode, tris: Int) {
            let parent = SCNNode()
            parent.name = "trees"
            var tris = 0
            func add(_ m: LeafMesh, _ material: SCNMaterial) {
                guard let g = m.geometry(material: material) else { return }
                parent.addChildNode(SCNNode(geometry: g))
                tris += m.triangleCount
            }
            for (k, m) in fronds { add(m, TreeTextures.foliage(TreeTextures.fronds[k]!)) }
            add(fans, TreeTextures.foliage(TreeTextures.fan))
            for (k, m) in sprigs { add(m, TreeTextures.foliage(TreeTextures.sprigs[k]!)) }
            add(palmBark, TreeTextures.solid(TreeTextures.palmBark, normal: TreeTextures.palmBarkNormal, sway: false))
            add(bark, TreeTextures.solid(TreeTextures.bark, normal: TreeTextures.barkNormal, sway: true))
            add(solid, TreeTextures.solid(nil, sway: true))
            add(masses, TreeTextures.solid(nil, sway: true))
            return (parent, tris)
        }
    }

    static func hexValue(_ s: String) -> V {
        let v = UInt32(s.dropFirst(), radix: 16) ?? 0
        return V(Float((v >> 16) & 255) / 255, Float((v >> 8) & 255) / 255, Float(v & 255) / 255)
    }

    /// Sets how far the leaves sway (meters at the crown) from the wind speed: none in calm air, about 12 cm at 10 mph,
    /// 35 cm at 30 mph.
    static func setWind(_ scene: SCNScene, mph: Double) {
        let amp = NSNumber(value: Float(min(0.35, max(0, mph) * 0.012)))
        scene.rootNode.childNode(withName: "trees", recursively: true)?.enumerateHierarchy { n, _ in
            for m in n.geometry?.materials ?? [] where m.name == "foliage" { m.setValue(amp, forKey: "windAmp") }
        }
    }
}

extension simd_float4x4 {
    init(translation t: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4(t, 1)
    }
    init(rotationY a: Float) {
        self = simd_float4x4(simd_quatf(angle: a, axis: SIMD3(0, 1, 0)))
    }
    init(scale s: SIMD3<Float>) {
        self = simd_float4x4(diagonal: SIMD4(s, 1))
    }
}
