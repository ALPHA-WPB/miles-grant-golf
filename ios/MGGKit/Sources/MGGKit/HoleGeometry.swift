import Foundation

/// A closed lat/lng ring with a point-in-polygon test (ray casting in the lat/lng plane: fine over a golf hole).
public struct Ring: Sendable, Equatable, Hashable {
    public var points: [Coordinate]
    public init(_ points: [Coordinate]) { self.points = points }

    public func contains(_ c: Coordinate) -> Bool {
        guard points.count >= 3 else { return false }
        var inside = false
        var j = points.count - 1
        for i in points.indices {
            let a = points[i], b = points[j]
            if (a.lat > c.lat) != (b.lat > c.lat),
               c.lng < (b.lng - a.lng) * (c.lat - a.lat) / (b.lat - a.lat) + a.lng {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Shortest distance in yards from a spot outside the ring to its edge (0 inside).
    public func yardsOutside(_ c: Coordinate) -> Double {
        if contains(c) { return 0 }
        guard points.count >= 2 else { return points.first.map { Geo.yards($0, c) } ?? .infinity }
        let frame = LocalFrame(origin: c)
        var best = Double.infinity
        for i in points.indices {
            let a = frame.meters(points[i]), b = frame.meters(points[(i + 1) % points.count])
            best = min(best, Self.distanceToSegment(px: 0, py: 0, ax: a.x, ay: a.y, bx: b.x, by: b.y))
        }
        return best * Geo.yardsPerMeter
    }

    /// Middle of the ring's corners.
    public var centroid: Coordinate {
        guard !points.isEmpty else { return Coordinate(lat: 0, lng: 0) }
        let n = Double(points.count)
        return Coordinate(lat: points.reduce(0) { $0 + $1.lat } / n, lng: points.reduce(0) { $0 + $1.lng } / n)
    }

    static func distanceToSegment(px: Double, py: Double, ax: Double, ay: Double, bx: Double, by: Double) -> Double {
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 == 0 ? 0 : max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / len2))
        let x = ax + t * dx - px, y = ay + t * dy - py
        return (x * x + y * y).squareRoot()
    }
}

/// The shapes of one hole as traced for the website's 3D course (`public/course3d/course.json`), bundled in MGGKit as
/// `holegeo.json` by `ios/tools/make_watch_course.py`: tee boxes, green, fringe, fairway, bunkers, water, the hole's
/// outline and its centerline (`spine`: back tee, the traced fairway line, middle of the green).
public struct HoleGeometry: Sendable, Equatable {
    public var hole: Int
    public var tees: [Ring]
    public var green: Ring
    public var fringe: Ring?
    public var fairway: [Ring]
    public var bunkers: [Ring]
    public var water: [Ring]
    public var outline: Ring?
    /// Tee to green, as traced (a dogleg bends). Never empty: at least the back tee and the green.
    public var spine: [Coordinate]

    public init(hole: Int, tees: [Ring], green: Ring, fringe: Ring? = nil, fairway: [Ring] = [], bunkers: [Ring] = [],
                water: [Ring] = [], outline: Ring? = nil, spine: [Coordinate]) {
        self.hole = hole; self.tees = tees; self.green = green; self.fringe = fringe; self.fairway = fairway
        self.bunkers = bunkers; self.water = water; self.outline = outline; self.spine = spine
    }

    // MARK: Where is a spot

    public func isOnTee(_ c: Coordinate, bufferYards: Double = 0) -> Bool {
        tees.contains { $0.contains(c) || (bufferYards > 0 && $0.yardsOutside(c) <= bufferYards) }
    }

    /// Inside the green (with an optional buffer round its edge, for GPS jitter).
    public func isOnGreen(_ c: Coordinate, bufferYards: Double = 0) -> Bool {
        green.contains(c) || (bufferYards > 0 && green.yardsOutside(c) <= bufferYards)
    }

    public func isOnFairway(_ c: Coordinate) -> Bool { fairway.contains { $0.contains(c) } }
    public func isInBunker(_ c: Coordinate) -> Bool { bunkers.contains { $0.contains(c) } }
    public func isInWater(_ c: Coordinate) -> Bool { water.contains { $0.contains(c) } }

    // MARK: Along the hole

    /// Length of the centerline in yards.
    public var spineYards: Double {
        zip(spine, spine.dropFirst()).reduce(0) { $0 + Geo.yards($1.0, $1.1) }
    }

    /// How far along the centerline (in yards from its start) the point nearest to `c` lies.
    public func yardsAlongSpine(_ c: Coordinate) -> Double {
        guard spine.count >= 2 else { return 0 }
        let frame = LocalFrame(origin: c)
        var best = Double.infinity, bestAlong = 0.0, run = 0.0
        for (a, b) in zip(spine, spine.dropFirst()) {
            let pa = frame.meters(a), pb = frame.meters(b)
            let dx = pb.x - pa.x, dy = pb.y - pa.y
            let len2 = dx * dx + dy * dy
            let t = len2 == 0 ? 0 : max(0, min(1, (-pa.x * dx - pa.y * dy) / len2))
            let x = pa.x + t * dx, y = pa.y + t * dy
            let d = (x * x + y * y).squareRoot()
            let seg = Geo.yards(a, b)
            if d < best { best = d; bestAlong = run + t * seg }
            run += seg
        }
        return bestAlong
    }

    /// The point `yards` along the centerline (clamped to its ends).
    public func pointAlongSpine(_ yards: Double) -> Coordinate {
        guard let first = spine.first else { return green.centroid }
        var left = max(0, yards)
        for (a, b) in zip(spine, spine.dropFirst()) {
            let seg = Geo.yards(a, b)
            if left <= seg, seg > 0 {
                let t = left / seg
                return Coordinate(lat: a.lat + (b.lat - a.lat) * t, lng: a.lng + (b.lng - a.lng) * t)
            }
            left -= seg
        }
        return spine.last ?? first
    }

    /// Compass direction of the centerline at `yards` along it.
    public func spineBearing(at yards: Double) -> Double {
        guard spine.count >= 2 else { return 0 }
        var left = max(0, yards)
        for (a, b) in zip(spine, spine.dropFirst()) {
            let seg = Geo.yards(a, b)
            if left <= seg { return Geo.bearing(a, b) }
            left -= seg
        }
        return Geo.bearing(spine[spine.count - 2], spine[spine.count - 1])
    }

    // MARK: Loading

    struct Raw: Decodable {
        var tees: [[[Double]]]?
        var green: [[Double]]?
        var fringe: [[Double]]?
        var fairway: [[[Double]]]?
        var bunkers: [[[Double]]]?
        var water: [[[Double]]]?
        var outline: [[Double]]?
        var spine: [[Double]]?
    }

    static func coords(_ r: [[Double]]?) -> [Coordinate] {
        (r ?? []).compactMap { $0.count >= 2 ? Coordinate(lat: $0[0], lng: $0[1]) : nil }
    }

    /// Every hole's shapes from the bundled `holegeo.json`, with `course` filling a missing centerline (tee to green).
    public static func bundled(course: Course = .bundled()) -> [Int: HoleGeometry] {
        guard let url = Bundle.module.url(forResource: "holegeo", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return decode(data, course: course)
    }

    public static func decode(_ data: Data, course: Course) -> [Int: HoleGeometry] {
        guard let raw = try? JSONDecoder().decode([String: Raw].self, from: data) else { return [:] }
        var out: [Int: HoleGeometry] = [:]
        for (k, r) in raw {
            guard let n = Int(k) else { continue }
            let hole = course.hole(n)
            let greenPts = coords(r.green)
            let green = greenPts.count >= 3 ? Ring(greenPts)
                : Ring(hole.map { [$0.greenFront, $0.greenBack] } ?? [])
            // The traced spine is the fairway's mowing line: it starts past the tee and stops short of the green.
            // The Watch's centerline runs from the back tee, along it, to the middle of the green.
            var spine = coords(r.spine)
            if let hole {
                let back = TeeKind.allCases.map { hole.tee($0) }.max { $0.yards < $1.yards }?.coordinate
                    ?? hole.tee(.mens).coordinate
                let mid = hole.greenCenter ?? hole.green
                if let f = spine.first, let l = spine.last, Geo.yards(f, back) > Geo.yards(l, back) { spine.reverse() }
                spine = [back] + spine + [mid]
            }
            out[n] = HoleGeometry(
                hole: n,
                tees: (r.tees ?? []).map { Ring(coords($0)) },
                green: green,
                fringe: r.fringe.map { Ring(coords($0)) },
                fairway: (r.fairway ?? []).map { Ring(coords($0)) },
                bunkers: (r.bunkers ?? []).map { Ring(coords($0)) },
                water: (r.water ?? []).map { Ring(coords($0)) },
                outline: r.outline.map { Ring(coords($0)) },
                spine: spine)
        }
        return out
    }
}

/// Ground heights cut from the iPhone's 1 m LiDAR file for the Watch (`holeterrain.json`, made by
/// `ios/tools/make_watch_course.py`): each green at 1 m (green view) and each whole hole at 4 m (low-detail 3D map).
public enum HoleTerrain {
    public struct Pair: Sendable {
        public var green: TerrainGrid
        public var hole: TerrainGrid
    }

    /// Reads every hole's grids (about 0.4 MB in memory for all 18).
    public static func bundled() -> [Int: Pair] {
        guard let url = Bundle.module.url(forResource: "holeterrain", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return decode(data)
    }

    public static func decode(_ data: Data) -> [Int: Pair] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [Int: Pair] = [:]
        for (k, v) in obj {
            guard let n = Int(k), let d = v as? [String: Any],
                  let g = d["green"] as? [String: Any], let h = d["hole"] as? [String: Any],
                  let green = TerrainGrid(json: g), let hole = TerrainGrid(json: h) else { continue }
            out[n] = Pair(green: green, hole: hole)
        }
        return out
    }
}
