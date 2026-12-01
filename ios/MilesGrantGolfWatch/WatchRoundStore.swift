import Foundation
import MGGKit

/// What the Watch keeps between launches so a round survives the app being closed or the Watch
/// restarting: scores and putts entered here, which of them the phone hasn't confirmed yet, and the hole.
/// The scores themselves also sit in WatchConnectivity's transferUserInfo queue (which the system keeps
/// across launches); this is what lets the Watch show them and the "waiting to send" marker meanwhile.
struct WatchRoundStore: Codable, Equatable {
    var roundPlayerId: String?
    var currentHole = 1
    var scores: [Int: Int] = [:]
    var putts: [Int: Int] = [:]
    /// Holes whose latest score hasn't reached the phone (or the Worker) yet.
    var pending: Set<Int> = []
    /// Shots tracked on this round (swings and marks; see ShotTracker). Nil in data saved before shot tracking.
    var shots: ShotLog?

    static let key = "watchRound.v1"

    static func load(from defaults: UserDefaults = .standard) -> WatchRoundStore {
        guard let data = defaults.data(forKey: key),
              let s = try? JSONDecoder().decode(WatchRoundStore.self, from: data) else { return WatchRoundStore() }
        return s
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    /// Scores to show after the phone sends its state: the phone's, except holes still waiting to send,
    /// where the Watch's newer value wins. A hole the phone now has with the same strokes is confirmed.
    mutating func merge(phoneScores: [Int: Int], roundPlayerId newRound: String?) {
        if let newRound, let old = roundPlayerId, newRound != old {
            // A different round started on the phone: putts and unsent scores belonged to the old one.
            putts = [:]; pending = []; shots = nil
        }
        if newRound != nil { roundPlayerId = newRound }
        for hole in pending where phoneScores[hole] == scores[hole] { pending.remove(hole) }
        var merged = phoneScores
        for hole in pending { merged[hole] = scores[hole] }
        scores = merged
        // Putts only make sense next to a score.
        putts = putts.filter { merged[$0.key] != nil }
    }
}
