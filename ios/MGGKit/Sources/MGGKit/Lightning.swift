import Foundation

/// Same rule as the web app (`src/lib/lightning.js`): "active" means a strike within 20 miles in the
/// last 30 minutes; stay sheltered until 30 minutes pass with no strike that close.
public enum LightningRule {
    public static let radiusMiles = 20.0
    public static let holdSeconds: TimeInterval = 30 * 60

    public struct Alert: Codable, Equatable, Sendable {
        public var lastStrike: Date
        public var miles: Double
        public var bearing: Double
        public var count: Int

        public init(lastStrike: Date, miles: Double, bearing: Double, count: Int) {
            self.lastStrike = lastStrike; self.miles = miles; self.bearing = bearing; self.count = count
        }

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

/// Turns successive lightning checks into the moments worth a notification and a buzz: lightning
/// arrives, it moves much closer (under 10 mi, then under 5 mi), or the 30 minutes pass and it's all clear.
/// Runs on the device, so it works before server push alerts exist.
public struct LightningWatcher: Sendable {
    public enum Event: Equatable, Sendable {
        case started(LightningRule.Alert)
        case closer(LightningRule.Alert)
        case allClear

        public var title: String {
            switch self {
            case .started(let a): "Lightning \(Int(a.miles.rounded())) mi \(a.direction)"
            case .closer(let a): "Lightning closer: \(Int(a.miles.rounded())) mi \(a.direction)"
            case .allClear: "Lightning all clear"
            }
        }

        public var body: String {
            switch self {
            case .started, .closer: "Take shelter. All clear 30 minutes after the last strike within 20 miles."
            case .allClear: "No strikes within 20 miles for 30 minutes."
            }
        }
    }

    /// Distance bands that count as "much closer".
    static let bands: [Double] = [10, 5]
    private var current: LightningRule.Alert?
    private var band = 0

    public init() {}

    public mutating func update(_ alert: LightningRule.Alert?) -> Event? {
        defer { current = alert }
        guard let alert else {
            if current != nil { band = 0; return .allClear }
            return nil
        }
        let newBand = Self.bands.filter { alert.miles < $0 }.count
        guard current != nil else { band = newBand; return .started(alert) }
        if newBand > band { band = newBand; return .closer(alert) }
        return nil
    }
}
