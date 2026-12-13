import Foundation

// Shapes for the accounts API (worker/account.js, admin.js, api.js `roundHistory`, pins.js `requestPin`).

/// Whether a golfer is a Miles Grant member or a guest (owner, 2026-12-13).
public enum PlayerType: String, Codable, Sendable, CaseIterable {
    case member, guest
    public var label: String { self == .member ? "Member" : "Guest" }
}

public struct AuthResponse: Codable, Sendable { public var token: String; public var user: User }

/// A shot as sent with a score and returned in the history.
public struct ShotUpload: Codable, Hashable, Sendable {
    public var from: Coordinate
    public var to: Coordinate
    public var yards: Int
    public var club: String?
    public init(from: Coordinate, to: Coordinate, yards: Int, club: String? = nil) {
        self.from = from; self.to = to; self.yards = yards; self.club = club
    }
}

public struct HistoryHole: Codable, Hashable, Sendable {
    public var hole: Int
    public var strokes: Int?
    public var putts: Int?
    public var shots: [ShotUpload]?
    public init(hole: Int, strokes: Int?, putts: Int?, shots: [ShotUpload]?) {
        self.hole = hole; self.strokes = strokes; self.putts = putts; self.shots = shots
    }
}

/// A finished round with its holes (GET /api/rounds/history).
public struct HistoryRound: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var round_type: String
    public var start_time: String?
    public var end_time: String?
    public var tee_selection: String?
    public var holes: [HistoryHole]
    public var total: Int
    public init(id: String, round_type: String, start_time: String?, end_time: String?, tee_selection: String?, holes: [HistoryHole], total: Int) {
        self.id = id; self.round_type = round_type; self.start_time = start_time; self.end_time = end_time
        self.tee_selection = tee_selection; self.holes = holes; self.total = total
    }
    public var round: Round { Round(id: id, creator_id: nil, status: "completed", round_type: round_type, join_code: nil, start_time: start_time, end_time: end_time) }
}

public struct AccountSettings: Codable, Hashable, Sendable {
    public var notify_weather: Bool
    public var notify_stats: Bool
    public var notify_friends: Bool
    public var club_tracking: Bool
    public init(notify_weather: Bool = true, notify_stats: Bool = true, notify_friends: Bool = true, club_tracking: Bool = false) {
        self.notify_weather = notify_weather; self.notify_stats = notify_stats
        self.notify_friends = notify_friends; self.club_tracking = club_tracking
    }
}

public struct FriendLink: Codable, Hashable, Sendable, Identifiable {
    public struct Person: Codable, Hashable, Sendable { public var id: String; public var full_name: String; public var avatar_url: String? }
    public var id: String
    public var status: String
    public var incoming: Bool
    public var friend: Person
}

public struct FriendScore: Codable, Hashable, Sendable, Identifiable {
    public struct Summary: Codable, Hashable, Sendable { public var rounds: Int; public var avg: Double; public var best: Int }
    public var user_id: String
    public var full_name: String
    public var me: Bool
    public var last_played: String?
    public var eighteen: Summary?
    public var nine: Summary?
    public var id: String { user_id }
}

public struct FriendAddResult: Codable, Sendable { public var ok: Bool; public var status: String }

public struct PinRequestResult: Codable, Sendable { public var status: String }

public struct AdminStats: Codable, Sendable {
    public struct Users: Codable, Sendable {
        public var total: Int; public var today: Int; public var signups_by_week: [KeyCount]
        public var by_type: [String: Int]?
    }
    public struct KeyCount: Codable, Sendable, Hashable { public var key: String; public var count: Int }
    public struct WeekPlayers: Codable, Sendable, Hashable { public var week: String; public var members: Int; public var guests: Int }
    public struct DayRounds: Codable, Sendable, Hashable { public var day: String; public var members: Int?; public var guests: Int? }
    public struct Last30: Codable, Sendable { public var member_players: Int; public var member_rounds: Int; public var guest_devices: Int; public var guest_rounds: Int }
    public struct Hour: Codable, Sendable, Hashable { public var hour: Int; public var count: Int }
    public struct HoleAvg: Codable, Sendable, Hashable { public var hole: Int; public var avg_strokes: Double; public var scores: Int }
    public struct Method: Codable, Sendable, Hashable { public var provider: String; public var users: Int }
    public struct Push: Codable, Sendable { public var devices: Int; public var alerts_on: Int }
    public struct Version: Codable, Sendable, Hashable { public var version: String; public var devices: Int }
    public var users: Users
    public var players_by_week: [WeekPlayers]
    public var rounds_by_day: [DayRounds]
    public var last_30_days: Last30
    public var rounds_completed_all_time: Int
    public var busy_hours_et: [Hour]
    public var hole_averages: [HoleAvg]
    public var sign_in_methods: [Method]
    public var push: Push
    public var app_versions: [Version]
    public var os_versions: [Version]
    public var pending_pin_requests: Int
    public var unread_messages: Int

    // Added 2026-12-13 (all optional: an older server simply leaves them out).
    public struct HoleCount: Codable, Sendable, Hashable { public var hole: Int; public var n: Int }
    public struct Feature: Codable, Sendable, Hashable { public var name: String; public var uses: Int; public var by_members: Int? }
    public struct Weekday: Codable, Sendable, Hashable { public var weekday: Int; public var rounds: Int }
    public struct Active: Codable, Sendable { public var last_7_days: Int?; public var last_30_days: Int? }
    public struct Repeat: Codable, Sendable { public var repeat_players: Int?; public var players: Int? }
    public struct Status: Codable, Sendable, Hashable { public var status: String?; public var n: Int }
    public var busiest_holes_30d: [HoleCount]?
    public var feature_use_30d: [Feature]?
    public var rounds_by_weekday_90d: [Weekday]?
    public var average_round_minutes: Double?
    public var active_members: Active?
    public var repeat_players: Repeat?
    public var rounds_by_status: [Status]?
    public var usage_map_points: Int?
    /// Accounts by member / guest / unknown (admins left out), and how many admins were left out of every number.
    public var admins_excluded: Int?
}

/// One member for Admin > Members (GET /api/admin/members).
public struct AdminMember: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String?
    public var email: String?
    public var joined: String?
    public var last_seen: String?
    public var sign_in: [String]?
    public var rounds: Int?
    public var rounds_completed: Int?
    public var last_played: String?
    public var holes_scored: Int?
    public var avg_strokes_per_hole: Double?
    public var avg_putts_per_hole: Double?
    public var friends: Int?
    public var app_version: String?
    public var ios_version: String?
    public var alerts_on: Bool?
    public var player_type: String?
    public var is_admin: Bool?
}

/// The anonymous usage heat map (GET /api/admin/heatmap): counts per grid cell, no names.
public struct AdminHeatmap: Codable, Sendable {
    public struct Cell: Codable, Sendable, Hashable { public var lat: Double; public var lng: Double; public var count: Int }
    public struct HolePoints: Codable, Sendable, Hashable { public var hole: Int; public var points: Int }
    public var days: Int
    public var hole: Int?
    public var cell_m: Double
    public var total_points: Int
    public var by_hole: [HolePoints]
    public var cells: [Cell]
}

/// What the app sends to POST /api/usage: on-course points and feature-use events, nothing that names anyone.
public struct UsageBatch: Codable, Sendable, Equatable {
    public struct Point: Codable, Sendable, Equatable { public var lat: Double; public var lng: Double; public var hole: Int?
        public init(lat: Double, lng: Double, hole: Int?) { self.lat = lat; self.lng = lng; self.hole = hole } }
    public struct Event: Codable, Sendable, Equatable { public var name: String; public var hole: Int?
        public init(name: String, hole: Int?) { self.name = name; self.hole = hole } }
    public var points: [Point]
    public var events: [Event]
    public var appVersion: String?
    public init(points: [Point], events: [Event], appVersion: String?) { self.points = points; self.events = events; self.appVersion = appVersion }
    public var isEmpty: Bool { points.isEmpty && events.isEmpty }
}

public struct AdminPinRequest: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var hole: Int
    public var lat: Double
    public var lng: Double
    public var accuracy_m: Double?
    public var created_at: String?
}

public struct AdminMessage: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String?
    public var reply_to: String?
    public var message: String
    public var created_at: String?
    public var read_at: String?
}

extension APIClient {
    struct OK: Decodable { let ok: Bool? }

    // MARK: Email + password

    public func passwordRegister(email: String, password: String, name: String, playerType: PlayerType? = nil) async throws -> User {
        var body = ["email": email, "password": password, "name": name]
        if let playerType { body["playerType"] = playerType.rawValue }
        let r: AuthResponse = try await send("/api/auth/password/register", method: "POST", body: body)
        tokens.save(r.token)
        return r.user
    }

    /// Member or guest, asked once (Google/Apple sign-ups and older accounts answer after signing in).
    public func setPlayerType(_ type: PlayerType) async throws {
        let _: OK = try await send("/api/me/player-type", method: "PUT", body: ["playerType": type.rawValue])
    }

    /// Changes your display name (1–40 characters). Returns the updated account.
    public func setDisplayName(_ name: String) async throws -> User {
        struct R: Decodable { var user: User }
        let r: R = try await send("/api/me/name", method: "PUT", body: ["name": name])
        return r.user
    }

    public func passwordLogin(email: String, password: String) async throws -> User {
        let r: AuthResponse = try await send("/api/auth/password/login", method: "POST", body: ["email": email, "password": password])
        tokens.save(r.token)
        return r.user
    }

    public func passwordResetRequest(email: String) async throws {
        let _: OK = try await send("/api/auth/password/reset-request", method: "POST", body: ["email": email])
    }

    public func passwordReset(email: String, code: String, password: String) async throws -> User {
        let r: AuthResponse = try await send("/api/auth/password/reset", method: "POST", body: ["email": email, "code": code, "password": password])
        tokens.save(r.token)
        return r.user
    }

    // MARK: Scores, history

    public func saveScore(roundPlayerId: String, hole: Int, strokes: Int, putts: Int?, shots: [ShotUpload]?) async throws -> Score {
        struct Body: Encodable { let roundPlayerId: String; let holeNumber: Int; let strokes: Int; let putts: Int?; let shots: [ShotUpload]? }
        return try await send("/api/scores", method: "PUT", body: Body(roundPlayerId: roundPlayerId, holeNumber: hole, strokes: strokes, putts: putts, shots: shots))
    }

    public func roundHistoryDetail(limit: Int = 100) async throws -> [HistoryRound] {
        try await send("/api/rounds/history?limit=\(limit)")
    }

    // MARK: Settings, friends

    public func settings() async throws -> AccountSettings { try await send("/api/me/settings") }
    public func saveSettings(_ s: AccountSettings) async throws -> AccountSettings { try await send("/api/me/settings", method: "PUT", body: s) }

    public func friends() async throws -> [FriendLink] { try await send("/api/friends") }
    public func addFriend(email: String) async throws -> FriendAddResult { try await send("/api/friends", method: "POST", body: ["email": email]) }
    public func acceptFriend(id: String) async throws { let _: OK = try await send("/api/friends/\(id)/accept", method: "POST") }
    public func removeFriend(id: String, block: Bool = false) async throws {
        let _: OK = try await send("/api/friends/\(id)" + (block ? "?block=1" : ""), method: "DELETE")
    }
    public func friendScores() async throws -> [FriendScore] { try await send("/api/friends/scores") }

    // MARK: Pins, guests, push

    /// "Request new pin": anyone on the green; guests send the anonymous device id instead of signing in.
    public func requestPin(hole: Int, at spot: Coordinate, accuracyMeters: Double?, deviceId: String?) async throws -> PinRequestResult {
        struct Body: Encodable { let lat: Double; let lng: Double; let accuracy_m: Double?; let deviceId: String? }
        return try await send("/api/pins/\(hole)/request", method: "POST",
                              body: Body(lat: spot.lat, lng: spot.lng, accuracy_m: accuracyMeters, deviceId: deviceId))
    }

    public func guestPing(deviceId: String, event: String, hole: Int?, appVersion: String?, osVersion: String?) async {
        struct Body: Encodable { let deviceId: String; let event: String; let hole: Int?; let appVersion: String?; let osVersion: String? }
        let _: OK? = try? await send("/api/guest/ping", method: "POST",
                                     body: Body(deviceId: deviceId, event: event, hole: hole, appVersion: appVersion, osVersion: osVersion))
    }

    public func registerPush(token: String, environment: PushEnvironment, alertsEnabled: Bool = true, playing: Bool?,
                             appVersion: String?, osVersion: String?) async throws {
        struct Body: Encodable {
            let token: String; let env: String; let platform: String; let alertsEnabled: Bool
            let playing: Bool?; let appVersion: String?; let osVersion: String?
        }
        let _: [String: Bool] = try await send("/api/push/register", method: "POST",
                                               body: Body(token: token, env: environment.rawValue, platform: "ios", alertsEnabled: alertsEnabled,
                                                          playing: playing, appVersion: appVersion, osVersion: osVersion))
    }

    // MARK: Admin

    public func adminStats() async throws -> AdminStats { try await send("/api/admin/stats") }
    public func adminMembers() async throws -> [AdminMember] { try await send("/api/admin/members") }
    /// `days` 30, 90 or 365; `hole` nil for the whole course.
    public func adminHeatmap(days: Int, hole: Int?, cell: Int = 6) async throws -> AdminHeatmap {
        try await send("/api/admin/heatmap?days=\(days)&cell=\(cell)" + (hole.map { "&hole=\($0)" } ?? ""))
    }
    /// Sends one batch of anonymous usage (auth header added when signed in). Throws on failure so the caller can
    /// keep the batch for the next try.
    public func postUsage(_ batch: UsageBatch) async throws {
        let _: OK = try await send("/api/usage", method: "POST", body: batch)
    }
    public func adminPinRequests() async throws -> [AdminPinRequest] { try await send("/api/admin/pin-requests") }
    public func reviewPinRequest(id: String, approve: Bool) async throws {
        let _: OK = try await send("/api/admin/pin-requests/\(id)/\(approve ? "approve" : "reject")", method: "POST")
    }
    public func adminMessages(markRead: Bool) async throws -> [AdminMessage] {
        try await send("/api/admin/messages" + (markRead ? "?markRead=1" : ""))
    }
}
