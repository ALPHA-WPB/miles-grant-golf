import SceneKit
import UIKit
import MGGKit
import simd

/// The extras that make the signature 18th (and every hole with a lake) look its best (owner, 2026-12-13):
/// live water with sky reflections, sun glints and slow ripples, and the measured hedges from the course data.
/// The data has no fountain, so none is drawn (accuracy over looks).
extension HoleSceneBuilder {
    /// Water surfaces in `rect` (local meters), each at its own measured level.
    func waterNode(_ water: [Course3D.Feature], rect: Rect) -> (node: SCNNode, tris: Int) {
        let parent = SCNNode()
        parent.name = "water"
        var tris = 0
        let material = Self.waterMaterial()
        for f in water {
            for ring in f.rings where ring.count >= 3 {
                let pts = ring.map { c -> SIMD2<Double> in let m = frame.meters(c); return SIMD2(m.x, m.y) }
                guard pts.contains(where: { rect.contains($0.x, $0.y) }) else { continue }
                // The lake's level: the low ground inside it (LiDAR measures the water surface), not its banks.
                let level = Self.waterLevel(ring: pts) { ground(x: $0.x, y: $0.y) }
                let idx = Triangulator.triangulate(pts.map { (x: $0.x, y: $0.y) })
                guard idx.count >= 3 else { continue }
                var verts = [SIMD3<Float>](), uvs = [SIMD2<Float>](), normals = [SIMD3<Float>]()
                for p in pts {
                    verts.append(SIMD3(Float(p.x), Float(level), Float(-p.y)))
                    uvs.append(SIMD2(Float(p.x / 14), Float(-p.y / 14)))   // one ripple tile every 14 m
                    normals.append(SIMD3(0, 1, 0))
                }
                // Triangulator winds counter-clockwise in (x, north); seen from above in scene axes that stays CCW.
                let index32 = idx.map { UInt32($0) }
                func source<T>(_ arr: [T], _ semantic: SCNGeometrySource.Semantic, _ comps: Int) -> SCNGeometrySource {
                    SCNGeometrySource(data: arr.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: arr.count,
                                      usesFloatComponents: true, componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0,
                                      dataStride: MemoryLayout<T>.stride)
                }
                let element = SCNGeometryElement(data: index32.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                                 primitiveCount: index32.count / 3, bytesPerIndex: 4)
                let geo = SCNGeometry(sources: [source(verts, .vertex, 3), source(normals, .normal, 3), source(uvs, .texcoord, 2)],
                                      elements: [element])
                geo.firstMaterial = material
                let node = SCNNode(geometry: geo)
                node.renderingOrder = -1
                parent.addChildNode(node)
                tris += index32.count / 3
            }
        }
        // Slow drift of the ripples (the normal map scrolls; the sky reflection stays put, like real water).
        let drift = SCNAction.customAction(duration: 3600) { _, t in
            let s = Float(t)
            material.normal.contentsTransform = SCNMatrix4MakeTranslation(s * 0.011, s * 0.007, 0)
        }
        parent.runAction(.repeatForever(drift))
        return (parent, tris)
    }

    /// The course's bridges and docks as real 3D structures (owner, 2026-12-14: the cart bridge on the 18th was missing;
    /// the data only had it as a flat shape on the ground, under the lake). Each traced rectangle becomes a plank deck
    /// at its LiDAR deck height (`z`), with pilings down into the water. Bridges get railings and solid ends against
    /// the banks; docks are low, with short mooring posts at the corners.
    func bridgesNode(_ bridges: [Course3D.Feature], rect: Rect) -> (node: SCNNode, tris: Int) {
        var mesh = ColorMesh()
        for f in bridges {
            guard let ring = f.rings.first, ring.count >= 4, let deck = f.ground else { continue }
            var pts = ring.map { c -> SIMD2<Double> in let m = frame.meters(c); return SIMD2(m.x, m.y) }
            if simd_distance(pts[0], pts[pts.count - 1]) < 0.01 { pts.removeLast() }
            guard pts.count >= 4, pts.contains(where: { rect.contains($0.x, $0.y) }) else { continue }
            let c = pts.reduce(SIMD2<Double>(), +) / Double(pts.count)
            // Long axis from the longest side; length and width from the corners projected on it.
            var best = (len: 0.0, dir: SIMD2<Double>(1, 0))
            for i in pts.indices { let d = pts[(i + 1) % pts.count] - pts[i]; let l = simd_length(d); if l > best.len { best = (l, d / l) } }
            let ax = best.dir, ac = SIMD2(-ax.y, ax.x)
            let us = pts.map { simd_dot($0 - c, ax) }, vs = pts.map { simd_dot($0 - c, ac) }
            let half = (us.max()! - us.min()!) / 2, halfW = (vs.max()! - vs.min()!) / 2
            let mid = c + ax * (us.max()! + us.min()!) / 2 + ac * (vs.max()! + vs.min()!) / 2
            let dock = f.style == "dock"
            Self.bridge(&mesh, center: mid, axis: ax, halfLength: half, halfWidth: halfW, deck: deck, dock: dock) { p in
                ground(x: p.x, y: p.y)
            }
        }
        let m = SCNMaterial()
        m.lightingModel = .lambert
        let node = SCNNode(geometry: mesh.geometry(material: m))
        node.name = "bridges"
        return (node, mesh.triangleCount)
    }

    /// A box with its centre `c`, along/across/up half sizes on the axes `u` (along) and `v` (across), in local
    /// meters (x east, y north, z up), added to the mesh in scene axes with outward faces.
    static func box(_ m: inout ColorMesh, _ c: SIMD3<Double>, u: SIMD2<Double>, half h: SIMD3<Double>, _ color: SIMD4<Float>) {
        let v = SIMD2(-u.y, u.x)
        func p(_ a: Double, _ b: Double, _ z: Double) -> SIMD3<Float> {
            let q = SIMD2(c.x, c.y) + u * (a * h.x) + v * (b * h.y)
            return SIMD3(Float(q.x), Float(c.z + z * h.z), Float(-q.y))
        }
        let center = SIMD3(Float(c.x), Float(c.z), Float(-c.y))
        let faces: [[SIMD3<Float>]] = [
            [p(-1, -1, 1), p(1, -1, 1), p(1, 1, 1), p(-1, 1, 1)],      // top
            [p(-1, -1, -1), p(-1, 1, -1), p(1, 1, -1), p(1, -1, -1)],  // bottom
            [p(1, -1, -1), p(1, 1, -1), p(1, 1, 1), p(1, -1, 1)],      // ends and sides
            [p(-1, -1, -1), p(-1, -1, 1), p(-1, 1, 1), p(-1, 1, -1)],
            [p(-1, 1, -1), p(-1, 1, 1), p(1, 1, 1), p(1, 1, -1)],
            [p(-1, -1, -1), p(1, -1, -1), p(1, -1, 1), p(-1, -1, 1)],
        ]
        for f in faces {
            let fc = (f[0] + f[1] + f[2] + f[3]) / 4
            let n = simd_cross(f[1] - f[0], f[3] - f[0])
            if simd_dot(n, fc - center) >= 0 { m.quad(f[0], f[1], f[2], f[3], color) } else { m.quad(f[0], f[3], f[2], f[1], color) }
        }
    }

    /// One bridge or dock (see `bridgesNode`). `ground` gives the measured ground (or lake bed) in local meters.
    static func bridge(_ m: inout ColorMesh, center c: SIMD2<Double>, axis u: SIMD2<Double>, halfLength L: Double,
                       halfWidth W: Double, deck: Double, dock: Bool, ground: (SIMD2<Double>) -> Double) {
        let v = SIMD2(-u.y, u.x)
        let plankA = SIMD4<Float>(0.47, 0.41, 0.33, 1), plankB = SIMD4<Float>(0.42, 0.36, 0.29, 1)
        let rail = SIMD4<Float>(0.29, 0.24, 0.19, 1), pile = SIMD4<Float>(0.24, 0.20, 0.16, 1)
        let beam = SIMD4<Float>(0.36, 0.31, 0.25, 1)
        let thick = 0.12
        // Deck planks across the bridge, 0.3 m wide with a hairline gap, two tones like weathered boards.
        let n = max(1, Int((2 * L / 0.3).rounded()))
        let step = 2 * L / Double(n)
        for k in 0..<n {
            let a = -L + (Double(k) + 0.5) * step
            let q = c + u * a
            box(&m, SIMD3(q.x, q.y, deck - thick / 2), u: u, half: SIMD3(step / 2 - 0.015, W, thick / 2), k % 3 == 1 ? plankB : plankA)
        }
        // The lowest ground under the deck: the lake bed or water, for the pilings to stand in.
        var low = deck
        for k in 0...20 { let q = c + u * (-L + 2 * L * Double(k) / 20); low = min(low, ground(q)) }
        // Stringers under the planks along both edges.
        for s in [-1.0, 1.0] {
            let q = c + v * (s * (W - 0.1))
            box(&m, SIMD3(q.x, q.y, deck - thick - 0.15), u: u, half: SIMD3(L, 0.08, 0.15), beam)
        }
        // Pilings: a pair every 3.5 m (docks: at the corners and every 3 m), down into the water.
        let gap = dock ? 3.0 : 3.5
        let count = max(1, Int((2 * L / gap).rounded()))
        for k in 0...count {
            let a = -L + 0.15 + (2 * L - 0.3) * Double(k) / Double(count)
            for s in [-1.0, 1.0] {
                let q = c + u * a + v * (s * (W - 0.12))
                let g = ground(q)
                let top = dock ? deck + 0.45 : deck - thick
                let bottom = min(g, low) - 0.3
                guard top > bottom + 0.05 else { continue }
                // Bridges: only pilings that stand in water or the dip (not on the bank, where the end block is).
                if !dock && g > deck - 0.6 { continue }
                box(&m, SIMD3(q.x, q.y, (top + bottom) / 2), u: u, half: SIMD3(0.11, 0.11, (top - bottom) / 2), pile)
            }
        }
        guard !dock else { return }
        // Railings: posts every ~1.8 m, a top rail and a middle rail on both sides.
        let posts = max(1, Int((2 * L / 1.8).rounded()))
        let railH = 1.05
        for s in [-1.0, 1.0] {
            let side = v * (s * (W - 0.06))
            for k in 0...posts {
                let q = c + u * (-L + 0.06 + (2 * L - 0.12) * Double(k) / Double(posts)) + side
                box(&m, SIMD3(q.x, q.y, deck + railH / 2), u: u, half: SIMD3(0.06, 0.06, railH / 2), rail)
            }
            let q = c + side
            box(&m, SIMD3(q.x, q.y, deck + railH - 0.05), u: u, half: SIMD3(L, 0.07, 0.05), rail)
            box(&m, SIMD3(q.x, q.y, deck + railH * 0.5), u: u, half: SIMD3(L, 0.04, 0.04), rail)
        }
        // Solid ends where the deck meets the banks, down to the ground, so it never floats over a gap.
        for s in [-1.0, 1.0] {
            let q = c + u * (s * (L - 0.4))
            let g = min(ground(q), ground(c + u * (s * L)))
            guard deck - thick > g - 0.3 else { continue }
            let bottom = g - 0.4, top = deck - thick
            box(&m, SIMD3(q.x, q.y, (top + bottom) / 2), u: u, half: SIMD3(0.4, W, (top - bottom) / 2), SIMD4(0.55, 0.53, 0.49, 1))
        }
    }

    /// Measured hedges: rounded green walls along their lines, on the ground the data measured under each point.
    func hedgesNode(_ hedges: [Course3D.Feature], rect: Rect) -> (node: SCNNode, tris: Int) {
        var mesh = ColorMesh()
        for f in hedges {
            guard let line = f.rings.first, line.count >= 2 else { continue }
            let pts = line.map { c -> SIMD2<Double> in let m = frame.meters(c); return SIMD2(m.x, m.y) }
            guard pts.contains(where: { rect.contains($0.x, $0.y) }) else { continue }
            let h = Float(max(0.8, f.height ?? 2)), w = Float(max(0.6, f.width ?? 1.5))
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                let za = Float(f.levels?[safe: i] ?? ground(x: a.x, y: a.y))
                let zb = Float(f.levels?[safe: i + 1] ?? ground(x: b.x, y: b.y))
                Self.hedge(&mesh, from: SIMD3(Float(a.x), za, Float(-a.y)), to: SIMD3(Float(b.x), zb, Float(-b.y)),
                           height: h, width: w, seed: i)
            }
        }
        let m = SCNMaterial()
        m.lightingModel = .lambert
        return (SCNNode(geometry: mesh.geometry(material: m)), mesh.triangleCount)
    }

    /// One hedge segment: a box with a rounded, slightly lumpy top, short pieces so the top undulates.
    static func hedge(_ m: inout ColorMesh, from a: SIMD3<Float>, to b: SIMD3<Float>, height h: Float, width w: Float, seed: Int) {
        let along = b - a
        let len = simd_length(SIMD2(along.x, along.z))
        guard len > 0.05 else { return }
        let dir = SIMD3(along.x / len, 0, along.z / len)
        let side = SIMD3(-dir.z, 0, dir.x) * (w / 2)
        let pieces = max(1, Int((len / 1.6).rounded(.up)))
        for k in 0..<pieces {
            let t0 = Float(k) / Float(pieces), t1 = Float(k + 1) / Float(pieces)
            let p0 = a + along * t0, p1 = a + along * t1
            // Gentle lumps (fixed per piece, so it never flickers).
            let lump = 0.12 * sin(Float(seed * 7 + k) * 1.7)
            let top0 = h + lump, top1 = h + 0.12 * sin(Float(seed * 7 + k + 1) * 1.7)
            let shade = 0.92 + 0.08 * sin(Float(seed * 3 + k) * 2.3)
            let side1 = SIMD4<Float>(0.17 * shade, 0.33 * shade, 0.14 * shade, 1)
            let topC = SIMD4<Float>(0.24 * shade, 0.44 * shade, 0.18 * shade, 1)
            let shoulder: Float = 0.25   // top edges rounded in by a quarter meter
            let inset = side * (1 - shoulder * 2 / w)
            // Sides (base slightly into the ground so slopes never show a gap).
            let lo0 = p0 - SIMD3(0, 0.2, 0), lo1 = p1 - SIMD3(0, 0.2, 0)
            let up = SIMD3<Float>(0, 1, 0)
            m.quad(lo0 + side, lo1 + side, p1 + side + up * (top1 - shoulder), p0 + side + up * (top0 - shoulder), side1)
            m.quad(lo1 - side, lo0 - side, p0 - side + up * (top0 - shoulder), p1 - side + up * (top1 - shoulder), side1)
            // Rounded shoulders and the flat top.
            m.quad(p0 + side + up * (top0 - shoulder), p1 + side + up * (top1 - shoulder), p1 + inset + up * top1, p0 + inset + up * top0, topC)
            m.quad(p1 - side + up * (top1 - shoulder), p0 - side + up * (top0 - shoulder), p0 - inset + up * top0, p1 - inset + up * top1, topC)
            m.quad(p0 + inset + up * top0, p1 + inset + up * top1, p1 - inset + up * top1, p0 - inset + up * top0, topC)
            if k == 0 { m.quad(lo0 - side, lo0 + side, p0 + side + up * top0, p0 - side + up * top0, side1) }
            if k == pieces - 1 { m.quad(lo1 + side, lo1 - side, p1 - side + up * top1, p1 + side + up * top1, side1) }
        }
    }

    /// A lake's surface level: the 30th percentile of the ground at points inside it (the banks are higher), a few
    /// centimeters up so it covers the painted water exactly.
    static func waterLevel(ring: [SIMD2<Double>], ground: (SIMD2<Double>) -> Double) -> Double {
        let xs = ring.map(\.x), ys = ring.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return 0 }
        let step = max(1.5, max(x1 - x0, y1 - y0) / 40)
        var samples: [Double] = []
        var y = y0
        while y <= y1 {
            var x = x0
            while x <= x1 {
                if inside(SIMD2(x, y), ring) { samples.append(ground(SIMD2(x, y))) }
                x += step
            }
            y += step
        }
        if samples.isEmpty { samples = ring.map(ground) }
        samples.sort()
        return samples[min(samples.count - 1, Int(Double(samples.count) * 0.3))] + 0.04
    }

    static func inside(_ p: SIMD2<Double>, _ ring: [SIMD2<Double>]) -> Bool {
        var c = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { c.toggle() }
            j = i
        }
        return c
    }

    /// Dark lake water that mirrors the sky at a low angle (Fresnel), with soft sun glints and a ripple normal map.
    static func waterMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.diffuse.contents = UIColor(red: 0.13, green: 0.30, blue: 0.34, alpha: 1)
        m.specular.contents = UIColor(white: 0.9, alpha: 1)
        m.shininess = 0.9
        m.reflective.contents = skyReflection
        m.reflective.intensity = 0.85
        m.fresnelExponent = 2.2
        m.normal.contents = rippleNormals
        m.normal.intensity = 0.55
        m.normal.wrapS = .repeat
        m.normal.wrapT = .repeat
        m.normal.mipFilter = .linear
        m.writesToDepthBuffer = true
        return m
    }

    /// Six faces of a soft sky (blue overhead, pale at the horizon, grass-green below) for the water to reflect.
    nonisolated(unsafe) static let skyReflection: [UIImage] = {
        let size = CGSize(width: 64, height: 64)
        func face(_ top: UIColor, _ bottom: UIColor) -> UIImage {
            UIGraphicsImageRenderer(size: size).image { ctx in
                let colors = [top.cgColor, bottom.cgColor] as CFArray
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
        let zenith = UIColor(red: 0.42, green: 0.62, blue: 0.86, alpha: 1)
        let horizon = UIColor(red: 0.84, green: 0.90, blue: 0.95, alpha: 1)
        let trees = UIColor(red: 0.20, green: 0.34, blue: 0.20, alpha: 1)
        let up = UIGraphicsImageRenderer(size: size).image { ctx in zenith.setFill(); ctx.fill(CGRect(origin: .zero, size: size)) }
        let down = UIGraphicsImageRenderer(size: size).image { ctx in trees.setFill(); ctx.fill(CGRect(origin: .zero, size: size)) }
        let sideFace = face(zenith, horizon)
        // Order: +x, -x, +y, -y, +z, -z.
        return [sideFace, sideFace, up, down, sideFace, sideFace]
    }()

    /// A tiling ripple normal map (256 px, made once): a few crossing wave trains with whole-number frequencies.
    nonisolated(unsafe) static let rippleNormals: UIImage = {
        let n = 256
        var heights = [Float](repeating: 0, count: n * n)
        let waves: [(Float, Float, Float, Float)] = [(3, 1, 1.0, 0.0), (-2, 4, 0.7, 1.3), (5, -3, 0.45, 2.1), (1, 6, 0.35, 0.7),
                                                     (7, 5, 0.22, 3.3), (-9, 4, 0.16, 1.9), (11, -8, 0.10, 0.4)]
        for j in 0..<n {
            for i in 0..<n {
                let u = Float(i) / Float(n) * 2 * .pi, v = Float(j) / Float(n) * 2 * .pi
                var h: Float = 0
                for (fx, fy, a, ph) in waves { h += a * sin(fx * u + fy * v + ph) }
                heights[j * n + i] = h
            }
        }
        var px = [UInt8](repeating: 255, count: n * n * 4)
        let strength: Float = 0.9
        for j in 0..<n {
            for i in 0..<n {
                let l = heights[j * n + (i + n - 1) % n], r = heights[j * n + (i + 1) % n]
                let d = heights[((j + n - 1) % n) * n + i], u = heights[((j + 1) % n) * n + i]
                let nv = simd_normalize(SIMD3<Float>(-(r - l) * strength, -(u - d) * strength, 8))
                let k = (j * n + i) * 4
                px[k] = UInt8(max(0, min(255, (nv.x * 0.5 + 0.5) * 255)))
                px[k + 1] = UInt8(max(0, min(255, (nv.y * 0.5 + 0.5) * 255)))
                px[k + 2] = UInt8(max(0, min(255, (nv.z * 0.5 + 0.5) * 255)))
            }
        }
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }()
}

/// Close-up detail for the hole's ground picture (owner's list A3): grass blades on the turf and grains in the sand,
/// tiled in true meters so they stay sharp when the camera is down at eye height. Two small tiling textures (128 px)
/// and one surface shader; colours come from the painted picture, so the measured layout never changes.
enum GroundDetail {
    nonisolated(unsafe) static let grass: UIImage = noise(seed: 3, blades: true)
    nonisolated(unsafe) static let sand: UIImage = noise(seed: 7, blades: false)
    nonisolated(unsafe) static let patches: UIImage = patchNoise(seed: 11)

    /// Soft blotches that tile (64 px): lighter and darker turf a few metres across, as real grass grows.
    static func patchNoise(seed: Double) -> UIImage {
        let n = 64
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                let a = TreeTextures.valueNoise(Double(i) / 8, Double(j) / 8, 8, 8, seed)
                let b = TreeTextures.valueNoise(Double(i) / 4, Double(j) / 4, 16, 16, seed + 1)
                let g = UInt8(max(0, min(255, (0.6 * a + 0.4 * b) * 255)))
                let k = (j * n + i) * 4
                px[k] = g; px[k + 1] = g; px[k + 2] = g
            }
        }
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                         shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }

    static func noise(seed: Double, blades: Bool) -> UIImage {
        let n = 128
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                var v: Double
                if blades {
                    // Short upright blades: streaks that tile, plus a little clumping.
                    let a = TreeTextures.valueNoise(Double(i) / 2, Double(j) / 9, 64, 14, seed)
                    let b = TreeTextures.valueNoise(Double(i) / 8, Double(j) / 8, 16, 16, seed + 1)
                    v = 0.62 * a + 0.38 * b
                } else {
                    let a = TreeTextures.hash3(Double(i), Double(j), seed)
                    let b = TreeTextures.valueNoise(Double(i) / 6, Double(j) / 6, 21, 21, seed + 2)
                    v = 0.55 * a + 0.45 * b
                }
                let g = UInt8(max(0, min(255, v * 255)))
                let k = (j * n + i) * 4
                px[k] = g; px[k + 1] = g; px[k + 2] = g
            }
        }
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                         shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }

    /// Adds the detail to a ground material whose picture covers `width` x `height` meters. Sandy pixels (yellow,
    /// pale) get grains, the rest blades; it fades out with distance so far ground never shimmers.
    static func apply(to m: SCNMaterial, width: Double, height: Double, originX: Double = 0, originY: Double = 0) {
        let grassP = SCNMaterialProperty(contents: grass)
        grassP.wrapS = .repeat; grassP.wrapT = .repeat; grassP.mipFilter = .linear
        let sandP = SCNMaterialProperty(contents: sand)
        sandP.wrapS = .repeat; sandP.wrapT = .repeat; sandP.mipFilter = .linear
        let patchP = SCNMaterialProperty(contents: patches)
        patchP.wrapS = .repeat; patchP.wrapT = .repeat; patchP.mipFilter = .linear
        // Blades and grains stay crisp at low angles instead of blurring to a smear.
        grassP.maxAnisotropy = 8; sandP.maxAnisotropy = 8
        m.setValue(patchP, forKey: "patchTex")
        m.setValue(grassP, forKey: "grassTex")
        m.setValue(sandP, forKey: "sandTex")
        m.setValue(NSNumber(value: Float(width)), forKey: "groundW")
        m.setValue(NSNumber(value: Float(height)), forKey: "groundH")
        // Where this strip starts within the hole, so the grass pattern runs on across strip seams.
        m.setValue(NSNumber(value: Float(originX)), forKey: "groundX0")
        m.setValue(NSNumber(value: Float(originY)), forKey: "groundY0")
        m.shaderModifiers = [.surface: """
        #pragma arguments
        texture2d grassTex;
        texture2d sandTex;
        texture2d patchTex;
        float groundW;
        float groundH;
        float groundX0;
        float groundY0;
        #pragma body
        constexpr sampler rs(filter::linear, mip_filter::linear, address::repeat);
        float2 meters = _surface.diffuseTexcoord * float2(groundW, groundH) + float2(groundX0, groundY0);
        float3 c = _surface.diffuse.rgb;
        float sandy = smoothstep(0.02, 0.10, c.r - c.g * 0.92) * smoothstep(0.25, 0.45, c.r);
        float g1 = grassTex.sample(rs, meters / 1.6).r;
        float g2 = grassTex.sample(rs, meters / 5.3 + 0.37).r;
        float s1 = sandTex.sample(rs, meters / 0.9).r;
        float grassD = 0.80 + 0.26 * g1 + 0.12 * (g2 - 0.5);
        float sandD = 0.90 + 0.18 * s1;
        // Blades only on green turf (not roads, paths or water), grains only on sand.
        float grassy = smoothstep(0.01, 0.06, c.g - c.r) * (1.0 - smoothstep(0.0, 0.03, c.b - c.g * 0.95));
        float d = mix(mix(1.0, grassD, grassy), sandD, sandy);
        float far = smoothstep(60.0, 220.0, length(_surface.position));
        _surface.diffuse.rgb = c * mix(d, 1.0, far);
        // Turf patches a few metres across (lighter and a touch yellow, or darker and bluer), still there from the
        // usual camera height where the blades have faded, so the rough isn't one flat colour.
        float p = patchTex.sample(rs, meters / 60.0).r * 0.65 + patchTex.sample(rs, meters / 23.0 + 0.29).r * 0.35;
        float3 tint = mix(float3(0.90, 0.94, 0.93), float3(1.08, 1.06, 0.93), smoothstep(0.25, 0.75, p));
        float patchFar = smoothstep(500.0, 1200.0, length(_surface.position));
        _surface.diffuse.rgb *= mix(float3(1.0), tint, grassy * (1.0 - patchFar));
        // Open water in the photo (dark, as blue as it is green): reflect the sky, more at grazing angles.
        float lum = dot(c, float3(0.3, 0.59, 0.11));
        float wet = smoothstep(-0.02, 0.03, c.b - c.g * 0.85) * (1.0 - smoothstep(0.10, 0.22, lum)) * (1.0 - sandy);
        float facing = saturate(dot(normalize(_surface.normal), normalize(_surface.view)));
        float fres = 0.08 + 0.92 * pow(1.0 - facing, 4.0);
        _surface.diffuse.rgb *= 1.0 - 0.4 * wet;
        _surface.emission.rgb += wet * fres * float3(0.42, 0.56, 0.70);
        """]
    }
}
