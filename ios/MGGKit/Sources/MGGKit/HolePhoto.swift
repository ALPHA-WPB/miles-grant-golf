import Foundation

/// Where one hole's aerial photo (the Watch's Satellite map) sits on the ground. The photos are USDA NAIP imagery
/// (public domain), cut and turned by ios/tools/make_hole_photos.swift so the tee is at the bottom and the green at the
/// top. They are bundled, so the Satellite map shows a real photo with or without a connection (watchOS MapKit has no
/// satellite imagery).
public struct HolePhoto: Codable, Equatable, Sendable {
    public var hole: Int
    /// Ground point at the photo's centre.
    public var lat: Double
    public var lng: Double
    /// Compass bearing (degrees) that points up the photo.
    public var heading: Double
    public var metersPerPixel: Double
    public var width: Int
    public var height: Int

    public var center: Coordinate { Coordinate(lat: lat, lng: lng) }

    /// The photo's pixel (x right, y down, from the top-left corner) for a spot on the ground.
    public func pixel(_ c: Coordinate) -> (x: Double, y: Double) {
        let m = LocalFrame(origin: center).meters(c)
        let h = heading * .pi / 180
        let u = m.x * cos(h) - m.y * sin(h), v = m.x * sin(h) + m.y * cos(h)
        return (Double(width) / 2 + u / metersPerPixel, Double(height) / 2 - v / metersPerPixel)
    }

    /// The spot on the ground under a pixel.
    public func coordinate(x: Double, y: Double) -> Coordinate {
        let u = (x - Double(width) / 2) * metersPerPixel, v = (Double(height) / 2 - y) * metersPerPixel
        let h = heading * .pi / 180
        return LocalFrame(origin: center).coordinate(x: u * cos(h) + v * sin(h), y: -u * sin(h) + v * cos(h))
    }

    /// Memory the photo takes once decoded (RGBA).
    public var decodedBytes: Int { width * height * 4 }

    /// Every hole's photo placement (`holephotos.json`).
    public static func bundled() -> [Int: HolePhoto] {
        guard let url = Bundle.module.url(forResource: "holephotos", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([HolePhoto].self, from: data) else { return [:] }
        return Dictionary(list.map { ($0.hole, $0) }, uniquingKeysWith: { a, _ in a })
    }
}
