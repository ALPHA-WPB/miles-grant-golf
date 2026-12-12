import Foundation

/// A latitude/longitude pair, the same shape the web app and Worker use (`{ lat, lng }`).
public struct Coordinate: Codable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double
    public init(lat: Double, lng: Double) { self.lat = lat; self.lng = lng }
}

public enum Geo {
    static let earthRadiusMeters = 6_371_000.0
    static let yardsPerMeter = 1.09361

    /// Great-circle distance in yards (haversine), matching `yardsBetween` in the web app's `src/lib/pins.js`.
    public static func yards(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = Double.pi / 180
        let dLat = (b.lat - a.lat) * r, dLng = (b.lng - a.lng) * r
        let h = pow(sin(dLat / 2), 2) + cos(a.lat * r) * cos(b.lat * r) * pow(sin(dLng / 2), 2)
        return earthRadiusMeters * 2 * asin(min(1, sqrt(h))) * yardsPerMeter
    }

    /// Compass bearing in degrees (0 = north) from `a` to `b`.
    public static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = Double.pi / 180
        let y = sin((b.lng - a.lng) * r) * cos(b.lat * r)
        let x = cos(a.lat * r) * sin(b.lat * r) - sin(a.lat * r) * cos(b.lat * r) * cos((b.lng - a.lng) * r)
        return (atan2(y, x) / r + 360).truncatingRemainder(dividingBy: 360)
    }
}
