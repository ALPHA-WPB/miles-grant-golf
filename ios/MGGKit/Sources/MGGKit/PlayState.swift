import Foundation

/// Moving or stopped, from GPS speed (and Core Motion's activity when available), with hysteresis so a step or a pause
/// doesn't flip it: moving after `movingSpeed` for `holdSeconds`, stopped after under `stoppedSpeed` for `holdSeconds`.
public struct MovementDetector: Sendable, Equatable {
    public struct Tuning: Sendable, Equatable {
        public var movingSpeed = 0.6   // m/s
        public var stoppedSpeed = 0.3  // m/s
        public var holdSeconds = 3.0
        /// Faster than walking: riding a cart (swings are ignored at this speed).
        public var cartSpeed = 2.6     // m/s (about 5.8 mph; a brisk walk is about 1.8)
        public init() {}
    }

    public var tuning = Tuning()
    public private(set) var isMoving = false
    public private(set) var inCart = false
    /// Slower than the stopped speed for the hold time (not just "not yet seen moving", as at the start of a walk).
    public private(set) var isStopped = false
    private var aboveSince: Date?
    private var belowSince: Date?
    private var fastSince: Date?

    public init(tuning: Tuning = Tuning()) { self.tuning = tuning }

    /// `speed` in m/s (negative = unknown, ignored). `activityMoving` is Core Motion's walking/running/automotive guess.
    @discardableResult
    public mutating func update(speed: Double, activityMoving: Bool? = nil, at now: Date) -> Bool {
        guard speed >= 0 else { return isMoving }
        let movingNow = speed > tuning.movingSpeed || (activityMoving == true && speed > tuning.stoppedSpeed)
        let stoppedNow = speed < tuning.stoppedSpeed && activityMoving != true
        if movingNow { aboveSince = aboveSince ?? now } else { aboveSince = nil }
        if stoppedNow { belowSince = belowSince ?? now } else { belowSince = nil }
        if !isMoving, let a = aboveSince, now.timeIntervalSince(a) >= tuning.holdSeconds { isMoving = true }
        if isMoving, let b = belowSince, now.timeIntervalSince(b) >= tuning.holdSeconds { isMoving = false }
        isStopped = !isMoving && belowSince.map { now.timeIntervalSince($0) >= tuning.holdSeconds } == true
        if speed > tuning.cartSpeed { fastSince = fastSince ?? now } else { fastSince = nil; if speed < tuning.movingSpeed { inCart = false } }
        if let f = fastSince, now.timeIntervalSince(f) >= 2 { inCart = true }
        return isMoving
    }
}

/// GPS fix quality: fixes worse than 15 m are rejected; marking waits up to 3 s for a good one.
public enum FixQuality {
    public static let maxAccuracyMeters = 15.0
    public static let waitSeconds = 3.0
    public static func isUsable(accuracy: Double?) -> Bool { (accuracy ?? .infinity) <= maxAccuracyMeters && (accuracy ?? -1) >= 0 }
}

/// What the Watch's main page shows. Changes by itself as the golfer plays.
public enum MainScreen: Equatable, Sendable {
    /// In the tee box before the tee shot.
    case tee
    /// Walking or riding after a shot (or anywhere without a shot spot yet).
    case moving
    /// Stopped at least 20 yd from the last shot spot (probably at the ball).
    case stopped
    /// At ball was just tapped: the shot's result.
    case atBall(ShotCallout)
    /// On the green (green view).
    case green
    /// The hole is over: the scoring card.
    case holeDone(Int)
}

/// The main page's state machine: tee -> moving -> stopped -> at ball -> ... -> green -> hole done -> next tee.
/// Pure logic, fed GPS fixes and taps; the Watch draws whatever `screen` says and acts on the returned events.
public struct PlayStateMachine: Sendable {
    public struct Tuning: Sendable, Equatable {
        /// "Stopped" screen only this far from the last shot spot (yards).
        public var stoppedAwayYards = 20.0
        /// Green: buffer round the green's edge (yards) and how long inside before switching (s).
        public var greenBufferYards = 2.0
        public var greenDwell = 3.0
        /// Off the green this far (yards) for this long (s) before leaving the green view.
        public var leaveGreenYards = 6.0
        public var leaveGreenDwell = 3.0
        /// Hole finished: this far from the green (yards) after being on it, heading to the next tee.
        public var holeDoneYards = 30.0
        /// Next hole's tee box for this long (s) moves on.
        public var nextTeeDwell = 3.0
        /// Round auto-start: in the 1st or 10th tee box this long (s).
        public var autoStartDwell = 20.0
        /// The At ball result stays up this long (s) unless the golfer moves on or swings.
        public var atBallSeconds = 25.0
        public init() {}
    }

    public enum Event: Equatable, Sendable {
        /// The golfer stopped away from the last shot: pulse At ball gold (+ one haptic).
        case flashAtBall
        /// Golfer is on the green: open the green view (if the setting is on).
        case enteredGreen
        /// Hole finished: show the scoring card for it.
        case holeFinished(Int)
        /// Walked into the next hole's tee box: move to that hole.
        case advance(to: Int)
        /// No round going and the golfer stood in the 1st or 10th tee box for a while: start one on that hole.
        case autoStartRound(hole: Int)
    }

    public var tuning = Tuning()
    public var settings: WatchSettings
    public private(set) var hole: Int
    public private(set) var screen: MainScreen = .moving
    public var movement = MovementDetector()
    public var roundActive = false

    /// Where the current shot was hit from (the last shot's start), nil before the tee shot.
    public var shotSpot: Coordinate?
    /// The golfer tapped At ball for the current shot (nothing more to remind about).
    public var atBallTapped = false
    private var flashedForShot = false
    private var visitedGreen = false
    private var greenSince: Date?
    private var offGreenSince: Date?
    private var nextTeeSince: Date?
    private var startTeeSince: (hole: Int, since: Date)?
    private var atBallUntil: Date?
    private var doneShown: Set<Int> = []
    private var geometry: [Int: HoleGeometry]

    public init(geometry: [Int: HoleGeometry], hole: Int = 1, settings: WatchSettings = WatchSettings()) {
        self.geometry = geometry; self.hole = hole; self.settings = settings
    }

    public var isOnGreenView: Bool { screen == .green }

    /// A GPS fix (already filtered for accuracy) and speed (m/s, negative unknown).
    public mutating func update(location c: Coordinate, speed: Double, activityMoving: Bool? = nil, at now: Date) -> [Event] {
        var events: [Event] = []
        movement.update(speed: speed, activityMoving: activityMoving, at: now)
        guard let geo = geometry[hole] else { return events }

        // Round auto-start on the 1st or 10th tee.
        if !roundActive {
            if let start = [1, 10].first(where: { geometry[$0]?.isOnTee(c) == true }) {
                if startTeeSince?.hole != start { startTeeSince = (start, now) }
                if let s = startTeeSince, now.timeIntervalSince(s.since) >= tuning.autoStartDwell {
                    startTeeSince = nil
                    events.append(.autoStartRound(hole: start))
                }
            } else {
                startTeeSince = nil
            }
        }

        // Next hole's tee box: finish this hole (if not done yet) and move on.
        let next = hole % 18 + 1
        if hole != next, geometry[next]?.isOnTee(c) == true, !geo.isOnTee(c) {
            nextTeeSince = nextTeeSince ?? now
            if let s = nextTeeSince, now.timeIntervalSince(s) >= tuning.nextTeeDwell {
                nextTeeSince = nil
                if roundActive, !doneShown.contains(hole), shotSpot != nil || visitedGreen {
                    doneShown.insert(hole)
                    events.append(.holeFinished(hole))
                }
                events.append(.advance(to: next))
                return events
            }
        } else {
            nextTeeSince = nil
        }

        // Green: dwell inside (with a small buffer) to switch; stay until clearly off.
        if geo.isOnGreen(c, bufferYards: tuning.greenBufferYards) {
            offGreenSince = nil
            greenSince = greenSince ?? now
            if screen != .green, let g = greenSince, now.timeIntervalSince(g) >= tuning.greenDwell {
                visitedGreen = true
                if settings.autoGreenView { screen = .green }
                events.append(.enteredGreen)
            }
            if screen == .green || visitedGreen { return events }
        } else {
            greenSince = nil
            if visitedGreen {
                let off = geo.green.yardsOutside(c)
                if off >= tuning.leaveGreenYards { offGreenSince = offGreenSince ?? now }
                // Left the green toward the next hole: the hole is over.
                if off >= tuning.holeDoneYards, roundActive, !doneShown.contains(hole) {
                    doneShown.insert(hole)
                    screen = .holeDone(hole)
                    events.append(.holeFinished(hole))
                    return events
                }
                if screen == .green, let o = offGreenSince, now.timeIntervalSince(o) >= tuning.leaveGreenDwell {
                    screen = .moving
                }
                if screen == .green { return events }
            }
        }
        if case .holeDone = screen { return events }

        // At ball result stays up until it times out or the golfer walks off.
        if case .atBall = screen {
            if let u = atBallUntil, now < u, !movement.isMoving { return events }
            screen = .moving
        }

        // Tee: in this hole's tee box before the tee shot.
        if shotSpot == nil, geo.isOnTee(c, bufferYards: 2) {
            screen = .tee
            return events
        }
        if movement.isMoving {
            screen = .moving
        } else if movement.isStopped, let spot = shotSpot, Geo.yards(spot, c) >= tuning.stoppedAwayYards {
            if screen != .stopped {
                screen = .stopped
                if settings.flashWhenStopped, !atBallTapped, !(settings.flashOncePerShot && flashedForShot) {
                    flashedForShot = true
                    events.append(.flashAtBall)
                }
            }
        } else if screen == .tee || screen == .stopped {
            screen = .moving
        }
        return events
    }

    /// A shot started here (swing, tap at ball, Action button): the next shot's reminders start over.
    public mutating func shotStarted(at c: Coordinate) {
        shotSpot = c
        atBallTapped = false
        flashedForShot = false
        if screen == .tee || screen == .stopped { screen = .moving }
        if case .atBall = screen { screen = .moving }
    }

    /// At ball tapped: show the result. The spot becomes the next shot's start.
    public mutating func atBall(_ callout: ShotCallout, at c: Coordinate, now: Date) {
        screen = .atBall(callout)
        atBallUntil = now.addingTimeInterval(tuning.atBallSeconds)
        shotSpot = c
        atBallTapped = true
        flashedForShot = false
    }

    /// Tap on the green view's "back" or the yardage: leave the green view by hand (it won't reopen until the golfer
    /// steps off and on again). Tapping the green on the map opens it.
    public mutating func showGreen(_ on: Bool) {
        screen = on ? .green : .moving
    }

    /// The scoring card was saved or dismissed.
    public mutating func cardClosed() {
        if case .holeDone = screen { screen = .moving }
    }

    /// Moved to another hole (auto-advance, the card, or by hand).
    public mutating func setHole(_ n: Int) {
        guard n != hole else { return }
        hole = n
        shotSpot = nil
        atBallTapped = false
        flashedForShot = false
        visitedGreen = false
        greenSince = nil; offGreenSince = nil; nextTeeSince = nil; atBallUntil = nil
        doneShown.remove(n)
        screen = .moving
    }

    public mutating func newRound() {
        doneShown = []
        setHole(hole)
        shotSpot = nil
        screen = .moving
    }

    /// Whether to show the At ball button now.
    public var showsAtBall: Bool {
        switch screen {
        case .stopped, .tee: true
        case .moving: settings.alwaysShowAtBall
        default: false
        }
    }
}

/// What the Watch shows and says after At ball (and the club to hit next).
public struct ShotCallout: Equatable, Sendable {
    public var shotNumber: Int
    /// The shot just measured (yards), nil when there was no shot spot.
    public var shotYards: Int?
    public var isDrive: Bool
    public var toPin: Int
    public var playsLike: Int
    public var front: Int
    public var back: Int
    public var club: Club?
    public var strike: StrikeGrade?

    public init(shotNumber: Int, shotYards: Int?, isDrive: Bool, toPin: Int, playsLike: Int, front: Int, back: Int,
                club: Club?, strike: StrikeGrade? = nil) {
        self.shotNumber = shotNumber; self.shotYards = shotYards; self.isDrive = isDrive; self.toPin = toPin
        self.playsLike = playsLike; self.front = front; self.back = back; self.club = club; self.strike = strike
    }

    /// Builds the callout: `shotNumber` is the shot just finished (1 = tee shot), `from` where it was hit.
    public static func make(shotNumber: Int, from: Coordinate?, ball: Coordinate, hole: Hole, playsLike: Int?,
                            clubs: ClubDistances, strike: StrikeGrade? = nil) -> ShotCallout {
        let toPin = Int(Geo.yards(ball, hole.green).rounded())
        let pl = playsLike ?? toPin
        return ShotCallout(shotNumber: shotNumber,
                           shotYards: from.map { Int(Geo.yards($0, ball).rounded()) },
                           isDrive: shotNumber == 1 && hole.par >= 4,
                           toPin: toPin, playsLike: pl,
                           front: Int(Geo.yards(ball, hole.greenFront).rounded()),
                           back: Int(Geo.yards(ball, hole.greenBack).rounded()),
                           club: clubs.suggestion(forPlaysLike: pl), strike: strike)
    }

    /// "Drive, 247 yards" / "Shot 2, 162 yards".
    public var title: String {
        let what = isDrive ? "Drive" : "Shot \(shotNumber)"
        return shotYards.map { "\(what), \($0) yards" } ?? what
    }

    /// Short on-screen title: "Drive 247" / "Shot 2 · 162".
    public var shortTitle: String {
        let what = isDrive ? "Drive" : "Shot \(shotNumber)"
        return shotYards.map { isDrive ? "\(what) \($0)" : "\(what) · \($0)" } ?? what
    }

    /// The whole thing, spoken.
    public var spoken: String {
        var s = "\(title). \(toPin) to the pin"
        if playsLike != toPin { s += ", plays \(playsLike)" }
        s += ". Front \(front), back \(back)."
        if let club { s += " \(club.spokenName.prefix(1).uppercased() + club.spokenName.dropFirst())." }
        return s
    }
}

/// The moving screen's strip: advances every `interval` seconds; a swipe shows the swiped item and pauses for 10 s.
public struct StripRotator: Sendable, Equatable {
    public var count: Int
    public var interval: Double?
    public static let swipePause = 10.0
    private var anchor: Date
    private var anchorIndex = 0
    private var pausedUntil: Date?

    public init(count: Int, interval: Double?, start: Date) { self.count = max(1, count); self.interval = interval; anchor = start }

    public func index(at now: Date) -> Int {
        if let p = pausedUntil, now < p { return anchorIndex }
        guard let interval, interval > 0 else { return anchorIndex }
        let from = pausedUntil.map { max($0, anchor) } ?? anchor
        let steps = Int(max(0, now.timeIntervalSince(from)) / interval)
        return (anchorIndex + steps) % count
    }

    /// The golfer swiped to `index`.
    public mutating func swipe(to index: Int, at now: Date) {
        anchorIndex = ((index % count) + count) % count
        pausedUntil = now.addingTimeInterval(Self.swipePause)
        anchor = now
    }

    public mutating func setInterval(_ i: Double?, at now: Date) {
        anchorIndex = index(at: now); anchor = now; pausedUntil = nil; interval = i
    }
}
