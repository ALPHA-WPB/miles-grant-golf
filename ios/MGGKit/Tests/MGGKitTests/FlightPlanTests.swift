import Testing
import Foundation
import simd
@testable import MGGKit

/// The app's bundled course (ios/MilesGrantGolf/course3d.json and the 1 m ground, terrain.mggt).
private let appFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appending(path: "MilesGrantGolf")
private let course3D: Course3D? = (try? Data(contentsOf: appFolder.appending(path: "course3d.json"))).flatMap { try? Course3D.decode($0) }
private let terrain: TerrainGrid? = (try? Data(contentsOf: appFolder.appending(path: "terrain.mggt"))).flatMap(TerrainGrid.decodeFine)
    ?? course3D?.terrain

@Test func flightThreadsTheTreesOnEveryHole() throws {
    let course = try #require(course3D)
    for hole in Course.bundled().holes {
        let frame = LocalFrame(origin: Coordinate(lat: (hole.tee(.mens).coordinate.lat + hole.green.lat) / 2,
                                                  lng: (hole.tee(.mens).coordinate.lng + hole.green.lng) / 2))
        let trees = FlightPlan.trees(in: course, frame: frame) { terrain?.meters(at: $0) ?? 0 }
        let path = FlightPlan.plan(hole: hole, course: course, terrain: terrain, frame: frame, trees: trees)
        let bad = FlightPlan.conflicts(path, trees: trees, margin: 1)
        #expect(bad.isEmpty, "hole \(hole.number): \(bad.count) samples inside a tree, first at \(bad.first.map { "\($0.point)" } ?? "")")
        // Low the whole way down the hole (no flying over the treetops), never under the grass.
        for (p, z) in zip(path.xy, path.z) {
            let g = terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0
            #expect(z - g >= 2.4, "hole \(hole.number) too low")
            if path.threaded { #expect(z - g <= 9, "hole \(hole.number) flies too high: \(z - g) m") }
        }
        // Smooth: no sudden turns between samples.
        for i in 2..<path.xy.count {
            let a = path.xy[i - 1] - path.xy[i - 2], b = path.xy[i] - path.xy[i - 1]
            guard simd_length(a) > 0.05, simd_length(b) > 0.05 else { continue }
            let turn = acos(max(-1, min(1, simd_dot(simd_normalize(a), simd_normalize(b)))))
            #expect(turn < 0.35, "hole \(hole.number) turns \(turn) rad at sample \(i)")
        }
        // Ends at the green and goes most of the way round the pin.
        #expect(simd_distance(path.xy.last!, path.pin) < 40)
        #expect(path.orbitXY.count == FlightPlan.orbitCount)
    }
}

@Test func flightGoesBetweenTwoTreesOnTheLine() {
    // A straight 300 m hole due north, with a wide oak right on the line and another 20 m to its left.
    let oak1 = FlightTree(at: SIMD2(0, 150), ground: 0, height: 10, radius: 5, palm: false)
    let oak2 = FlightTree(at: SIMD2(-20, 150), ground: 0, height: 10, radius: 5, palm: false)
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 300), spine: [], greenRadius: 12, trees: [oak1, oak2]) { _ in 0 }
    #expect(path.threaded)
    #expect(FlightPlan.conflicts(path, trees: [oak1, oak2], margin: FlightPlan.clearance - 0.5).isEmpty)
    #expect(path.z.allSatisfy { $0 < 6 })          // around the trees, not over them
    // It passes the oaks on the open right-hand side.
    let near = path.xy.min { abs($0.y - 150) < abs($1.y - 150) }!
    #expect(near.x > 5)
}

@Test func palmsOnlyNeedTrunkRoomAtEyeHeight() {
    let palm = FlightTree(at: SIMD2(0, 0), ground: 0, height: 12, radius: 3, palm: true)
    #expect(!palm.inCrownBand(4))
    #expect(palm.keepOut(at: 4, extra: 0) < 0.5)
    #expect(palm.inCrownBand(10))
}

@Test func treePicksMatchTheWebsite() {
    // treeRand is a pure 32-bit hash: same answer for the same spot every time, spread over 0..1.
    let a = TreeForms.rand(-80.2511, 27.1503, 31), b = TreeForms.rand(-80.2511, 27.1503, 31)
    #expect(a == b && a >= 0 && a < 1)
    var kinds = Set<String>()
    for i in 0..<400 { kinds.insert(TreeForms.palmKind(lng: -80.25 + Double(i) * 0.00037, lat: 27.15 + Double(i % 17) * 0.0004, height: 7.8).rawValue) }
    #expect(kinds.count >= 7)
    let big = TreeForms.broadleafForm(lng: -80.25, lat: 27.15, radius: 8, height: 12)
    #expect(big == .banyan || big == .oak_spread)
}
