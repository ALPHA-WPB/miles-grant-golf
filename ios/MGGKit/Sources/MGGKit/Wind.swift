import Foundation

/// Current wind at the course, from Open-Meteo (the same free source the website uses; no key).
public struct Wind: Equatable, Sendable {
    /// Speed in miles per hour.
    public var mph: Double
    /// Compass direction the wind blows FROM, in degrees (0 = from the north), as weather reports give it.
    public var fromDegrees: Double
    /// Air temperature in °F from the same report (for the plays-like yardage), when it came back.
    public var temperatureF: Double?

    public init(mph: Double, fromDegrees: Double, temperatureF: Double? = nil) {
        self.mph = mph
        self.fromDegrees = fromDegrees
        self.temperatureF = temperatureF
    }

    /// Compass direction the air is moving TOWARD.
    public var towardDegrees: Double { (fromDegrees + 180).truncatingRemainder(dividingBy: 360) }

    /// Direction of travel on a map whose top points at `heading` (degrees), as a unit vector in screen
    /// coordinates (x right, y down). A tailwind on a tee-to-green map flows up (y = -1), a headwind
    /// flows down toward the golfer (y = +1), and wind from the left flows to the right (x = +1).
    public func screenVector(mapHeading heading: Double) -> (dx: Double, dy: Double) {
        let a = (towardDegrees - heading) * .pi / 180
        return (sin(a), -cos(a))
    }

    /// Plain words relative to the hole: "Helping", "Into you", "Left to right", and so on.
    public func relativeDescription(holeBearing: Double) -> String {
        if mph < 1 { return "Calm" }
        var a = (towardDegrees - holeBearing).truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        switch a {
        case ..<22.5, 337.5...: return "Helping"
        case ..<67.5: return "Helping, left to right"
        case ..<112.5: return "Left to right"
        case ..<157.5: return "Into you, left to right"
        case ..<202.5: return "Into you"
        case ..<247.5: return "Into you, right to left"
        case ..<292.5: return "Right to left"
        default: return "Helping, right to left"
        }
    }

    /// Direction the air moves as a unit vector on the ground: (east, north).
    public var groundVector: (east: Double, north: Double) {
        let a = towardDegrees * .pi / 180
        return (sin(a), cos(a))
    }

    /// Clockwise rotation, 0..<360 degrees, for an arrow that points straight up when the wind blows toward
    /// `heading` (e.g. the bearing to the green: 0 = helping, 180 = into you, 90 = left to right).
    public func arrowDegrees(heading: Double) -> Double {
        var a = (towardDegrees - heading).truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        return a
    }

    /// How fast the 3D wind streaks travel, in meters per second: the real wind speed plus a little,
    /// so light breezes still read as moving.
    public var streakSpeed: Double { 2 + mph * 0.447 * 1.5 }

    /// How fast the drawn wind lines should travel, in screen points per second.
    public var lineSpeed: Double { 20 + min(mph, 40) * 6 }

    static let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=27.147&longitude=-80.179&current=wind_speed_10m,wind_direction_10m,temperature_2m&wind_speed_unit=mph&temperature_unit=fahrenheit&forecast_days=1")!

    struct Response: Decodable {
        struct Current: Decodable { let wind_speed_10m: Double; let wind_direction_10m: Double; let temperature_2m: Double? }
        let current: Current
    }

    public static func decode(_ data: Data) throws -> Wind {
        let c = try JSONDecoder().decode(Response.self, from: data).current
        return Wind(mph: c.wind_speed_10m, fromDegrees: c.wind_direction_10m, temperatureF: c.temperature_2m)
    }

    public static func fetch(session: URLSession = .shared) async throws -> Wind {
        let (data, _) = try await session.data(from: url)
        return try decode(data)
    }
}
