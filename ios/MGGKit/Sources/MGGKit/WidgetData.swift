import Foundation

// Home Screen / Lock Screen widgets (iPhone widget extension). The app writes what only it knows (the round in
// progress, the last finished round, who is signed in) to the App Group; the widgets fetch wind, lightning and the
// public leaderboard themselves. No session token is shared: everything the widgets fetch is public.

/// Widget kinds, shared so the app can ask WidgetKit to reload a specific widget.
public enum WidgetKind {
    public static let conditions = "golf.milesgrant.conditions"
    public static let round = "golf.milesgrant.round"
}

// MARK: - Deep links

/// Where a tap on a widget opens the app: `milesgrant://play`, `milesgrant://play?hole=7`,
/// `milesgrant://scorecard`, `milesgrant://leaders`, `milesgrant://me`, `milesgrant://round/last`.
/// (`milesgrant://auth` is the sign-in callback and is not a deep link.)
public enum DeepLink: Equatable, Sendable {
    case play(hole: Int?)
    case scorecard
    case leaderboard
    case me
    case lastRound

    public var url: URL {
        var c = URLComponents()
        c.scheme = APIClient.callbackScheme
        switch self {
        case .play(let hole):
            c.host = "play"
            if let hole { c.queryItems = [URLQueryItem(name: "hole", value: String(hole))] }
        case .scorecard: c.host = "scorecard"
        case .leaderboard: c.host = "leaders"
        case .me: c.host = "me"
        case .lastRound: c.host = "round"; c.path = "/last"
        }
        return c.url!
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == APIClient.callbackScheme,
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch c.host?.lowercased() {
        case "play":
            let hole = c.queryItems?.first { $0.name == "hole" }?.value.flatMap(Int.init)
            self = .play(hole: hole.flatMap { (1...18).contains($0) ? $0 : nil })
        case "scorecard": self = .scorecard
        case "leaders", "leaderboard": self = .leaderboard
        case "me": self = .me
        case "round" where c.path == "/last": self = .lastRound
        default: return nil
        }
    }

    /// Tab in the iPhone app: 0 Play, 1 Scorecard, 2 Leaders, 3 Me. The last round's summary opens over the Scorecard.
    public var tab: Int {
        switch self {
        case .play: 0
        case .scorecard, .lastRound: 1
        case .leaderboard: 2
        case .me: 3
        }
    }
}

// MARK: - What the app shares

/// A round in progress, as the "Your round" widget shows it.
public struct WidgetRound: Codable, Equatable, Sendable {
    public var hole: Int
    public var par: Int
    /// "All 18", "Front 9"…
    public var label: String
    /// Strokes so far on the scored holes.
    public var strokes: Int
    /// Against par for the scored holes, `nil` before the first score.
    public var toPar: Int?
    public var holesScored: Int
    /// Compass bearing from your tee to the green on this hole, so wind words can say "Into you".
    public var holeBearing: Double
    public var updated: Date

    public init(hole: Int, par: Int, label: String, strokes: Int, toPar: Int?, holesScored: Int, holeBearing: Double,
                updated: Date) {
        self.hole = hole; self.par = par; self.label = label; self.strokes = strokes
        self.toPar = holesScored > 0 ? toPar : nil
        self.holesScored = holesScored; self.holeBearing = holeBearing; self.updated = updated
    }

    /// A round left open overnight shouldn't show as in progress the next day.
    public static let staleAfter: TimeInterval = 8 * 3600
    public func isStale(at now: Date) -> Bool { now.timeIntervalSince(updated) > Self.staleAfter }

    /// "E", "+3", "-1", or "–" before any score.
    public var toParText: String { toPar.map(RoundSummary.toParText) ?? "–" }
    /// "thru 6", or "No score yet".
    public var thruText: String { holesScored > 0 ? "thru \(holesScored)" : "No score yet" }

    /// Same round, same hole and score: no need to reload the widget (the time alone changing doesn't count).
    public func sameContent(as other: WidgetRound) -> Bool {
        var a = self, b = other
        a.updated = .distantPast; b.updated = .distantPast
        a.holeBearing = (a.holeBearing * 10).rounded(); b.holeBearing = (b.holeBearing * 10).rounded()
        return a == b
    }
}

/// The last finished round, for the widget when no round is going.
public struct WidgetLastRound: Codable, Equatable, Sendable {
    public var finishedAt: Date
    public var label: String
    public var gross: Int
    public var toPar: Int
    public var holesPlayed: Int

    public init(finishedAt: Date, label: String, gross: Int, toPar: Int, holesPlayed: Int) {
        self.finishedAt = finishedAt; self.label = label; self.gross = gross; self.toPar = toPar; self.holesPlayed = holesPlayed
    }

    public init?(_ round: FinishedRound, course: Course) {
        let s = round.summary(course: course)
        guard s.total.holesPlayed > 0 else { return nil }
        self.init(finishedAt: round.finishedAt, label: RoundActivityAttributes.label(for: s.roundType),
                  gross: s.total.gross, toPar: s.total.toPar, holesPlayed: s.total.holesPlayed)
    }

    public var toParText: String { RoundSummary.toParText(toPar) }
    /// "84 (+12)".
    public var scoreText: String { "\(gross) (\(toParText))" }
}

/// Who is signed in (id to find your row on the public leaderboard; first name for the widget).
public struct WidgetAccount: Codable, Equatable, Sendable {
    public var userId: String
    public var name: String
    public init(userId: String, name: String) { self.userId = userId; self.name = name }
}

/// Your place on the public leaderboard.
public struct LeaderboardSpot: Codable, Equatable, Sendable {
    public enum Board: String, Codable, Sendable { case eighteen, nine }
    public var board: Board
    public var rank: Int
    public var of: Int
    public var average: Double
    public var rounds: Int
    public var fetchedAt: Date

    public init(board: Board, rank: Int, of: Int, average: Double, rounds: Int, fetchedAt: Date) {
        self.board = board; self.rank = rank; self.of = of; self.average = average; self.rounds = rounds; self.fetchedAt = fetchedAt
    }

    /// Your row on the 18-hole board, else the 9-hole board. Ties share the better rank (same average, same place).
    public static func find(userId: String, in board: Leaderboard, now: Date = .now) -> LeaderboardSpot? {
        func look(_ rows: [LeaderboardEntry], _ kind: Board) -> LeaderboardSpot? {
            guard let me = rows.first(where: { $0.user_id == userId }) else { return nil }
            let better = rows.filter { $0.avg_score < me.avg_score }.count
            return LeaderboardSpot(board: kind, rank: better + 1, of: rows.count, average: me.avg_score,
                                   rounds: me.rounds_played, fetchedAt: now)
        }
        return look(board.eighteen, .eighteen) ?? look(board.nine, .nine)
    }

    /// "#3 of 12".
    public var rankText: String { "#\(rank) of \(of)" }
    /// "18 holes" / "9 holes".
    public var boardText: String { board == .eighteen ? "18 holes" : "9 holes" }
    /// "Avg 86.4".
    public var averageText: String { String(format: "Avg %.1f", average) }
}

/// Wind, temperature and lightning at the course, as last fetched (cached so the widget can show the last
/// known conditions if a fetch fails on patchy coverage).
public struct WidgetConditions: Codable, Equatable, Sendable {
    public var windMph: Double
    public var windFromDegrees: Double
    public var temperatureF: Double?
    /// `nil` when clear (or unknown, see `lightningKnown`).
    public var lightning: LightningRule.Alert?
    /// False when the lightning check failed, so the widget doesn't claim "clear".
    public var lightningKnown: Bool
    public var fetchedAt: Date

    public init(wind: Wind, lightning: LightningRule.Alert?, lightningKnown: Bool = true, fetchedAt: Date) {
        windMph = wind.mph; windFromDegrees = wind.fromDegrees; temperatureF = wind.temperatureF
        self.lightning = lightning; self.lightningKnown = lightningKnown; self.fetchedAt = fetchedAt
    }

    public var wind: Wind { Wind(mph: windMph, fromDegrees: windFromDegrees, temperatureF: temperatureF) }
}

// MARK: - Storage (App Group)

/// Reads and writes the widget data in the App Group shared by the iPhone app and its widget extension.
public struct WidgetStore: @unchecked Sendable {
    public static let appGroup = ComplicationSnapshot.appGroup
    let defaults: UserDefaults?

    /// Falls back to nothing stored if the App Group isn't granted (widgets then show their empty states).
    public init(defaults: UserDefaults? = UserDefaults(suiteName: WidgetStore.appGroup)) { self.defaults = defaults }

    enum Key: String { case round = "widget.round", lastRound = "widget.lastRound", account = "widget.account",
                            spot = "widget.spot", conditions = "widget.conditions" }

    private func get<T: Decodable>(_ key: Key) -> T? {
        defaults?.data(forKey: key.rawValue).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func set<T: Encodable>(_ value: T?, _ key: Key) {
        if let value, let data = try? JSONEncoder().encode(value) { defaults?.set(data, forKey: key.rawValue) }
        else { defaults?.removeObject(forKey: key.rawValue) }
    }

    public var round: WidgetRound? { get { get(.round) } nonmutating set { set(newValue, .round) } }
    public var lastRound: WidgetLastRound? { get { get(.lastRound) } nonmutating set { set(newValue, .lastRound) } }
    public var account: WidgetAccount? { get { get(.account) } nonmutating set { set(newValue, .account) } }
    public var spot: LeaderboardSpot? { get { get(.spot) } nonmutating set { set(newValue, .spot) } }
    public var conditions: WidgetConditions? { get { get(.conditions) } nonmutating set { set(newValue, .conditions) } }
}

// MARK: - Conditions wording

/// Words and numbers for the course conditions widget, all in one place so the families stay consistent.
public struct ConditionsDisplay: Equatable, Sendable {
    public var conditions: WidgetConditions
    /// The hole you're on when a round is going (wind words are then relative to it).
    public var hole: Int?
    public var holeBearing: Double?
    public var now: Date

    public init(conditions: WidgetConditions, round: WidgetRound?, now: Date) {
        self.conditions = conditions
        let live = round.flatMap { $0.isStale(at: now) ? nil : $0 }
        hole = live?.hole
        holeBearing = live?.holeBearing
        self.now = now
    }

    var wind: Wind { conditions.wind }

    /// "12 mph".
    public var windSpeedText: String { "\(Int(wind.mph.rounded())) mph" }
    /// Where it blows from: "NE".
    public var windFromText: String { LightningRule.cardinal(wind.fromDegrees) }
    /// "Into you", "Left to right" on the hole you're on; otherwise "From the NE". "Calm" under 1 mph.
    public var windWords: String {
        if wind.mph < 1 { return "Calm" }
        if let holeBearing { return wind.relativeDescription(holeBearing: holeBearing) }
        return "From the \(windFromText)"
    }
    /// Clockwise rotation for an up-pointing arrow: toward the green when a round is going, else north-up.
    public var arrowDegrees: Double { wind.arrowDegrees(heading: holeBearing ?? 0) }
    /// "84°", or nil when the report had no temperature.
    public var temperatureText: String? { conditions.temperatureF.map { "\(Int($0.rounded()))°" } }

    /// The alert, unless its 30 minutes have run out by `now` (the widget may be drawn after the all-clear time).
    public var activeLightning: LightningRule.Alert? {
        guard let a = conditions.lightning, now < a.allClearAt else { return nil }
        return a
    }
    /// "Lightning 8 mi SW", "No lightning", or "Lightning: no data".
    public var lightningTitle: String {
        if let a = activeLightning { return "Lightning \(Int(a.miles.rounded())) mi \(a.direction)" }
        return conditions.lightningKnown ? "No lightning" : "Lightning: no data"
    }
    /// Short form for tight spots: "8 mi SW", "Clear", "–".
    public var lightningShort: String {
        if let a = activeLightning { return "\(Int(a.miles.rounded())) mi \(a.direction)" }
        return conditions.lightningKnown ? "Clear" : "–"
    }
    /// "None within 20 mi" when clear.
    public var clearDetail: String { "None within \(Int(LightningRule.radiusMiles)) mi" }
    /// The fetch is older than 30 minutes, so say when it's from.
    public var isOld: Bool { now.timeIntervalSince(conditions.fetchedAt) > 30 * 60 }

    /// One line for the Lock Screen inline slot: "12 mph NE · 84°" or "Lightning 8 mi SW".
    public var inlineText: String {
        if activeLightning != nil { return lightningTitle }
        let windPart = wind.mph < 1 ? "Calm" : windSpeedText + " " + windFromText
        return [windPart, temperatureText].compactMap { $0 }.joined(separator: " · ")
    }

    /// Spoken summary for VoiceOver.
    public var accessibilityText: String {
        var parts = ["Wind \(windSpeedText), \(windWords)"]
        if let t = conditions.temperatureF { parts.append("\(Int(t.rounded())) degrees") }
        parts.append(activeLightning.map { "Lightning \(Int($0.miles.rounded())) miles \($0.direction). Take shelter" } ?? lightningTitle)
        return parts.joined(separator: ". ")
    }
}

// MARK: - Round widget content

/// What the "Your round" widget shows: the round in progress, else a recap (last round and/or leaderboard
/// spot), else a prompt to start one.
public enum RoundWidgetContent: Equatable, Sendable {
    case playing(WidgetRound)
    case recap(last: WidgetLastRound?, spot: LeaderboardSpot?)
    case start(signedIn: Bool)

    /// A last round older than this gives way to the leaderboard spot on the small widget.
    public static let recentRound: TimeInterval = 7 * 24 * 3600

    public static func choose(round: WidgetRound?, last: WidgetLastRound?, spot: LeaderboardSpot?, signedIn: Bool,
                              now: Date) -> RoundWidgetContent {
        if let round, !round.isStale(at: now) { return .playing(round) }
        let spot = signedIn ? spot : nil
        if last != nil || spot != nil { return .recap(last: last, spot: spot) }
        return .start(signedIn: signedIn)
    }

    /// Where a tap goes: the scorecard during a round, the last round's summary, the leaderboard, or Play.
    public var link: DeepLink {
        switch self {
        case .playing: .scorecard
        case .recap(let last, _) where last != nil: .lastRound
        case .recap: .leaderboard
        case .start: .play(hole: nil)
        }
    }

    /// For the small widget, which has room for one thing: the last round if it's recent, else the spot.
    public func smallShowsSpot(now: Date) -> Bool {
        guard case .recap(let last, let spot) = self, spot != nil else { return false }
        guard let last else { return true }
        return now.timeIntervalSince(last.finishedAt) > Self.recentRound
    }
}

// MARK: - Refresh decisions

public enum WidgetRefresh {
    /// Normal conditions refresh (Open-Meteo updates about every 15 minutes).
    public static let conditionsInterval: TimeInterval = 15 * 60
    /// While lightning is near, check more often so distance and the all-clear stay current.
    public static let lightningInterval: TimeInterval = 5 * 60
    /// After a failed fetch, try again sooner.
    public static let retryInterval: TimeInterval = 5 * 60
    /// The round widget during a round (the app also reloads it on every hole or score change).
    public static let roundInterval: TimeInterval = 15 * 60
    /// The round widget with no round going (leaderboard changes rarely).
    public static let idleInterval: TimeInterval = 60 * 60

    /// When WidgetKit should ask for a new conditions timeline.
    public static func nextConditionsReload(now: Date, lightning: LightningRule.Alert?, fetchFailed: Bool) -> Date {
        if let a = lightning, now < a.allClearAt {
            // A minute after the all-clear time confirms it, unless the 5-minute check comes first.
            return min(now.addingTimeInterval(lightningInterval), a.allClearAt.addingTimeInterval(60))
        }
        return now.addingTimeInterval(fetchFailed ? retryInterval : conditionsInterval)
    }

    /// Entry dates for one conditions timeline: now, plus the all-clear moment if it falls before the next reload
    /// (so the widget flips to "No lightning" on time even if the reload is late).
    public static func conditionsEntryDates(now: Date, lightning: LightningRule.Alert?, reloadAt: Date) -> [Date] {
        guard let a = lightning, a.allClearAt > now, a.allClearAt < reloadAt else { return [now] }
        return [now, a.allClearAt]
    }

    public static func nextRoundReload(now: Date, playing: Bool) -> Date {
        now.addingTimeInterval(playing ? roundInterval : idleInterval)
    }

    /// Should the app ask WidgetKit to redraw the round widget? Only when what it shows changed (reloads are rationed).
    public static func shouldReloadRound(new: WidgetRound?, old: WidgetRound?) -> Bool {
        switch (new, old) {
        case (nil, nil): false
        case let (n?, o?): !n.sameContent(as: o)
        default: true
        }
    }

    /// Should the app redraw the conditions widget after its own lightning check? When lightning starts, ends,
    /// moves a mile or more, or changes direction; not for wind (the widget refreshes that itself).
    public static func shouldReloadConditions(new: LightningRule.Alert?, old: LightningRule.Alert?) -> Bool {
        switch (new, old) {
        case (nil, nil): false
        case let (n?, o?): Int(n.miles.rounded()) != Int(o.miles.rounded()) || n.direction != o.direction
        default: true
        }
    }
}
