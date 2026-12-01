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
    public enum Kind: String, Codable, Sendable { case full, putt }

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

    public init(id: String = UUID().uuidString, hole: Int, time: Date, location: Coordinate, source: Source,
                kind: Kind, club: Club? = nil, clubSetAt: Date? = nil, yards: Int? = nil) {
        self.id = id; self.hole = hole; self.time = time; self.location = location; self.source = source
        self.kind = kind; self.club = club; self.clubSetAt = clubSetAt; self.yards = yards
    }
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
        public init() {}
    }

    public enum Outcome: Equatable, Sendable {
        /// A new shot (its number on the hole).
        case added(Int)
        /// Replaced the previous shot (practice swing, or a mark over an auto shot); its number.
        case replaced(Int)
        /// Swing absorbed by a manual mark made just before.
        case ignored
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

    /// A swing the Watch felt at `time`, where the Watch was then.
    @discardableResult
    public mutating func feed(swing time: Date, location: Coordinate) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        let kind: TrackedShot.Kind = isOnGreen(location, hole: h) ? .putt : .full
        if let last = list.last {
            let dt = time.timeIntervalSince(last.time)
            if last.source == .manual, abs(dt) <= rules.mergeWindow { return .ignored }
            if last.source == .auto, dt >= 0, dt <= rules.practiceWindow,
               Geo.yards(last.location, location) <= rules.practiceYards {
                // The earlier one was a practice swing: keep this one (and any club already picked).
                list[list.count - 1].time = time
                list[list.count - 1].location = location
                list[list.count - 1].kind = kind
                store(list, hole: h)
                return .replaced(list.count)
            }
        }
        list.append(TrackedShot(hole: h, time: time, location: location, source: .auto, kind: kind,
                                club: kind == .putt ? .putter : nil))
        store(list, hole: h)
        return .added(list.count)
    }

    /// A shot marked by hand (Mark shot button or the Action button). Replaces an auto shot within the merge window.
    @discardableResult
    public mutating func feed(mark time: Date, location: Coordinate) -> Outcome {
        let h = log.currentHole
        var list = log.shots(hole: h)
        let kind: TrackedShot.Kind = isOnGreen(location, hole: h) ? .putt : .full
        if let i = list.lastIndex(where: { $0.source == .auto && abs(time.timeIntervalSince($0.time)) <= rules.mergeWindow }) {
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
                list[i].yards = Int(Geo.yards(list[i].location, list[i + 1].location).rounded())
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
