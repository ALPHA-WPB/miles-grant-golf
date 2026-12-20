import Foundation

// Display rules for the Watch that are worth testing: distance units, the scrolling ticker, the 6-second return to
// the main screen, the score summary, and the sun-readability (contrast) of the colours over the grass background.

// MARK: Distances

/// A distance as shown on the Watch (A2): whole yards under 1,000 yards, otherwise miles with one decimal. (The iPhone
/// uses `DistanceText`, which switches at a mile.)
public struct WatchDistance: Equatable, Sendable {
    public var value: String
    /// "yd" or "mi".
    public var unit: String

    public static let mileYards = 1760.0
    /// From this many yards on, the distance is shown in miles.
    public static let milesFrom = 1000.0

    public init(value: String, unit: String) { self.value = value; self.unit = unit }

    public init(yards: Double) {
        if yards < Self.milesFrom {
            value = "\(Int(max(0, yards).rounded()))"
            unit = "yd"
        } else {
            let miles = (yards / Self.mileYards * 10).rounded() / 10
            value = String(format: "%.1f", miles)
            unit = "mi"
        }
    }

    public var isMiles: Bool { unit == "mi" }
    /// "158" / "0.6 mi": yards go without a unit (the Watch's number is always yards to the pin).
    public var short: String { isMiles ? "\(value) mi" : value }
    /// "158 yards" / "0.6 miles", for VoiceOver and the voice.
    public var spoken: String { isMiles ? "\(value) miles" : "\(value) yards" }
}

// MARK: Ticker

/// How fast the main page's ticker moves (iPhone setting). Each value is how long an item stays fully readable as it
/// passes. Off shows the items as a still list. Faster after the owner's first test on the course (2026-12-13: "too
/// slow"): Slow is now about the old Medium, and every speed moves at least half the screen per item.
public enum TickerSpeed: String, Codable, CaseIterable, Sendable, Identifiable {
    case slow, medium, fast, off
    public var id: String { rawValue }
    public var secondsPerItem: Double? {
        switch self {
        case .slow: 2
        case .medium: 1.4
        case .fast: 1
        case .off: nil
        }
    }
    public var label: String {
        switch self {
        case .slow: "Slow"
        case .medium: "Medium"
        case .fast: "Fast"
        case .off: "Off"
        }
    }
}

/// The ticker's position: it scrolls right to left at a steady speed; touch and hold pauses it where it is, letting go
/// resumes from there. Pure, so it can be tested; the Watch draws `offset(at:)` modulo the strip's length.
public struct TickerMotion: Equatable, Sendable {
    /// Points per second.
    public private(set) var speed: Double
    private var anchorOffset = 0.0
    private var anchorTime: Date
    private var pausedAt: Date?

    public init(speed: Double, start: Date) { self.speed = max(0, speed); anchorTime = start }

    public var isPaused: Bool { pausedAt != nil }

    /// How far the strip has moved left (points), always growing while it runs.
    public func offset(at now: Date) -> Double {
        let until = pausedAt ?? now
        return anchorOffset + max(0, until.timeIntervalSince(anchorTime)) * speed
    }

    public mutating func pause(at now: Date) {
        guard pausedAt == nil else { return }
        pausedAt = now
    }

    public mutating func resume(at now: Date) {
        guard let p = pausedAt else { return }
        anchorOffset = offset(at: p)
        anchorTime = now
        pausedAt = nil
    }

    public mutating func setSpeed(_ s: Double, at now: Date) {
        anchorOffset = offset(at: now)
        anchorTime = pausedAt ?? now
        if pausedAt != nil { pausedAt = anchorTime }
        speed = max(0, s)
    }

    /// The speed that keeps every item fully on screen for at least `secondsPerItem`: an item `w` wide in a
    /// `viewport` is fully visible while it moves `viewport - w` points. Never slower than half the viewport per item
    /// (wide items would otherwise crawl, which is what made the first version feel slow).
    public static func speed(viewport: Double, widestItem: Double, secondsPerItem: Double) -> Double {
        guard viewport > 0, secondsPerItem > 0 else { return 0 }
        let travel = max(viewport - widestItem, viewport / 2)
        return travel / secondsPerItem
    }
}

// MARK: Auto-return

/// Any page or card other than the main screen goes back to the main screen after 6 seconds with no touch (a tap,
/// swipe or Crown turn restarts the count). The permission explainers are exempt, and the green view isn't a page
/// (it's the main screen while the golfer is on the green).
public struct AutoReturn: Equatable, Sendable {
    public static let seconds = 6.0   // owner, 2026-12-20 (was 8)
    public private(set) var lastTouch: Date

    public init(now: Date) { lastTouch = now }

    public mutating func touch(at now: Date) { lastTouch = max(lastTouch, now) }

    /// Whether to go back to the main screen now.
    public func isDue(at now: Date, onMain: Bool, exempt: Bool = false) -> Bool {
        !onMain && !exempt && now.timeIntervalSince(lastTouch) >= Self.seconds
    }
}

// MARK: Score summary

/// The Watch's Scorecard page: one big score against par and "41 strokes · thru 9". Per-hole detail is on the iPhone.
public struct ScoreSummary: Equatable, Sendable {
    public var toPar: Int
    public var strokes: Int
    public var holes: Int

    public init(cards: RoundCards, course: Course) {
        let c = cards.cards.values
        strokes = c.reduce(0) { $0 + $1.strokes }
        holes = c.count
        toPar = c.reduce(0) { $0 + $1.strokes - (course.hole($1.hole)?.par ?? 4) }
    }

    /// "+3", "Even", "−1" (a real minus sign).
    public var toParText: String { toPar == 0 ? "Even" : toPar > 0 ? "+\(toPar)" : "\u{2212}\(-toPar)" }
    /// "41 strokes · thru 9" ("No holes yet" before the first card).
    public var detail: String {
        guard holes > 0 else { return "No holes yet" }
        return "\(strokes) stroke\(strokes == 1 ? "" : "s") · thru \(holes)"
    }
    public var spoken: String {
        guard holes > 0 else { return "No holes scored yet" }
        let par = toPar == 0 ? "even par" : toPar > 0 ? "\(toPar) over par" : "\(-toPar) under par"
        return "\(par), \(strokes) strokes through \(holes) hole\(holes == 1 ? "" : "s")"
    }
}

// MARK: Colours and contrast

/// An sRGB colour as plain numbers (the Watch's SwiftUI colours are built from these, so the contrast tests check the
/// exact colours on screen).
public struct RGB: Equatable, Sendable {
    public var r, g, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio between two luminances.
    public static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// This colour at `alpha` over a background of luminance `under` (black tint over grass: darkens it).
    public static func blackTint(alpha: Double, over under: Double) -> Double { (1 - alpha) * under }
}

/// The Watch's colours on the grass background with dark glass bubbles.
public enum WatchPalette {
    public static let gold = RGB(0.831, 0.686, 0.216)          // #D4AF37
    public static let white = RGB(1, 1, 1)
    /// Secondary text: white at 78%, already mixed over the bubble.
    public static let secondary = RGB(0.78, 0.78, 0.78)
    /// Front of the green: bright light blue.
    public static let front = RGB(0.55, 0.82, 1.0)
    /// Back of the green: bright red.
    public static let back = RGB(1.0, 0.53, 0.50)
    /// Lightning: alert red.
    public static let warn = RGB(1.0, 0.27, 0.23)

    /// Black tint of the glass bubbles (over the blurred grass). 60% was the starting point; the 7:1 rule over the
    /// brightest grass needs more (see the tests): 90% was enough for the first grass, the close-up grass the owner
    /// picked (option C, with water drops) needs at least 94.2%.
    public static let bubbleTint = 0.95
    /// White edge of the bubbles.
    public static let bubbleEdge = 0.20
    /// Brightest luminance of the grass texture after a blur like the bubbles' (printed by
    /// ios/tools/make_grass_texture.py for ios/Shared/grass-c.jpg).
    public static let grassBrightestBlurred = 0.2492
    /// Brightest single pixel of the grass texture (a water drop's highlight).
    public static let grassBrightest = 0.9936

    /// Luminance of a bubble sitting on the brightest part of the grass.
    public static var worstBubble: Double { RGB.blackTint(alpha: bubbleTint, over: grassBrightestBlurred) }

    /// Every colour used for text, numbers or icons inside a bubble.
    public static let textColors: [(String, RGB)] = [
        ("white", white), ("gold", gold), ("secondary", secondary), ("front", front), ("back", back),
    ]

    /// Contrast of a text colour on a bubble over the brightest grass.
    public static func contrastOnBubble(_ c: RGB) -> Double { RGB.contrast(c.luminance, worstBubble) }
}
