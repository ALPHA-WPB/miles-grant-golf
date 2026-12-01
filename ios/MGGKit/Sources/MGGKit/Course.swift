import Foundation

/// Tee boxes, keyed the same way as the web app (`champ` = blue, `mens` = white, `womens` = red).
public enum TeeKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case champ, mens, womens
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .champ: "Blue"
        case .mens: "White"
        case .womens: "Red"
        }
    }
    /// Value stored in `round_players.tee_selection` (the database default is "White").
    public var databaseValue: String { label }
}

public struct Tee: Codable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double
    public var yards: Int
    public var coordinate: Coordinate { Coordinate(lat: lat, lng: lng) }
}

public struct Hole: Codable, Hashable, Sendable, Identifiable {
    public var number: Int
    public var par: Int
    public var handicap: Int
    public var tees: [String: Tee]
    /// Where yardages point: today's pin if one is set, otherwise the middle of the green.
    public var green: Coordinate
    public var greenFront: Coordinate
    public var greenBack: Coordinate
    /// Middle of the green as traced (never changed by pins).
    public var greenCenter: Coordinate?
    public var pinSetAt: String?

    public var id: Int { number }

    /// The player's tee, falling back to the white (mens) tee like the web app's `holeTee`.
    public func tee(_ kind: TeeKind) -> Tee {
        tees[kind.rawValue] ?? tees[TeeKind.mens.rawValue]!
    }
}

/// Front / middle / back yardages from a spot to a hole's green.
public struct GreenYardages: Equatable, Sendable {
    public var front: Int
    public var middle: Int
    public var back: Int

    public init(front: Int, middle: Int, back: Int) {
        self.front = front
        self.middle = middle
        self.back = back
    }
}

public struct Course: Sendable {
    public static let name = "Miles Grant"
    /// Rough middle of the course, used for lightning distance and "are you at the course?" checks.
    public static let center = Coordinate(lat: 27.147, lng: -80.179)
    /// Same loose box the Worker uses to reject pins that aren't on the course.
    public static let bounds = (south: 27.140, north: 27.156, west: -80.190, east: -80.166)

    public var holes: [Hole]

    public init(holes: [Hole]) { self.holes = holes }

    /// The 18 holes bundled with the app (exported from `HOLES` in the web app's `src/App.jsx`).
    public static func bundled() -> Course {
        guard let url = Bundle.module.url(forResource: "holes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let holes = try? JSONDecoder().decode([Hole].self, from: data)
        else { fatalError("holes.json missing from MGGKit resources") }
        return Course(holes: holes)
    }

    public var totalPar: Int { holes.reduce(0) { $0 + $1.par } }

    public func hole(_ number: Int) -> Hole? { holes.first { $0.number == number } }

    public static func isOnCourse(_ c: Coordinate) -> Bool {
        c.lat > bounds.south && c.lat < bounds.north && c.lng > bounds.west && c.lng < bounds.east
    }

    public func yardages(from spot: Coordinate, to hole: Hole) -> GreenYardages {
        GreenYardages(
            front: Int(Geo.yards(spot, hole.greenFront).rounded()),
            middle: Int(Geo.yards(spot, hole.green).rounded()),
            back: Int(Geo.yards(spot, hole.greenBack).rounded())
        )
    }

    /// A pin more than this far from the middle of the green is ignored (same rule as the web app).
    public static let maxPinOffsetYards = 45.0

    /// Point each hole's `green` at today's pin, keeping the traced middle as `greenCenter`.
    public mutating func apply(pins: [Pin]) {
        let byHole = Dictionary(pins.map { ($0.hole, $0) }, uniquingKeysWith: { a, _ in a })
        for i in holes.indices {
            let center = holes[i].greenCenter ?? holes[i].green
            holes[i].greenCenter = center
            if let p = byHole[holes[i].number], Geo.yards(p.coordinate, center) <= Self.maxPinOffsetYards {
                holes[i].green = p.coordinate
                holes[i].pinSetAt = p.set_at
            } else {
                holes[i].green = center
                holes[i].pinSetAt = nil
            }
        }
    }
}
