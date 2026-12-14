import UIKit
import MGGKit

/// Paints the ground picture draped over a hole's terrain, in the website's colours and layer order
/// (`HoleMap3D.jsx`): rough, lawns, water, roads, fairway with mowing stripes and a soft edge, collar, fringe,
/// green, tees, paths, pools, tree shadows (the sun is to the south, so they fall north), bunkers with their
/// baked sun-side shade and lit far face, then the yardage arcs. Made fresh for each hole and dropped with it.
struct GroundPainter {
    let frame: LocalFrame
    /// Area covered, in local meters (x east, y north).
    let minX: Double, minY: Double, maxX: Double, maxY: Double
    /// Picture pixels per meter.
    let scale: Double

    var pixelWidth: Int { Int(((maxX - minX) * scale).rounded()) }
    var pixelHeight: Int { Int(((maxY - minY) * scale).rounded()) }

    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
    }

    /// Fill colours, from the website's map style.
    static let fills: [String: UIColor] = [
        "course": hex(0x4d9a45), "lawn": hex(0x56a04a), "water": hex(0x2c5a66), "bridge": hex(0x9a7b55),
        "roadcase": hex(0xa9a79f), "road": hex(0x8a8b8d), "roadline": hex(0xf2c81e),
        "fairway": hex(0x79c552), "stripe": hex(0x86d05e), "collar": hex(0x6fbd4f), "fringe": hex(0x62b348),
        "green": hex(0xa3e672), "tee": hex(0x8bd862), "pool": hex(0x6fcbee), "cartedge": hex(0xa49d8c),
        "cartpath": hex(0xdcd6c8), "bunker": hex(0xe6c598), "bshade": hex(0x5a3d1e, 0.24), "blit": hex(0xfff7e4, 0.3),
    ]
    static let paved: [String: UInt32] = ["rock": 0x8f8d86, "asphalt": 0xa9a8a4, "walk": 0xd3cec2, "grass": 0x58a048,
                                          "deck": 0xdde4e7, "court": 0x5b9b69, "courtblue": 0x3b6ea5, "sand": 0xd8c6a0,
                                          "lane": 0x6a9468, "putt": 0x4f9a45, "chip": 0x5cab4d, "mat": 0x2f7a5c, "mulch": 0xb98d55]
    /// Soft edge lines drawn over a fill: colour, width in meters, opacity.
    static let edges: [String: (UInt32, Double, CGFloat)] = [
        "water": (0x9fc4c4, 0.5, 0.45), "fairway": (0x4f9a45, 1.6, 0.6), "collar": (0x4f9a45, 1.0, 0.5),
        "green": (0x6cba4d, 0.7, 0.8), "bunker": (0xa7835a, 0.35, 0.75),
    ]
    /// Ground outside the course (gardens and verges between the houses).
    static let base = hex(0x5d9a4c)

    func paint(features: [Course3D.Feature], trees: [Course3D.Feature], arcs: [(center: Coordinate, meters: Double)],
               line: (Coordinate, Coordinate), aerial: AerialPhoto? = nil) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: pixelWidth, height: pixelHeight)
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            let g = r.cgContext
            g.setFillColor(Self.base.cgColor)
            g.fill(CGRect(origin: .zero, size: size))
            if let a = aerial {
                // The real photo under everything; the course's traced surfaces cover it inside the course.
                let p0 = pixel(a.northWest), p1 = pixel(a.southEast)
                g.interpolationQuality = .high
                a.image.draw(in: CGRect(x: p0.x, y: p0.y, width: p1.x - p0.x, height: p1.y - p0.y))
            }
            drawSurfaces(g, features: features, trees: trees, size: size)
            drawArcs(g, arcs: arcs, line: line)
        }
    }

    /// Paints the same layers into a picture of `outputSize` pixels, with `transform` taking this painter's pixels
    /// to the output's (used to turn the offline hole drawing tee-to-green).
    func paint(features: [Course3D.Feature], trees: [Course3D.Feature], outputSize: CGSize,
               transform: CGAffineTransform) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { r in
            let g = r.cgContext
            g.setFillColor(Self.base.cgColor)
            g.fill(CGRect(origin: .zero, size: outputSize))
            g.concatenate(transform)
            drawSurfaces(g, features: features, trees: trees, size: CGSize(width: pixelWidth, height: pixelHeight))
            drawRoofs(g, features.filter { $0.kind == "building" })
            drawCrowns(g, trees)
        }
    }

    /// Roofs seen from above, in their measured colour, with a soft shadow to the north (the sun is to the south).
    private func drawRoofs(_ g: CGContext, _ buildings: [Course3D.Feature]) {
        for b in buildings {
            let roof = path(b)
            let off = max(1.5, min(6, (b.height ?? 4) * 0.45)) * scale
            g.saveGState()
            g.translateBy(x: 0, y: -off)
            g.addPath(roof)
            g.setFillColor(Self.hex(0x0f2a12, 0.22).cgColor)
            g.fillPath(using: .evenOdd)
            g.restoreGState()
            let c = HouseShapes.color(hex: b.roofColor)
            g.addPath(roof)
            g.setFillColor(UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1).cgColor)
            g.fillPath(using: .evenOdd)
            g.addPath(roof)
            g.setStrokeColor(UIColor(white: 0, alpha: 0.28).cgColor)
            g.setLineWidth(max(1, 0.3 * scale))
            g.strokePath()
        }
    }

    /// Tree crowns seen from above: oaks as round dark masses lit on the south side, palms as small light stars.
    private func drawCrowns(_ g: CGContext, _ trees: [Course3D.Feature]) {
        let oak = Self.hex(0x2f5a24), oakLit = Self.hex(0x4b7d34, 0.9), palm = Self.hex(0x5c8f3a), palmEdge = Self.hex(0x2d4f1f, 0.8)
        for t in trees {
            guard let p = t.point else { continue }
            let c = pixel(p)
            if t.treeType == "palm" {
                let r = max(1.6, (t.radius ?? 2.5)) * scale
                let star = CGMutablePath()
                for i in 0..<14 {
                    let a = Double(i) / 14 * 2 * .pi
                    let rr = i % 2 == 0 ? r : r * 0.45
                    let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
                    if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                }
                star.closeSubpath()
                g.addPath(star)
                g.setFillColor(palm.cgColor)
                g.fillPath()
                g.addPath(star)
                g.setStrokeColor(palmEdge.cgColor)
                g.setLineWidth(max(1, 0.25 * scale))
                g.strokePath()
            } else {
                let r = max(1.2, t.radius ?? 2.5) * scale
                g.setFillColor(oak.cgColor)
                g.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                let lr = r * 0.62
                g.setFillColor(oakLit.cgColor)
                g.fillEllipse(in: CGRect(x: c.x - lr, y: c.y - lr + r * 0.25, width: 2 * lr, height: 2 * lr))
            }
        }
    }

    private func drawSurfaces(_ g: CGContext, features: [Course3D.Feature], trees: [Course3D.Feature], size: CGSize) {
        g.setLineJoin(.round)
        g.setLineCap(.round)
        for kind in Course3D.groundKinds {
            if kind == "bunker" { drawTreeShadows(g, trees) }   // the website draws tree shadows just under the sand
            for f in features where f.kind == kind {
                let path = self.path(f)
                let fill: UIColor
                if kind == "paved" { fill = Self.hex(Self.paved[f.style ?? ""] ?? 0xbdb9ae) } else { fill = Self.fills[kind] ?? .gray }
                g.addPath(path)
                g.setFillColor(fill.cgColor)
                g.fillPath(using: .evenOdd)
                if kind == "bunker" { drawSand(g, path: path, feature: f) }
                if kind == "green" { drawGreenStripes(g, path: path) }
                if kind == "tee" { drawTeeEdge(g, path: path) }
                if let (c, w, a) = Self.edges[kind] {
                    g.saveGState()
                    g.addPath(path)
                    g.setStrokeColor(Self.hex(c, a * 0.5).cgColor)
                    g.setLineWidth(w * 2 * scale)
                    g.strokePath()
                    g.addPath(path)
                    g.setStrokeColor(Self.hex(c, a).cgColor)
                    g.setLineWidth(w * scale)
                    g.strokePath()
                    g.restoreGState()
                }
            }
        }
        drawGrain(g, size: size)
    }

    /// A tee box reads as a flat, mown pad standing a little proud of the rough: a crisp darker rim just inside its
    /// edge (the cut face) and a thin soft shadow just outside, so it never looks like a blurred blob.
    private func drawTeeEdge(_ g: CGContext, path: CGPath) {
        g.saveGState()
        g.addRect(path.boundingBoxOfPath.insetBy(dx: -4 * scale, dy: -4 * scale))
        g.addPath(path)
        g.clip(using: .evenOdd)                      // outside the pad only
        g.addPath(path)
        g.setStrokeColor(Self.hex(0x2f5d2a, 0.22).cgColor)
        g.setLineWidth(0.7 * scale)
        g.strokePath()
        g.restoreGState()
        g.saveGState()
        g.addPath(path)
        g.clip()                                     // inside the pad only
        g.addPath(path)
        g.setStrokeColor(Self.hex(0x5f9f45, 0.9).cgColor)
        g.setLineWidth(0.36 * scale)
        g.strokePath()
        g.restoreGState()
    }

    /// Inside a bunker: rake lines (gentle parallel curves about 40 cm apart, each bunker raked its own way), a
    /// darker, damp band just inside the turf lip, and fine grain. Only drawn when the picture is sharp enough
    /// (3 px a meter or more) to show them.
    private func drawSand(_ g: CGContext, path: CGPath, feature f: Course3D.Feature) {
        guard scale >= 3 else { return }
        let box = path.boundingBoxOfPath
        guard box.width > 2, box.height > 2 else { return }
        g.saveGState()
        g.addPath(path)
        g.clip(using: .evenOdd)
        // Lip: the sand drops away under the grass edge, so the outer 0.5 m is shaded.
        g.addPath(path)
        g.setStrokeColor(Self.hex(0x8a6a44, 0.30).cgColor)
        g.setLineWidth(1.0 * scale)
        g.strokePath()
        g.addPath(path)
        g.setStrokeColor(Self.hex(0x8a6a44, 0.22).cgColor)
        g.setLineWidth(0.45 * scale)
        g.strokePath()
        // Rake lines, turned by a stable per-bunker angle.
        let seed = abs(Int((box.midX * 7 + box.midY * 13).rounded()))
        let angle = Double(seed % 180) * .pi / 180
        let c = CGPoint(x: box.midX, y: box.midY)
        let reach = hypot(box.width, box.height) / 2 + 2
        let gap = 0.42 * scale, wave = 0.35 * scale, waveLen = 9.0 * scale
        let ux = cos(angle), uy = sin(angle)          // along the lines
        let vx = -uy, vy = ux                          // across them
        g.setLineCap(.round)
        var k = -reach
        var i = 0
        while k <= reach {
            let line = CGMutablePath()
            var t = -reach
            var first = true
            while t <= reach {
                let off = k + wave * sin(t / waveLen * 2 * .pi + Double(i) * 0.15)
                let p = CGPoint(x: c.x + ux * t + vx * off, y: c.y + uy * t + vy * off)
                if first { line.move(to: p); first = false } else { line.addLine(to: p) }
                t += max(2, scale)
            }
            g.addPath(line)
            g.setStrokeColor((i % 2 == 0 ? Self.hex(0xb08a5c, 0.22) : Self.hex(0xfff6e0, 0.20)).cgColor)
            g.setLineWidth(max(1, 0.09 * scale))
            g.strokePath()
            k += gap / 2
            i += 1
        }
        g.restoreGState()
    }

    /// Greens are mowed in straight passes about 0.9 m wide, alternate passes leaning light and dark. Faint, and
    /// only when the picture is sharp enough to show them.
    private func drawGreenStripes(_ g: CGContext, path: CGPath) {
        guard scale >= 3 else { return }
        let box = path.boundingBoxOfPath
        g.saveGState()
        g.addPath(path)
        g.clip(using: .evenOdd)
        let seed = abs(Int((box.midX * 3 + box.midY * 5).rounded()))
        let angle = Double(seed % 90 + 45) * .pi / 180
        let c = CGPoint(x: box.midX, y: box.midY)
        let reach = hypot(box.width, box.height) / 2 + 2
        let w = 0.9 * scale
        let ux = cos(angle), uy = sin(angle), vx = -uy, vy = ux
        g.setFillColor(Self.hex(0xffffff, 0.06).cgColor)
        var k = -reach
        var i = 0
        while k <= reach {
            if i % 2 == 0 {
                let p = CGMutablePath()
                let a = CGPoint(x: c.x + vx * k - ux * reach, y: c.y + vy * k - uy * reach)
                let b = CGPoint(x: c.x + vx * k + ux * reach, y: c.y + vy * k + uy * reach)
                p.move(to: a); p.addLine(to: b)
                p.addLine(to: CGPoint(x: b.x + vx * w, y: b.y + vy * w))
                p.addLine(to: CGPoint(x: a.x + vx * w, y: a.y + vy * w))
                p.closeSubpath()
                g.addPath(p)
                g.fillPath()
            }
            k += w; i += 1
        }
        g.restoreGState()
    }

    func pixel(_ c: Coordinate) -> CGPoint {
        let m = frame.meters(c)
        return CGPoint(x: (m.x - minX) * scale, y: (maxY - m.y) * scale)
    }

    private func path(_ f: Course3D.Feature) -> CGPath {
        let p = CGMutablePath()
        for poly in f.polygons {
            for ring in poly where ring.count >= 3 {
                p.addLines(between: ring.map(pixel))
                p.closeSubpath()
            }
        }
        return p
    }

    /// Soft round shadows north of each tree; length grows with the tree's height.
    private func drawTreeShadows(_ g: CGContext, _ trees: [Course3D.Feature]) {
        g.saveGState()
        g.setFillColor(Self.hex(0x0f2a12, 0.24).cgColor)
        for t in trees {
            guard let p = t.point else { continue }
            let h = t.height ?? 6, r = max(0.8, t.radius ?? 2) * (t.treeType == "palm" ? 0.8 : 1)
            let c = pixel(p)
            let off = h * 0.45 * scale
            let rect = CGRect(x: c.x - r * scale, y: c.y - off - r * 1.1 * scale, width: 2 * r * scale, height: 2.2 * r * scale)
            g.fillEllipse(in: rect)
        }
        g.restoreGState()
    }

    /// Fine colour variation over everything (mower passes, patchy grass), from a small shared noise tile.
    private func drawGrain(_ g: CGContext, size: CGSize) {
        guard let tile = Self.grainTile else { return }
        g.saveGState()
        g.setBlendMode(.overlay)
        g.setAlpha(0.32)
        let step = CGFloat(tile.width) * 0.75
        var y: CGFloat = 0
        while y < size.height {
            var x: CGFloat = 0
            while x < size.width {
                g.draw(tile, in: CGRect(x: x, y: y, width: step, height: step))
                x += step
            }
            y += step
        }
        g.restoreGState()
    }

    /// Dashed arcs at round yardages from the green, across the hole only (like the website's arcs).
    private func drawArcs(_ g: CGContext, arcs: [(center: Coordinate, meters: Double)], line: (Coordinate, Coordinate)) {
        let a = frame.meters(line.0), b = frame.meters(line.1)
        let back = atan2(-(a.y - b.y), a.x - b.x)   // pixel space y runs down
        g.saveGState()
        g.setStrokeColor(Self.hex(0xfff6d8, 0.7).cgColor)
        g.setLineWidth(0.45 * scale)
        g.setLineDash(phase: 0, lengths: [1.2 * scale, 2.4 * scale])
        for arc in arcs {
            let c = pixel(arc.center)
            let r = arc.meters * scale
            let half = min(0.5, 32 / arc.meters)   // about 32 m each side of the line
            g.addArc(center: c, radius: r, startAngle: back - half, endAngle: back + half, clockwise: false)
            g.strokePath()
        }
        g.restoreGState()
    }

    /// 128 x 128 grey value-noise tile (two octaves), made once.
    static let grainTile: CGImage? = {
        let n = 128
        func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
            var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ s &* 1_442_695_041)
            h = (h ^ (h >> 13)) &* 1_274_126_177
            return Double(h & 0xffff) / 65535
        }
        func noise(_ x: Double, _ y: Double, cells: Int, seed: Int) -> Double {
            let fx = x * Double(cells), fy = y * Double(cells)
            let x0 = Int(fx), y0 = Int(fy), tx = fx - Double(x0), ty = fy - Double(y0)
            let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
            func v(_ i: Int, _ j: Int) -> Double { hash((x0 + i) % cells, (y0 + j) % cells, seed) }
            return (v(0, 0) * (1 - sx) + v(1, 0) * sx) * (1 - sy) + (v(0, 1) * (1 - sx) + v(1, 1) * sx) * sy
        }
        var px = [UInt8](repeating: 0, count: n * n)
        for j in 0..<n {
            for i in 0..<n {
                let x = Double(i) / Double(n), y = Double(j) / Double(n)
                let v = 0.55 * noise(x, y, cells: 8, seed: 1) + 0.3 * noise(x, y, cells: 32, seed: 2) + 0.15 * hash(i, j, 3)
                px[j * n + i] = UInt8(max(0, min(255, 128 + (v - 0.5) * 150)))
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()
}
