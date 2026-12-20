import Foundation

/// Clubs the golfer can put on a shot (optional; a short list, no per-bag setup).
public enum Club: String, Codable, CaseIterable, Sendable, Identifiable {
    case driver, wood3, wood5, hybrid
    case iron3, iron4, iron5, iron6, iron7, iron8, iron9
    case pw, gw, sw, lw, putter

    public var id: String { rawValue }

    /// Short label for lists and chips ("Driver", "3W", "7i", "PW", "Putter").
    public var label: String {
        switch self {
        case .driver: "Driver"
        case .wood3: "3W"
        case .wood5: "5W"
        case .hybrid: "Hybrid"
        case .iron3: "3i"
        case .iron4: "4i"
        case .iron5: "5i"
        case .iron6: "6i"
        case .iron7: "7i"
        case .iron8: "8i"
        case .iron9: "9i"
        case .pw: "PW"
        case .gw: "GW"
        case .sw: "SW"
        case .lw: "LW"
        case .putter: "Putter"
        }
    }

    /// Spoken / long name for VoiceOver.
    public var spokenName: String {
        switch self {
        case .wood3: "3 wood"
        case .wood5: "5 wood"
        case .iron3, .iron4, .iron5, .iron6, .iron7, .iron8, .iron9: "\(label.dropLast()) iron"
        case .pw: "pitching wedge"
        case .gw: "gap wedge"
        case .sw: "sand wedge"
        case .lw: "lob wedge"
        default: label.lowercased()
        }
    }
}

/// One shot on a hole: where and when it was hit, how it was found, and (once the next shot or the
/// end of the hole is known) how far it went.
public struct TrackedShot: Codable, Hashable, Sendable, Identifiable {
    public enum Source: String, Codable, Sendable { case auto, manual }
    /// `chip` covers chips and pitches (partial swings).
    public enum Kind: String, Codable, Sendable { case full, chip, putt }

    public var id: String
    public var hole: Int
    public var time: Date
    public var location: Coordinate
    public var source: Source
    public var kind: Kind
    public var club: Club?
    /// When the club was last picked (on the Watch or the phone); the newer pick wins when they meet.
    public var clubSetAt: Date?
    /// To the next shot, or to the pin for the hole's last shot once the hole is over. Nil while unknown.
    public var yards: Int?
    /// A chip or putt the Watch wasn't sure about: counted, with a one-tap confirm/undo (nil = sure).
    public var pending: Bool?
    /// Swing detection confidence 0...1 (nil for shots marked by hand).
    public var confidence: Double?
    /// The real swing felt for a shot that was marked by hand first (At ball, Action button).
    public var swungAt: Date?
    /// Sound check (beta): how the strike sounded, when the Watch was sure.
    public var strike: StrikeGrade?
    /// The swing detector felt a real strike (motion jolt and/or a click on the microphone). Nil: unknown.
    public var impactFelt: Bool?

    public init(id: String = UUID().uuidString, hole: Int, time: Date, location: Coordinate, source: Source,
                kind: Kind, club: Club? = nil, clubSetAt: Date? = nil, yards: Int? = nil, pending: Bool? = nil,
                confidence: Double? = nil, swungAt: Date? = nil, strike: StrikeGrade? = nil) {
        self.id = id; self.hole = hole; self.time = time; self.location = location; self.source = source
        self.kind = kind; self.club = club; self.clubSetAt = clubSetAt; self.yards = yards
        self.pending = pending; self.confidence = confidence; self.swungAt = swungAt; self.strike = strike
    }

    public var isPending: Bool { pending == true }
}

/// A hole's green: the traced outline from the 3D course data, or a circle round the middle if there is none.
public struct GreenArea: Sendable, Equatable {
    public var center: Coordinate
    /// Outline as traced (lat/lng ring). Empty means "use the radius".
    public var outline: [Coordinate]
    public var radiusYards: Double

    public init(center: Coordinate, outline: [Coordinate] = [], radiusYards: Double = 17) {
        self.center = center; self.outline = outline; self.radiusYards = radiusYards
    }

    public func contains(_ c: Coordinate) -> Bool {
        guard outline.count >= 3 else { return Geo.yards(center, c) <= radiusYards }
        // Ray casting in the lat/lng plane (fine over a green's few dozen yards).
        var inside = false
        var j = outline.count - 1
        for i in outline.indices {
            let a = outline[i], b = outline[j]
            if (a.lat > c.lat) != (b.lat > c.lat),
               c.lng < (b.lng - a.lng) * (c.lat - a.lat) / (b.lat - a.lat) + a.lng {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Green outlines bundled in MGGKit (`greens.json`, the `green` polygons of the website's 3D course data).
    public static func bundledOutlines() -> [Int: [Coordinate]] {
        guard let url = Bundle.module.url(forResource: "greens", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: [[Double]]].self, from: data) else { return [:] }
        var out: [Int: [Coordinate]] = [:]
        for (k, ring) in raw {
            guard let h = Int(k) else { continue }
            out[h] = ring.compactMap { $0.count == 2 ? Coordinate(lat: $0[0], lng: $0[1]) : nil }
        }
        return out
    }

    /// Every hole's green: traced outline where there is one, otherwise a circle reaching the front/back edges.
    public static func all(for course: Course, outlines: [Int: [Coordinate]] = bundledOutlines()) -> [Int: GreenArea] {
        var out: [Int: GreenArea] = [:]
        for h in course.holes {
            let center = h.greenCenter ?? h.green
            let r = max(Geo.yards(center, h.greenFront), Geo.yards(center, h.greenBack), 8)
            out[h.number] = GreenArea(center: center, outline: outlines[h.number] ?? [], radiusYards: r)
        }
        return out
    }
}

/// Every hole's shots for the round in progress (kept on the Watch, sent to the phone; never to the server).
public struct ShotLog: Codable, Equatable, Sendable {
    public var holes: [Int: [TrackedShot]] = [:]
    /// Holes the golfer has moved on from: their last shot is measured to the pin.
    public var closed: Set<Int> = []
    public var currentHole: Int = 1

    public init(holes: [Int: [TrackedShot]] = [:], closed: Set<Int> = [], currentHole: Int = 1) {
        self.holes = holes; self.closed = closed; self.currentHole = currentHole
    }

    public func shots(hole: Int) -> [TrackedShot] { holes[hole] ?? [] }
    public var isEmpty: Bool { holes.values.allSatisfy(\.isEmpty) }
    public var lastShotTime: Date? { holes.values.flatMap { $0 }.map(\.time).max() }

    /// A log whose newest shot is more than `age` old belongs to an earlier round.
    public func isStale(now: Date, age: TimeInterval = 12 * 3600) -> Bool {
        guard let t = lastShotTime else { return false }
        return now.timeIntervalSince(t) > age
    }

    /// The most recently left hole that has shots (shown under the current hole on the Watch).
    public var previousHole: Int? {
        closed.filter { $0 != currentHole && !(holes[$0] ?? []).isEmpty }
            .max { (holes[$0]?.last?.time ?? .distantPast) < (holes[$1]?.last?.time ?? .distantPast) }
    }

    /// Club picks from the other device (newest pick wins). Returns true if anything changed.
    @discardableResult
    public mutating func apply(picks: [ClubPick]) -> Bool {
        var changed = false
        for p in picks {
            for (h, list) in holes {
                guard let i = list.firstIndex(where: { $0.id == p.shotId }) else { continue }
                if (list[i].clubSetAt ?? .distantPast) < p.at {
                    holes[h]![i].club = p.club
                    holes[h]![i].clubSetAt = p.at
                    changed = true
                }
            }
        }
        return changed
    }
}

/// A club picked for one shot (or cleared, `club == nil`), sent between Watch and phone.
public struct ClubPick: Codable, Hashable, Sendable {
    public var shotId: String
    public var club: Club?
    public var at: Date
    public init(shotId: String, club: Club?, at: Date) { self.shotId = shotId; self.club = club; self.at = at }
}

extension Array where Element == TrackedShot {
    /// The Watch's shots for a hole, keeping clubs picked later on this device (the phone).
    public func mergingClubs(from mine: [TrackedShot]) -> [TrackedShot] {
        let byId = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return map { s in
            guard let m = byId[s.id], (m.clubSetAt ?? .distantPast) > (s.clubSetAt ?? .distantPast) else { return s }
            var s = s
            s.club = m.club; s.clubSetAt = m.clubSetAt
            return s
        }
    }

    /// The newest club picks in this list (for sending back to the other device).
    public var clubPicks: [ClubPick] {
        compactMap { s in s.clubSetAt.map { ClubPick(shotId: s.id, club: s.club, at: $0) } }
    }

    /// "Driver 245 · 7i 150 · Putter 12" style summary.
    public var summaryText: String {
        map { s in
            let name = s.club?.label ?? (s.kind == .putt ? "Putt" : "Shot")
            return s.yards.map { "\(name) \($0)" } ?? name
        }.joined(separator: " · ")
    }
}

/// Automatic shot tracking: swings detected on the Watch become shots at the GPS spot of the swing,
/// with practice swings filtered out and manual marks (tap or Action button) merged in. Pure logic so
/// it can be tested; the Watch feeds it swings, marks and hole changes.
public struct ShotTracker: Sendable {
    public struct Rules: Sendable, Equatable {
        /// A swing this soon after the previous auto shot...
        public var practiceWindow: TimeInterval = 15
        /// ...and this close to it was a practice swing: the later one is kept.
        public var practiceYards: Double = 10
        /// A manual mark this close in time to an auto shot is the same shot (the mark replaces it).
        public var mergeWindow: TimeInterval = 10
        /// A swing this close to a shot marked by hand (At ball) that hasn't been swung yet is that shot's swing.
        public var markedSpotYards: Double = 15
        /// ...if it comes within this long of the mark.
        public var markedSpotWindow: TimeInterval = 5 * 60
        /// Ball here tapped after the swing, at the same spot (within `markedSpotYards`) and this soon: the same shot.
        public var tapAfterSwingWindow: TimeInterval = 120
        /// Ball here tapped twice at the same spot this soon (before swinging): still one shot.
        public var repeatTapWindow: TimeInterval = 45
        /// A shot is measured to the next swing's spot even if At ball wasn't tapped (Watch setting "Auto-mark on next
        /// swing"). Off: only a spot marked by hand ends a shot; otherwise its distance stays unknown.
        public var measureToNextSwing = true
        public init() {}
    }

    /// What the swing detector knows about a swing, beyond its time and place.
    public struct SwingInfo: Equatable, Sendable {
        public var kind: TrackedShot.Kind
        /// A real strike was felt (motion jolt and/or a click on the microphone lined up with it). Nil: unknown.
        public var impact: Bool?
        public var confidence: Double
        public var strike: StrikeGrade?
        /// Chips and putts: counted, but with a confirm/undo.
        public var pending: Bool
        public init(kind: TrackedShot.Kind, impact: Bool?, confidence: Double, strike: StrikeGrade? = nil, pending: Bool = false) {
            self.kind = kind; self.impact = impact; self.confidence = confidence; self.strike = strike; self.pending = pending
        }
    }

    public enum Outcome: Equatable, Sendable {
        /// A new shot (its number on the hole).
        case added(Int)
        /// Replaced the previous shot (practice swing, or a mark over an auto shot); its number.
        case replaced(Int)
        /// Swing absorbed by a manual mark made just before.
        case ignored
        /// The swing of a shot already marked by hand at the ball (its number): nothing new to count.
        case swungMarked(Int)
    }

    public private(set) var log: ShotLog
    public var rules = Rules()
    private var greens: [Int: GreenArea]
    private var pins: [Int: Coordinate]

    public init(course: Course, log: ShotLog = ShotLog(), greens: [Int: GreenArea]? = nil) {
        self.log = log
        self.greens = greens ?? GreenArea.all(for: course)
        self.pins = Dictionary(uniqueKeysWithValues: course.holes.map { ($0.number, $0.green) })
    }

    /// Today's pins moved: re-measure the last shot of finished holes.
    public mutating func update(course: Course) {
        pins = Dictionary(uniqueKeysWithValues: course.holes.map { ($0.number, $0.green) })
        for h in log.holes.keys { recompute(h) }
    }

    public var currentHole: Int { log.currentHole }
    public var shots: [TrackedShot] { log.shots(hole: log.currentHole) }

    public func isOnGreen(_ c: Coordinate, hole: Int) -> Bool { greens[hole]?.contains(c) ?? false }

    /// A swing the Watch felt at `time`, where the Watch was then. `info` (from the swing classifier) says what kind of
    /// swing and whether a real strike was felt; without it, a swing on the green is a putt and anything else a full shot.
    @discardableResult
    public mutating func feed(swing time: Date, location: Coordinate, info: SwingInfo? = nil) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        let onGreen = isOnGreen(location, hole: h)
        let kind: TrackedShot.Kind = onGreen ? .putt : (info?.kind == .putt ? .chip : info?.kind ?? .full)
        if let last = list.last {
            let dt = time.timeIntervalSince(last.time)
            if last.source == .manual, last.swungAt == nil, dt >= 0, dt <= rules.markedSpotWindow,
               Geo.yards(last.location, location) <= rules.markedSpotYards {
                // The shot was marked at the ball (At ball / Action button): this is its swing.
                list[list.count - 1].swungAt = time
                list[list.count - 1].confidence = info?.confidence
                if let strike = info?.strike { list[list.count - 1].strike = strike }
                store(list, hole: h)
                return .swungMarked(list.count)
            }
            if last.source == .manual, abs(dt) <= rules.mergeWindow { return .ignored }
            if last.source == .auto, dt >= 0, dt <= rules.practiceWindow,
               Geo.yards(last.location, location) <= rules.practiceYards {
                // Practice swings: keep the one with a real strike; with none (or both), keep the later one.
                let lastHit = last.impactFelt == true
                if lastHit, info?.impact == false { return .ignored }
                if !(lastHit && info?.impact == true) {
                    list[list.count - 1].time = time
                    list[list.count - 1].location = location
                    list[list.count - 1].kind = kind
                    list[list.count - 1].confidence = info?.confidence
                    list[list.count - 1].strike = info?.strike
                    list[list.count - 1].pending = info?.pending == true ? true : nil
                    list[list.count - 1].impactFelt = info?.impact
                    store(list, hole: h)
                    return .replaced(list.count)
                }
            }
        }
        var shot = TrackedShot(hole: h, time: time, location: location, source: .auto, kind: kind,
                               club: kind == .putt ? .putter : nil, pending: info?.pending == true ? true : nil,
                               confidence: info?.confidence, strike: info?.strike)
        shot.impactFelt = info?.impact
        list.append(shot)
        store(list, hole: h)
        return .added(list.count)
    }

    /// Confirm a pending chip or putt (it stays counted, without the question mark).
    public mutating func confirm(shotId: String) {
        for (h, list) in log.holes {
            guard let i = list.firstIndex(where: { $0.id == shotId }) else { continue }
            log.holes[h]![i].pending = nil
        }
    }

    /// The last shot on the current hole that is still waiting for a confirm/undo.
    public var pendingShot: TrackedShot? { shots.last { $0.isPending } }

    /// Ball here (or the Action button): the golfer is at their ball. Tapped before or after the swing, it marks the
    /// same shot; a tap at the next ball starts a new shot, which ends (measures) the one before it.
    /// - Before the swing: a new shot here; the swing that follows is absorbed (`feed(swing:)`, `.swungMarked`).
    /// - After the swing, at the same spot: the swing's shot, now confirmed by hand (`.replaced`).
    /// - Twice before swinging: still one shot (`.replaced`).
    /// On the green every tap is a new putt (the balls are too close together to tell apart).
    @discardableResult
    public mutating func feed(mark time: Date, location: Coordinate) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        let onGreen = isOnGreen(location, hole: h)
        let kind: TrackedShot.Kind = onGreen ? .putt : .full
        if !onGreen, let last = list.last, last.kind != .putt,
           Geo.yards(last.location, location) <= rules.markedSpotYards {
            let dt = time.timeIntervalSince(last.time)
            let afterSwing = last.source == .auto && dt >= 0 && dt <= rules.tapAfterSwingWindow
            let repeatTap = last.source == .manual && last.swungAt == nil && dt >= 0 && dt <= rules.repeatTapWindow
            if afterSwing || repeatTap {
                let i = list.count - 1
                if afterSwing { list[i].swungAt = list[i].swungAt ?? list[i].time }
                list[i].location = location
                list[i].source = .manual
                list[i].pending = nil
                store(list, hole: h)
                return .replaced(i + 1)
            }
        }
        if let i = list.lastIndex(where: { $0.source == .auto && abs(time.timeIntervalSince($0.time)) <= rules.mergeWindow }) {
            // The auto shot was a real swing: the mark only moves it, so a later swing here is a new shot.
            list[i].swungAt = list[i].swungAt ?? list[i].time
            list[i].time = time
            list[i].location = location
            list[i].source = .manual
            list[i].kind = kind
            if kind == .putt, list[i].club == nil { list[i].club = .putter }
            store(list, hole: h)
            return .replaced(i + 1)
        }
        list.append(TrackedShot(hole: h, time: time, location: location, source: .manual, kind: kind,
                                club: kind == .putt ? .putter : nil))
        store(list, hole: h)
        return .added(list.count)
    }

    /// The shot button's second step, "Tap at ball" (owner's bug report 2026-12-19): it always ends the shot in flight,
    /// however close the ball is and however long it took, so the result is always shown. The ball's spot becomes the
    /// next shot's start (a new shot). Returns `.added(n)`; shot n-1 is the one just measured.
    @discardableResult
    public mutating func feed(atBall time: Date, location: Coordinate) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        let kind: TrackedShot.Kind = isOnGreen(location, hole: h) ? .putt : .full
        list.append(TrackedShot(hole: h, time: time, location: location, source: .manual, kind: kind,
                                club: kind == .putt ? .putter : nil))
        store(list, hole: h)
        return .added(list.count)
    }

    /// The shot button's first step, "Tap before swing". At the ball the last "Tap at ball" marked (no swing since),
    /// it is the same shot, however long the golfer waited (no extra zero-yard shot); elsewhere it works like
    /// `feed(mark:)`.
    @discardableResult
    public mutating func feed(beforeSwing time: Date, location: Coordinate) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        if let last = list.last, last.source == .manual, last.swungAt == nil,
           Geo.yards(last.location, location) <= rules.markedSpotYards {
            let i = list.count - 1
            list[i].location = location
            list[i].pending = nil
            store(list, hole: h)
            return .replaced(i + 1)
        }
        return feed(mark: time, location: location)
    }

    /// The golfer moved to another hole: the hole being left is over (its last shot is measured to the pin).
    /// Coming back to a hole opens it again.
    public mutating func holeChanged(to hole: Int) {
        let old = log.currentHole
        guard hole != old else { return }
        if !log.shots(hole: old).isEmpty { log.closed.insert(old) }
        log.closed.remove(hole)
        log.currentHole = hole
        recompute(old)
        recompute(hole)
    }

    /// Pick (or clear) the club for a shot on any hole.
    @discardableResult
    public mutating func setClub(_ club: Club?, shotId: String, at: Date = .now) -> Bool {
        log.apply(picks: [ClubPick(shotId: shotId, club: club, at: at)])
    }

    /// Club picks made on the other device (newest pick wins). Returns true if anything changed.
    @discardableResult
    public mutating func apply(picks: [ClubPick]) -> Bool { log.apply(picks: picks) }

    /// A better fix for a shot's spot came in just after the tap (SpotRefiner): move the shot there. Distances are
    /// worked out from the locations, so the shot before it is re-measured too.
    @discardableResult
    public mutating func relocate(shotId: String, to location: Coordinate) -> Bool {
        for (h, list) in log.holes {
            guard let i = list.firstIndex(where: { $0.id == shotId }) else { continue }
            var l = list
            l[i].location = location
            store(l, hole: h)
            recompute(h)
            return true
        }
        return false
    }

    /// Remove a shot (a false detection).
    public mutating func delete(shotId: String) {
        for (h, list) in log.holes where list.contains(where: { $0.id == shotId }) {
            store(list.filter { $0.id != shotId }, hole: h)
        }
    }

    public mutating func reset() { log = ShotLog(currentHole: log.currentHole) }

    private mutating func store(_ list: [TrackedShot], hole: Int) {
        log.holes[hole] = list.sorted { $0.time < $1.time }
        recompute(hole)
    }

    private mutating func recompute(_ hole: Int) {
        guard var list = log.holes[hole], !list.isEmpty else { return }
        for i in list.indices {
            if i + 1 < list.count {
                list[i].yards = !rules.measureToNextSwing && list[i + 1].source == .auto ? nil
                    : Int(Geo.yards(list[i].location, list[i + 1].location).rounded())
            } else if log.closed.contains(hole), let pin = pins[hole] {
                list[i].yards = Int(Geo.yards(list[i].location, pin).rounded())
            } else {
                list[i].yards = nil
            }
        }
        log.holes[hole] = list
    }
}

/// Shots for one hole, sent from the Watch to the phone (WatchConnectivity user info / message).
/// Uses its own key, so older phones (which only read `hole` + `strokes`) ignore it.
public struct WatchShots: Codable, Equatable, Sendable {
    public var hole: Int
    public var shots: [TrackedShot]
    public init(hole: Int, shots: [TrackedShot]) { self.hole = hole; self.shots = shots }

    static let key = "shotsV1"

    public func dictionary() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    public init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.key] as? Data,
              let s = try? JSONDecoder().decode(WatchShots.self, from: data) else { return nil }
        self = s
    }
}
