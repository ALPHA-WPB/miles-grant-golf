import Foundation

/// The Watch map's view: the Digital Crown moves a target along the hole's centerline from the golfer toward the pin.
/// The map isn't freely pannable (so vertical page swipes still work); tapping picks a target too.
public struct WatchMapCamera: Equatable, Sendable {
    /// Yards shown across the screen when zoomed in at the golfer, and when the target reaches the green.
    public static let nearSpan = 90.0
    public static let farSpan = 160.0

    public let geometry: HoleGeometry
    public let pin: Coordinate
    /// Where the crown starts (yards along the centerline): the golfer's spot, or the tee.
    public let startAlong: Double
    public let endAlong: Double

    public init(geometry: HoleGeometry, golfer: Coordinate?, pin: Coordinate) {
        self.geometry = geometry
        self.pin = pin
        startAlong = golfer.map { geometry.yardsAlongSpine($0) } ?? 0
        endAlong = max(startAlong, geometry.yardsAlongSpine(pin))
    }

    /// Crown 0...1: 0 at the golfer, 1 at the pin.
    public func target(crown: Double) -> Coordinate {
        let t = max(0, min(1, crown))
        if t >= 0.999 { return pin }
        return geometry.pointAlongSpine(startAlong + (endAlong - startAlong) * t)
    }

    /// Map center and width (yards) for a crown position: zoomed in at the golfer, widening as it moves toward the pin.
    public func view(crown: Double, golfer: Coordinate?) -> (center: Coordinate, spanYards: Double, heading: Double) {
        let t = max(0, min(1, crown))
        let target = target(crown: t)
        let span = Self.nearSpan + (Self.farSpan - Self.nearSpan) * t
        let heading = geometry.spineBearing(at: startAlong + (endAlong - startAlong) * t)
        guard let golfer, t < 0.05 else { return (target, span, heading) }
        return (golfer, span, heading)
    }

    /// Yards from the golfer to a target, and from the target to the pin.
    public static func distances(golfer: Coordinate?, target: Coordinate, pin: Coordinate) -> (toTarget: Int?, toPin: Int) {
        (golfer.map { Int(Geo.yards($0, target).rounded()) }, Int(Geo.yards(target, pin).rounded()))
    }
}

/// Map styles on the Watch.
public enum WatchMapStyle: String, CaseIterable, Codable, Sendable {
    case drawing, satellite, threeD
    public var label: String {
        switch self {
        case .drawing: "2D"
        case .satellite: "Satellite"
        case .threeD: "3D"
        }
    }
}

/// The low-detail 3D hole for the Watch: a decimated ground grid (from the 4 m hole terrain) coloured by surface.
/// No trees or buildings. True scale: heights are never exaggerated (owner rule).
public struct LowPolyHole: Sendable {
    public enum Surface: UInt8, Sendable { case rough, fairway, green, tee, bunker, water }

    /// Vertex positions in meters: x east, y up (height above the hole's lowest point), z south, around the green-tee
    /// midpoint.
    public var positions: [Float]
    public var surfaces: [Surface]
    public var indices: [UInt16]
    public let columns: Int, rows: Int
    public let origin: Coordinate
    public let minHeight: Double

    /// Bytes the mesh takes once on the GPU (positions + colours + indices), for the memory cap.
    public var byteSize: Int { positions.count * 4 + surfaces.count * 4 * 4 + indices.count * 2 }

    /// Hard cap for one hole's 3D map on the Watch (bytes). The meshes are far below it; past it, 2D is used.
    public static let memoryCap = 4_000_000

    /// Builds the mesh, skipping every `step`th grid point (1 = all, 2 = 8 m on the 4 m grid). Nil when it would exceed
    /// `UInt16` indices or the memory cap.
    public init?(terrain: TerrainGrid, geometry: HoleGeometry, step: Int = 1) {
        let cols = (terrain.width - 1) / step + 1, rws = (terrain.height - 1) / step + 1
        guard cols >= 2, rws >= 2, cols * rws < 65_000 else { return nil }
        columns = cols; rows = rws
        let mid = Coordinate(lat: (terrain.north + terrain.south) / 2, lng: (terrain.east + terrain.west) / 2)
        origin = mid
        let frame = LocalFrame(origin: mid)
        let lo = terrain.centimeters.min().map { Double($0) / 100 } ?? 0
        minHeight = lo
        var pos: [Float] = []; pos.reserveCapacity(cols * rws * 3)
        var surf: [Surface] = []; surf.reserveCapacity(cols * rws)
        for j in 0..<rws {
            for i in 0..<cols {
                let gi = min(terrain.width - 1, i * step), gj = min(terrain.height - 1, j * step)
                let lat = terrain.north - (terrain.north - terrain.south) * Double(gj) / Double(terrain.height - 1)
                let lng = terrain.west + (terrain.east - terrain.west) * Double(gi) / Double(terrain.width - 1)
                let c = Coordinate(lat: lat, lng: lng)
                let m = frame.meters(c)
                let h = Double(terrain.centimeters[gj * terrain.width + gi]) / 100 - lo
                pos += [Float(m.x), Float(h), Float(-m.y)]
                surf.append(Self.surface(at: c, geometry))
            }
        }
        var idx: [UInt16] = []; idx.reserveCapacity((cols - 1) * (rws - 1) * 6)
        for j in 0..<(rws - 1) {
            for i in 0..<(cols - 1) {
                let a = UInt16(j * cols + i), b = a + 1, c = UInt16((j + 1) * cols + i), d = c + 1
                idx += [a, c, b, b, c, d]
            }
        }
        positions = pos; surfaces = surf; indices = idx
        guard byteSize <= Self.memoryCap else { return nil }
    }

    static func surface(at c: Coordinate, _ g: HoleGeometry) -> Surface {
        if g.isInWater(c) { return .water }
        if g.isOnGreen(c) { return .green }
        if g.isInBunker(c) { return .bunker }
        if g.isOnTee(c) { return .tee }
        if g.isOnFairway(c) { return .fairway }
        return .rough
    }

    /// Meters (x east, z south) in the mesh's frame for a spot, and the ground height there.
    public func local(_ c: Coordinate, terrain: TerrainGrid) -> (x: Float, y: Float, z: Float) {
        let m = LocalFrame(origin: origin).meters(c)
        return (Float(m.x), Float(terrain.meters(at: c) - minHeight), Float(-m.y))
    }
}
