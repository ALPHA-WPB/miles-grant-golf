import Foundation
import Testing
@testable import MGGKit

@Suite struct SunPositionTests {
    /// Miles Grant, Stuart FL.
    let lat = 27.148, lng = -80.178

    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    @Test func noonInWinterIsLowInTheSouth() {
        // Solar noon there in mid-December is about 12:20 EST (17:20 UTC); the sun is about 39.5 degrees up.
        let s = SunPosition.at(lat: lat, lng: lng, date: date("2026-12-13T17:20:00Z"))
        #expect(abs(s.azimuth - 180) < 4)
        #expect(abs(s.elevation - 39.6) < 1.5)
    }

    @Test func morningSunIsInTheEastAndNightIsBelow() {
        let morning = SunPosition.at(lat: lat, lng: lng, date: date("2026-12-13T14:00:00Z"))   // 9 AM EST
        #expect(morning.azimuth > 120 && morning.azimuth < 160)
        #expect(morning.elevation > 15 && morning.elevation < 30)
        let night = SunPosition.at(lat: lat, lng: lng, date: date("2026-12-14T04:00:00Z"))
        #expect(night.elevation < 0)
        #expect(SunPosition.light(lat: lat, lng: lng, date: date("2026-12-14T04:00:00Z")).elevation == 45)
    }

    @Test func summerNoonIsNearlyOverhead() {
        let s = SunPosition.at(lat: lat, lng: lng, date: date("2026-06-21T17:25:00Z"))
        #expect(s.elevation > 83)
    }
}
