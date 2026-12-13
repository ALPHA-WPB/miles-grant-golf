import Foundation

/// The round as both devices see it: started on either (or automatically on the 1st/10th tee), ended on either.
public struct RoundStatus: Codable, Equatable, Sendable {
    /// Local id shared by both devices for this round (a guest round has no server id).
    public var id: String
    /// The server's round player id once the phone (signed in) created the round there.
    public var roundPlayerId: String?
    public var startedAt: Date
    public var endedAt: Date?
    public var startHole: Int
    /// Last change to this status (start, end, server id).
    public var editedAt: Date

    public init(id: String = UUID().uuidString, roundPlayerId: String? = nil, startedAt: Date, endedAt: Date? = nil,
                startHole: Int = 1, editedAt: Date? = nil) {
        self.id = id; self.roundPlayerId = roundPlayerId; self.startedAt = startedAt; self.endedAt = endedAt
        self.startHole = startHole; self.editedAt = editedAt ?? startedAt
    }

    public var isActive: Bool { endedAt == nil }
}

/// Everything the phone and the Watch keep in step (WatchConnectivity). Each side sends its whole state whenever it
/// changes: `updateApplicationContext` (latest state), `transferUserInfo` (queued, for scores and shots), and
/// `sendMessage` when the other device is reachable. Merging is idempotent, so getting the same state twice is harmless.
public struct WatchSync: Codable, Equatable, Sendable {
    public enum Side: String, Codable, Sendable { case phone, watch }

    public var from: Side
    public var sentAt: Date
    /// The phone's sign-in token (phone -> Watch only; the Watch keeps it in its Keychain).
    public var token: String?
    public var tee: TeeKind?
    public var settings: WatchSettings?
    public var clubs: ClubDistances?
    public var round: RoundStatus?
    public var currentHole: Int?
    public var holeSetAt: Date?
    public var cards: RoundCards?
    /// Shots on every hole of the round (with clubs, picks and pending marks).
    public var shots: ShotLog?
    /// When `shots` last changed on the sending side.
    public var shotsEditedAt: Date?
    /// The Watch's permission answers (Watch -> phone only), for the iPhone's Watch settings (Privacy).
    public var permissions: [String: PermissionState]?

    public init(from: Side, sentAt: Date = .now) { self.from = from; self.sentAt = sentAt }

    public static let key = "syncV2"

    public func dictionary() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    public init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.key] as? Data, let s = try? JSONDecoder().decode(WatchSync.self, from: data) else {
            return nil
        }
        self = s
    }
}

/// One device's synced state, and the merge of the other device's.
public struct SyncedState: Codable, Equatable, Sendable {
    public var token: String?
    public var tee: TeeKind = .mens
    public var settings = WatchSettings()
    public var clubs = ClubDistances()
    public var round: RoundStatus?
    public var currentHole = 1
    public var holeSetAt: Date = .distantPast
    public var cards = RoundCards()
    public var shots = ShotLog()
    public var shotsEditedAt: Date = .distantPast
    /// The Watch's permission answers, keyed by `WatchPermission.rawValue` (set on the Watch, shown on the phone).
    public var permissions: [String: PermissionState] = [:]

    public init() {}

    // The token is never written to UserDefaults: the Watch keeps it in its Keychain (TokenStore).
    enum CodingKeys: String, CodingKey {
        case tee, settings, clubs, round, currentHole, holeSetAt, cards, shots, shotsEditedAt, permissions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tee = (try? c.decode(TeeKind.self, forKey: .tee)) ?? .mens
        settings = (try? c.decode(WatchSettings.self, forKey: .settings)) ?? WatchSettings()
        clubs = (try? c.decode(ClubDistances.self, forKey: .clubs)) ?? ClubDistances()
        round = try? c.decode(RoundStatus.self, forKey: .round)
        currentHole = (try? c.decode(Int.self, forKey: .currentHole)) ?? 1
        holeSetAt = (try? c.decode(Date.self, forKey: .holeSetAt)) ?? .distantPast
        cards = (try? c.decode(RoundCards.self, forKey: .cards)) ?? RoundCards()
        shots = (try? c.decode(ShotLog.self, forKey: .shots)) ?? ShotLog()
        shotsEditedAt = (try? c.decode(Date.self, forKey: .shotsEditedAt)) ?? .distantPast
        permissions = (try? c.decode([String: PermissionState].self, forKey: .permissions)) ?? [:]
    }

    /// What changed when merging the other device's state.
    public struct Changes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let token = Changes(rawValue: 1)
        public static let settings = Changes(rawValue: 2)
        public static let clubs = Changes(rawValue: 4)
        public static let roundStarted = Changes(rawValue: 8)
        public static let roundEnded = Changes(rawValue: 16)
        public static let hole = Changes(rawValue: 32)
        public static let cards = Changes(rawValue: 64)
        public static let shots = Changes(rawValue: 128)
        public static let tee = Changes(rawValue: 256)
        public static let roundId = Changes(rawValue: 512)
        public static let permissions = Changes(rawValue: 1024)
    }

    public func message(from side: WatchSync.Side, now: Date = .now) -> WatchSync {
        var m = WatchSync(from: side, sentAt: now)
        if side == .phone { m.token = token }
        m.tee = tee
        m.settings = settings; m.clubs = clubs; m.round = round
        m.currentHole = currentHole; m.holeSetAt = holeSetAt
        m.cards = cards; m.shots = shots; m.shotsEditedAt = shotsEditedAt
        if side == .watch { m.permissions = permissions }
        return m
    }

    /// Merges the other device's state: newest wins for settings, clubs, the round, the hole and each hole's card;
    /// the phone's token and tee win (they are set on the phone).
    @discardableResult
    public mutating func merge(_ m: WatchSync) -> Changes {
        var ch: Changes = []
        if m.from == .phone {
            if m.token != token { token = m.token; ch.insert(.token) }
            if let t = m.tee, t != tee { tee = t; ch.insert(.tee) }
        }
        if m.from == .watch, let p = m.permissions, p != permissions { permissions = p; ch.insert(.permissions) }
        if let s = m.settings {
            let merged = settings.merged(with: s)
            if merged != settings { settings = merged; ch.insert(.settings) }
        }
        if let c = m.clubs {
            let merged = clubs.merged(with: c)
            if merged != clubs { clubs = merged; ch.insert(.clubs) }
        }
        if let r = m.round {
            ch.formUnion(mergeRound(r))
        }
        if let h = m.currentHole, let at = m.holeSetAt, at > holeSetAt {
            if h != currentHole { ch.insert(.hole) }
            currentHole = h; holeSetAt = at
        }
        if let c = m.cards, c.roundKey == cards.roundKey || cards.roundKey == nil || c.roundKey == nil || ch.contains(.roundStarted) {
            if cards.merge(c) { ch.insert(.cards) }
        }
        if let s = m.shots, let at = m.shotsEditedAt {
            if at > shotsEditedAt {
                // Their log is newer as a whole, but keep any club picks made here later.
                var merged = s
                merged.apply(picks: shots.holes.values.flatMap { $0 }.clubPicks)
                if merged != shots { shots = merged; ch.insert(.shots) }
                shotsEditedAt = at
            } else if shots.apply(picks: s.holes.values.flatMap { $0 }.clubPicks) {
                ch.insert(.shots)
            }
        }
        return ch
    }

    mutating func mergeRound(_ r: RoundStatus) -> Changes {
        guard let mine = round else {
            round = r
            if r.isActive { startFresh(for: r); return [.roundStarted] }
            return []
        }
        if r.id == mine.id {
            guard r.editedAt > mine.editedAt else { return [] }
            var ch: Changes = []
            if mine.isActive, !r.isActive { ch.insert(.roundEnded) }
            if !mine.isActive, r.isActive { ch.insert(.roundStarted) }
            if r.roundPlayerId != mine.roundPlayerId { ch.insert(.roundId) }
            round = r
            if r.roundPlayerId != nil { cards.roundKey = r.roundPlayerId }
            return ch
        }
        // A different round: the one started later wins.
        guard r.startedAt > mine.startedAt else { return [] }
        round = r
        if r.isActive { startFresh(for: r); return mine.isActive ? [.roundEnded, .roundStarted] : [.roundStarted] }
        return mine.isActive ? [.roundEnded] : []
    }

    mutating func startFresh(for r: RoundStatus) {
        cards = RoundCards(roundKey: r.roundPlayerId ?? r.id)
        shots = ShotLog(currentHole: r.startHole)
        shotsEditedAt = r.startedAt
    }

    // MARK: Local changes (stamp them so they win on the other device)

    public mutating func startRound(hole: Int, at now: Date = .now) -> RoundStatus {
        let r = RoundStatus(startedAt: now, startHole: hole)
        round = r
        startFresh(for: r)
        setHole(hole, at: now)
        return r
    }

    public mutating func endRound(at now: Date = .now) {
        guard var r = round, r.isActive else { return }
        r.endedAt = now; r.editedAt = now
        round = r
    }

    /// The phone created the round on the server.
    public mutating func setRoundPlayerId(_ id: String?, at now: Date = .now) {
        guard var r = round, r.roundPlayerId != id else { return }
        r.roundPlayerId = id; r.editedAt = now
        round = r
        if let id { cards.roundKey = id }
    }

    public mutating func setHole(_ h: Int, at now: Date = .now) { currentHole = h; holeSetAt = now }

    public mutating func setCard(_ c: HoleCard) { cards.set(c) }

    public mutating func setShots(_ log: ShotLog, at now: Date = .now) { shots = log; shotsEditedAt = now }

    public static let key = "syncedState.v1"

    public static func load(from defaults: UserDefaults = .standard) -> SyncedState {
        guard let d = defaults.data(forKey: key), let s = try? JSONDecoder().decode(SyncedState.self, from: d) else { return SyncedState() }
        return s
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(self) { defaults.set(d, forKey: Self.key) }
    }
}
