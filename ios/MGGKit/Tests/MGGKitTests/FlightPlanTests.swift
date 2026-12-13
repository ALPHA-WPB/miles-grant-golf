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
        // About 30 ft (9 m) up the whole way down the hole (P4); only the start may be higher, to see past trees
        // behind the tee, and it comes down over the first third.
        for (i, (p, z)) in zip(path.xy, path.z).enumerated() {
            let g = terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0
            #expect(z - g >= 2.4, "hole \(hole.number) too low")
            let f = Double(i) / Double(path.xy.count - 1)
            if path.threaded, f > 0.34 {
                #expect(z - g <= FlightPlan.cruise + 1.6, "hole \(hole.number) flies too high: \(z - g) m at \(f)")
                #expect(z - g >= FlightPlan.cruise - 2.0, "hole \(hole.number) flies too low: \(z - g) m at \(f)")
            }
        }
        #expect(path.startLift <= FlightPlan.maxStartLift)
        // Smooth: no sudden turns between samples.
        for i in 2..<path.xy.count {
            let a = path.xy[i - 1] - path.xy[i - 2], b = path.xy[i] - path.xy[i - 1]
            guard simd_length(a) > 0.05, simd_length(b) > 0.05 else { continue }
            let turn = acos(max(-1, min(1, simd_dot(simd_normalize(a), simd_normalize(b)))))
            #expect(turn < 0.35, "hole \(hole.number) turns \(turn) rad at sample \(i)")
        }
        // Hovers about 100 ft (30 m) from the pin, then one full circle round it.
        let hover = simd_distance(path.xy.last!, path.pin)
        #expect(hover > 22 && hover < 45, "hole \(hole.number) hovers \(hover) m from the pin")
        #expect(path.orbitXY.count == FlightPlan.orbitCount)
        var swept = 0.0
        for k in 1..<path.orbitXY.count {
            let a = path.orbitXY[k - 1] - path.pin, b = path.orbitXY[k] - path.pin
            swept += atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))
        }
        #expect(abs(abs(swept) - 2 * .pi) < 0.2, "hole \(hole.number) orbit sweeps \(swept) rad")
        let radii = path.orbitXY.dropFirst(path.orbitXY.count / 5).map { simd_distance($0, path.pin) }.sorted()
        #expect(radii[radii.count / 2] > 20 && radii.last! < 46, "hole \(hole.number) orbit radius \(radii[radii.count / 2]) m")
    }
}

@Test func flightGoesBetweenTwoTreesOnTheLine() {
    // A straight 300 m hole due north, with a wide oak right on the line and another 20 m to its left.
    let oak1 = FlightTree(at: SIMD2(0, 150), ground: 0, height: 10, radius: 5, palm: false)
    let oak2 = FlightTree(at: SIMD2(-20, 150), ground: 0, height: 10, radius: 5, palm: false)
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 300), spine: [], greenRadius: 12, trees: [oak1, oak2]) { _ in 0 }
    #expect(path.threaded)
    #expect(FlightPlan.conflicts(path, trees: [oak1, oak2], margin: FlightPlan.clearance - 0.5).isEmpty)
    #expect(path.z.allSatisfy { $0 < FlightPlan.cruise + 1 })   // around the trees, not over them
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

@Test func startRisesOverTreesBlockingTheTeeViewThenComesDown() {
    // A big oak just ahead of the tee, right on the line: from 9 m up its crown fills the view down the hole.
    let oak = FlightTree(at: SIMD2(0, 25), ground: 0, height: 16, radius: 9, palm: false)
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 400), spine: [], greenRadius: 12, trees: [oak]) { _ in 0 }
    #expect(path.startLift > 0)
    #expect(path.z[0] > FlightPlan.cruise + 3)
    let mid = path.z[path.z.count / 2]
    #expect(abs(mid - FlightPlan.cruise) < 0.6)
    #expect(FlightPlan.conflicts(path, trees: [oak], margin: 1).isEmpty)
    // Comes down smoothly: never climbs again after the start.
    for i in 1..<path.z.count { #expect(path.z[i] <= path.z[i - 1] + 0.05) }
}

@Test func openTeeViewStartsAtCruiseHeight() {
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 350), spine: [], greenRadius: 12, trees: []) { _ in 0 }
    #expect(path.startLift == 0)
    #expect(path.z.allSatisfy { abs($0 - FlightPlan.cruise) < 0.01 })
    #expect(abs(simd_distance(path.xy.last!, path.pin) - FlightPlan.orbitRadius) < 2)
}
