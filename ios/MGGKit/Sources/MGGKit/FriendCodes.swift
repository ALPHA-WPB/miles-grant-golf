import Foundation

/// Friends by code and playing together (owner, list 4 item 12; server: worker/friendcode.js).
public struct FriendCode: Codable, Sendable, Equatable {
    /// Goes in "My golf code" and is what Add nearby sends between phones.
    public var code: String
    /// The "Text an invite" link; also what the QR holds, so the iPhone Camera opens it.
    public var url: String
    public var name: String
    public init(code: String, url: String, name: String) { self.code = code; self.url = url; self.name = name }
}

public struct FriendByCodeResult: Codable, Sendable {
    public struct Friend: Codable, Sendable { public var id: String; public var name: String }
    public var status: String
    public var friend: Friend?
}

/// GET /api/rounds/:id/card: everyone's scores in a shared round.
public struct RoundCard: Codable, Sendable, Equatable {
    public struct Hole: Codable, Sendable, Equatable { public var hole: Int; public var strokes: Int; public var putts: Int? }
    public struct Player: Codable, Sendable, Equatable, Identifiable {
        public var round_player_id: String
        public var name: String
        public var me: Bool
        public var holes: [Hole]
        public var id: String { round_player_id }
        public var total: Int { holes.reduce(0) { $0 + $1.strokes } }
        public func strokes(_ hole: Int) -> Int? { holes.first { $0.hole == hole }?.strokes }
    }
    public var round: Round
    public var players: [Player]
}

/// What a scanned QR, a tapped link or a typed code means.
public enum FriendLinkTarget: Equatable, Sendable {
    /// Someone's golf code: add them as a friend.
    case friend(String)
    /// A round's join code: play in that round.
    case joinRound(String)

    /// Reads `mggolf://friend/<code>`, `mggolf://join/<CODE>`, `https://…/api/invite/<code>` or a bare golf code.
    public static func parse(_ text: String) -> FriendLinkTarget? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let codeChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
        func isCode(_ s: String, _ range: ClosedRange<Int>) -> Bool {
            range.contains(s.count) && s.unicodeScalars.allSatisfy { codeChars.contains($0) }
        }
        if let u = URL(string: t), let scheme = u.scheme?.lowercased() {
            let parts = u.pathComponents.filter { $0 != "/" }
            if scheme == "mggolf" {
                // mggolf://friend/<code>: the host is "friend", the code the first path part.
                let kind = u.host?.lowercased() ?? parts.first?.lowercased()
                let value = u.host == nil ? parts.dropFirst().first : parts.first
                guard let value else { return nil }
                if kind == "friend", isCode(value, 20...40) { return .friend(value) }
                if kind == "join", isCode(value, 4...8) { return .joinRound(value.uppercased()) }
                return nil
            }
            if scheme == "https" || scheme == "http" {
                guard parts.count == 3, parts[0] == "api", parts[1] == "invite", isCode(parts[2], 20...40) else { return nil }
                return .friend(parts[2])
            }
        }
        if isCode(t, 20...40) { return .friend(t) }
        if isCode(t, 4...8), t.allSatisfy({ $0.isLetter || $0.isNumber }) { return .joinRound(t.uppercased()) }
        return nil
    }

    public var url: URL {
        switch self {
        case .friend(let c): URL(string: "mggolf://friend/\(c)")!
        case .joinRound(let c): URL(string: "mggolf://join/\(c)")!
        }
    }
}

extension APIClient {
    public func myFriendCode() async throws -> FriendCode { try await send("/api/friends/code") }
    public func addFriend(code: String) async throws -> FriendByCodeResult {
        try await send("/api/friends/code", method: "POST", body: ["code": code])
    }
    public func joinRound(code: String, tee: String) async throws -> CreateRoundResponse {
        try await send("/api/rounds/join", method: "POST", body: ["joinCode": code, "teeSelection": tee])
    }
    public func roundCard(id: String) async throws -> RoundCard { try await send("/api/rounds/\(id)/card") }
}
