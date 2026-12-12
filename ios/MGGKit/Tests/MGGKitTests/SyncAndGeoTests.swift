import Testing
import Foundation
@testable import MGGKit

// Phone ↔ Watch messages must survive either side being updated first.

@Test func syncStateRoundTrips() throws {
    let picks = [ClubPick(shotId: "s1", club: nil, at: Date(timeIntervalSince1970: 1_800_000_000))]
    let s = SyncState(token: "t", tee: .champ, roundPlayerId: "rp", roundId: "r", currentHole: 12,
                      scores: [1: 4, 12: 3], clubPicks: picks)
    let back = try #require(SyncState(dictionary: s.dictionary()))
    #expect(back == s)
}

@Test func syncStateFromOlderPhoneHasNoClubPicks() throws {
    // What a phone built before shot tracking sends: no clubPicks key.
    let old = #"{"tee":"mens","currentHole":3,"scores":{}}"#
    let s = try #require(SyncState(dictionary: ["state": Data(old.utf8)]))
    #expect(s.clubPicks == nil)
    #expect(s.token == nil && s.roundId == nil)
    #expect(s.currentHole == 3 && s.tee == .mens && s.scores.isEmpty)
}

@Test func syncStateRejectsJunk() {
    #expect(SyncState(dictionary: [:]) == nil)
    #expect(SyncState(dictionary: ["state": "not data"]) == nil)
    #expect(SyncState(dictionary: ["state": Data("{}".utf8)]) == nil)
}

@Test func watchScoreDictionary() {
    #expect(WatchScore(hole: 4, strokes: 5).dictionary().keys.sorted() == ["hole", "strokes"])
    let withPutts = WatchScore(hole: 4, strokes: 5, putts: 2)
    #expect(WatchScore(dictionary: withPutts.dictionary()) == withPutts)
    #expect(WatchScore(dictionary: ["hole": 4]) == nil)
    #expect(WatchScore(dictionary: ["hole": "4", "strokes": 5]) == nil)
}

// GPS math.

@Test func geoYardsKnownDistances() {
    let a = Coordinate(lat: 27.2, lng: -80.25)
    #expect(Geo.yards(a, a) == 0)
    // One thousandth of a degree of latitude ≈ 111.2 m ≈ 121.6 yd anywhere.
    let north = Coordinate(lat: 27.201, lng: -80.25)
    #expect(abs(Geo.yards(a, north) - 121.6) < 0.5)
    // Symmetric.
    #expect(abs(Geo.yards(a, north) - Geo.yards(north, a)) < 1e-9)
    // Longitude shrinks with cos(latitude).
    let east = Coordinate(lat: 27.2, lng: -80.249)
    #expect(abs(Geo.yards(a, east) - 121.6 * cos(27.2 * .pi / 180)) < 0.5)
}

@Test func geoBearingCompassPoints() {
    let a = Coordinate(lat: 27.2, lng: -80.25)
    func b(_ dLat: Double, _ dLng: Double) -> Double { Geo.bearing(a, Coordinate(lat: a.lat + dLat, lng: a.lng + dLng)) }
    #expect(abs(b(0.001, 0)) < 0.01)
    #expect(abs(b(0, 0.001) - 90) < 0.01)
    #expect(abs(b(-0.001, 0) - 180) < 0.01)
    #expect(abs(b(0, -0.001) - 270) < 0.01)
    let ne = b(0.001, 0.001)
    #expect(ne > 0 && ne < 90)
    // Always 0..<360.
    #expect((0..<360).contains(b(0.0005, -0.002)))
}

@Test func strikeTimeIsMilliseconds() {
    let s = Strike(t: 1_800_000_000_000, mi: 8.5, brg: 200)
    #expect(s.date == Date(timeIntervalSince1970: 1_800_000_000))
}

@Test func roundTypeOddMixesArePartial() {
    // Nine holes that straddle the turn are not a front or back nine.
    #expect(RoundType.classify(playedHoles: [5, 6, 7, 8, 9, 10, 11, 12, 13]) == .partial)
    #expect(RoundType.classify(playedHoles: Array(10...18)) == .back9)
    #expect(RoundType.classify(playedHoles: Array(1...17)) == .partial)
}
