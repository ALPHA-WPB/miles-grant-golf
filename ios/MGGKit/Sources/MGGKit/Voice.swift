import Foundation

/// What Siri says for the app's voice commands (App Intents on the iPhone and Watch). Plain sentences,
/// written to be heard rather than read: numbers as digits (Siri reads them well), no symbols like "+2".
public enum Voice {
    /// Highest stroke count a voice score accepts ("I made a 12"). The Watch caps manual entry at 20,
    /// but nobody says "I made a 17" to Siri, and a short list keeps Siri's phrase matching accurate.
    public static let maxSpokenStrokes = 12

    // MARK: Yardage

    /// Distances for "How far to the green". `middle` is the middle of the green (not the pin);
    /// `pin` is today's pin when one is set. `fromTee` is the tee used when you're not on the course.
    public struct Yardage: Equatable, Sendable {
        public var hole: Int
        public var front: Int
        public var middle: Int
        public var back: Int
        public var pin: Int?
        public var fromTee: TeeKind?

        public init(hole: Int, front: Int, middle: Int, back: Int, pin: Int? = nil, fromTee: TeeKind? = nil) {
            self.hole = hole; self.front = front; self.middle = middle; self.back = back
            self.pin = pin; self.fromTee = fromTee
        }

        /// Builds it from the course: `spot` is where you are, or nil to measure from your tee.
        public init(course: Course, hole: Hole, spot: Coordinate?, tee: TeeKind) {
            // Owner, 2026-12-13: always from where you are, on the course or not (no GPS: from your tee).
            let from = spot
            let origin = from ?? hole.tee(tee).coordinate
            let y = course.yardages(from: origin, to: hole)
            let center = hole.greenCenter ?? hole.green
            self.init(hole: hole.number, front: y.front, middle: Int(Geo.yards(origin, center).rounded()), back: y.back,
                      pin: hole.pinSetAt == nil ? nil : y.middle, fromTee: from == nil ? tee : nil)
        }

        /// "Hole 7: 142 to the middle, 130 to the front, 155 to the back. The pin is 147."
        /// From the tee it adds "From the white tee." so you know it isn't your GPS spot.
        public var spoken: String {
            if DistanceText.isMiles(middle) {   // 1,000 yards or more away: just the distance, in miles
                return "Hole \(hole): \(DistanceText.spoken(pin ?? middle)) to the green."
            }
            let b = DistanceText.bare
            var s = "Hole \(hole): \(b(middle)) to the middle, \(b(front)) to the front, \(b(back)) to the back."
            if let pin { s += " The pin is \(b(pin))." }
            if let fromTee { s += " From the \(fromTee.label.lowercased()) tee." }
            return s
        }

        /// Short version for the Siri card or a Watch screen: "142 · F 130 · B 155".
        public var short: String {
            if DistanceText.isMiles(middle) { return DistanceText.text(pin ?? middle) }
            let b = DistanceText.bareShort
            return "\(b(pin ?? middle)) · F \(b(front)) · B \(b(back))"
        }
    }

    // MARK: Scoring

    /// "Birdie", "Par", "Double bogey", "Hole in one"... or nil when there's no common name (e.g. +4).
    public static func scoreName(strokes: Int, par: Int) -> String? {
        if strokes == 1 { return "Hole in one" }
        switch strokes - par {
        case ...(-3): return "Albatross"
        case -2: return "Eagle"
        case -1: return "Birdie"
        case 0: return "Par"
        case 1: return "Bogey"
        case 2: return "Double bogey"
        case 3: return "Triple bogey"
        default: return nil
        }
    }

    /// After a voice score: "Got it: 5 on hole 7, a bogey. You're 3 over par through 7."
    public static func scoreRecorded(hole: Int, strokes: Int, par: Int, totalStrokes: Int, parForScored: Int,
                                     holesScored: Int) -> String {
        var s = "Got it: \(strokes) on hole \(hole)"
        if let name = scoreName(strokes: strokes, par: par) {
            s += name == "Hole in one" ? ", a hole in one!" : ", \(article(name)) \(name.lowercased())."
        } else {
            s += "."
        }
        return s + " " + standing(totalStrokes: totalStrokes, parForScored: parForScored, holesScored: holesScored)
    }

    /// "You're 3 over par through 7." / "You're even par through 9." / "No scores yet this round."
    public static func standing(totalStrokes: Int, parForScored: Int, holesScored: Int) -> String {
        guard holesScored > 0 else { return "No scores yet this round." }
        let through = holesScored == 18 ? "for 18 holes" : "through \(holesScored)"
        return "You're \(toPar(totalStrokes - parForScored)) \(through)."
    }

    /// "What's my score": "You've taken 42 strokes on 9 holes. You're 6 over par."
    public static func score(totalStrokes: Int, parForScored: Int, holesScored: Int) -> String {
        guard holesScored > 0 else { return "No scores yet this round." }
        let holes = holesScored == 1 ? "1 hole" : "\(holesScored) holes"
        let strokes = totalStrokes == 1 ? "1 stroke" : "\(totalStrokes) strokes"
        return "You've taken \(strokes) on \(holes). You're \(toPar(totalStrokes - parForScored))."
    }

    /// "even par", "2 over par", "1 under par".
    public static func toPar(_ d: Int) -> String {
        d == 0 ? "even par" : d > 0 ? "\(d) over par" : "\(-d) under par"
    }

    // MARK: Holes

    /// "Hole 12, par 4, 380 yards from the white tee."
    public static func hole(_ hole: Hole, tee: TeeKind) -> String {
        "Hole \(hole.number), par \(hole.par), \(hole.tee(tee).yards) yards from the \(tee.label.lowercased()) tee."
    }

    /// The hole after `current`, wrapping 18 to 1 (same as the Watch's Digital Crown).
    public static func nextHole(after current: Int) -> Int { current % 18 + 1 }

    // MARK: Lightning

    /// "Is there lightning": the same rule as the app (a strike within 20 miles in the last 30 minutes).
    public static func lightning(_ alert: LightningRule.Alert?, now: Date = .now) -> String {
        guard let a = alert else {
            return "No lightning within 20 miles in the last 30 minutes. You're clear to play."
        }
        let miles = Int(a.miles.rounded())
        let ago = max(0, Int(now.timeIntervalSince(a.lastStrike) / 60))
        let when = ago == 0 ? "just now" : ago == 1 ? "1 minute ago" : "\(ago) minutes ago"
        let left = max(1, Int((a.allClearAt.timeIntervalSince(now) / 60).rounded(.up)))
        let mi = miles == 1 ? "1 mile" : "\(miles) miles"
        return "Lightning \(mi) to the \(directionWord(a.direction)), \(when). Take shelter. "
            + "All clear in \(left) minute\(left == 1 ? "" : "s") if no more strikes come within 20 miles."
    }

    /// "N" → "north", "SW" → "southwest".
    public static func directionWord(_ cardinal: String) -> String {
        let words = ["N": "north", "NE": "northeast", "E": "east", "SE": "southeast",
                     "S": "south", "SW": "southwest", "W": "west", "NW": "northwest"]
        return words[cardinal] ?? cardinal
    }

    // MARK: Numbers

    /// Spoken words for 1...20, so Siri matches "I made a five" as well as "I made a 5".
    public static func numberWord(_ n: Int) -> String? {
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                     "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
                     "nineteen", "twenty"]
        return (1...words.count).contains(n) ? words[n - 1] : nil
    }

    /// Reads a number said or typed as digits or words ("7", "seven", "Seven "); nil if it isn't one.
    public static func number(from text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let n = Int(t) { return n }
        return (1...20).first { numberWord($0) == t }
    }

    private static func article(_ word: String) -> String {
        "aeiou".contains(word.lowercased().first ?? "x") ? "an" : "a"
    }
}

/// Distances everywhere, on screen and spoken (owner, 2026-12-20): whole yards up to 999, then miles with one
/// decimal from 1,000 yards on. Same rule as the website and the Watch (`WatchDistance`).
public enum DistanceText {
    /// From this many yards on, a distance is given in miles.
    public static let milesFrom = 1000
    public static func isMiles(_ yards: Int) -> Bool { yards >= milesFrom }
    /// ("142", "yards", "yds") or ("3.4", "miles", "mi").
    public static func parts(_ yards: Int) -> (value: String, unit: String, short: String) {
        if yards < milesFrom { return ("\(yards)", "yards", "yds") }
        return (String(format: "%.1f", Double(yards) / 1760), "miles", "mi")
    }
    /// "142 yds" or "3.4 mi".
    public static func text(_ yards: Int) -> String { let p = parts(yards); return "\(p.value) \(p.short)" }
    /// For the voice: "142 yards" or "3.4 miles".
    public static func spoken(_ yards: Int) -> String { let p = parts(yards); return "\(p.value) \(p.unit)" }
    /// Where yards go without a unit ("142 to the pin"): "142", or "3.4 miles" from 1,000 yards on.
    public static func bare(_ yards: Int) -> String { isMiles(yards) ? spoken(yards) : "\(yards)" }
    /// On screen where yards go without a unit: "142", or "3.4 mi".
    public static func bareShort(_ yards: Int) -> String { isMiles(yards) ? text(yards) : "\(yards)" }
}
