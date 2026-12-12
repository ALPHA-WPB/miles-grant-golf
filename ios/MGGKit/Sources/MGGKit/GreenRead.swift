import Foundation

/// The Watch's green view: a heat map of the green from the 1 m LiDAR ground at true scale, slope arrows, and an
/// estimated break line from the golfer to the hole.
///
/// Owner rule: never exaggerate terrain. Colours use a fixed height per band (3 inches) counted up from the green's
/// lowest point, never stretched to fill the palette, so a flat green looks flat (one or two bands).
public struct GreenRead: Sendable {
    /// Height of one colour band (m): 3 inches.
    public static let bandMeters = 0.0762
    /// Number of colours; anything higher than the top band uses the top colour.
    public static let bandCount = 8

    public struct Cell: Equatable, Sendable {
        /// Meters east/north of the green's middle.
        public var x, y: Double
        public var band: Int
    }

    public struct Arrow: Equatable, Sendable {
        public var x, y: Double
        /// Compass direction the ground falls toward (water drains that way), degrees.
        public var downhillBearing: Double
        public var slopePercent: Double
    }

    public struct Break: Equatable, Sendable {
        public var distanceFeet: Int
        /// Inches of break; positive = breaks right (to the golfer's right as they face the hole), negative = left.
        public var breakInches: Double
        /// Hole above the golfer (inches); negative = downhill.
        public var uphillInches: Double
        /// Putt path in meters east/north of the green's middle, golfer to hole.
        public var path: [(x: Double, y: Double)]

        public var breakText: String {
            let b = abs(breakInches)
            if b < 1 { return "Straight" }
            return "Breaks \(breakInches > 0 ? "right" : "left") \(Int(b.rounded())) in"
        }
        public var slopeText: String {
            let u = uphillInches
            if abs(u) < 1 { return "Level" }
            return "\(u > 0 ? "Uphill" : "Downhill") \(Int(abs(u).rounded())) in"
        }

        public static func == (a: Break, b: Break) -> Bool {
            a.distanceFeet == b.distanceFeet && a.breakInches == b.breakInches && a.uphillInches == b.uphillInches
                && a.path.count == b.path.count
        }
    }

    public let center: Coordinate
    public let frame: LocalFrame
    public let outline: [(x: Double, y: Double)]
    public let cells: [Cell]
    /// Real high-to-low drop across the green (inches).
    public let dropInches: Double
    public let arrows: [Arrow]
    let terrain: TerrainGrid
    let ring: Ring

    /// `terrain` covers the green (the 1 m patch from HoleTerrain), `green` is its traced outline.
    public init(terrain: TerrainGrid, green: Ring, cellMeters: Double = 1, arrowSpacing: Double = 3.5) {
        self.terrain = terrain
        ring = green
        center = green.centroid
        frame = LocalFrame(origin: center)
        let fr = frame
        outline = green.points.map { fr.meters($0) }
        let xs = outline.map(\.x), ys = outline.map(\.y)
        var raw: [(x: Double, y: Double, h: Double)] = []
        if let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() {
            var y = y0
            while y <= y1 {
                var x = x0
                while x <= x1 {
                    let c = fr.coordinate(x: x, y: y)
                    if green.contains(c), let h = terrain.metersIfInside(at: c) { raw.append((x, y, h)) }
                    x += cellMeters
                }
                y += cellMeters
            }
        }
        let lo = raw.map(\.h).min() ?? 0, hi = raw.map(\.h).max() ?? 0
        dropInches = (hi - lo) / 0.0254
        cells = raw.map { Cell(x: $0.x, y: $0.y, band: min(Self.bandCount - 1, Int(($0.h - lo) / Self.bandMeters))) }
        var arrows: [Arrow] = []
        if let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() {
            var y = y0 + arrowSpacing / 2
            while y <= y1 {
                var x = x0 + arrowSpacing / 2
                while x <= x1 {
                    let c = fr.coordinate(x: x, y: y)
                    if green.contains(c), let g = Self.gradient(terrain, fr, x, y) {
                        let pct = (g.dx * g.dx + g.dy * g.dy).squareRoot() * 100
                        // Falls toward minus the gradient; bearing measured from north, clockwise.
                        let bearing = (atan2(-g.dx, -g.dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                        arrows.append(Arrow(x: x, y: y, downhillBearing: bearing, slopePercent: pct))
                    }
                    x += arrowSpacing
                }
                y += arrowSpacing
            }
        }
        self.arrows = arrows
    }

    /// Rise per meter east (dx) and north (dy), from heights 1 m either side.
    static func gradient(_ t: TerrainGrid, _ fr: LocalFrame, _ x: Double, _ y: Double) -> (dx: Double, dy: Double)? {
        guard let e = t.metersIfInside(at: fr.coordinate(x: x + 1, y: y)),
              let w = t.metersIfInside(at: fr.coordinate(x: x - 1, y: y)),
              let n = t.metersIfInside(at: fr.coordinate(x: x, y: y + 1)),
              let s = t.metersIfInside(at: fr.coordinate(x: x, y: y - 1)) else { return nil }
        return ((e - w) / 2, (n - s) / 2)
    }

    /// Distance to the hole in feet (today's pin if set, else the middle of the green).
    public static func feet(_ a: Coordinate, _ b: Coordinate) -> Int { Int((Geo.yards(a, b) * 3).rounded()) }

    /// Estimated putt from `golfer` to `hole`. Break uses a simple rule of thumb (a stimp-10 green breaks about
    /// 0.75 inch per 1% of side slope per 10 ft, growing a little faster than distance); it is labelled an estimate.
    public func putt(from golfer: Coordinate, to hole: Coordinate) -> Break {
        let a = frame.meters(golfer), b = frame.meters(hole)
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(0.01, (dx * dx + dy * dy).squareRoot())
        // Unit vectors: along the putt (u) and to the golfer's right (r).
        let ux = dx / len, uy = dy / len
        let rx = uy, ry = -ux
        // Average side slope along the line (positive = ground rises to the right, so the ball breaks left).
        var side = 0.0, n = 0.0
        for k in 0...10 {
            let t = Double(k) / 10
            if let g = Self.gradient(terrain, frame, a.x + dx * t, a.y + dy * t) {
                side += g.dx * rx + g.dy * ry
                n += 1
            }
        }
        let sidePct = n > 0 ? side / n * 100 : 0
        let feet = len * 3.28084
        let breakIn = -sidePct * 0.75 * pow(feet / 10, 1.3)
        let up = (terrain.heightDifference(from: golfer, to: hole) ?? 0) / 0.0254
        // Path: bulges to the high side, most at about 60% of the way.
        var path: [(x: Double, y: Double)] = []
        let bulge = -breakIn * 0.0254 * 1.2       // aim the other way: the ball curves back to the hole
        for k in 0...12 {
            let t = Double(k) / 12
            let off = bulge * sin(.pi * pow(t, 0.85))
            path.append((a.x + dx * t + rx * off, a.y + dy * t + ry * off))
        }
        return Break(distanceFeet: Int(feet.rounded()), breakInches: breakIn, uphillInches: up, path: path)
    }
}
