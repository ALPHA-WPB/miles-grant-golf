import Testing
import Foundation
@testable import MGGKit

/// A tiny course.json: a 3 x 2 height grid, one green, one tree, one building, and a kind the app skips.
private func sampleJSON() -> Data {
    // Heights in cm, row 0 = north: [100, 200, 300] / [-50, 0, 50]
    let cm: [Int16] = [100, 200, 300, -50, 0, 50]
    var bytes = Data()
    for v in cm { let u = UInt16(bitPattern: v); bytes.append(UInt8(u & 0xff)); bytes.append(UInt8(u >> 8)) }
    let json = """
    {"type":"FeatureCollection","holes":[1],
     "terrain":{"grid":{"bounds":[-80.002,27.000,-80.000,27.001],"w":3,"h":2,"cm":"\(bytes.base64EncodedString())"}},
     "features":[
      {"type":"Feature","properties":{"kind":"green","hole":1},"geometry":{"type":"Polygon","coordinates":[[[-80.0010,27.0004],[-80.0008,27.0004],[-80.0008,27.0006],[-80.0010,27.0006],[-80.0010,27.0004]]]}},
      {"type":"Feature","properties":{"kind":"tree","r":1.9,"h":7.8,"type":"palm","z":-3.9},"geometry":{"type":"Point","coordinates":[-80.0005,27.0005]}},
      {"type":"Feature","properties":{"kind":"building","h":7.0},"geometry":{"type":"Polygon","coordinates":[[[-80.0015,27.0001],[-80.0014,27.0001],[-80.0014,27.0002],[-80.0015,27.0001]]]}},
      {"type":"Feature","properties":{"kind":"stripe","hole":1},"geometry":{"type":"MultiPolygon","coordinates":[]}}
     ]}
    """
    return Data(json.utf8)
}

@Test func course3DDecodes() throws {
    let c = try Course3D.decode(sampleJSON())
    #expect(c.features.map(\.kind) == ["green", "tree", "building"])
    let green = c.features[0]
    #expect(green.hole == 1)
    #expect(green.rings.count == 1)
    #expect(green.rings[0].count == 4)          // closing point dropped
    #expect(c.features[1].treeType == "palm")
    #expect(c.features[1].height == 7.8)
    #expect(c.features[2].height == 7.0)
}

@Test func terrainGridHeights() throws {
    let t = try #require(try Course3D.decode(sampleJSON()).terrain)
    #expect(t.width == 3 && t.height == 2)
    #expect(t.centimeters == [100, 200, 300, -50, 0, 50])
    // North-west corner lands on a grid point (1 m); just inside the south-west corner is about -0.5 m.
    // (The last row/column itself reads 0, same as the website.)
    #expect(abs(t.meters(at: Coordinate(lat: 27.001, lng: -80.002)) - 1.0) < 1e-6)
    #expect(abs(t.meters(at: Coordinate(lat: 27.0000001, lng: -80.002)) - -0.5) < 1e-3)
    // Middle of the west cell: mean of 1, 2, -0.5, 0.
    #expect(abs(t.meters(at: Coordinate(lat: 27.0005, lng: -80.0015)) - 0.625) < 1e-6)
    // Outside the grid is 0, like the website.
    #expect(t.meters(at: Coordinate(lat: 28, lng: -80.001)) == 0)
}

@Test func localFrameRoundTrips() {
    let f = LocalFrame(origin: Coordinate(lat: 27.147, lng: -80.179))
    let p = f.coordinate(x: 120, y: -45)
    let m = f.meters(p)
    #expect(abs(m.x - 120) < 1e-6 && abs(m.y - -45) < 1e-6)
    // 100 m north is about 109 yards.
    #expect(abs(Geo.yards(f.origin, f.coordinate(x: 0, y: 100)) - 109.4) < 0.5)
}

@Test func triangulatesConcavePolygons() {
    func area(_ p: [(x: Double, y: Double)], _ tris: [Int]) -> Double {
        stride(from: 0, to: tris.count, by: 3).reduce(0) { sum, i in
            let a = p[tris[i]], b = p[tris[i + 1]], c = p[tris[i + 2]]
            return sum + ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2
        }
    }
    let square: [(x: Double, y: Double)] = [(0, 0), (1, 0), (1, 1), (0, 1)]
    let s = Triangulator.triangulate(square)
    #expect(s.count == 6)
    #expect(abs(area(square, s) - 1) < 1e-9)

    // L shape, given clockwise: area 3, every triangle wound counter-clockwise.
    let l: [(x: Double, y: Double)] = [(0, 0), (0, 2), (1, 2), (1, 1), (2, 1), (2, 0)]
    let t = Triangulator.triangulate(l)
    #expect(t.count == 12)
    #expect(abs(area(l, t) - 3) < 1e-9)
}

@Test func featuresForAHole() throws {
    let c = try Course3D.decode(sampleJSON())
    let hole = Hole(number: 1, par: 3, handicap: 1,
                    tees: ["mens": Tee(lat: 27.0002, lng: -80.0009, yards: 30)],
                    green: Coordinate(lat: 27.0005, lng: -80.0009),
                    greenFront: Coordinate(lat: 27.0004, lng: -80.0009),
                    greenBack: Coordinate(lat: 27.0006, lng: -80.0009))
    #expect(c.features(for: hole, tee: .mens, margin: 70).count == 3)
    // A tight box still keeps the hole's own green.
    #expect(c.features(for: hole, tee: .mens, margin: 1).map(\.kind) == ["green"])
}

@Test func fineTerrainFileDecodes() throws {
    // 3 x 2 grid, row 0 north: [100, 200, 300] / [-50, 0, 50], stored as deltas (left neighbour; first column: above).
    let deltas: [Int16] = [100, 100, 100, -150, 50, 50]
    var body = Data()
    for v in deltas { let u = UInt16(bitPattern: v); body.append(UInt8(u & 0xff)); body.append(UInt8(u >> 8)) }
    let packed = try (body as NSData).compressed(using: .zlib) as Data
    var file = Data("MGGT".utf8)
    func put<T>(_ v: T) { withUnsafeBytes(of: v) { file.append(contentsOf: $0) } }
    put(UInt32(1).littleEndian)
    for d in [-80.002, 27.000, -80.000, 27.001] { put(d.bitPattern.littleEndian) }
    put(UInt32(3).littleEndian); put(UInt32(2).littleEndian)
    file.append(packed)
    let t = try #require(TerrainGrid.decodeFine(file))
    #expect(t.width == 3 && t.height == 2)
    #expect(t.centimeters == [100, 200, 300, -50, 0, 50])
    #expect(t.west == -80.002 && t.north == 27.001)
    #expect(abs(t.meters(at: Coordinate(lat: 27.0005, lng: -80.0015)) - 0.625) < 1e-6)
    #expect(TerrainGrid.decodeFine(Data("nope".utf8)) == nil)
}
