import SwiftUI
import MGGKit

/// Approximate green slope (owner, 2026-12-12) from the bundled 2018-19 LiDAR ground (1 m cells, about 10 cm
/// vertical accuracy): slope % as colour over the traced green, with arrows pointing downhill. Heights are smoothed
/// over about 2.5 m first, so single noisy cells don't show as bumps. Labelled "Approximate" because it is.
struct SlopeMap: Sendable {
    struct Cell: Sendable { var x, y: Double; var percent: Double; var down: Double }   // metres east/north of centre; down = radians
    var cells: [Cell]
    var arrows: [Cell]
    var outline: [CGPoint]          // metres east/north of centre
    var radius: Double              // half the widest extent, metres
    var maxPercent: Double
    /// Where (0, 0) is: the middle of the traced outline.
    var center = Coordinate(lat: 0, lng: 0)

    static func compute(green: GreenArea, terrain: TerrainGrid) -> SlopeMap? {
        var c = green.center
        // Centre on the traced outline itself, so the green fills the card.
        if green.outline.count >= 3 {
            let lats = green.outline.map(\.lat), lngs = green.outline.map(\.lng)
            c = Coordinate(lat: (lats.min()! + lats.max()!) / 2, lng: (lngs.min()! + lngs.max()!) / 2)
        }
        let mLat = 111_320.0, mLng = 111_320.0 * cos(c.lat * .pi / 180)
        func local(_ p: Coordinate) -> CGPoint { CGPoint(x: (p.lng - c.lng) * mLng, y: (p.lat - c.lat) * mLat) }
        var ring = green.outline.map(local)
        if ring.count < 3 {
            let r = green.radiusYards * 0.9144
            ring = (0..<36).map { CGPoint(x: r * cos(Double($0) * .pi / 18), y: r * sin(Double($0) * .pi / 18)) }
        }
        // Out past the traced edge, so the fringe and collar get their colours too (owner, list 4).
        let minX = ring.map(\.x).min()! - 6, maxX = ring.map(\.x).max()! + 6
        let minY = ring.map(\.y).min()! - 6, maxY = ring.map(\.y).max()! + 6
        let nx = Int(maxX - minX) + 1, ny = Int(maxY - minY) + 1
        guard nx > 3, ny > 3, nx * ny < 40_000 else { return nil }
        // Heights on a 1 m grid.
        var h = [Double](repeating: .nan, count: nx * ny)
        for j in 0..<ny { for i in 0..<nx {
            let x = minX + Double(i), y = minY + Double(j)
            let p = Coordinate(lat: c.lat + y / mLat, lng: c.lng + x / mLng)
            h[j * nx + i] = terrain.metersIfInside(at: p) ?? .nan
        } }
        guard h.contains(where: { !$0.isNaN }) else { return nil }
        // Gaussian smoothing, sigma 1.5 m (about a 3 m window), in two passes: LiDAR cells are noisy at 1 m.
        let k = (-4...4).map { exp(-Double($0 * $0) / (2 * 1.5 * 1.5)) }
        func blur(_ src: [Double], dx: Int, dy: Int) -> [Double] {
            var out = src
            for j in 0..<ny { for i in 0..<nx {
                var s = 0.0, w = 0.0
                for (n, kv) in k.enumerated() {
                    let ii = i + (n - 4) * dx, jj = j + (n - 4) * dy
                    guard ii >= 0, ii < nx, jj >= 0, jj < ny else { continue }
                    let v = src[jj * nx + ii]
                    if !v.isNaN { s += v * kv; w += kv }
                }
                out[j * nx + i] = w > 0 ? s / w : .nan
            } }
            return out
        }
        h = blur(blur(h, dx: 1, dy: 0), dx: 0, dy: 1)
        let path = Path { p in p.addLines(ring); p.closeSubpath() }
        var cells: [Cell] = [], arrows: [Cell] = []
        for j in 2..<(ny - 2) { for i in 2..<(nx - 2) {
            let x = minX + Double(i), y = minY + Double(j)
            guard path.contains(CGPoint(x: x, y: y)) || Self.distance(CGPoint(x: x, y: y), to: ring) <= 3 else { continue }
            // Slope over 4 m (2 m each side).
            let gx = (h[j * nx + i + 2] - h[j * nx + i - 2]) / 4, gy = (h[(j + 2) * nx + i] - h[(j - 2) * nx + i]) / 4
            guard !gx.isNaN, !gy.isNaN else { continue }
            let cell = Cell(x: x, y: y, percent: hypot(gx, gy) * 100, down: atan2(-gy, -gx))
            cells.append(cell)
            if Int(x.rounded()) % 4 == 0 && Int(y.rounded()) % 4 == 0 { arrows.append(cell) }
        } }
        guard !cells.isEmpty else { return nil }
        let radius = ring.map { hypot($0.x, $0.y) }.max() ?? 15
        return SlopeMap(cells: cells, arrows: arrows, outline: ring, radius: radius, maxPercent: cells.map(\.percent).max() ?? 0, center: c)
    }

    /// Metres from `p` to the nearest edge of the closed outline.
    static func distance(_ p: CGPoint, to ring: [CGPoint]) -> Double {
        var best = Double.infinity
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            let abx = b.x - a.x, aby = b.y - a.y, len2 = max(1e-9, abx * abx + aby * aby)
            let t = min(1, max(0, ((p.x - a.x) * abx + (p.y - a.y) * aby) / len2))
            best = min(best, hypot(p.x - (a.x + abx * t), p.y - (a.y + aby * t)))
        }
        return best
    }

    static func color(_ pct: Double) -> Color {
        switch pct {
        case ..<1: Color(red: 0.25, green: 0.55, blue: 0.95)
        case ..<2: Color(red: 0.25, green: 0.8, blue: 0.45)
        case ..<3: Color(red: 0.98, green: 0.85, blue: 0.2)
        case ..<4: Color(red: 0.98, green: 0.55, blue: 0.15)
        default: Color(red: 0.95, green: 0.25, blue: 0.25)
        }
    }
}

/// The colour key for the slope painted on the 3D green (hole 1 trial): the same fixed bands as the card.
struct SlopeLegend: View {
    var onClose: () -> Void
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("GREEN SLOPE").font(.system(size: 10, weight: .heavy)).tracking(0.5).foregroundStyle(MG.gold)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist) }
                    .accessibilityLabel("Hide green slope")
            }
            HStack(spacing: 4) {
                ForEach([(0.5, "<1"), (1.5, "1-2"), (2.5, "2-3"), (3.5, "3-4"), (5.0, "4+")], id: \.1) { v, t in
                    HStack(spacing: 2) { RoundedRectangle(cornerRadius: 2).fill(SlopeMap.color(v)).frame(width: 8, height: 8)
                        Text(t).font(.system(size: 9, weight: .bold)).foregroundStyle(MG.mist) }
                }
                Text("%").font(.system(size: 9, weight: .bold)).foregroundStyle(MG.mist)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Text("Arrows point downhill. Approximate.")
                .font(.system(size: 9)).foregroundStyle(MG.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(maxWidth: 220)
        .mgPanel(radius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Green slope shown on the 3D green. Blue under 1 percent, green 1 to 2, yellow 2 to 3, orange 3 to 4, red over 4. Arrows point downhill.")
    }
}

/// The slope card: the green seen from where you are (the far side of the green at the top), colours and arrows.
struct GreenSlopeCard: View {
    let map: SlopeMap
    /// Bearing from you (or the tee) to the green, degrees; turned so that direction points up.
    let facing: Double
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("APPROXIMATE GREEN SLOPE").font(.system(size: 10, weight: .heavy)).tracking(0.5).foregroundStyle(MG.gold)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist) }
                    .accessibilityLabel("Close green slope")
            }
            Canvas { ctx, size in
                let s = min(size.width, size.height) / 2 / (map.radius + 2)
                let a = facing * .pi / 180
                // East/north metres -> screen, rotated so `facing` is up.
                func pt(_ x: Double, _ y: Double) -> CGPoint {
                    let rx = x * cos(a) - y * sin(a), ry = x * sin(a) + y * cos(a)
                    return CGPoint(x: size.width / 2 + rx * s, y: size.height / 2 - ry * s)
                }
                let ring = Path { p in p.addLines(map.outline.map { pt($0.x, $0.y) }); p.closeSubpath() }
                var c = ctx
                c.clip(to: ring)
                for cell in map.cells {
                    let p = pt(cell.x, cell.y)
                    c.fill(Path(CGRect(x: p.x - s * 0.6, y: p.y - s * 0.6, width: s * 1.2, height: s * 1.2)), with: .color(SlopeMap.color(cell.percent)))
                }
                ctx.stroke(ring, with: .color(.white.opacity(0.8)), lineWidth: 1.5)
                for cell in map.arrows where cell.percent >= 0.5 {
                    let p = pt(cell.x, cell.y)
                    let dir = cell.down - a
                    let len = s * min(2.6, 1.2 + cell.percent * 0.35)
                    let tip = CGPoint(x: p.x + cos(dir) * len, y: p.y - sin(dir) * len)
                    var arrow = Path()
                    arrow.move(to: p); arrow.addLine(to: tip)
                    let back = dir + .pi
                    arrow.move(to: tip); arrow.addLine(to: CGPoint(x: tip.x + cos(back + 0.5) * len * 0.45, y: tip.y - sin(back + 0.5) * len * 0.45))
                    arrow.move(to: tip); arrow.addLine(to: CGPoint(x: tip.x + cos(back - 0.5) * len * 0.45, y: tip.y - sin(back - 0.5) * len * 0.45))
                    ctx.stroke(arrow, with: .color(.black.opacity(0.75)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                }
            }
            .frame(height: 170)
            HStack(spacing: 6) {
                ForEach([(0.5, "<1%"), (1.5, "1-2"), (2.5, "2-3"), (3.5, "3-4"), (5.0, "4%+")], id: \.1) { v, t in
                    HStack(spacing: 2) { RoundedRectangle(cornerRadius: 2).fill(SlopeMap.color(v)).frame(width: 9, height: 9)
                        Text(t).font(.system(size: 9, weight: .bold)).foregroundStyle(MG.mist) }
                }
            }
            Text("Arrows pointing downhill are approximate.")
                .font(.system(size: 9)).foregroundStyle(MG.muted).multilineTextAlignment(.center)
        }
        .padding(10)
        .mgPanel(radius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Approximate green slope. Steepest about \(Int(map.maxPercent.rounded())) percent.")
    }
}
