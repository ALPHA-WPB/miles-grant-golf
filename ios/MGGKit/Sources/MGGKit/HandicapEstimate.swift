import Foundation

/// An unofficial handicap index worked out from the rounds in the app (owner, list 4 item 6), the World Handicap System
/// way: score differentials from the most recent 20 eighteen-hole scores (two nines make one), then the average of the
/// best few. The app has no course rating or slope for Miles Grant yet, so each differential is the adjusted score
/// minus par at slope 113: close to an official index, not the same. Official posting is through GHIN.
public enum HandicapEstimate {
    public struct Result: Sendable, Equatable {
        public var index: Double
        /// How many differentials counted, out of how many.
        public var used: Int
        public var of: Int
        public var differentials: [Double]
    }

    /// One played round: strokes by hole number, newest first in the list given to `compute`.
    public typealias Card = [Int: Int]

    /// WHS table: how many of the lowest differentials count, and the adjustment, by how many there are.
    static func rule(_ n: Int) -> (count: Int, adjust: Double)? {
        switch n {
        case ..<3: nil
        case 3: (1, -2)
        case 4: (1, -1)
        case 5: (1, 0)
        case 6: (2, -1)
        case 7...8: (2, 0)
        case 9...11: (3, 0)
        case 12...14: (4, 0)
        case 15...16: (5, 0)
        case 17...18: (6, 0)
        case 19: (7, 0)
        default: (8, 0)
        }
    }

    /// Adjusted gross for one hole: never more than net double bogey (par + 2 + strokes received), or par + 5 with no
    /// index yet.
    static func adjusted(_ strokes: Int, hole: Hole, received: Int?) -> Int {
        min(strokes, received.map { hole.par + 2 + $0 } ?? hole.par + 5)
    }

    /// `cards` newest first. Full 18-hole cards count on their own; nine-hole cards (front or back, all nine holes
    /// scored) are paired with the next nine-hole card into one score. Anything else is left out.
    public static func compute(cards: [Card], holes: [Hole], currentIndex: Double? = nil) -> Result? {
        let byNumber = Dictionary(uniqueKeysWithValues: holes.map { ($0.number, $0) })
        let received = currentIndex.map { Handicap.strokes(playingHandicap: Handicap.playingHandicap(index: $0, holeCount: 18), holes: holes) }
        func diff(_ card: Card) -> Double {
            var total = 0, par = 0
            for (n, s) in card { guard let h = byNumber[n] else { continue }; total += adjusted(s, hole: h, received: received?[n]); par += h.par }
            return Double(total - par)
        }
        var diffs: [Double] = []
        var pendingNine: Card?
        for c in cards where diffs.count < 20 {
            let front = (1...9).allSatisfy { c[$0] != nil }, back = (10...18).allSatisfy { c[$0] != nil }
            if front && back { diffs.append(diff(c)); continue }
            guard c.count == 9, front || back else { continue }
            if let p = pendingNine { diffs.append(diff(p.merging(c) { a, _ in a })); pendingNine = nil } else { pendingNine = c }
        }
        guard let r = rule(diffs.count) else { return nil }
        let best = diffs.sorted().prefix(r.count)
        let raw = best.reduce(0, +) / Double(best.count) + r.adjust
        let index = min(max((raw * 10).rounded() / 10, Handicap.indexRange.lowerBound), Handicap.indexRange.upperBound)
        return Result(index: index, used: r.count, of: diffs.count, differentials: diffs)
    }
}
