import XCTest
@testable import MGGKit

final class WatchScoreTests: XCTestCase {
    func testPuttsRoundTrip() {
        let s = WatchScore(hole: 4, strokes: 5, putts: 2)
        XCTAssertEqual(WatchScore(dictionary: s.dictionary()), s)
    }

    func testNoPuttsLeavesKeyOut() {
        let d = WatchScore(hole: 4, strokes: 5).dictionary()
        XCTAssertNil(d["putts"])
        XCTAssertEqual(WatchScore(dictionary: d)?.putts, nil)
    }

    func testOldMessageWithoutPuttsStillDecodes() {
        let s = WatchScore(dictionary: ["hole": 9, "strokes": 3])
        XCTAssertEqual(s, WatchScore(hole: 9, strokes: 3))
    }
}
