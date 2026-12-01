import Foundation

/// Decides when the Watch starts or ends its golf workout from what the iPhone shares (SyncState).
/// The phone has a round on when it has an account round (`roundPlayerId`) or a local card with scores;
/// `finishRound()` on the phone clears both. The Watch starts a workout once per phone round, so a
/// workout the golfer ended by hand isn't restarted when the same state arrives again (every launch
/// re-delivers the last application context), and ends it when that round finishes.
public struct RoundWorkoutTrigger: Codable, Equatable, Sendable {
    public enum Action: Equatable, Sendable { case none, start, end }

    /// The phone round the Watch last reacted to ("local" for a card without an account round).
    public private(set) var lastRoundKey: String?

    public init(lastRoundKey: String? = nil) { self.lastRoundKey = lastRoundKey }

    public static func roundKey(_ s: SyncState) -> String? {
        if let rp = s.roundPlayerId { return rp }
        return s.scores.isEmpty ? nil : "local"
    }

    /// What to do with the workout for this phone state. `workoutActive` is whether one is running now.
    public mutating func update(with s: SyncState, workoutActive: Bool) -> Action {
        let key = Self.roundKey(s)
        defer { lastRoundKey = key }
        switch (lastRoundKey, key) {
        case (nil, nil): return .none
        case (_?, nil): return workoutActive ? .end : .none          // the phone finished the round
        case (let old, let new?) where old != new:
            // A local card that gains an account round is the same round, not a new one.
            if old == "local", workoutActive { return .none }
            return workoutActive ? .none : .start
        default: return .none                                        // same round as before
        }
    }

    public static let key = "roundWorkoutTrigger.v1"

    public static func load(from defaults: UserDefaults = .standard) -> RoundWorkoutTrigger {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(RoundWorkoutTrigger.self, from: $0) } ?? RoundWorkoutTrigger()
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
