import Foundation

/// What the Watch face complication shows: the hole you're on and the yardage to the green.
/// The Watch app writes it to a shared App Group store; the widget extension reads it.
public struct ComplicationSnapshot: Codable, Equatable, Sendable {
    public var hole: Int
    public var par: Int
    public var middle: Int
    public var front: Int
    public var back: Int
    /// True when the yardage is from your GPS position, false when it's from the tee (not at the course).
    public var live: Bool
    public var updated: Date

    public init(hole: Int, par: Int, yardages: GreenYardages, live: Bool, updated: Date) {
        self.hole = hole
        self.par = par
        middle = yardages.middle
        front = yardages.front
        back = yardages.back
        self.live = live
        self.updated = updated
    }

    /// App Group shared by the Watch app and its complication.
    public static let appGroup = "group.golf.milesgrant.app"
    static let key = "complication"
    /// After this long without an update the complication goes back to the plain flag (round is likely over).
    public static let staleAfter: TimeInterval = 3 * 3600
    /// Don't rewrite (and reload the complication) more often than this unless the hole changed.
    public static let minInterval: TimeInterval = 20
    /// ...or unless the yardage moved at least this much.
    public static let minYardChange = 5

    public func isStale(at now: Date) -> Bool { now.timeIntervalSince(updated) > Self.staleAfter }

    /// Whether `new` is worth writing out over the last published snapshot. Complication reloads are
    /// rationed by watchOS, so only publish when the hole changes, the yardage moves a few yards,
    /// or the GPS/tee source flips, and never more often than `minInterval` for small moves.
    public static func shouldPublish(_ new: ComplicationSnapshot, over old: ComplicationSnapshot?) -> Bool {
        guard let old else { return true }
        if new.hole != old.hole || new.live != old.live || new.par != old.par { return true }
        guard abs(new.middle - old.middle) >= minYardChange else { return false }
        return new.updated.timeIntervalSince(old.updated) >= minInterval
    }

    // MARK: Storage

    public static func load(from defaults: UserDefaults?) -> ComplicationSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ComplicationSnapshot.self, from: data)
    }

    public func save(to defaults: UserDefaults?) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults?.set(data, forKey: Self.key)
    }

    /// The shared store (falls back to a private one if the App Group isn't granted, so nothing crashes).
    public static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: appGroup) }
}
