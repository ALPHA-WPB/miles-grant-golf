import Foundation

/// The website's 3D course data (`public/course3d/course.json`), read for the iPhone's 3D hole view.
/// Only the parts the native view draws are kept: the ground height grid, the course surfaces
/// (fairways, greens, tees, bunkers, water, cart paths), buildings and trees.
/// Heights are true scale, never exaggerated.
public struct Course3D: Sendable {
    public var terrain: TerrainGrid?
    public var features: [Feature]

    public init(terrain: TerrainGrid?, features: [Feature]) {
        self.terrain = terrain
        self.features = features
    }

    public struct Feature: Sendable {
        public var kind: String
        public var hole: Int?
        /// Outer rings of each polygon (inner rings are dropped; the surfaces drawn here have none that matter).
        public var rings: [[Coordinate]]
        /// Trees are points.
        public var point: Coordinate?
        /// Building or tree height in meters.
        public var height: Double?
        /// Tree crown radius in meters.
        public var radius: Double?
        /// Tree type, e.g. "palm".
        public var treeType: String?
        /// Every ring of each polygon, outer ring first (holes included), for painting with even-odd fill.
        public var polygons: [[[Coordinate]]] = []
        /// Style tag (`s` in the data), e.g. a paved surface's material.
        public var style: String?
        /// Building colour index (`c`) and roof colour (`roof`, "#rrggbb").
        public var colorIndex: Int?
        public var roofColor: String?
        /// Ground level the building or tree stands on (`z`, meters, same reference as the terrain).
        public var ground: Double?
        /// A building's measured roof shape (1 m LiDAR height grid) and its wall line (`wr`, just inside the roof edge).
        public var roofGrid: RoofGrid?
        public var wallRing: [Coordinate]?
        /// A hedge's width (`w`) and the measured ground under each of its points (`zs`).
        public var width: Double?
        public var levels: [Double]?
        /// A moved tee marker pair ("teemark"): which tee it is for ("champ", "mens", "womens").
        public var tee: String?
    }

    /// Roof heights above the building's ground on a grid turned to the building (`g` in course.json):
    /// node (i, j) sits `step` meters apart along the building's axes from the corner at `origin`, `angle` radians
    /// counter-clockwise from east; height = `minimum + scale * bytes[j * width + i]`.
    public struct RoofGrid: Sendable {
        public var origin: Coordinate
        public var angle, step, minimum, scale: Double
        public var width, height: Int
        public var bytes: [UInt8]

        init?(json g: [String: Any]) {
            func num(_ k: String) -> Double? { (g[k] as? NSNumber)?.doubleValue }
            guard let lng = num("lng"), let lat = num("lat"), let th = num("th"), let step = num("step"), let mn = num("min"),
                  let sc = num("sc"), let w = (g["w"] as? NSNumber)?.intValue, let h = (g["h"] as? NSNumber)?.intValue,
                  let d = g["d"] as? String, let data = Data(base64Encoded: d), data.count >= w * h, w > 0, h > 0 else { return nil }
            origin = Coordinate(lat: lat, lng: lng)
            angle = th; self.step = step; minimum = mn; scale = sc; width = w; height = h; bytes = [UInt8](data)
        }

        /// Roof height at node (i, j), clamped to the grid.
        public func node(_ i: Int, _ j: Int) -> Double {
            minimum + scale * Double(bytes[min(height - 1, max(0, j)) * width + min(width - 1, max(0, i))])
        }

        /// Roof height between nodes, bilinear.
        public func at(_ u: Double, _ v: Double) -> Double {
            let i = Int(u.rounded(.down)), j = Int(v.rounded(.down)), fu = u - Double(i), fv = v - Double(j)
            return (node(i, j) * (1 - fu) + node(i + 1, j) * fu) * (1 - fv) + (node(i, j + 1) * (1 - fu) + node(i + 1, j + 1) * fu) * fv
        }
    }

    /// Feature kinds drawn as flat surfaces on the ground, bottom layer first.
    public static let surfaceKinds = ["water", "pool", "cartpath", "fairway", "fringe", "collar", "bunker", "tee", "green"]

    /// Kinds painted onto the ground picture, bottom first, in the website's layer order (HoleMap3D.jsx).
    public static let groundKinds = ["course", "lawn", "water", "bridge", "roadcase", "road", "roadline", "fairway", "stripe",
                                     "collar", "fringe", "green", "tee", "paved", "pool", "cartedge", "cartpath",
                                     "bunker", "bshade", "blit"]

    public static func decode(_ data: Data) throws -> Course3D {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DecodeError.notAnObject
        }
        var terrain: TerrainGrid?
        if let t = root["terrain"] as? [String: Any], let g = t["grid"] as? [String: Any] {
            terrain = TerrainGrid(json: g)
        }
        let keep = Set(surfaceKinds + groundKinds + ["building", "tree", "spine", "hedge", "teemark"])
        var out: [Feature] = []
        for case let f as [String: Any] in root["features"] as? [Any] ?? [] {
            guard let p = f["properties"] as? [String: Any], let kind = p["kind"] as? String, keep.contains(kind),
                  let geom = f["geometry"] as? [String: Any], let type = geom["type"] as? String else { continue }
            var feature = Feature(kind: kind, hole: (p["hole"] as? NSNumber)?.intValue, rings: [], point: nil,
                                  height: (p["h"] as? NSNumber)?.doubleValue, radius: (p["r"] as? NSNumber)?.doubleValue,
                                  treeType: p["type"] as? String)
            feature.style = (p["s"] as? String) ?? (p["s"] as? NSNumber)?.stringValue ?? (p["dock"] != nil ? "dock" : nil)
            feature.colorIndex = (p["c"] as? NSNumber)?.intValue
            feature.roofColor = p["roof"] as? String
            feature.ground = (p["z"] as? NSNumber)?.doubleValue
            if let g = p["g"] as? [String: Any] { feature.roofGrid = RoofGrid(json: g) }
            if let wr = p["wr"] as? [Any] { feature.wallRing = ring(wr) }
            feature.width = (p["w"] as? NSNumber)?.doubleValue
            feature.levels = (p["zs"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue }
            feature.tee = p["tee"] as? String
            switch type {
            case "Point":
                feature.point = coordinate(geom["coordinates"])
            case "Polygon":
                if let rings = geom["coordinates"] as? [Any], let outer = ring(rings.first) {
                    feature.rings = [outer]
                    feature.polygons = [[outer] + rings.dropFirst().compactMap(ring)]
                }
            case "MultiPolygon":
                for case let poly as [Any] in geom["coordinates"] as? [Any] ?? [] {
                    if let outer = ring(poly.first) {
                        feature.rings.append(outer)
                        feature.polygons.append([outer] + poly.dropFirst().compactMap(ring))
                    }
                }
            case "LineString":
                // The fairway's centre line ("spine", tee end first) or a hedge: kept as one open line in `rings`.
                let pts = (geom["coordinates"] as? [Any] ?? []).compactMap(coordinate)
                if pts.count >= 2 { feature.rings = [pts] }
            default: continue
            }
            if feature.point != nil || !feature.rings.isEmpty { out.append(feature) }
        }
        return Course3D(terrain: terrain, features: out)
    }

    public enum DecodeError: Error { case notAnObject }

    private static func coordinate(_ any: Any?) -> Coordinate? {
        guard let a = any as? [Any], a.count >= 2,
              let lng = (a[0] as? NSNumber)?.doubleValue, let lat = (a[1] as? NSNumber)?.doubleValue else { return nil }
        return Coordinate(lat: lat, lng: lng)
    }

    private static func ring(_ any: Any?) -> [Coordinate]? {
        guard let a = any as? [Any] else { return nil }
        var pts = a.compactMap(coordinate)
        if pts.count > 1, pts.first == pts.last { pts.removeLast() }   // GeoJSON closes rings; triangulation doesn't want that
        return pts.count >= 3 ? pts : nil
    }

    /// Features worth drawing for one hole: its own surfaces plus anything inside the box around tee and green.
    public func features(for hole: Hole, tee: TeeKind, margin: Double = 70) -> [Feature] {
        let box = LocalFrame.box(around: [hole.tee(tee).coordinate, hole.green], marginMeters: margin)
        return features.filter { f in
            if let h = f.hole, h == hole.number { return true }
            if let p = f.point { return box.contains(p) }
            return f.rings.contains { $0.contains(where: box.contains) }
        }
    }
}

/// The course's compact ground-height grid: little-endian Int16 centimeters, row 0 at the north edge.
public struct TerrainGrid: Sendable {
    public var west, south, east, north: Double
    public var width, height: Int
    public var centimeters: [Int16]

    public init(west: Double, south: Double, east: Double, north: Double, width: Int, height: Int, centimeters: [Int16]) {
        self.west = west; self.south = south; self.east = east; self.north = north
        self.width = width; self.height = height; self.centimeters = centimeters
    }

    init?(json g: [String: Any]) {
        guard let b = g["bounds"] as? [NSNumber], b.count == 4,
              let w = (g["w"] as? NSNumber)?.intValue, let h = (g["h"] as? NSNumber)?.intValue,
              let s = g["cm"] as? String, let data = Data(base64Encoded: s), data.count >= w * h * 2 else { return nil }
        var cm = [Int16](repeating: 0, count: w * h)
        data.withUnsafeBytes { raw in
            for i in 0..<(w * h) {
                cm[i] = Int16(bitPattern: UInt16(raw[2 * i]) | (UInt16(raw[2 * i + 1]) << 8))
            }
        }
        self.init(west: b[0].doubleValue, south: b[1].doubleValue, east: b[2].doubleValue, north: b[3].doubleValue,
                  width: w, height: h, centimeters: cm)
    }

    /// Reads the iPhone's fine (1 m) ground file, `terrain.mggt`, made by `ios/tools/make_terrain.py` from the website's
    /// LiDAR terrain tiles: "MGGT", version 1, west/south/east/north (Float64), width/height (UInt32), then raw DEFLATE
    /// of Int16 centimeters (little-endian, row 0 north), each stored as the change from its left neighbour
    /// (first column: from the one above).
    public static func decodeFine(_ data: Data) -> TerrainGrid? {
        let header = 4 + 4 + 32 + 8
        guard data.count > header, data.prefix(4) == Data("MGGT".utf8) else { return nil }
        func u32(_ o: Int) -> Int { data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt32.self))) } }
        func f64(_ o: Int) -> Double { data.withUnsafeBytes { Double(bitPattern: UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt64.self))) } }
        guard u32(4) == 1 else { return nil }
        let w = u32(40), h = u32(44)
        guard w >= 2, h >= 2, w * h < 20_000_000,
              let raw = try? (data.subdata(in: header..<data.count) as NSData).decompressed(using: .zlib) as Data,
              raw.count >= w * h * 2 else { return nil }
        var cm = [Int16](repeating: 0, count: w * h)
        raw.withUnsafeBytes { b in
            cm.withUnsafeMutableBufferPointer { out in
                var rowStart: Int16 = 0
                for j in 0..<h {
                    var v: Int16 = 0
                    for i in 0..<w {
                        let k = j * w + i
                        let d = Int16(bitPattern: UInt16(b[2 * k]) | (UInt16(b[2 * k + 1]) << 8))
                        v = i == 0 ? rowStart &+ d : v &+ d
                        if i == 0 { rowStart = v }
                        out[k] = v
                    }
                }
            }
        }
        return TerrainGrid(west: f64(8), south: f64(16), east: f64(24), north: f64(32), width: w, height: h, centimeters: cm)
    }

    /// Ground height in meters at a spot, bilinear between grid points; 0 outside the grid (same as the website).
    public func meters(at c: Coordinate) -> Double {
        let x = (c.lng - west) / (east - west) * Double(width - 1)
        let y = (north - c.lat) / (north - south) * Double(height - 1)
        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down))
        guard x0 >= 0, y0 >= 0, x0 < width - 1, y0 < height - 1 else { return 0 }
        let fx = x - Double(x0), fy = y - Double(y0)
        func at(_ i: Int, _ j: Int) -> Double { Double(centimeters[j * width + i]) / 100 }
        return at(x0, y0) * (1 - fx) * (1 - fy) + at(x0 + 1, y0) * fx * (1 - fy)
            + at(x0, y0 + 1) * (1 - fx) * fy + at(x0 + 1, y0 + 1) * fx * fy
    }

    /// Grid spacing in meters (east-west, north-south).
    public var spacingMeters: (x: Double, y: Double) {
        let frame = LocalFrame(origin: Coordinate(lat: (north + south) / 2, lng: west))
        return (frame.meters(Coordinate(lat: frame.origin.lat, lng: east)).x / Double(width - 1),
                (north - south) * LocalFrame.metersPerDegree / Double(height - 1))
    }
}

/// Flat meters around an origin: x east, y north. Plenty accurate across a golf hole.
public struct LocalFrame: Sendable {
    public static let metersPerDegree = 111_320.0
    public var origin: Coordinate
    private let k: Double

    public init(origin: Coordinate) {
        self.origin = origin
        k = cos(origin.lat * .pi / 180)
    }

    public func meters(_ c: Coordinate) -> (x: Double, y: Double) {
        ((c.lng - origin.lng) * Self.metersPerDegree * k, (c.lat - origin.lat) * Self.metersPerDegree)
    }

    public func coordinate(x: Double, y: Double) -> Coordinate {
        Coordinate(lat: origin.lat + y / Self.metersPerDegree, lng: origin.lng + x / (Self.metersPerDegree * k))
    }

    public struct Box: Sendable {
        public var south, north, west, east: Double
        public init(south: Double, north: Double, west: Double, east: Double) {
            self.south = south; self.north = north; self.west = west; self.east = east
        }
        public func contains(_ c: Coordinate) -> Bool { c.lat >= south && c.lat <= north && c.lng >= west && c.lng <= east }
    }

    public static func box(around points: [Coordinate], marginMeters m: Double) -> Box {
        let lats = points.map(\.lat), lngs = points.map(\.lng)
        let dLat = m / metersPerDegree
        let dLng = m / (metersPerDegree * cos((lats.min()! + lats.max()!) / 2 * .pi / 180))
        return Box(south: lats.min()! - dLat, north: lats.max()! + dLat, west: lngs.min()! - dLng, east: lngs.max()! + dLng)
    }
}

/// Splits a simple polygon (no self-crossings) into triangles by ear clipping.
/// Returns index triples into `points`, wound counter-clockwise.
public enum Triangulator {
    public static func triangulate(_ points: [(x: Double, y: Double)]) -> [Int] {
        let n = points.count
        guard n >= 3 else { return [] }
        var idx = Array(0..<n)
        // Work counter-clockwise.
        var area = 0.0
        for i in 0..<n { let a = points[i], b = points[(i + 1) % n]; area += a.x * b.y - b.x * a.y }
        if area < 0 { idx.reverse() }

        func cross(_ o: (x: Double, y: Double), _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        func inside(_ p: (x: Double, y: Double), _ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ c: (x: Double, y: Double)) -> Bool {
            cross(a, b, p) >= 0 && cross(b, c, p) >= 0 && cross(c, a, p) >= 0
        }

        var out: [Int] = []
        out.reserveCapacity((n - 2) * 3)
        var guardCount = 0
        var i = 0
        while idx.count > 3 && guardCount < idx.count * 2 {
            let m = idx.count
            let ia = idx[(i + m - 1) % m], ib = idx[i % m], ic = idx[(i + 1) % m]
            let a = points[ia], b = points[ib], c = points[ic]
            var isEar = cross(a, b, c) > 1e-12
            if isEar {
                for j in idx where j != ia && j != ib && j != ic {
                    if inside(points[j], a, b, c) { isEar = false; break }
                }
            }
            if isEar {
                out += [ia, ib, ic]
                idx.remove(at: i % m)
                guardCount = 0
                i = i % idx.count
            } else {
                i = (i + 1) % m
                guardCount += 1
            }
        }
        if idx.count == 3 {
            out += idx
        } else if idx.count > 3 {
            // Degenerate leftovers (touching edges): fan them so nothing goes missing.
            for k in 1..<(idx.count - 1) { out += [idx[0], idx[k], idx[k + 1]] }
        }
        return out
    }
}
