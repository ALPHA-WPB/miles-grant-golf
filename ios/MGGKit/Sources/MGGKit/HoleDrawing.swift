import Foundation

/// The offline hole map: a top-down drawing of one hole painted from the bundled course data (`course3d.json`),
/// turned like the satellite map so the tee is at the bottom and the green at the top.
///
/// Drawing space: `u` meters to the right across the hole, `v` meters up the hole (tee to green), both from the
/// middle of tee and green. Pixels: `x` right, `y` down, `pixelsPerMeter` per meter.
public struct HoleDrawing: Sendable {
    public let tee: Coordinate
    /// The traced middle of the green (not today's pin), so the picture doesn't change when the pin moves.
    public let green: Coordinate
    /// Compass bearing from tee to green: the heading at the top of the drawing.
    public let heading: Double
    public let frame: LocalFrame
    /// Area drawn, in drawing meters.
    public let minU, maxU, minV, maxV: Double
    public let pixelsPerMeter: Double

    /// Meters drawn past the tee and past the green, plus a share of the hole's length below the tee and above the
    /// green, so the ground carries on under the yardage cards and the header like the satellite map does.
    public static let endMargin = 60.0
    public static let belowTee = 0.7
    public static let aboveGreen = 0.3
    /// Narrowest width drawn, in meters.
    public static let minimumWidth = 300.0
    /// About 0.4 m a pixel: what a phone shows for a whole hole on screen at 3x.
    public static let preferredPixelsPerMeter = 2.5
    /// Longest side of the picture in pixels (memory: 2048 x 2048 is 16 MB while painting).
    public static let maxPixels = 2048.0

    public init(tee: Coordinate, green: Coordinate) {
        self.tee = tee
        self.green = green
        heading = Geo.bearing(tee, green)
        frame = LocalFrame(origin: Coordinate(lat: (tee.lat + green.lat) / 2, lng: (tee.lng + green.lng) / 2))
        let g = frame.meters(green)
        let half = (g.x * g.x + g.y * g.y).squareRoot()   // half the tee-to-green length
        let length = 2 * half
        minV = -half - Self.endMargin - Self.belowTee * length
        maxV = half + Self.endMargin + Self.aboveGreen * length
        let height = maxV - minV
        let width = max(Self.minimumWidth, length + 2 * Self.endMargin)
        minU = -width / 2
        maxU = width / 2
        pixelsPerMeter = min(Self.preferredPixelsPerMeter, Self.maxPixels / max(width, height))
    }

    public init(hole: Hole, tee: TeeKind) {
        self.init(tee: hole.tee(tee).coordinate, green: hole.greenCenter ?? hole.green)
    }

    public var pixelWidth: Int { Int(((maxU - minU) * pixelsPerMeter).rounded()) }
    public var pixelHeight: Int { Int(((maxV - minV) * pixelsPerMeter).rounded()) }

    private var radians: Double { heading * .pi / 180 }

    /// Local meters (x east, y north) to drawing meters (u right, v up the hole).
    public func drawingMeters(x: Double, y: Double) -> (u: Double, v: Double) {
        let c = cos(radians), s = sin(radians)
        return (x * c - y * s, x * s + y * c)
    }

    /// Where a spot falls on the picture, in pixels (may be outside it).
    public func pixel(_ c: Coordinate) -> (x: Double, y: Double) {
        let m = frame.meters(c)
        let d = drawingMeters(x: m.x, y: m.y)
        return ((d.u - minU) * pixelsPerMeter, (maxV - d.v) * pixelsPerMeter)
    }

    /// The spot under a pixel of the picture.
    public func coordinate(pixelX px: Double, pixelY py: Double) -> Coordinate {
        let u = px / pixelsPerMeter + minU, v = maxV - py / pixelsPerMeter
        let c = cos(radians), s = sin(radians)
        return frame.coordinate(x: u * c + v * s, y: -u * s + v * c)
    }

    public func contains(_ c: Coordinate) -> Bool {
        let p = pixel(c)
        return p.x >= 0 && p.y >= 0 && p.x <= Double(pixelWidth) && p.y <= Double(pixelHeight)
    }

    /// Affine map from local meters (x east, y north) to picture pixels, in CGAffineTransform order:
    /// `px = a*x + c*y + tx`, `py = b*x + d*y + ty`.
    public var metersToPixels: (a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        let k = pixelsPerMeter, co = cos(radians), si = sin(radians)
        return (k * co, -k * si, -k * si, -k * co, -k * minU, k * maxV)
    }

    /// The north-up box (local meters) that holds the whole turned picture: what to paint before turning it.
    public var boundsMeters: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        let c = cos(radians), s = sin(radians)
        // The picture's real edges (its size is rounded to whole pixels).
        let right = minU + Double(pixelWidth) / pixelsPerMeter, bottom = maxV - Double(pixelHeight) / pixelsPerMeter
        let corners = [(minU, bottom), (minU, maxV), (right, bottom), (right, maxV)].map { u, v in (u * c + v * s, -u * s + v * c) }
        return (corners.map(\.0).min()!, corners.map(\.1).min()!, corners.map(\.0).max()!, corners.map(\.1).max()!)
    }

    /// The north-up box as latitude/longitude, for picking which course features to paint.
    public var boundsBox: LocalFrame.Box {
        let b = boundsMeters
        let sw = frame.coordinate(x: b.minX, y: b.minY), ne = frame.coordinate(x: b.maxX, y: b.maxY)
        return LocalFrame.Box(south: sw.lat, north: ne.lat, west: sw.lng, east: ne.lng)
    }

    /// How to place the picture in a view of `width` x `height` points: the stretch from just behind the tee to just
    /// past the green (`spanMargin` meters each end) fills the view's height, centred.
    /// Returns the picture's on-screen scale (points per picture pixel) and its top-left corner in the view.
    public func placement(width: Double, height: Double, spanMargin: Double = 25)
        -> (scale: Double, originX: Double, originY: Double) {
        guard pixelWidth > 0, pixelHeight > 0, width > 0, height > 0 else { return (1, 0, 0) }
        let a = frame.meters(tee), b = frame.meters(green)
        let length = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
        let scale = height / ((length + 2 * spanMargin) * pixelsPerMeter)
        // The middle of tee and green (u = 0, v = 0) goes to the middle of the view.
        let cx = -minU * pixelsPerMeter, cy = maxV * pixelsPerMeter
        return (scale, width / 2 - cx * scale, height / 2 - cy * scale)
    }

    /// File name for the cached picture. Changes with the course data, the tee, the painting style and the size,
    /// so a stale picture is never shown after an app update.
    public static func cacheKey(hole: Int, tee: TeeKind, dataTag: String) -> String {
        "\(cachePrefix(dataTag: dataTag))h\(String(format: "%02d", hole))-\(tee.rawValue).jpg"
    }

    /// `cacheVersion` goes up whenever the way holes are painted changes.
    public static let cacheVersion = 2

    public static func cachePrefix(dataTag: String) -> String {
        "v\(cacheVersion)-\(dataTag)-\(Int(preferredPixelsPerMeter * 100))-"
    }

    /// Cached files made from older course data or an older painting style (safe to delete).
    public static func isStale(fileName: String, dataTag: String) -> Bool {
        !fileName.hasPrefix(cachePrefix(dataTag: dataTag))
    }

    /// A short, stable fingerprint of the course data (64-bit FNV-1a, hex). Swift's `Hasher` changes every launch,
    /// so it can't name files.
    public static func dataTag(_ data: Data) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        data.withUnsafeBytes { raw in
            for b in raw { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        }
        return String(h, radix: 16)
    }
}

/// Which map the Play screen shows: the satellite picture when it can load, otherwise the drawing.
public enum HoleMapStyle: String, CaseIterable, Sendable {
    /// Apple's satellite imagery; falls back to the drawing by itself when there's no signal.
    case satellite
    /// Always the drawing made from the course data.
    case drawing

    public var label: String {
        switch self {
        case .satellite: "Satellite"
        case .drawing: "Course drawing"
        }
    }
}

/// Whether satellite tiles are loading, as far as the app can tell.
public enum TileState: Sendable, Equatable {
    case unknown, ok, failed
}

public enum MapSource {
    /// Decides what the hole map shows. `online` is the phone's network path; `tiles` is the last satellite check.
    /// The badge says the drawing is standing in for the satellite map (not shown when the golfer picked it).
    public static func decide(style: HoleMapStyle, online: Bool, tiles: TileState) -> (drawing: Bool, offlineBadge: Bool) {
        switch style {
        case .drawing: return (true, false)
        case .satellite:
            let fallback = !online || tiles == .failed
            return (fallback, fallback)
        }
    }
}
