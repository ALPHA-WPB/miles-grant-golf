import SwiftUI
import MGGKit

/// On the green: a heat map of the green from the 1 m LiDAR ground at true scale (3 inches per colour band, never
/// stretched), slope arrows (length = % slope), and the estimated break line from the golfer to the hole.
/// Distance to the hole in feet (today's pin if set, else the middle of the green). Watch GPS is ±3–5 m.
/// Stays up until GPS shows the golfer has left the green (not timed out); Back shows the main screen until then.
struct GreenScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let n = model.hole.number
        let read = GreenReadCache.shared.read(hole: n, model: model)
        let pin = model.hole.green
        let golfer = model.here
        let putt = golfer.flatMap { g in read.map { $0.putt(from: g, to: pin) } }
        VStack(spacing: 1) {
            ViewThatFits(in: .horizontal) {
                Text(putt.map { "\($0.breakText) · \($0.slopeText) (est.)" } ?? "Drop \(Int((read?.dropInches ?? 0).rounded())) in")
                Text(putt.map { "\($0.breakText) (est.)" } ?? "Green")
            }
            .font(.system(.footnote, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.6)
            .glassCapsule()
            if let read {
                GreenCanvas(read: read, golfer: golfer, pin: pin, putt: putt)
                    .accessibilityLabel(putt.map { "\($0.distanceFeet) feet. \($0.breakText). \($0.slopeText). Estimate." }
                                        ?? "Green heat map")
            } else {
                Spacer()
            }
            BackButton { model.closeGreen() }
        }
        .scenePadding(.horizontal)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                let ft = golfer.map { GreenRead.feet($0, pin) }
                Text(ft.map { "\($0) ft" } ?? model.holeTitle)
                    .font(.system(.body, design: .rounded).weight(.bold)).monospacedDigit()
                    .foregroundStyle(WatchTheme.gold).lineLimit(1).minimumScaleFactor(0.5)
                    .glassCapsule(h: 7, v: 2)
            }
            if model.lightning.tier != .none {
                ToolbarItem(placement: .topBarTrailing) { LightningButton() }
            }
        }
    }
}

/// Builds each hole's GreenRead once (it walks the green's terrain).
@MainActor
final class GreenReadCache {
    static let shared = GreenReadCache()
    private var cache: [Int: GreenRead] = [:]

    func read(hole n: Int, model: WatchModel) -> GreenRead? {
        if let r = cache[n] { return r }
        guard let t = model.terrain[n]?.green, let g = model.geometry[n]?.green else { return nil }
        let r = GreenRead(terrain: t, green: g)
        cache = [n: r]                      // one green at a time
        return r
    }
}

struct GreenCanvas: View {
    let read: GreenRead
    let golfer: Coordinate?
    let pin: Coordinate
    let putt: GreenRead.Break?

    var body: some View {
        Canvas { ctx, size in
            // Turn the green so the golfer looks at the hole (golfer at the bottom), fit it to the canvas.
            let f = read.frame
            let p = f.meters(pin)
            let g = golfer.map { f.meters($0) }
            let heading = g.map { atan2(p.x - $0.x, p.y - $0.y) } ?? 0     // radians from north
            let xs = read.outline.map(\.x), ys = read.outline.map(\.y)
            let span = max((xs.max() ?? 10) - (xs.min() ?? -10), (ys.max() ?? 10) - (ys.min() ?? -10), 8) * 1.08
            let scale = min(size.width, size.height) / span
            let cx = size.width / 2, cy = size.height / 2
            func pt(_ x: Double, _ y: Double) -> CGPoint {
                // Rotate by -heading (so the putt line points up), then flip y for the screen.
                let c = cos(-heading), s = sin(-heading)
                let rx = x * c + y * s, ry = -x * s + y * c
                return CGPoint(x: cx + rx * scale, y: cy - ry * scale)
            }
            // Heat map cells (1 m).
            let cell = scale * 1.05
            for c in read.cells {
                let q = pt(c.x, c.y)
                let color = WatchTheme.bands[min(c.band, WatchTheme.bands.count - 1)]
                ctx.fill(Path(CGRect(x: q.x - cell / 2, y: q.y - cell / 2, width: cell, height: cell)), with: .color(color))
            }
            // Outline.
            var outline = Path()
            for (i, o) in read.outline.enumerated() { i == 0 ? outline.move(to: pt(o.x, o.y)) : outline.addLine(to: pt(o.x, o.y)) }
            outline.closeSubpath()
            ctx.stroke(outline, with: .color(.white.opacity(0.7)), lineWidth: 1)
            // Slope arrows: point downhill, length grows with slope (2% = 1.75 m).
            for a in read.arrows where a.slopePercent >= 0.3 {
                let len = min(3.0, a.slopePercent * 0.875)
                let b = a.downhillBearing * .pi / 180
                let ex = a.x + sin(b) * len, ey = a.y + cos(b) * len
                let s = pt(a.x, a.y), e = pt(ex, ey)
                var line = Path(); line.move(to: s); line.addLine(to: e)
                ctx.stroke(line, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
                let ang = atan2(e.y - s.y, e.x - s.x)
                var head = Path()
                head.move(to: e)
                head.addLine(to: CGPoint(x: e.x - 4 * cos(ang - 0.5), y: e.y - 4 * sin(ang - 0.5)))
                head.move(to: e)
                head.addLine(to: CGPoint(x: e.x - 4 * cos(ang + 0.5), y: e.y - 4 * sin(ang + 0.5)))
                ctx.stroke(head, with: .color(.white.opacity(0.85)), lineWidth: 1.2)
            }
            // Break line (estimate).
            if let putt {
                var path = Path()
                for (i, q) in putt.path.enumerated() { i == 0 ? path.move(to: pt(q.x, q.y)) : path.addLine(to: pt(q.x, q.y)) }
                ctx.stroke(path, with: .color(WatchTheme.gold), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 3]))
            }
            // Golfer and pin.
            if let g {
                let q = pt(g.x, g.y)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(.white))
                ctx.stroke(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(.black), lineWidth: 1)
            }
            let q = pt(p.x, p.y)
            var flag = Path()
            flag.move(to: q); flag.addLine(to: CGPoint(x: q.x, y: q.y - 14))
            ctx.stroke(flag, with: .color(.white), lineWidth: 1.5)
            var cloth = Path()
            cloth.move(to: CGPoint(x: q.x, y: q.y - 14)); cloth.addLine(to: CGPoint(x: q.x + 8, y: q.y - 11))
            cloth.addLine(to: CGPoint(x: q.x, y: q.y - 8)); cloth.closeSubpath()
            ctx.fill(cloth, with: .color(WatchTheme.warn))
        }
    }
}
