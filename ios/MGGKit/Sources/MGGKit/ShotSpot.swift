import Foundation

// Tap before swing / Tap at ball act at once (owner, 2026-12-16): the spot is marked with the best fix available right
// now, never "Waiting for GPS", and then quietly refined by better fixes over the next few seconds. A weak signal is
// shown (amber icon, one wrist tap) before the golfer taps, once per weak spell.

/// One location reading: the Watch's own GPS or the iPhone's.
public struct SpotSample: Equatable, Sendable {
    public var coordinate: Coordinate
    /// Horizontal accuracy, metres (smaller is better).
    public var accuracy: Double
    public var time: Date
    public init(coordinate: Coordinate, accuracy: Double, time: Date) {
        self.coordinate = coordinate; self.accuracy = accuracy; self.time = time
    }
    public var isValid: Bool { accuracy >= 0 && accuracy.isFinite }
}

/// The spot of one tap, marked at once and improved for a few seconds.
public struct SpotRefiner: Equatable, Sendable {
    /// How long after the tap a better fix may still move the spot.
    public static let windowSeconds = 5.0
    /// How far a better fix may move it (further away means the golfer has walked on).
    public static let maxMoveMeters = 10.0
    /// Worse than this, the Watch also asks the iPhone for its location.
    public static let poorMeters = 15.0

    public let tappedAt: Date
    public private(set) var spot: SpotSample?

    /// Starts from the best reading available at the tap (any age, any accuracy: a rough spot now beats none).
    public init(tappedAt: Date, candidates: [SpotSample?]) {
        self.tappedAt = tappedAt
        spot = candidates.compactMap { $0 }.filter(\.isValid).min { Self.score($0, at: tappedAt) < Self.score($1, at: tappedAt) }
    }

    /// Accuracy, made worse by age (a stale fix is less trustworthy, about 2 m per second old).
    static func score(_ s: SpotSample, at t: Date) -> Double { s.accuracy + 2 * max(0, t.timeIntervalSince(s.time)) }

    /// Whether the spot is still poor enough to ask the iPhone.
    public var isPoor: Bool { (spot?.accuracy ?? .infinity) > Self.poorMeters }

    public var isOpen: Bool { spot == nil || !isFinal }
    private var isFinal = false

    /// A newer reading: takes it if it is inside the window, better, and near the spot (or if there was no spot).
    /// Returns true when the spot changed.
    public mutating func offer(_ s: SpotSample) -> Bool {
        guard s.isValid, !isFinal else { return false }
        guard s.time.timeIntervalSince(tappedAt) <= Self.windowSeconds else { return false }
        guard let cur = spot else { spot = s; return true }
        guard s.accuracy < cur.accuracy, Geo.yards(cur.coordinate, s.coordinate) / 1.09361 <= Self.maxMoveMeters + cur.accuracy
        else { return false }
        spot = s
        return true
    }

    /// The window is over: no more changes.
    public mutating func close() { isFinal = true }
}

/// Weak-signal warning: amber icon while accuracy is worse than about 15 yd; one wrist tap and "Weak GPS, wait a
/// moment" once per weak spell. Hysteresis so it doesn't flicker or nag: weak above 15 yd, good again only under
/// 12 yd, and a new spell warns again only after the signal was good for 30 s.
public struct WeakGPSWarning: Equatable, Sendable {
    public static let weakMeters = 13.7      // 15 yd
    public static let goodMeters = 11.0      // 12 yd
    public static let quietAfterGoodSeconds = 30.0
    /// No fix at all for this long counts as weak.
    public static let staleSeconds = 10.0

    public enum Event: Equatable, Sendable { case warn, cleared }

    public private(set) var isWeak = false
    private var warnedThisSpell = false
    private var goodSince: Date?
    private var lastFix: Date?

    public init() {}

    /// A new fix's accuracy (metres). `armed`: the golfer is about to tap before the swing (main screen, no shot in
    /// flight); a warning waits until then.
    public mutating func update(accuracy: Double, at now: Date, armed: Bool) -> Event? {
        lastFix = now
        if accuracy > Self.weakMeters || accuracy < 0 { return becomeWeak(at: now, armed: armed) }
        if accuracy < Self.goodMeters { return becomeGood(at: now) }
        return isWeak ? warnIfDue(armed: armed) : nil
    }

    /// Called every second or so: no fixes counts as weak too.
    public mutating func tick(at now: Date, armed: Bool) -> Event? {
        if let t = lastFix, now.timeIntervalSince(t) < Self.staleSeconds { return isWeak ? warnIfDue(armed: armed) : nil }
        if lastFix == nil, !isWeak { lastFix = now; return nil }   // just started: give GPS a moment
        return becomeWeak(at: now, armed: armed)
    }

    private mutating func becomeWeak(at now: Date, armed: Bool) -> Event? {
        if !isWeak {
            isWeak = true
            // Good for a while since the last warning: this is a new spell.
            if let g = goodSince, now.timeIntervalSince(g) >= Self.quietAfterGoodSeconds { warnedThisSpell = false }
            goodSince = nil
        }
        return warnIfDue(armed: armed)
    }

    private mutating func warnIfDue(armed: Bool) -> Event? {
        guard armed, !warnedThisSpell else { return nil }
        warnedThisSpell = true
        return .warn
    }

    private mutating func becomeGood(at now: Date) -> Event? {
        if goodSince == nil { goodSince = now }
        guard isWeak else { return nil }
        isWeak = false
        return .cleared
    }
}

/// The Watch asking the iPhone for its location over WatchConnectivity (sendMessage with a reply).
public enum PhoneLocationMessage {
    public static let requestKey = "mggLocationRequest"
    public static var request: [String: Any] { [requestKey: 1] }

    public static func isRequest(_ m: [String: Any]) -> Bool { m[requestKey] != nil }

    public static func reply(_ s: SpotSample?) -> [String: Any] {
        guard let s else { return ["none": true] }
        return ["lat": s.coordinate.lat, "lng": s.coordinate.lng, "acc": s.accuracy, "t": s.time.timeIntervalSince1970]
    }

    public static func sample(from reply: [String: Any]) -> SpotSample? {
        guard let lat = reply["lat"] as? Double, let lng = reply["lng"] as? Double, let acc = reply["acc"] as? Double,
              let t = reply["t"] as? Double else { return nil }
        let s = SpotSample(coordinate: Coordinate(lat: lat, lng: lng), accuracy: acc, time: Date(timeIntervalSince1970: t))
        return s.isValid ? s : nil
    }
}
