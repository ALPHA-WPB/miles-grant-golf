import Foundation
#if os(iOS) && canImport(ActivityKit)
import ActivityKit
#endif

/// The Lock Screen Live Activity for a round in progress (iPhone app starts it, the iPhone widget
/// extension draws it; the Watch shows it in the Smart Stack). Lives here so both targets compile it.
public struct RoundActivityAttributes: Codable, Hashable, Sendable {
    /// Fixed for the whole round, e.g. "All 18" or "Front 9".
    public var roundLabel: String

    public init(roundLabel: String) { self.roundLabel = roundLabel }

    public struct ContentState: Codable, Hashable, Sendable {
        public var hole: Int
        public var par: Int
        public var front: Int
        public var middle: Int
        public var back: Int
        /// True when the yardage is from your GPS position, false when it's from the tee (not at the course).
        public var live: Bool
        /// Strokes so far against par for the holes scored, `nil` before the first score (or with no card).
        public var toPar: Int?
        public var holesScored: Int
        /// Closest lightning in the last 30 minutes within 20 miles, `nil` when clear.
        public var lightningMiles: Int?
        public var lightningDirection: String?
        public var allClearAt: Date?
        /// Swing button state (owner, 2026-12-12): set once "Tap before swing" was pressed; the Lock Screen then
        /// shows the live distance walked from there and the button reads "Tap at ball". Optional so older
        /// activities and the Watch decode fine.
        public var shotStarted: Bool?
        public var shotSoFar: Int?
        public var lastShot: Int?
        public var windMph: Int?
        /// Wind arrow on screen, degrees clockwise from up (toward the green).
        public var windArrow: Double?
        public var playsLike: Int?
        /// What the last Lock Screen tap did (owner's P6), e.g. "✓ Shot 3 marked" or "✓ Shot 2: 152 yds".
        public var notice: String?
        /// Yards to the pin from where the last shot ended.
        public var lastToPin: Int?

        public init(hole: Int, par: Int, yardages: GreenYardages, live: Bool, toPar: Int?, holesScored: Int,
                    lightning: LightningRule.Alert?) {
            self.hole = hole
            self.par = par
            front = yardages.front
            middle = yardages.middle
            back = yardages.back
            self.live = live
            self.toPar = holesScored > 0 ? toPar : nil
            self.holesScored = holesScored
            lightningMiles = lightning.map { Int($0.miles.rounded()) }
            lightningDirection = lightning?.direction
            allClearAt = lightning?.allClearAt
        }

        public var lightning: Bool { lightningMiles != nil }

        /// "E", "+3", "-1", or "–" before any score.
        public var toParText: String { toPar.map(RoundActivityAttributes.toParText) ?? "–" }
    }

    public static func toParText(_ n: Int) -> String { n == 0 ? "E" : n > 0 ? "+\(n)" : "\(n)" }

    // MARK: Update throttle

    /// Yardage change that's worth an update right away (a few steps of walking).
    public static let minYardChange = 10
    /// Smaller yardage changes are sent at most this often.
    public static let minInterval: TimeInterval = 15

    /// Whether `new` is worth sending over the last state sent at `lastSent`. Hole, score, lightning
    /// and the GPS/tee switch go out right away; walking goes out every ~10 yards, and small drifts
    /// at most every 15 seconds, so GPS jitter doesn't redraw the Lock Screen every second.
    public static func shouldUpdate(_ new: ContentState, over old: ContentState?, lastSent: Date?, now: Date) -> Bool {
        guard let old, let lastSent else { return true }
        if new == old { return false }
        if new.hole != old.hole || new.par != old.par || new.toPar != old.toPar || new.holesScored != old.holesScored
            || new.live != old.live || new.lightningMiles != old.lightningMiles || new.lightningDirection != old.lightningDirection {
            return true
        }
        if new.shotStarted != old.shotStarted || new.lastShot != old.lastShot || new.notice != old.notice { return true }
        if abs(new.middle - old.middle) >= minYardChange { return true }
        if abs((new.shotSoFar ?? 0) - (old.shotSoFar ?? 0)) >= minYardChange { return true }
        return now.timeIntervalSince(lastSent) >= minInterval
    }

    /// Short name for the kind of round.
    public static func label(for type: RoundType) -> String {
        switch type {
        case .all18: "All 18"
        case .front9: "Front 9"
        case .back9: "Back 9"
        case .nine: "9 holes"
        case .open: "Just play"
        case .partial: "Round"
        }
    }
}

#if os(iOS) && canImport(ActivityKit)
extension RoundActivityAttributes: ActivityAttributes {}
#endif

#if os(iOS) && canImport(AppIntents) && canImport(ActivityKit)
import AppIntents

/// The Lock Screen's swing button: "Tap before swing", then "Tap at ball", without unlocking. Runs in the app's
/// process (a Live Activity intent), which sets `handler` at launch.
public struct SwingIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Mark shot"
    public static let description = IntentDescription("Marks where you hit from, then measures the shot at your ball.")
    @MainActor public static var handler: (@MainActor () async -> Void)?

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await Self.handler?()
        return .result()
    }
}
#endif
