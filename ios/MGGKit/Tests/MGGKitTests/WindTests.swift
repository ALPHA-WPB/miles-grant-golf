import Testing
import Foundation
@testable import MGGKit

@Test func windLinesFollowTheHole() {
    // Hole plays due north (tee at bottom, green at top of the map).
    let north = 0.0
    func v(_ from: Double) -> (Double, Double) {
        let r = Wind(mph: 10, fromDegrees: from).screenVector(mapHeading: north)
        return ((r.dx * 1000).rounded() / 1000, (r.dy * 1000).rounded() / 1000)
    }
    #expect(v(180) == (0, -1))   // from the south = helping, lines flow up toward the green
    #expect(v(0) == (0, 1))      // from the north = into you, lines flow down
    #expect(v(270) == (1, 0))    // from the west = left to right
    #expect(v(90) == (-1, 0))    // from the east = right to left

    // A south wind on a hole that plays due east blows toward the north, which is to the left on that map.
    let east = Wind(mph: 10, fromDegrees: 180).screenVector(mapHeading: 90)
    #expect((east.dx * 1000).rounded() / 1000 == -1)
    #expect(Wind(mph: 10, fromDegrees: 180).relativeDescription(holeBearing: 0) == "Helping")
    #expect(Wind(mph: 10, fromDegrees: 270).relativeDescription(holeBearing: 0) == "Left to right")
    #expect(Wind(mph: 0.4, fromDegrees: 270).relativeDescription(holeBearing: 0) == "Calm")
    #expect(Wind(mph: 25, fromDegrees: 0).lineSpeed > Wind(mph: 5, fromDegrees: 0).lineSpeed)
}

@Test func windArrowAndGroundVector() {
    func r(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
    // From the south blows north: ground vector points north.
    let s = Wind(mph: 10, fromDegrees: 180).groundVector
    #expect(r(s.east) == 0 && r(s.north) == 1)
    // From the west blows east.
    let w = Wind(mph: 10, fromDegrees: 270).groundVector
    #expect(r(w.east) == 1 && r(w.north) == 0)
    // Arrow relative to a hole playing due east (heading 90).
    #expect(r(Wind(mph: 10, fromDegrees: 270).arrowDegrees(heading: 90)) == 0)    // helping
    #expect(r(Wind(mph: 10, fromDegrees: 90).arrowDegrees(heading: 90)) == 180)   // into you
    #expect(r(Wind(mph: 10, fromDegrees: 0).arrowDegrees(heading: 90)) == 90)     // blowing south = left to right
    #expect(r(Wind(mph: 10, fromDegrees: 180).arrowDegrees(heading: 90)) == 270)  // blowing north = right to left
    #expect(Wind(mph: 20, fromDegrees: 0).streakSpeed > Wind(mph: 2, fromDegrees: 0).streakSpeed)
}

@Test func windDecodesOpenMeteo() throws {
    let json = #"{"current":{"time":"2026-11-30T14:00","wind_speed_10m":12.4,"wind_direction_10m":95}}"#
    let w = try Wind.decode(Data(json.utf8))
    #expect(w == Wind(mph: 12.4, fromDegrees: 95))
}
