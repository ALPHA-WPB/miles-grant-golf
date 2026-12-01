import Testing
import Foundation
@testable import MGGKit

// Shots below play due north (bearing 0) unless said otherwise.

@Test func playsLikeFlatCalmIsTheActualDistance() throws {
    let p = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: 0, wind: nil, shotBearing: 0, temperatureF: nil))
    #expect(p.yards == 150 && p.adjustment == 0)
    #expect(p.breakdown.isEmpty && p.aimHint == nil)
    // Chips and putts get nothing.
    #expect(PlaysLike.compute(distanceYards: 20, elevationDeltaMeters: 3, wind: nil, shotBearing: 0, temperatureF: nil) == nil)
    // Nor does a whole par 5 from the tee: that's more than one shot.
    #expect(PlaysLike.compute(distanceYards: 480, elevationDeltaMeters: 3, wind: nil, shotBearing: 0, temperatureF: nil) == nil)
}

@Test func playsLikeElevation() throws {
    // 4 m up = 4.4 yd up: +4.
    let up = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: 4, wind: nil, shotBearing: 0, temperatureF: nil))
    #expect(up.elevation == 4 && up.yards == 154 && up.breakdown == ["+4 uphill"])
    // 10 m down = 10.9 yd down, at 0.9 per yard: −10.
    let down = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: -10, wind: nil, shotBearing: 0, temperatureF: nil))
    #expect(down.elevation == -10 && down.yards == 140 && down.breakdown == ["−10 downhill"])
    // Unknown ground: no elevation part at all.
    let unknown = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: nil, shotBearing: 0, temperatureF: nil))
    #expect(unknown.elevation == nil && unknown.yards == 150)
}

@Test func playsLikeWindAlongTheLine() throws {
    // 10 mph from the north on a shot north = straight into you: +1%/mph = +15 on 150.
    let into = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 0), shotBearing: 0, temperatureF: nil))
    #expect(into.wind == 15 && into.yards == 165 && into.breakdown == ["+15 into the wind"])
    #expect(into.aimHint == nil)
    // 10 mph from the south = helping: −0.5%/mph = −7.5, rounds to −8.
    let help = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 180), shotBearing: 0, temperatureF: nil))
    #expect(help.wind == -8 && help.yards == 142 && help.breakdown == ["−8 wind helping"])
    // Quartering: 10 mph from the north-east on a shot north is ~7.1 mph into you: +11 on 150.
    let quarter = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 45), shotBearing: 0, temperatureF: nil))
    #expect(quarter.wind == 11)
}

@Test func playsLikeCrosswindIsAnAimHint() throws {
    // From the west on a shot north blows left to right: ball drifts right, so aim left; distance unchanged.
    let lr = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 270), shotBearing: 0, temperatureF: nil))
    #expect(lr.wind == 0 && lr.yards == 150)
    #expect(lr.aimHint == "Aim 7 yds left")
    let rl = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 90), shotBearing: 0, temperatureF: nil))
    #expect(rl.aimHint == "Aim 7 yds right")
    // A light breeze across a short shot isn't worth a hint.
    let light = try #require(PlaysLike.compute(distanceYards: 80, elevationDeltaMeters: nil, wind: Wind(mph: 3, fromDegrees: 270), shotBearing: 0, temperatureF: nil))
    #expect(light.aimHint == nil)
    // Shot east (90) with wind from the north blows the ball right: aim left.
    let east = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: Wind(mph: 10, fromDegrees: 0), shotBearing: 90, temperatureF: nil))
    #expect(east.aimHint == "Aim 7 yds left")
}

@Test func playsLikeTemperature() throws {
    // 50 °F on 150 yds: 20 °F colder than 70 = +2.
    let cold = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: nil, shotBearing: 0, temperatureF: 50))
    #expect(cold.temperature == 2 && cold.breakdown == ["+2 cold (50°F)"])
    // 90 °F on 150: −2.
    let hot = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: nil, shotBearing: 0, temperatureF: 90))
    #expect(hot.temperature == -2 && hot.breakdown == ["−2 warm (90°F)"])
    // 74 °F: rounds to 0 and is left out of the breakdown.
    let mild = try #require(PlaysLike.compute(distanceYards: 150, elevationDeltaMeters: nil, wind: nil, shotBearing: 0, temperatureF: 74))
    #expect(mild.temperature == 0 && mild.breakdown.isEmpty)
}

@Test func playsLikeAllTogetherAddsUp() throws {
    let p = try #require(PlaysLike.compute(distanceYards: 150.4, elevationDeltaMeters: 3.5, wind: Wind(mph: 6, fromDegrees: 20), shotBearing: 0, temperatureF: 60))
    // 3.83 yd up → +4; head 6·cos20 = 5.64 mph → +8.5 → +8 (150.4·5.64% = 8.48); 10 °F cold → +1.
    #expect(p.actualYards == 150)
    #expect(p.breakdown == ["+4 uphill", "+8 into the wind", "+1 cold (60°F)"])
    #expect(p.yards == 163)
    #expect(p.aimHint == nil)   // 6·sin20 = 2.05 mph across → 1.4 yd
}

@Test func windComponentsAndTemperatureDecode() throws {
    let c = Wind(mph: 10, fromDegrees: 0).components(shotBearing: 0)
    #expect((c.headMph * 1000).rounded() == 10000 && abs(c.crossMph) < 1e-9)
    let json = #"{"current":{"wind_speed_10m":8,"wind_direction_10m":200,"temperature_2m":64.5}}"#
    #expect(try Wind.decode(Data(json.utf8)) == Wind(mph: 8, fromDegrees: 200, temperatureF: 64.5))
}

@Test func terrainHeightDifferenceIsNilOffTheGrid() {
    // 3 x 3 grid: west column 0 m, middle 1 m, east 2 m.
    let g = TerrainGrid(west: 0, south: 0, east: 0.002, north: 0.002, width: 3, height: 3,
                        centimeters: [0, 100, 200, 0, 100, 200, 0, 100, 200])
    let d = g.heightDifference(from: Coordinate(lat: 0.001, lng: 0.0005), to: Coordinate(lat: 0.001, lng: 0.0015))
    #expect(d.map { ($0 * 100).rounded() } == 100)
    #expect(g.heightDifference(from: Coordinate(lat: 0.001, lng: 0.0005), to: Coordinate(lat: 0.001, lng: 0.01)) == nil)
}

/// The real LiDAR ground bundled in the iPhone app, read from the repo.
private func realTerrain() -> TerrainGrid? {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../MilesGrantGolf/terrain.mggt").standardized
    return (try? Data(contentsOf: url)).flatMap(TerrainGrid.decodeFine)
}

@Test func playsLikeOnTheRealCourse() throws {
    let terrain = try #require(realTerrain())
    let course = Course.bundled()
    var checked = 0
    for hole in course.holes {
        let tee = hole.tee(.mens).coordinate
        // From the tee on par 3s; from 150 yds out (on the tee-to-green line) on the longer holes.
        let t = min(1, 150 / Geo.yards(tee, hole.green))
        let spot = Coordinate(lat: hole.green.lat + (tee.lat - hole.green.lat) * t, lng: hole.green.lng + (tee.lng - hole.green.lng) * t)
        let p = try #require(PlaysLike.compute(from: spot, to: hole.green, terrain: terrain, wind: nil))
        checked += 1
        // Florida: tee-to-green height changes are a few meters at most, never wild.
        let dm = try #require(p.elevationDeltaMeters)
        #expect(abs(dm) < 8, "hole \(hole.number): \(dm) m")
        #expect(abs(p.yards - p.actualYards) <= 9)
    }
    #expect(checked == 18)
}
