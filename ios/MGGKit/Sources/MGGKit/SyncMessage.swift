import Foundation

/// What the iPhone shares with the Watch (WatchConnectivity application context), so the Watch can
/// talk to the Worker on its own and stay on the same hole and round.
public struct SyncState: Codable, Equatable, Sendable {
    public var token: String?
    public var tee: TeeKind
    public var roundPlayerId: String?
    public var roundId: String?
    public var currentHole: Int
    public var scores: [Int: Int]
    /// Clubs picked for Watch-tracked shots on the phone (newer field: older Watches ignore it, and
    /// states from older phones decode with nil).
    public var clubPicks: [ClubPick]?

    public init(token: String?, tee: TeeKind, roundPlayerId: String?, roundId: String?, currentHole: Int, scores: [Int: Int],
                clubPicks: [ClubPick]? = nil) {
        self.token = token; self.tee = tee; self.roundPlayerId = roundPlayerId; self.roundId = roundId
        self.currentHole = currentHole; self.scores = scores; self.clubPicks = clubPicks
    }

    public func dictionary() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["state": data]
    }

    public init?(dictionary: [String: Any]) {
        guard let data = dictionary["state"] as? Data, let s = try? JSONDecoder().decode(SyncState.self, from: data) else { return nil }
        self = s
    }
}

/// A score entered on the Watch, sent back to the iPhone (which also saves it to the Worker).
/// `putts` is optional and newer: older phones ignore the extra key, and messages without it decode
/// with `putts == nil`, so either side can be updated first.
public struct WatchScore: Codable, Equatable, Sendable {
    public var hole: Int
    public var strokes: Int
    public var putts: Int?
    public init(hole: Int, strokes: Int, putts: Int? = nil) { self.hole = hole; self.strokes = strokes; self.putts = putts }
    public func dictionary() -> [String: Any] {
        var d: [String: Any] = ["hole": hole, "strokes": strokes]
        if let putts { d["putts"] = putts }
        return d
    }
    public init?(dictionary: [String: Any]) {
        guard let h = dictionary["hole"] as? Int, let s = dictionary["strokes"] as? Int else { return nil }
        hole = h; strokes = s; putts = dictionary["putts"] as? Int
    }
}
