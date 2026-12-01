import Testing
import Foundation
@testable import MGGKit

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func snap(hole: Int = 1, middle: Int = 400, live: Bool = true, at offset: TimeInterval = 0) -> ComplicationSnapshot {
    ComplicationSnapshot(hole: hole, par: 4, yardages: GreenYardages(front: middle - 15, middle: middle, back: middle + 15),
                         live: live, updated: t0.addingTimeInterval(offset))
}

@Test func complicationPublishRules() {
    let old = snap()
    #expect(ComplicationSnapshot.shouldPublish(old, over: nil))
    #expect(ComplicationSnapshot.shouldPublish(snap(hole: 2, at: 1), over: old))        // new hole: right away
    #expect(ComplicationSnapshot.shouldPublish(snap(live: false, at: 1), over: old))    // left the course
    #expect(!ComplicationSnapshot.shouldPublish(snap(middle: 397, at: 60), over: old))  // GPS jitter
    #expect(!ComplicationSnapshot.shouldPublish(snap(middle: 380, at: 5), over: old))   // too soon
    #expect(ComplicationSnapshot.shouldPublish(snap(middle: 380, at: 25), over: old))   // walked 20 yds
}

@Test func complicationStalenessAndStorage() throws {
    let s = snap()
    #expect(!s.isStale(at: t0.addingTimeInterval(3600)))
    #expect(s.isStale(at: t0.addingTimeInterval(4 * 3600)))

    let suite = "mgg-complication-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(ComplicationSnapshot.load(from: defaults) == nil)
    s.save(to: defaults)
    #expect(ComplicationSnapshot.load(from: defaults) == s)
    #expect(s.front == 385 && s.back == 415)
}
