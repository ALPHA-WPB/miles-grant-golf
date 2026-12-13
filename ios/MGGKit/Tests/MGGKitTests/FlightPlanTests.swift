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

@Test func flightIsStraightAndClearOnEveryHole() throws {
    let course = try #require(course3D)
    var report: [String] = []
    for hole in Course.bundled().holes {
        let frame = LocalFrame(origin: Coordinate(lat: (hole.tee(.mens).coordinate.lat + hole.green.lat) / 2,
                                                  lng: (hole.tee(.mens).coordinate.lng + hole.green.lng) / 2))
        let trees = FlightPlan.trees(in: course, frame: frame) { terrain?.meters(at: $0) ?? 0 }
        let path = FlightPlan.plan(hole: hole, course: course, terrain: terrain, frame: frame, trees: trees)
        let bad = FlightPlan.conflicts(path, trees: trees, margin: 1)
        #expect(bad.isEmpty, "hole \(hole.number): \(bad.count) samples inside a tree, first at \(bad.first.map { "\($0.point)" } ?? "")")
        for (p, z) in zip(path.xy, path.z) {
            let g = terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0
            #expect(z - g >= 2.4, "hole \(hole.number) too low")
        }
        // Straight (owner, list 4): one gentle bend at most, and no swerves.
        let turn = FlightPlan.turning(path)
        let deg = 180 / Double.pi
        #expect(turn.total * deg < 75, "hole \(hole.number) turns \(turn.total * deg) degrees in all")
        #expect(turn.maxIn20m * deg < 30, "hole \(hole.number) turns \(turn.maxIn20m * deg) degrees within 20 m")
        // Ends 30 m short of the pin, heading straight at it.
        let hover = simd_distance(path.xy.last!, path.pin)
        #expect(hover > 22 && hover < 45, "hole \(hole.number) hovers \(hover) m from the pin")
        let n = path.xy.count
        let heading = simd_normalize(path.xy[n - 1] - path.xy[n - 6]), toPin = simd_normalize(path.pin - path.xy[n - 1])
        #expect(simd_dot(heading, toPin) > 0.995, "hole \(hole.number) is not heading at the pin at the end")
        // One full circle round the green, starting and ending where the flight ends.
        var swept = 0.0
        for k in 1..<path.orbitXY.count {
            let a = path.orbitXY[k - 1] - path.pin, b = path.orbitXY[k] - path.pin
            swept += atan2(a.x * b.y - a.y * b.x, simd_dot(a, b))
        }
        #expect(abs(abs(swept) - 2 * .pi) < 0.2, "hole \(hole.number) orbit sweeps \(swept) rad")
        #expect(path.orbitXY.first == path.xy.last && path.orbitXY.last == path.xy.last)
        let clear = FlightPlan.leastClearance(path, trees: trees)
        let over = zip(path.xy, path.z).map { p, z in z - (terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0) }.max() ?? 0
        report.append(String(format: "hole %2d: %4.0f m, turns %3.0f deg in all, at most %3.0f deg in 20 m, least tree room %4.1f m, highest %4.1f m up",
                             hole.number, path.s.last ?? 0, turn.total * deg, turn.maxIn20m * deg, clear, over))
    }
    print(report.joined(separator: "\n"))
}

@Test func flightClimbsOverATreeOnTheLine() {
    // A straight 300 m hole due north with a wide oak right on the line: fly straight over it, never round it.
    let oak = FlightTree(at: SIMD2(0, 150), ground: 0, height: 14, radius: 6, palm: false)
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 300), spine: [], greenRadius: 12, trees: [oak]) { _ in 0 }
    #expect(path.xy.allSatisfy { abs($0.x) < 0.01 })
    #expect(FlightPlan.conflicts(path, trees: [oak], margin: 1).isEmpty)
    let over = zip(path.xy, path.z).filter { abs($0.0.y - 150) < 1 }.map(\.1)
    #expect(over.allSatisfy { $0 > oak.top + 2 })
    // Back down to 30 ft before the green.
    #expect(abs(path.z.last! - FlightPlan.cruise) < 0.6)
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
    // A big oak just ahead of the tee, right on the line: start high enough to see past it, then come down.
    let oak = FlightTree(at: SIMD2(0, 25), ground: 0, height: 16, radius: 9, palm: false)
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 400), spine: [], greenRadius: 12, trees: [oak]) { _ in 0 }
    #expect(path.z[0] > FlightPlan.cruise + 3)
    let mid = path.z[path.z.count / 2]
    #expect(abs(mid - FlightPlan.cruise) < 0.6)
    #expect(FlightPlan.conflicts(path, trees: [oak], margin: 1).isEmpty)
}

@Test func openTeeViewStartsAtCruiseHeight() {
    let path = FlightPlan.plan(tee: SIMD2(0, 0), green: SIMD2(0, 350), spine: [], greenRadius: 12, trees: []) { _ in 0 }
    #expect(path.startLift == 0)
    #expect(path.z.allSatisfy { abs($0 - FlightPlan.cruise) < 0.01 })
    #expect(abs(simd_distance(path.xy.last!, path.pin) - FlightPlan.orbitRadius) < 2)
}
