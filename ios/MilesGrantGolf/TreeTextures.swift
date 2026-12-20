import UIKit
import SceneKit
import simd

/// The website's tree textures (src/components/trees.js), drawn in code on the phone: palm fronds (three leaflet
/// patterns), fan leaves, palm bark, broadleaf bark and five kinds of leaf spray. Made once, about 4 MB in all.
/// Under the see-through parts each picture carries the average leaf colour, so distant (mipmapped) leaves never get
/// a dark fringe.
enum TreeTextures {
    // MARK: Helpers

    /// The website's little random generator (an LCG), so the drawings match.
    struct LCG {
        var s: UInt32
        init(_ seed: UInt32) { s = seed == 0 ? 1 : seed }
        mutating func next() -> CGFloat { s = s &* 1_664_525 &+ 1_013_904_223; return CGFloat(s) / 4_294_967_296 }
    }

    static func hash3(_ x: Double, _ y: Double, _ z: Double) -> Double {
        let h = sin(x * 127.1 + y * 311.7 + z * 74.7) * 43758.5453
        return h - h.rounded(.down)
    }

    static func gray(_ g: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: g / 255, green: g / 255, blue: g / 255, alpha: a) }

    static func hex(_ s: String) -> CGColor {
        let v = UInt32(s.dropFirst(), radix: 16) ?? 0
        return CGColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    /// Draws with the canvas's axes (y down), then stores straight (not premultiplied) alpha with the average colour
    /// under the clear parts.
    static func paint(_ w: Int, _ h: Int, _ draw: (CGContext, CGFloat, CGFloat) -> Void) -> UIImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return UIImage() }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        draw(ctx, CGFloat(w), CGFloat(h))
        guard let raw = ctx.data else { return UIImage() }
        let src = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var r = 0, g = 0, b = 0, n = 0
        for i in stride(from: 0, to: w * h * 4, by: 4) where src[i + 3] > 200 {
            r += Int(src[i]) * 255 / Int(src[i + 3]); g += Int(src[i + 1]) * 255 / Int(src[i + 3]); b += Int(src[i + 2]) * 255 / Int(src[i + 3]); n += 1
        }
        if n > 0 { r /= n; g /= n; b /= n }
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let a = Int(src[i + 3])
            if a < 24 {
                out[i] = UInt8(r); out[i + 1] = UInt8(g); out[i + 2] = UInt8(b); out[i + 3] = 0
            } else {
                out[i] = UInt8(min(255, Int(src[i]) * 255 / a)); out[i + 1] = UInt8(min(255, Int(src[i + 1]) * 255 / a))
                out[i + 2] = UInt8(min(255, Int(src[i + 2]) * 255 / a)); out[i + 3] = UInt8(a)
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData),
              let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil,
                                shouldInterpolate: true, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: img)
    }

    /// Texture position of the small solid square every picture carries in its bottom-left corner (fruit, stalks).
    static func solidUV(_ w: Int, _ h: Int, px: Int = 12) -> SIMD2<Float> { SIMD2(Float(px) / Float(w), 1 - Float(px) / Float(h)) }

    // MARK: Palm fronds

    enum FrondKind: String, CaseIterable { case regular, fine, stiff }

    struct FrondSpec { var seed: UInt32; var n: Int; var a0, a1, wid, jit, solid: CGFloat; var reach: (CGFloat) -> CGFloat }

    static func frondSpec(_ k: FrondKind) -> FrondSpec {
        func smooth(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        switch k {
        case .regular: return FrondSpec(seed: 11, n: 62, a0: 64, a1: 26, wid: 6.6, jit: 0.1, solid: 0.78) { t in pow(sin(.pi * (0.13 + 0.85 * t)), 0.55) }
        case .fine: return FrondSpec(seed: 23, n: 92, a0: 58, a1: 22, wid: 4.2, jit: 0.3, solid: 0.6) { t in
            0.72 + 0.28 * pow(max(0, sin(.pi * (0.1 + 0.88 * t))), 0.5) * (0.75 + 0.25 * sin(t * 40)) }
        case .stiff: return FrondSpec(seed: 37, n: 74, a0: 52, a1: 30, wid: 5.0, jit: 0.06, solid: 0.72) { t in
            (t < 0.16 ? 0.25 + 2.2 * t : 0.62) * (1 - 0.5 * smooth(0.75, 1, t)) + 0.2 }
        }
    }

    nonisolated(unsafe) static let fronds: [FrondKind: UIImage] = Dictionary(uniqueKeysWithValues: FrondKind.allCases.map { ($0, frond($0)) })

    /// One frond, base at the bottom: a stalk with leaflets down each side, in greys (the crown's colour tints it).
    static func frond(_ kind: FrondKind) -> UIImage {
        let P = frondSpec(kind)
        return paint(128, 512) { x, W, H in
            var r = LCG(P.seed)
            let cx = W / 2
            struct Leaf { var sd: CGFloat; var y0, dx, dy, w, g: CGFloat }
            var lf: [Leaf] = []
            for i in 0..<P.n {
                for sd in [-1.0, 1.0] as [CGFloat] {
                    let t = (CGFloat(i) + r.next() * 0.8) / CGFloat(P.n)
                    let y0 = H * (1 - (0.045 + 0.94 * t))
                    let ang = (P.a0 + (P.a1 - P.a0) * t) * .pi / 180 + (r.next() - 0.5) * P.jit
                    let hx = (W / 2 - 1.5) * min(1, max(0.08, P.reach(t))) * (0.86 + 0.14 * r.next())
                    lf.append(Leaf(sd: sd, y0: y0, dx: sd * hx, dy: -hx / tan(ang), w: P.wid * 0.5 * (0.8 + 0.4 * r.next()),
                                   g: (165 + 90 * r.next()).rounded()))
                }
            }
            // The solid inner blade (leaflets overlap there) in the gap tone, so a thin frond still reads as a frond.
            for sd in [-1.0, 1.0] as [CGFloat] {
                x.setFillColor(gray(128))
                x.beginPath(); x.move(to: CGPoint(x: cx, y: H))
                for l in lf where l.sd == sd { x.addLine(to: CGPoint(x: cx + l.dx * P.solid, y: l.y0 + l.dy * P.solid)) }
                x.addLine(to: CGPoint(x: cx, y: H * 0.015)); x.closePath(); x.fillPath()
            }
            for l in lf {
                let L = hypot(l.dx, l.dy), px = -l.dy / L, py = l.dx / L
                x.setFillColor(gray(l.g))
                x.beginPath()
                x.move(to: CGPoint(x: cx, y: l.y0))
                x.addQuadCurve(to: CGPoint(x: cx + l.dx, y: l.y0 + l.dy), control: CGPoint(x: cx + l.dx * 0.42 + px * l.w, y: l.y0 + l.dy * 0.42 + py * l.w))
                x.addQuadCurve(to: CGPoint(x: cx, y: l.y0), control: CGPoint(x: cx + l.dx * 0.42 - px * l.w, y: l.y0 + l.dy * 0.42 - py * l.w))
                x.fillPath()
                x.setStrokeColor(gray(255, 0.22)); x.setLineWidth(0.5)
                x.beginPath(); x.move(to: CGPoint(x: cx, y: l.y0)); x.addLine(to: CGPoint(x: cx + l.dx, y: l.y0 + l.dy)); x.strokePath()
            }
            x.setFillColor(CGColor(red: 214 / 255, green: 208 / 255, blue: 176 / 255, alpha: 1))   // the stalk, thick at the base
            x.beginPath(); x.move(to: CGPoint(x: cx - 2.4, y: H)); x.addLine(to: CGPoint(x: cx + 2.4, y: H))
            x.addLine(to: CGPoint(x: cx + 0.5, y: H * 0.02)); x.addLine(to: CGPoint(x: cx - 0.5, y: H * 0.02)); x.fillPath()
            x.setFillColor(gray(215)); x.fill(CGRect(x: 0, y: H - 12, width: 12, height: 12))
        }
    }

    // MARK: Fan leaves

    /// A fan leaf (cabbage, Mexican fan, Bismarck): pleated, its outer half split into pointed segments.
    nonisolated(unsafe) static let fan: UIImage = paint(256, 256) { x, S, _ in
        var r = LCG(77)
        let hx = S / 2, hy = S * 0.8, R = S * 0.74, n = 46, span: CGFloat = 2.3
        var segs: [(th: CGFloat, k: CGFloat, g: CGFloat)] = []
        for i in 0..<n { segs.append((-span + 2 * span * (CGFloat(i) + 0.5) / CGFloat(n) + (r.next() - 0.5) * 0.03, 0.88 + 0.2 * r.next(), (140 + 105 * r.next()).rounded())) }
        for s in segs {
            let L = R * (0.8 + 0.2 * cos(s.th * 0.75)) * s.k, dx = sin(s.th), dy = -cos(s.th), w = R * 0.062
            x.setFillColor(gray(s.g))
            x.beginPath(); x.move(to: CGPoint(x: hx, y: hy))
            x.addQuadCurve(to: CGPoint(x: hx + dx * L, y: hy + dy * L), control: CGPoint(x: hx + dx * L * 0.5 - dy * w, y: hy + dy * L * 0.5 + dx * w))
            x.addQuadCurve(to: CGPoint(x: hx, y: hy), control: CGPoint(x: hx + dx * L * 0.5 + dy * w, y: hy + dy * L * 0.5 - dx * w))
            x.fillPath()
        }
        x.setFillColor(gray(196))   // the joined inner half
        x.beginPath(); x.move(to: CGPoint(x: hx, y: hy))
        x.addArc(center: CGPoint(x: hx, y: hy), radius: R * 0.47, startAngle: -.pi / 2 - span, endAngle: -.pi / 2 + span, clockwise: false)
        x.closePath(); x.fillPath()
        x.setLineWidth(0.7)
        for s in segs {   // pleats
            x.setStrokeColor(s.g > 190 ? gray(255, 0.3) : gray(0, 0.2))
            x.beginPath(); x.move(to: CGPoint(x: hx, y: hy)); x.addLine(to: CGPoint(x: hx + sin(s.th) * R * 0.5, y: hy - cos(s.th) * R * 0.5)); x.strokePath()
        }
        x.setFillColor(CGColor(red: 205 / 255, green: 200 / 255, blue: 170 / 255, alpha: 1)); x.fill(CGRect(x: hx - 2, y: hy - 1, width: 4, height: S - hy + 1))
        x.setFillColor(gray(215)); x.fill(CGRect(x: 0, y: S - 12, width: 12, height: 12))
    }

    // MARK: Bark

    /// Value noise that tiles every (px, py) cells.
    static func valueNoise(_ u: Double, _ v: Double, _ px: Int, _ py: Int, _ sd: Double) -> Double {
        let xi = Int(u.rounded(.down)), yi = Int(v.rounded(.down)), fx = u - Double(xi), fy = v - Double(yi)
        func h(_ a: Int, _ b: Int) -> Double { hash3(Double(((a % px) + px) % px), Double(((b % py) + py) % py), sd) }
        func sm(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let ux = sm(fx), uy = sm(fy)
        return (h(xi, yi) * (1 - ux) + h(xi + 1, yi) * ux) * (1 - uy) + (h(xi, yi + 1) * (1 - ux) + h(xi + 1, yi + 1) * ux) * uy
    }

    /// Palm bark: vertical fissures and growth rings in light grey, tinted per kind. Tiles both ways.
    nonisolated(unsafe) static let palmBark: UIImage = barkImage(width: 64, height: 512, rings: 38, warm: false)
    /// Broadleaf bark: deeper ridges, no rings.
    nonisolated(unsafe) static let bark: UIImage = barkImage(width: 64, height: 256, rings: 0, warm: true)

    static func barkImage(width W: Int, height H: Int, rings: Int, warm: Bool) -> UIImage {
        let v = barkRelief(width: W, height: H, rings: rings, warm: warm)
        var px = [UInt8](repeating: 255, count: W * H * 4)
        for j in 0..<H {
            for i in 0..<W {
                let k = (j * W + i) * 4, s = v[j * W + i] + (hash3(Double(i), Double(j), 47) - 0.5) * 16
                px[k] = UInt8(max(0, min(255, 196 + s))); px[k + 1] = UInt8(max(0, min(255, 190 + s * 0.97)))
                px[k + 2] = UInt8(max(0, min(255, 180 + s * 0.92)))
            }
        }
        return rgbImage(px, W, H)
    }

    /// The bark's ridges, fissures and rings as a height field (the same numbers that shade its colour, without the
    /// pixel grain), so the colour and the relief line up. Tiles both ways.
    static func barkRelief(width W: Int, height H: Int, rings: Int, warm: Bool) -> [Double] {
        var out = [Double](repeating: 0, count: W * H)
        for j in 0..<H {
            for i in 0..<W {
                let ridge = valueNoise(Double(i) / Double(W) * 16, Double(j) / Double(H) * 4, 16, 4, 41) * 0.6
                    + valueNoise(Double(i) / Double(W) * 32, Double(j) / Double(H) * 12, 32, 12, 43) * 0.4
                let fis: Double = abs(ridge - 0.5) < (warm ? 0.08 : 0.05) ? -1 : 0
                let band = rings > 0 ? sin(Double(j) / Double(H) * .pi * 2 * Double(rings) + ridge * 5) * 0.5 : 0
                out[j * W + i] = (ridge - 0.5) * (warm ? 70 : 46) + band * 16 + fis * 40
            }
        }
        return out
    }

    /// Tangent-space normal map from the bark's relief, so trunks catch the sun on their ridges and go dark in the
    /// fissures instead of looking painted on (graphics loop item 5). `depth` scales how deep the relief reads.
    static func barkNormalImage(width W: Int, height H: Int, rings: Int, warm: Bool, depth: Double) -> UIImage {
        let h = barkRelief(width: W, height: H, rings: rings, warm: warm)
        func at(_ i: Int, _ j: Int) -> Double { h[((j + H) % H) * W + (i + W) % W] }
        var px = [UInt8](repeating: 255, count: W * H * 4)
        for j in 0..<H {
            for i in 0..<W {
                // Height units are colour steps (about +-60); depth turns a step across one pixel into a slope.
                let dx = (at(i + 1, j) - at(i - 1, j)) * 0.5 * depth, dy = (at(i, j + 1) - at(i, j - 1)) * 0.5 * depth
                let n = simd_normalize(SIMD3<Double>(-dx, dy, 1))   // image rows run down, texture v runs up
                let k = (j * W + i) * 4
                px[k] = UInt8((n.x * 0.5 + 0.5) * 255); px[k + 1] = UInt8((n.y * 0.5 + 0.5) * 255); px[k + 2] = UInt8((n.z * 0.5 + 0.5) * 255)
            }
        }
        return rgbImage(px, W, H)
    }

    nonisolated(unsafe) static let palmBarkNormal: UIImage = barkNormalImage(width: 64, height: 512, rings: 38, warm: false, depth: 0.035)
    nonisolated(unsafe) static let barkNormal: UIImage = barkNormalImage(width: 64, height: 256, rings: 0, warm: true, depth: 0.03)

    static func rgbImage(_ px: [UInt8], _ W: Int, _ H: Int) -> UIImage {
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let img = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                          shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: img)
    }

    // MARK: Leaf sprays

    enum Sprig: String, CaseIterable { case liveoak, ficus, round, fine, pine }

    struct SprigSpec { var seed: UInt32; var n: Int; var len: ClosedRange<CGFloat>; var asp: CGFloat; var cols: [String]; var twig: String
        var gloss: CGFloat = 0; var vein: CGColor? = nil; var pinnate = 0; var needles = 0; var back: String? = nil }

    static func sprigSpec(_ k: Sprig) -> SprigSpec {
        switch k {
        case .liveoak: SprigSpec(seed: 5, n: 280, len: 0.085...0.125, asp: 0.4, cols: ["#3a7a2a", "#479034", "#2e6626", "#589c3c", "#68a846"], twig: "#5a4a36", gloss: 0.1)
        case .ficus: SprigSpec(seed: 9, n: 96, len: 0.15...0.2, asp: 0.5, cols: ["#267028", "#318332", "#1f5c24", "#409636", "#2a7a2c"], twig: "#6a5a48", gloss: 0.35)
        case .round: SprigSpec(seed: 13, n: 46, len: 0.2...0.27, asp: 0.92, cols: ["#4f8a3a", "#5c9a45", "#6ea34f", "#7f9c44", "#447c36"], twig: "#70583e",
                               gloss: 0.2, vein: CGColor(red: 190 / 255, green: 90 / 255, blue: 70 / 255, alpha: 0.5))
        case .fine: SprigSpec(seed: 17, n: 30, len: 0.3...0.4, asp: 0.3, cols: ["#5e9a3c", "#6cab45", "#52893a", "#78b450"], twig: "#5f5038", pinnate: 13)
        case .pine: SprigSpec(seed: 21, n: 46, len: 0.2...0.27, asp: 0, cols: ["#35683a", "#427840", "#2c5a36", "#528648"], twig: "#5b4632", needles: 44, back: "#274a2c")
        }
    }

    nonisolated(unsafe) static let sprigs: [Sprig: UIImage] = Dictionary(uniqueKeysWithValues: Sprig.allCases.map { ($0, sprig($0, size: 256)) })

    /// A spray of leaves on a twig: the card a broadleaf crown is built from. Solid dark middle, leafy edge.
    static func sprig(_ kind: Sprig, size: Int) -> UIImage {
        let P = sprigSpec(kind)
        return paint(size, size) { x, S, _ in
            var r = LCG(P.seed)
            let bx = S * 0.5, by = S * 0.97, cx = S * 0.5, cy = S * 0.46, rx = S * 0.45, ry = S * 0.46
            func leaf(_ px: CGFloat, _ py: CGFloat, _ ang: CGFloat, _ len: CGFloat, _ col: CGColor) {
                let dx = cos(ang), dy = sin(ang), tx = px + dx * len, ty = py + dy * len, w = len * P.asp / 2
                let mx = px + dx * len * 0.45, my = py + dy * len * 0.45, nx = -dy, ny = dx
                for (o, style) in [(CGPoint(x: 1, y: 1.5), CGColor(red: 8 / 255, green: 22 / 255, blue: 6 / 255, alpha: 0.45)), (CGPoint.zero, col)] {
                    x.setFillColor(style)
                    x.beginPath(); x.move(to: CGPoint(x: px + o.x, y: py + o.y))
                    x.addQuadCurve(to: CGPoint(x: tx + o.x, y: ty + o.y), control: CGPoint(x: mx + nx * w * 1.9 + o.x, y: my + ny * w * 1.9 + o.y))
                    x.addQuadCurve(to: CGPoint(x: px + o.x, y: py + o.y), control: CGPoint(x: mx - nx * w * 1.9 + o.x, y: my - ny * w * 1.9 + o.y))
                    x.fillPath()
                }
                x.setFillColor(gray(255, 0.09))   // one half of the blade catches the light
                x.beginPath(); x.move(to: CGPoint(x: px, y: py))
                x.addQuadCurve(to: CGPoint(x: tx, y: ty), control: CGPoint(x: mx + nx * w * 1.9, y: my + ny * w * 1.9)); x.closePath(); x.fillPath()
                x.setStrokeColor(P.vein ?? CGColor(red: 225 / 255, green: 240 / 255, blue: 190 / 255, alpha: 0.3)); x.setLineWidth(max(0.6, S / 512))
                x.beginPath(); x.move(to: CGPoint(x: px, y: py)); x.addLine(to: CGPoint(x: tx, y: ty)); x.strokePath()
                if r.next() < P.gloss {
                    x.setStrokeColor(gray(255, 0.28)); x.setLineWidth(max(0.8, w * 0.35))
                    x.beginPath(); x.move(to: CGPoint(x: px + dx * len * 0.3 + nx * w * 0.5, y: py + dy * len * 0.3 + ny * w * 0.5))
                    x.addLine(to: CGPoint(x: px + dx * len * 0.7 + nx * w * 0.4, y: py + dy * len * 0.7 + ny * w * 0.4)); x.strokePath()
                }
            }
            func pick() -> CGColor { hex(P.cols[min(P.cols.count - 1, Int(r.next() * CGFloat(P.cols.count)))]) }
            func spot() -> CGPoint {
                while true { let u = r.next() * 2 - 1, v = r.next() * 2 - 1; if u * u + v * v <= 1 { return CGPoint(x: cx + u * rx, y: cy + v * ry) } }
            }
            // The solid middle in the tone seen between leaves: crowns of these cards read as a closed mass.
            if let back = P.back { x.setFillColor(hex(back)) } else {
                let c = hex(P.cols[2]).components ?? [0.2, 0.4, 0.2, 1]
                x.setFillColor(CGColor(red: c[0] * 0.62, green: c[1] * 0.62, blue: c[2] * 0.62, alpha: 1))
            }
            for _ in 0..<46 {
                let u = r.next() * 2 - 1, v = r.next() * 2 - 1
                if u * u + v * v > 0.62 { continue }
                let rad = S * (0.06 + 0.05 * r.next())
                x.fillEllipse(in: CGRect(x: cx + u * rx - rad, y: cy + v * ry - rad, width: rad * 2, height: rad * 2))
            }
            x.setStrokeColor(hex(P.twig)); x.setLineCap(.round)
            for _ in 0..<7 {
                let t = spot()
                x.setLineWidth(S * (0.006 + 0.008 * r.next()))
                x.beginPath(); x.move(to: CGPoint(x: bx, y: by))
                x.addQuadCurve(to: t, control: CGPoint(x: bx + (t.x - bx) * 0.3, y: by + (t.y - by) * 0.7)); x.strokePath()
            }
            for _ in 0..<P.n {
                let p = spot()
                let out = atan2(p.y - by, p.x - bx) + (r.next() - 0.5) * 1.5
                let len = S * (P.len.lowerBound + (P.len.upperBound - P.len.lowerBound) * r.next())
                if P.needles > 0 {
                    for _ in 0..<P.needles {
                        let a = out + (r.next() - 0.5) * 2.3, l = len * (0.6 + 0.4 * r.next())
                        x.setStrokeColor(pick()); x.setLineWidth(max(0.9, S / 250))
                        x.beginPath(); x.move(to: p)
                        x.addQuadCurve(to: CGPoint(x: p.x + cos(a) * l, y: p.y + sin(a) * l + l * 0.12),
                                       control: CGPoint(x: p.x + cos(a) * l * 0.5, y: p.y + sin(a) * l * 0.5 + l * 0.05))
                        x.strokePath()
                    }
                } else if P.pinnate > 0 {
                    let dx = cos(out), dy = sin(out), col = pick()
                    x.setStrokeColor(hex(P.twig)); x.setLineWidth(max(0.7, S / 420))
                    x.beginPath(); x.move(to: p); x.addLine(to: CGPoint(x: p.x + dx * len, y: p.y + dy * len)); x.strokePath()
                    for k in 1...P.pinnate {
                        for sd in [-1.0, 1.0] as [CGFloat] {
                            let t = CGFloat(k) / (CGFloat(P.pinnate) + 0.5), l = len * 0.2 * sin(.pi * (0.15 + 0.8 * t))
                            leaf(p.x + dx * len * t, p.y + dy * len * t, out + sd * 1.05, l / P.asp * 0.42, col)
                        }
                    }
                } else {
                    leaf(p.x - cos(out) * len * 0.5, p.y - sin(out) * len * 0.5, out, len, pick())
                }
            }
            let q = (S * 0.047).rounded()
            x.setFillColor(hex(P.cols[0])); x.fill(CGRect(x: 0, y: S - q, width: q, height: q))
        }
    }

    // MARK: Materials

    /// Leaves and fronds: cut out where the picture is clear (no blending, so no sorting), both sides drawn and lit
    /// the same, swaying with the wind (vertex alpha says how freely each point moves; windAmp in meters).
    static func foliage(_ image: UIImage) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        m.isDoubleSided = true
        m.blendMode = .replace
        m.writesToDepthBuffer = true
        m.shaderModifiers = [.geometry: swayShader, .surface: "if (_surface.diffuse.a < 0.45) { discard_fragment(); }\n_surface.diffuse.a = 1.0;"]
        m.setValue(NSNumber(value: Float(0)), forKey: "windAmp")
        m.name = "foliage"
        return m
    }

    /// Bark and other solid tree parts, tinted by vertex colour; crowns' inner masses sway with their leaves.
    static func solid(_ image: UIImage?, normal: UIImage? = nil, sway: Bool) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = image ?? UIColor.white
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.mipFilter = .linear
        if let normal {
            m.normal.contents = normal
            m.normal.wrapS = .repeat
            m.normal.wrapT = .repeat
            m.normal.mipFilter = .linear
        }
        if sway {
            m.shaderModifiers = [.geometry: swayShader]
            m.setValue(NSNumber(value: Float(0)), forKey: "windAmp")
            m.name = "foliage"
        } else {
            m.shaderModifiers = [.geometry: "_geometry.color.a = 1.0;"]
        }
        return m
    }

    static let swayShader = """
    #pragma arguments
    float windAmp;
    #pragma body
    float w = _geometry.color.a;
    _geometry.color.a = 1.0;
    float t = scn_frame.time;
    float ph = _geometry.position.x * 0.23 + _geometry.position.z * 0.19;
    float s = sin(t * 1.6 + ph) * 0.7 + sin(t * 2.9 + ph * 1.9) * 0.3;
    _geometry.position.x += w * windAmp * s;
    _geometry.position.z += w * windAmp * cos(t * 1.25 + ph) * 0.5;
    """
}
