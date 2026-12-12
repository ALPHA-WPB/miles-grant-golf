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

/// The Watch's lightning display: a small bolt within 20 mi (with one haptic tap when it first appears), and within
/// 10 mi a soft red glow pulsing round the screen edge plus a bolt button. Tapping the bolt dismisses the glow (the
/// small bolt stays while lightning is within 20 mi); it comes back if a strike lands 3+ mi closer than at dismissal,
/// or within 5 mi. Clearing follows LightningRule (30 minutes with no strike within 20 mi), quietly.
public struct LightningDisplay: Equatable, Sendable {
    public static let nearMiles = 10.0
    public static let closeMiles = 5.0
    public static let closerByMiles = 3.0

    public enum Tier: Int, Equatable, Sendable, Comparable {
        case none = 0, within20, within10
        public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Event: Equatable, Sendable {
        /// Lightning appeared within 20 mi: one haptic tap.
        case tap
        /// The glow started (or came back): the standard alert haptic.
        case glow
        /// All clear (no sound, no speech).
        case cleared
    }

    public private(set) var alert: LightningRule.Alert?
    public private(set) var glowDismissedAt: Double?
    public private(set) var glowing = false

    public init() {}

    public var tier: Tier {
        guard let a = alert else { return .none }
        return a.miles <= Self.nearMiles ? .within10 : .within20
    }

    /// "8 mi SW".
    public var label: String? { alert.map { "\(Int($0.miles.rounded())) mi \($0.direction)" } }

    public mutating func update(_ new: LightningRule.Alert?) -> [Event] {
        var events: [Event] = []
        let oldTier = tier
        alert = new
        guard let a = new else {
            glowing = false; glowDismissedAt = nil
            if oldTier != .none { events.append(.cleared) }
            return events
        }
        if oldTier == .none { events.append(.tap) }
        if a.miles <= Self.nearMiles {
            if let d = glowDismissedAt {
                let comeBack = a.miles <= d - Self.closerByMiles || (a.miles <= Self.closeMiles && d > Self.closeMiles)
                if comeBack { glowDismissedAt = nil }
            }
            if glowDismissedAt == nil, !glowing {
                glowing = true
                events.append(.glow)
            }
        } else {
            glowing = false
        }
        return events
    }

    /// The golfer tapped the bolt: stop the glow (the small bolt stays).
    public mutating func dismissGlow() {
        guard glowing, let a = alert else { return }
        glowing = false
        glowDismissedAt = a.miles
    }
}
