import Foundation

// Shapes returned by the Cloudflare Worker (`worker/*.js`). Field names match the D1 columns.

public struct User: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var email: String
    public var full_name: String?
    public var avatar_url: String?
    /// Not sent by the Worker yet (no handicap column in D1). Read here so the apps pick it up if the
    /// website profile ever gains one; until then the golfer enters their index in the Me tab.
    public var handicap_index: Double?
    /// "member" or "guest" (owner, 2026-12-13); nil until the golfer has answered.
    public var player_type: String?
    /// Set by the server from its own admin list (GET /api/me); the apps never hold that list.
    public var is_admin: Bool?
    public var has_password: Bool?
    public var displayName: String { full_name ?? email.components(separatedBy: "@").first ?? "Golfer" }
}

public struct MeResponse: Codable, Sendable { public var user: User? }

public enum RoundType: String, Codable, CaseIterable, Sendable {
    case open, all18, front9, back9, nine, partial

    /// Works out what a finished round was from which holes have scores:
    /// all 18, a clean front or back nine, otherwise a partial round.
    public static func classify(playedHoles holes: some Sequence<Int>) -> RoundType {
        let played = Set(holes)
        if played.count >= 18 { return .all18 }
        if played.count == 9, played.isSubset(of: Set(1...9)) { return .front9 }
        if played.count == 9, played.isSubset(of: Set(10...18)) { return .back9 }
        return .partial
    }
}

public struct Round: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var creator_id: String?
    public var status: String
    public var round_type: String
    public var join_code: String?
    public var start_time: String?
    public var end_time: String?
}

public struct RoundPlayer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var round_id: String
    public var user_id: String
    public var tee_selection: String?
}

public struct CreateRoundResponse: Codable, Sendable {
    public var round: Round
    public var roundPlayer: RoundPlayer
}

public struct Score: Codable, Hashable, Sendable {
    public var id: String
    public var round_player_id: String
    public var hole_number: Int
    public var strokes: Int?
}

public struct LeaderboardEntry: Codable, Hashable, Sendable, Identifiable {
    public var user_id: String
    public var full_name: String
    public var rounds_played: Int
    public var total_strokes: Int
    public var avg_score: Double
    public var id: String { user_id }
}

public struct Leaderboard: Codable, Sendable {
    public var eighteen: [LeaderboardEntry]
    public var nine: [LeaderboardEntry]
}

public struct Pin: Codable, Hashable, Sendable {
    public var hole: Int
    public var lat: Double
    public var lng: Double
    public var accuracy_m: Double?
    public var set_at: String?
    public var coordinate: Coordinate { Coordinate(lat: lat, lng: lng) }
}

public struct PinsResponse: Codable, Sendable { public var pins: [Pin] }

public struct Strike: Codable, Hashable, Sendable {
    /// Strike time, milliseconds since 1970.
    public var t: Double
    /// Miles from the course.
    public var mi: Double
    /// Compass bearing from the course, degrees.
    public var brg: Double
    public var date: Date { Date(timeIntervalSince1970: t / 1000) }
}

public struct LightningResponse: Codable, Sendable {
    public var ok: Bool
    public var checkedAt: Double?
    public var dataThrough: Double?
    public var windowMinutes: Double?
    public var strikes: [Strike]?
    public var error: String?
}

public struct APIErrorBody: Codable, Sendable { public var error: String? }
