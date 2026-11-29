import Foundation

/// Same rule as the web app (`src/lib/lightning.js`): "active" means a strike within 20 miles in the
/// last 30 minutes; stay sheltered until 30 minutes pass with no strike that close.
public enum LightningRule {
    public static let radiusMiles = 20.0
    public static let holdSeconds: TimeInterval = 30 * 60

    public struct Alert: Equatable, Sendable {
        public var lastStrike: Date
        public var miles: Double
        public var bearing: Double
        public var count: Int
        public var allClearAt: Date { lastStrike.addingTimeInterval(LightningRule.holdSeconds) }
        public var direction: String { LightningRule.cardinal(bearing) }
    }

    /// The current alert, or nil if nothing within 20 miles in the last 30 minutes.
    public static func alert(from strikes: [Strike], now: Date = .now) -> Alert? {
        let near = strikes.filter { $0.mi <= radiusMiles }.sorted { $0.t > $1.t }
        guard let newest = near.first, now.timeIntervalSince(newest.date) < holdSeconds else { return nil }
        let recent = near.filter { $0.t >= newest.t - 5 * 60 * 1000 }
        let closest = recent.min { $0.mi < $1.mi } ?? newest
        return Alert(lastStrike: newest.date, miles: closest.mi, bearing: closest.brg, count: near.count)
    }

    public static func cardinal(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let d = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((d / 45).rounded()) % 8]
    }
}
