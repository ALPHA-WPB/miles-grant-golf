import Foundation
import Testing
@testable import MGGKit

@Suite struct UsageLogTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func keepsOnlyPointsOnTheCourse() {
        var log = UsageLog()
        let ok1 = log.addPoint(lat: 27.1482, lng: -80.1782, hole: 7, at: t0)
        #expect(ok1)
        let home = log.addPoint(lat: 27.2000, lng: -80.1782, hole: 7, at: t0.addingTimeInterval(120))   // off course
        #expect(!home)
        #expect(log.points.count == 1)
        #expect(log.points[0].lat == 27.1482 && log.points[0].hole == 7)
    }

    @Test func onePointAMinuteUnlessTheHoleChanges() {
        var log = UsageLog()
        let ok2 = log.addPoint(lat: 27.148, lng: -80.178, hole: 1, at: t0)
        #expect(ok2)
        let ok3 = log.addPoint(lat: 27.148, lng: -80.178, hole: 1, at: t0.addingTimeInterval(30))
        #expect(!ok3)
        let ok4 = log.addPoint(lat: 27.148, lng: -80.178, hole: 2, at: t0.addingTimeInterval(31), force: true)
        #expect(ok4)
        let ok5 = log.addPoint(lat: 27.148, lng: -80.178, hole: 2, at: t0.addingTimeInterval(95))
        #expect(ok5)
        #expect(log.points.count == 3)
    }

    @Test func batchesStayWithinTheServersLimitsAndClearWhenSent() {
        var log = UsageLog()
        for i in 0..<150 { log.addPoint(lat: 27.148, lng: -80.178, hole: 3, at: t0.addingTimeInterval(Double(i) * 60)) }
        for _ in 0..<70 { log.addEvent("view_from_here", hole: 3) }
        log.addEvent("Bad Name!")
        let b = try! #require(log.nextBatch(appVersion: "1.0"))
        #expect(b.points.count == 120 && b.events.count == 60)
        log.sent(b)
        #expect(log.points.count == 30 && log.events.count == 10)
        let c = try! #require(log.nextBatch(appVersion: "1.0"))
        log.sent(c)
        #expect(log.isEmpty && log.nextBatch(appVersion: nil) == nil)
    }

    @Test func eventsEncodeAsTheServerReadsThem() throws {
        let b = UsageBatch(points: [.init(lat: 27.1, lng: -80.1, hole: nil)], events: [.init(name: "app_open", hole: nil)], appVersion: "2")
        let s = String(decoding: try JSONEncoder().encode(b), as: UTF8.self)
        #expect(s.contains("\"points\"") && s.contains("\"events\"") && s.contains("\"app_open\"") && s.contains("\"appVersion\""))
    }
}
