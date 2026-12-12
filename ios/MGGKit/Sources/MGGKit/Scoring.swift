import Foundation

// Putts, handicap strokes and net scores. The Worker only stores strokes per hole, so putts and the
// handicap index live on the device (see ios/STATUS.json); everything here is plain math so both apps
// and the tests can share it.

public enum Putts {
    /// Putts can't be negative or more than the strokes on the hole. `nil` means "not recorded".
    public static func clamp(_ putts: Int?, strokes: Int?) -> Int? {
        guard let putts else { return nil }
        guard let strokes else { return nil }
        return max(0, min(putts, strokes))
    }
}

public enum Handicap {
    /// The World Handicap System allows indexes from +10 (written -10 here) up to 54.0.
    public static let indexRange: ClosedRange<Double> = -10...54

    /// Strokes the golfer gets for a round of `holeCount` holes. Without the course's slope and rating
    /// this is the index rounded (half of it for nine holes), the same as a course with slope 113.
    public static func playingHandicap(index: Double, holeCount: Int) -> Int {
        let i = min(max(index, indexRange.lowerBound), indexRange.upperBound)
        return Int((holeCount <= 9 ? i / 2 : i).rounded())
    }

    /// Handicap strokes on each hole, handed out by hole handicap (stroke index): the hardest hole
    /// gets the first stroke. Over the number of holes, the hardest holes get a second, and so on.
    /// A plus handicap (negative) gives strokes back on the easiest holes first.
    public static func strokes(playingHandicap: Int, holes: [Hole]) -> [Int: Int] {
        let ranked = holes.sorted { ($0.handicap, $0.number) < ($1.handicap, $1.number) }
        var result = Dictionary(uniqueKeysWithValues: holes.map { ($0.number, 0) })
        guard !ranked.isEmpty, playingHandicap != 0 else { return result }
        let n = ranked.count
        let total = abs(playingHandicap)
        let order = playingHandicap > 0 ? ranked : ranked.reversed()
        let sign = playingHandicap > 0 ? 1 : -1
        for (i, hole) in order.enumerated() {
            let extra = i < total % n ? 1 : 0
            result[hole.number] = sign * (total / n + extra)
        }
        return result
    }
}

/// One finished (or in-progress) round's numbers: gross, net, putts, against par, by nine.
public struct RoundSummary: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var holesPlayed: Int
        public var gross: Int
        public var par: Int
        /// `nil` when no handicap is known.
        public var net: Int?
        /// `nil` when no putts were recorded on these holes.
        public var putts: Int?
        public var puttsHoles: Int
        public var toPar: Int { gross - par }
        public var netToPar: Int? { net.map { $0 - par } }
    }

    public var roundType: RoundType
    /// Holes the handicap strokes are spread over (all 18, or one nine).
    public var holesInPlay: [Int]
    public var playingHandicap: Int?
    /// Handicap strokes per hole number.
    public var strokesReceived: [Int: Int]
    public var total: Part
    public var front: Part?
    public var back: Part?

    /// - Parameters:
    ///   - type: the round the golfer started. `open`/`partial` are worked out from the scored holes.
    ///   - handicapIndex: the golfer's index, or `nil` to skip net scores.
    public init(course: Course, type: RoundType, strokes: [Int: Int], putts: [Int: Int], handicapIndex: Double?) {
        let resolved: RoundType = switch type {
        case .all18, .front9, .back9: type
        default: strokes.isEmpty ? .all18 : RoundType.classify(playedHoles: strokes.keys)
        }
        let inPlay: [Int] = switch resolved {
        case .front9: Array(1...9)
        case .back9: Array(10...18)
        default:
            // A loose nine or partial round: still nine-hole strokes if every hole is on one side.
            if !strokes.isEmpty, strokes.keys.allSatisfy({ $0 <= 9 }), strokes.count <= 9 { Array(1...9) }
            else if !strokes.isEmpty, strokes.keys.allSatisfy({ $0 >= 10 }), strokes.count <= 9 { Array(10...18) }
            else { Array(1...18) }
        }
        roundType = resolved
        holesInPlay = inPlay
        let holes = inPlay.compactMap { course.hole($0) }
        let hcp = handicapIndex.map { Handicap.playingHandicap(index: $0, holeCount: holes.count) }
        let received = hcp.map { Handicap.strokes(playingHandicap: $0, holes: holes) } ?? [:]
        playingHandicap = hcp
        strokesReceived = received

        func part(_ numbers: some Sequence<Int>) -> Part? {
            let scored = numbers.filter { strokes[$0] != nil }
            guard !scored.isEmpty else { return nil }
            let gross = scored.reduce(0) { $0 + strokes[$1]! }
            let par = scored.reduce(0) { $0 + (course.hole($1)?.par ?? 0) }
            let net = hcp == nil ? nil : gross - scored.reduce(0) { $0 + (received[$1] ?? 0) }
            let puttHoles = scored.filter { putts[$0] != nil }
            let puttTotal = puttHoles.isEmpty ? nil : puttHoles.reduce(0) { $0 + putts[$1]! }
            return Part(holesPlayed: scored.count, gross: gross, par: par, net: net, putts: puttTotal, puttsHoles: puttHoles.count)
        }
        total = part(1...18) ?? Part(holesPlayed: 0, gross: 0, par: 0, net: hcp == nil ? nil : 0, putts: nil, puttsHoles: 0)
        front = part(1...9)
        back = part(10...18)
    }

    /// Net score on one hole, if it has a score and a handicap is known.
    public func net(hole: Int, strokes: Int?) -> Int? {
        guard let strokes, playingHandicap != nil else { return nil }
        return strokes - (strokesReceived[hole] ?? 0)
    }

    /// "E", "+3", "-2".
    public static func toParText(_ d: Int) -> String { d == 0 ? "E" : d > 0 ? "+\(d)" : "\(d)" }
}

/// A finished round kept on the phone so its summary can be opened again (the server keeps strokes only).
public struct FinishedRound: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var finishedAt: Date
    public var type: RoundType
    public var tee: TeeKind
    public var strokes: [Int: Int]
    public var putts: [Int: Int]
    public var handicapIndex: Double?
    /// Shots tracked by the Watch, by hole (kept on this phone only; nil for rounds saved before shot tracking).
    public var shots: [Int: [TrackedShot]]?
    /// When the round started (nil for rounds saved before this was kept).
    public var startedAt: Date?
    /// Weather during the round, e.g. "82° · Partly cloudy · wind 9 mph".
    public var weather: String?
    /// True when this round set a new best score for its kind (18 holes, front 9, back 9) on this phone.
    public var personalBest: Bool?

    public init(id: UUID = UUID(), finishedAt: Date = .now, type: RoundType, tee: TeeKind,
                strokes: [Int: Int], putts: [Int: Int], handicapIndex: Double?, shots: [Int: [TrackedShot]]? = nil,
                startedAt: Date? = nil, weather: String? = nil, personalBest: Bool? = nil) {
        self.id = id; self.finishedAt = finishedAt; self.type = type; self.tee = tee
        self.strokes = strokes; self.putts = putts; self.handicapIndex = handicapIndex; self.shots = shots
        self.startedAt = startedAt; self.weather = weather; self.personalBest = personalBest
    }

    public func summary(course: Course) -> RoundSummary {
        RoundSummary(course: course, type: type, strokes: strokes, putts: putts, handicapIndex: handicapIndex)
    }
}
