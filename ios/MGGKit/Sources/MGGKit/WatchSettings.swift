import Foundation

/// The Watch's settings. All are set on the iPhone (Settings > Watch) except the two quick toggles on the Watch's
/// Round page (voice mute, auto swing detection). Synced both ways; the newer `editedAt` wins as a whole.
public struct WatchSettings: Codable, Equatable, Sendable {
    /// Speeds saved by builds before the ticker (read only, to carry "Off" over).
    enum LegacyStripSpeed: String, Codable { case fast, medium, slow, slowest, off }

    // Main screen
    /// How fast the main page's ticker scrolls (Slow by default; Off shows a still list).
    public var tickerSpeed: TickerSpeed = .medium
    /// Ball here pulses gold (with one haptic) when the golfer stops after a shot.
    public var flashWhenStopped = true
    /// Unused since Ball here is always on the main page (kept so older settings still decode and sync).
    public var alwaysShowAtBall = false
    /// If Ball here was never tapped, the next swing's spot ends the previous shot.
    public var autoMarkOnNextSwing = true
    /// Flash Ball here only once per shot.
    public var flashOncePerShot = false
    /// Switch to the green view when the golfer walks onto the green.
    public var autoGreenView = true

    // Shots
    /// Watch quick toggle too.
    public var autoSwingDetection = true
    /// Listen for the club hitting the ball on full swings (on the Watch only, nothing saved).
    public var microphone = true

    // Voice
    public var voiceOn = true
    /// 0...1.
    public var voiceVolume = 0.8
    /// Speak only with the wrist raised or right after a tap.
    public var muteWhenWristDown = true
    /// Watch quick toggle: silence the voice for now (separate from Voice on/off on the phone).
    public var voiceMuted = false

    public var editedAt: Date

    public init(editedAt: Date = .distantPast) { self.editedAt = editedAt }

    /// The two settings that can be changed on the Watch with one tap.
    public mutating func setQuickToggles(voiceMuted: Bool? = nil, autoSwingDetection: Bool? = nil, at: Date = .now) {
        if let voiceMuted { self.voiceMuted = voiceMuted }
        if let autoSwingDetection { self.autoSwingDetection = autoSwingDetection }
        editedAt = at
    }

    /// Settings from the other device: the newer set wins.
    public func merged(with other: WatchSettings) -> WatchSettings { other.editedAt > editedAt ? other : self }

    /// Whether to speak now.
    public func shouldSpeak(wristRaised: Bool, justTapped: Bool) -> Bool {
        guard voiceOn, !voiceMuted else { return false }
        return !muteWhenWristDown || wristRaised || justTapped
    }

    // Decoding tolerates settings saved by an older build (missing keys keep their defaults).
    enum CodingKeys: String, CodingKey {
        case tickerSpeed, stripSpeed, flashWhenStopped, alwaysShowAtBall, autoMarkOnNextSwing, flashOncePerShot, autoGreenView
        case autoSwingDetection, microphone, voiceOn, voiceVolume, muteWhenWristDown, voiceMuted, editedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WatchSettings()
        if let t = try? c.decode(TickerSpeed.self, forKey: .tickerSpeed) {
            tickerSpeed = t
        } else {
            // Before the ticker: "Off" stays off; any other strip speed becomes the new default, Slow.
            tickerSpeed = (try? c.decode(LegacyStripSpeed.self, forKey: .stripSpeed)) == .off ? .off : d.tickerSpeed
        }
        flashWhenStopped = (try? c.decode(Bool.self, forKey: .flashWhenStopped)) ?? d.flashWhenStopped
        alwaysShowAtBall = (try? c.decode(Bool.self, forKey: .alwaysShowAtBall)) ?? d.alwaysShowAtBall
        autoMarkOnNextSwing = (try? c.decode(Bool.self, forKey: .autoMarkOnNextSwing)) ?? d.autoMarkOnNextSwing
        flashOncePerShot = (try? c.decode(Bool.self, forKey: .flashOncePerShot)) ?? d.flashOncePerShot
        autoGreenView = (try? c.decode(Bool.self, forKey: .autoGreenView)) ?? d.autoGreenView
        autoSwingDetection = (try? c.decode(Bool.self, forKey: .autoSwingDetection)) ?? d.autoSwingDetection
        microphone = (try? c.decode(Bool.self, forKey: .microphone)) ?? d.microphone
        voiceOn = (try? c.decode(Bool.self, forKey: .voiceOn)) ?? d.voiceOn
        voiceVolume = (try? c.decode(Double.self, forKey: .voiceVolume)) ?? d.voiceVolume
        muteWhenWristDown = (try? c.decode(Bool.self, forKey: .muteWhenWristDown)) ?? d.muteWhenWristDown
        voiceMuted = (try? c.decode(Bool.self, forKey: .voiceMuted)) ?? d.voiceMuted
        editedAt = (try? c.decode(Date.self, forKey: .editedAt)) ?? .distantPast
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tickerSpeed, forKey: .tickerSpeed)
        try c.encode(flashWhenStopped, forKey: .flashWhenStopped)
        try c.encode(alwaysShowAtBall, forKey: .alwaysShowAtBall)
        try c.encode(autoMarkOnNextSwing, forKey: .autoMarkOnNextSwing)
        try c.encode(flashOncePerShot, forKey: .flashOncePerShot)
        try c.encode(autoGreenView, forKey: .autoGreenView)
        try c.encode(autoSwingDetection, forKey: .autoSwingDetection)
        try c.encode(microphone, forKey: .microphone)
        try c.encode(voiceOn, forKey: .voiceOn)
        try c.encode(voiceVolume, forKey: .voiceVolume)
        try c.encode(muteWhenWristDown, forKey: .muteWhenWristDown)
        try c.encode(voiceMuted, forKey: .voiceMuted)
        try c.encode(editedAt, forKey: .editedAt)
    }

    public static let key = "watchSettings.v1"

    public static func load(from defaults: UserDefaults = .standard) -> WatchSettings {
        guard let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(WatchSettings.self, from: data) else {
            return WatchSettings()
        }
        return s
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

/// The golfer's carry distance per club (iPhone setting, synced to the Watch) and the club suggestion at the ball.
public struct ClubDistances: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var club: Club
        public var yards: Int
        /// In the bag.
        public var enabled: Bool
        public var id: Club { club }
        public init(club: Club, yards: Int, enabled: Bool = true) { self.club = club; self.yards = yards; self.enabled = enabled }
    }

    public var entries: [Entry]
    public var editedAt: Date

    public static let defaultYards: [(Club, Int)] = [
        (.driver, 220), (.wood3, 180), (.wood5, 170), (.hybrid, 165), (.iron3, 160), (.iron4, 155), (.iron5, 150),
        (.iron6, 140), (.iron7, 130), (.iron8, 120), (.iron9, 110), (.pw, 100), (.gw, 85), (.sw, 70), (.lw, 55),
    ]

    public init(entries: [Entry] = ClubDistances.defaultYards.map { Entry(club: $0.0, yards: $0.1) },
                editedAt: Date = .distantPast) {
        self.entries = entries; self.editedAt = editedAt
    }

    public static let maxYards = 400

    public mutating func set(_ club: Club, yards: Int? = nil, enabled: Bool? = nil, at: Date = .now) {
        guard let i = entries.firstIndex(where: { $0.club == club }) else { return }
        if let yards { entries[i].yards = max(1, min(Self.maxYards, yards)) }
        if let enabled { entries[i].enabled = enabled }
        editedAt = at
    }

    public func yards(_ club: Club) -> Int? { entries.first { $0.club == club && $0.enabled }?.yards }

    /// The club in the bag whose distance is nearest `playsLike` yards (the longer club on a tie, since most
    /// amateurs come up short). Nil with no clubs, or inside wedge-chip range (under half the shortest club).
    public func suggestion(forPlaysLike playsLike: Int) -> Club? {
        let bag = entries.filter { $0.enabled && $0.club != .putter }
        guard let shortest = bag.map(\.yards).min(), playsLike >= shortest / 2 else { return nil }
        return bag.min { a, b in
            let da = abs(a.yards - playsLike), db = abs(b.yards - playsLike)
            return da != db ? da < db : a.yards > b.yards
        }?.club
    }

    /// Average tracked distance per club (full shots with a club and a measured distance), a hint shown on the
    /// phone next to each entry. Never changes the table by itself.
    public static func averages(from shots: [TrackedShot]) -> [Club: (yards: Int, count: Int)] {
        var sums: [Club: (Int, Int)] = [:]
        for s in shots where s.kind == .full {
            guard let c = s.club, c != .putter, let y = s.yards, y > 0 else { continue }
            let old = sums[c] ?? (0, 0)
            sums[c] = (old.0 + y, old.1 + 1)
        }
        return sums.mapValues { (yards: Int((Double($0.0) / Double($0.1)).rounded()), count: $0.1) }
    }

    public func merged(with other: ClubDistances) -> ClubDistances { other.editedAt > editedAt ? other : self }

    public static let key = "clubDistances.v1"

    public static func load(from defaults: UserDefaults = .standard) -> ClubDistances {
        guard let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(ClubDistances.self, from: data) else {
            return ClubDistances()
        }
        return s
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}
