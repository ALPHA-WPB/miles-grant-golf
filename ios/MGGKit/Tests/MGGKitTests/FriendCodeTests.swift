import Testing
import Foundation
@testable import MGGKit

@Test func friendLinksAreRead() {
    let code = "u1a2b3c4d5e6f7g8h9i0j1k2"
    #expect(FriendLinkTarget.parse("mggolf://friend/\(code)") == .friend(code))
    #expect(FriendLinkTarget.parse("https://www.milesgrant.golf/api/invite/\(code)") == .friend(code))
    #expect(FriendLinkTarget.parse("  \(code)\n") == .friend(code))
    #expect(FriendLinkTarget.parse("mggolf://join/ab12") == .joinRound("AB12"))
    #expect(FriendLinkTarget.parse("ab12") == .joinRound("AB12"))
    #expect(FriendLinkTarget.parse("https://example.com/api/invite/\(code)/x") == nil)
    #expect(FriendLinkTarget.parse("https://www.milesgrant.golf/play") == nil)
    #expect(FriendLinkTarget.parse("mggolf://friend/short") == nil)
    #expect(FriendLinkTarget.parse("hello there") == nil)
    #expect(FriendLinkTarget.parse(FriendLinkTarget.joinRound("ZX9Q").url.absoluteString) == .joinRound("ZX9Q"))
}

@Test func roundCardDecodesAndTotals() throws {
    let json = #"{"round":{"id":"r1","status":"in_progress","round_type":"open","join_code":"AB12"},"players":[{"round_player_id":"p1","user_id":"u1","tee_selection":"White","name":"Pat","me":true,"holes":[{"hole":1,"strokes":5,"putts":2},{"hole":2,"strokes":4,"putts":null}]},{"round_player_id":"p2","user_id":"u2","name":"Lee","me":false,"holes":[]}]}"#
    let c = try JSONDecoder().decode(RoundCard.self, from: Data(json.utf8))
    #expect(c.players[0].total == 9)
    #expect(c.players[0].strokes(2) == 4)
    #expect(c.players[1].strokes(1) == nil)
    #expect(c.round.join_code == "AB12")
}
