import Foundation

/// "Plays like" yardage: the distance a shot effectively plays once the slope to the green, the wind along the
/// shot line and the air temperature are counted. These are the common rules of thumb golfers and caddies use
/// (and that rangefinders with a "slope" mode approximate), not a ball-flight model, so the result is a guide.
public struct PlaysLike: Equatable, Sendable {

    // MARK: Rules of thumb (all adjustments are in yards; positive = the shot plays longer)

    /// Uphill: about 1 yard longer for each yard the green sits above you.
    public static let uphillYardsPerYardOfRise = 1.0
    /// Downhill: a little less than 1 yard shorter for each yard of drop (the ball comes down steeper and
    /// loses less than it gains going up), so 0.9.
    public static let downhillYardsPerYardOfDrop = 0.9
    /// Into the wind: about 1% longer per mph of headwind (a 150-yd shot into 10 mph plays ~165).
    public static let headwindPercentPerMph = 1.0
    /// Downwind: about 0.5% shorter per mph of tailwind (helping wind does less than a headwind hurts).
    public static let tailwindPercentPerMph = 0.5
    /// Temperature: about 1 yard per 10 °F away from 70 °F on a 150-yd shot, scaled with the distance
    /// (cold air is denser and the ball is less lively, so cold plays longer).
    public static let neutralTemperatureF = 70.0
    public static let yardsPer10FAt150 = 1.0
    /// Crosswind: the ball drifts roughly 0.7 yd per mph of crosswind on a 150-yd shot (scaled with the
    /// distance). Shown as an aim hint, not added to the distance.
    public static let driftYardsPerMphAt150 = 0.7
    /// Below this the hint isn't worth showing.
    public static let minAimHintYards = 2.0
    /// Shorter than this (chips and putts) there's no point adjusting.
    public static let minDistanceYards = 30.0
    /// Longer than this it's not one shot (e.g. 480 yds from a par-5 tee), and percentages of the whole hole
    /// would be meaningless, so no plays-like is given. About a long driver carry.
    public static let maxDistanceYards = 250.0

    static let yardsPerMeter = 1.09361

    // MARK: Result

    /// Straight-line (map) distance, rounded.
    public var actualYards: Int
    /// The slope adjustment in yards (rounded): + uphill, − downhill. Nil when the ground height isn't known.
    public var elevation: Int?
    /// Height of the green above you in meters (negative = below you), when known.
    public var elevationDeltaMeters: Double?
    /// The wind adjustment in yards (rounded): + into the wind, − helping. Nil without wind.
    public var wind: Int?
    /// The temperature adjustment in yards (rounded): + cold, − warm. Nil without a temperature.
    public var temperature: Int?
    public var temperatureF: Double?
    /// Crosswind drift in yards: + the ball moves right (wind left to right, so aim left), − it moves left.
    public var driftYards: Double

    /// The plays-like distance. Built from the rounded parts so the breakdown always adds up on screen.
    public var yards: Int { actualYards + (elevation ?? 0) + (wind ?? 0) + (temperature ?? 0) }
    /// Total adjustment in yards.
    public var adjustment: Int { yards - actualYards }

    /// "Aim 4 yds left" when the crosswind pushes the ball enough to matter.
    public var aimHint: String? {
        guard abs(driftYards) >= Self.minAimHintYards else { return nil }
        return "Aim \(Int(abs(driftYards).rounded())) yds \(driftYards > 0 ? "left" : "right")"
    }

    /// One line per adjustment, e.g. ["+4 uphill", "+6 into the wind", "+1 cold (61°F)"]. Zero parts are left out.
    public var breakdown: [String] {
        var lines: [String] = []
        func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : "−\(abs(v))" }
        if let e = elevation, e != 0 { lines.append("\(signed(e)) \(e > 0 ? "uphill" : "downhill")") }
        if let w = wind, w != 0 { lines.append("\(signed(w)) \(w > 0 ? "into the wind" : "wind helping")") }
        if let t = temperature, t != 0, let f = temperatureF {
            lines.append("\(signed(t)) \(t > 0 ? "cold" : "warm") (\(Int(f.rounded()))°F)")
        }
        return lines
    }

    // MARK: Compute

    /// - Parameters:
    ///   - distanceYards: straight-line distance to the target.
    ///   - elevationDeltaMeters: target height minus your height (positive = uphill), or nil if unknown.
    ///   - wind: current wind, or nil.
    ///   - shotBearing: compass bearing of the shot (degrees, 0 = north).
    ///   - temperatureF: air temperature, or nil.
    /// - Returns: nil for chips and putts (under `minDistanceYards`) and beyond one shot (over `maxDistanceYards`).
    public static func compute(distanceYards: Double, elevationDeltaMeters: Double?, wind: Wind?,
                               shotBearing: Double, temperatureF: Double?) -> PlaysLike? {
        guard distanceYards.isFinite, distanceYards >= minDistanceYards, distanceYards <= maxDistanceYards else { return nil }

        var elevation: Int?
        if let dm = elevationDeltaMeters, dm.isFinite {
            let dy = dm * yardsPerMeter
            elevation = Int((dy >= 0 ? dy * uphillYardsPerYardOfRise : dy * downhillYardsPerYardOfDrop).rounded())
        }

        var windYards: Int?
        var drift = 0.0
        if let w = wind {
            let c = w.components(shotBearing: shotBearing)
            let percent = c.headMph >= 0 ? c.headMph * headwindPercentPerMph : c.headMph * tailwindPercentPerMph
            windYards = Int((distanceYards * percent / 100).rounded())
            drift = c.crossMph * driftYardsPerMphAt150 * distanceYards / 150
        }

        var temperature: Int?
        if let f = temperatureF, f.isFinite {
            temperature = Int(((neutralTemperatureF - f) / 10 * yardsPer10FAt150 * distanceYards / 150).rounded())
        }

        return PlaysLike(actualYards: Int(distanceYards.rounded()), elevation: elevation,
                         elevationDeltaMeters: elevationDeltaMeters, wind: windYards,
                         temperature: temperature, temperatureF: temperatureF, driftYards: drift)
    }

    /// Plays-like from a spot to a target on the course, reading both ground heights from the LiDAR grid.
    /// Elevation is left out when either point is off the grid.
    public static func compute(from spot: Coordinate, to target: Coordinate, terrain: TerrainGrid?,
                               wind: Wind?) -> PlaysLike? {
        compute(distanceYards: Geo.yards(spot, target),
                elevationDeltaMeters: terrain?.heightDifference(from: spot, to: target),
                wind: wind, shotBearing: Geo.bearing(spot, target), temperatureF: wind?.temperatureF)
    }
}

extension Wind {
    /// Wind split along and across a shot: `headMph` > 0 is into you (< 0 helping); `crossMph` > 0 blows
    /// left to right (pushes the ball right), < 0 right to left.
    public func components(shotBearing: Double) -> (headMph: Double, crossMph: Double) {
        let a = (towardDegrees - shotBearing) * .pi / 180
        return (-mph * cos(a), mph * sin(a))
    }
}

extension TerrainGrid {
    /// Ground height in meters, or nil off the grid (unlike `meters(at:)`, which gives 0 there).
    public func metersIfInside(at c: Coordinate) -> Double? {
        guard c.lng > west, c.lng < east, c.lat > south, c.lat < north else { return nil }
        return meters(at: c)
    }

    /// Height of `target` above `spot` in meters (negative = below), or nil if either is off the grid.
    public func heightDifference(from spot: Coordinate, to target: Coordinate) -> Double? {
        guard let a = metersIfInside(at: spot), let b = metersIfInside(at: target) else { return nil }
        return b - a
    }

    /// The 1 m LiDAR ground file `terrain.mggt` from an app bundle, if it was bundled.
    public static func bundledFine(in bundle: Bundle = .main) -> TerrainGrid? {
        guard let url = bundle.url(forResource: "terrain", withExtension: "mggt"),
              let data = try? Data(contentsOf: url) else { return nil }
        return decodeFine(data)
    }
}
