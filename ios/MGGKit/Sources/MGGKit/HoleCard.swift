import Foundation

/// One hole's score as kept on the phone and the Watch (synced both ways). The website's server stores strokes only;
/// putts, penalties, fairway hit and green in regulation stay on the devices.
public struct HoleCard: Codable, Equatable, Sendable {
    public var hole: Int
    public var strokes: Int
    public var putts: Int?
    public var penalties: Int
    /// Nil on par 3s (no fairway to hit) or when unknown.
    public var fairwayHit: Bool?
    public var greenInRegulation: Bool?
    /// When this hole was last edited (either device). The newest edit wins.
    public var editedAt: Date

    public init(hole: Int, strokes: Int, putts: Int? = nil, penalties: Int = 0, fairwayHit: Bool? = nil,
                greenInRegulation: Bool? = nil, editedAt: Date) {
        self.hole = hole; self.strokes = strokes; self.putts = putts; self.penalties = penalties
        self.fairwayHit = fairwayHit; self.greenInRegulation = greenInRegulation; self.editedAt = editedAt
    }

    public static let maxStrokes = 20
}

/// Works out a hole's score from what the Watch tracked: strokes = shots + penalties (putts are shots on the green);
/// fairway hit = the tee shot on a par 4/5 ended in the fairway; green in regulation = on the green in par - 2 strokes.
public enum AutoScore {
    public struct Guess: Equatable, Sendable {
        public var strokes: Int
        public var putts: Int
        public var fullShots: Int
        public var penalties: Int
        public var fairwayHit: Bool?
        public var greenInRegulation: Bool?

        /// "3 shots + 2 putts" (+ "+ 1 penalty").
        public var breakdown: String {
            var parts = ["\(fullShots) shot\(fullShots == 1 ? "" : "s")"]
            if putts > 0 { parts.append("\(putts) putt\(putts == 1 ? "" : "s")") }
            if penalties > 0 { parts.append("\(penalties) penalt\(penalties == 1 ? "y" : "ies")") }
            return parts.joined(separator: " + ")
        }
    }

    /// `shots` on the hole in order (each `location` is where it was hit from); `holedAt` is where the ball ended
    /// (the pin) once the hole is over.
    public static func guess(shots: [TrackedShot], penalties: Int, hole: Hole, geometry: HoleGeometry?) -> Guess {
        let putts = shots.filter { $0.kind == .putt }.count
        let other = shots.count - putts
        let strokes = shots.count + penalties
        var fairway: Bool?
        if hole.par >= 4, let geometry, shots.count >= 2 {
            // The tee shot ended where the second shot was hit from.
            fairway = geometry.isOnFairway(shots[1].location) || geometry.isOnGreen(shots[1].location)
        }
        var gir: Bool?
        if !shots.isEmpty {
            let onGreen: (TrackedShot) -> Bool = { s in s.kind == .putt || (geometry?.isOnGreen(s.location) ?? false) }
            if let i = shots.firstIndex(where: onGreen) {
                // Strokes taken before the first shot from the green (penalties count; assume they came before).
                gir = i + penalties <= hole.par - 2
            } else {
                // Holed from off the green: in regulation if holed in par - 1 or fewer (it was "on" before that).
                gir = strokes <= hole.par - 1
            }
        }
        return Guess(strokes: max(1, strokes), putts: putts, fullShots: other, penalties: penalties,
                     fairwayHit: fairway, greenInRegulation: gir)
    }
}

/// The round's cards on one device, merged with the other device's (newest edit per hole wins), plus which holes have
/// already been posted to the server (so the phone and the Watch never double-post).
public struct RoundCards: Codable, Equatable, Sendable {
    /// The server's round player id when signed in; a local id for guest rounds.
    public var roundKey: String?
    public var cards: [Int: HoleCard] = [:]
    /// "roundKey#hole" -> strokes posted. Shared between devices.
    public var posted: [String: Int] = [:]

    public init(roundKey: String? = nil) { self.roundKey = roundKey }

    public mutating func set(_ card: HoleCard) {
        if let old = cards[card.hole], old.editedAt > card.editedAt { return }
        cards[card.hole] = card
    }

    /// Cards and posted marks from the other device for the same round: newest edit wins per hole; posted marks add up.
    /// A different round replaces everything.
    @discardableResult
    public mutating func merge(_ other: RoundCards) -> Bool {
        let before = self
        if other.roundKey != nil, other.roundKey != roundKey {
            if roundKey == nil || isOlder(than: other) {
                self = other
                return self != before
            }
            return false
        }
        for (h, c) in other.cards {
            if let mine = cards[h], mine.editedAt >= c.editedAt { continue }
            cards[h] = c
        }
        for (k, v) in other.posted where posted[k] == nil || cards[Self.hole(fromKey: k) ?? 0]?.strokes == v {
            posted[k] = v
        }
        return self != before
    }

    /// The other side's round is newer (it was started later: its newest edit is after all of ours).
    func isOlder(than other: RoundCards) -> Bool {
        let mine = cards.values.map(\.editedAt).max() ?? .distantPast
        let theirs = other.cards.values.map(\.editedAt).max() ?? .distantPast
        return theirs >= mine
    }

    static func key(_ round: String, _ hole: Int) -> String { "\(round)#\(hole)" }
    static func hole(fromKey k: String) -> Int? { k.split(separator: "#").last.flatMap { Int($0) } }

    /// Holes whose latest strokes haven't been posted for this round (needs the server's round player id).
    public func toPost(roundPlayerId: String?) -> [HoleCard] {
        guard let rp = roundPlayerId else { return [] }
        return cards.values.filter { posted[Self.key(rp, $0.hole)] != $0.strokes }.sorted { $0.hole < $1.hole }
    }

    public mutating func markPosted(roundPlayerId: String, hole: Int, strokes: Int) {
        posted[Self.key(roundPlayerId, hole)] = strokes
    }

    public func isPosted(roundPlayerId: String?, hole: Int) -> Bool {
        guard let rp = roundPlayerId, let c = cards[hole] else { return false }
        return posted[Self.key(rp, hole)] == c.strokes
    }

    public var strokes: [Int: Int] { cards.mapValues(\.strokes) }
    public var putts: [Int: Int] { cards.compactMapValues(\.putts) }

    /// "+3 today" style.
    public func toPar(course: Course) -> Int? {
        guard !cards.isEmpty else { return nil }
        return cards.values.reduce(0) { $0 + $1.strokes - (course.hole($1.hole)?.par ?? 4) }
    }
}
