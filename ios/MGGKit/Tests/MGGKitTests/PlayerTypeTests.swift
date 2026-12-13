import Foundation
import Testing
@testable import MGGKit

/// Member/guest and the server's admin flag on /api/me (owner, 2026-12-13).
struct PlayerTypeTests {
    @Test func meCarriesPlayerTypeAndAdminFlag() throws {
        let json = #"{"user":{"id":"u1","email":"a@b.c","full_name":"A","player_type":"guest","is_admin":true,"has_password":false}}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        #expect(me.user?.player_type == "guest")
        #expect(me.user?.is_admin == true)
        #expect(me.user?.has_password == false)
    }

    @Test func olderServerWithoutTheFieldsStillDecodes() throws {
        let json = #"{"user":{"id":"u1","email":"a@b.c"}}"#
        let me = try JSONDecoder().decode(MeResponse.self, from: Data(json.utf8))
        #expect(me.user?.player_type == nil)
        #expect(me.user?.is_admin == nil)
    }

    @Test func playerTypeValuesMatchTheServer() {
        #expect(PlayerType.member.rawValue == "member")
        #expect(PlayerType.guest.rawValue == "guest")
    }

    @Test func statsReadMemberGuestCounts() throws {
        let json = #"{"total":3,"today":0,"signups_by_week":[],"by_type":{"member":2,"guest":1}}"#
        let u = try JSONDecoder().decode(AdminStats.Users.self, from: Data(json.utf8))
        #expect(u.by_type?["member"] == 2)
    }
}
