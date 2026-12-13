// Cuts one aerial photo per hole for the Watch's Satellite map, from USDA NAIP imagery (public domain), turned so the
// tee is at the bottom and the green at the top.
//
// Source: USGS The National Map "USGSNAIPPlus" image service (USDA Farm Production and Conservation, National
// Agriculture Imagery Program). NAIP imagery is in the public domain. Tiles are fetched with
//   https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPPlus/ImageServer/exportImage
//     ?bbox=W,S,E,N&bboxSR=4326&imageSR=4326&size=990,1000&format=jpg&f=image
// over the course in a 5 x 4 grid of 0.005 deg (lng) x 0.0045 deg (lat) tiles starting at (-80.190, 27.140), saved as
// tiles/t_<row>_<col>.jpg (row 0 = south). See ios/AppStore/IMAGE-SOURCES.md.
//
//   swift ios/tools/make_hole_photos.swift <tiles dir> <MGGKit Resources dir> <Watch Assets.xcassets dir>
//
// Writes HolePhotoN.imageset/hole-N.jpg into the asset catalog and holephotos.json (where each photo sits on the
// ground) into MGGKit's resources.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 4 else { print("usage: make_hole_photos.swift tiles resources assets"); exit(1) }
let tilesDir = URL(fileURLWithPath: args[1]), resDir = URL(fileURLWithPath: args[2]), assets = URL(fileURLWithPath: args[3])

// Tile grid.
let west = -80.190, south = 27.140, tileLng = 0.005, tileLat = 0.0045, cols = 5, rows = 4, tileW = 990, tileH = 1000

func load(_ url: URL) -> CGImage {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { fatalError("can't read \(url.path)") }
    return img
}

// Stitch into one RGBA buffer (north up; row 0 of the buffer is the north edge).
let W = tileW * cols, H = tileH * rows
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let mosaic = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// The image service keeps pixels square in degrees: asked for 0.005 x 0.0045 deg in 990 x 1000 px, it returns
// 0.005/990 deg per pixel both ways, so each tile really covers more latitude (centred on the one asked for). Stretch
// each tile so only the part asked for lands in its cell (checked against the course shapes: seams and greens line up).
let degPerPx = max(tileLng / Double(tileW), tileLat / Double(tileH))
let latStretch = Double(tileH) * degPerPx / tileLat, lngStretch = Double(tileW) * degPerPx / tileLng
for r in 0..<rows { for c in 0..<cols {
    let img = load(tilesDir.appendingPathComponent("t_\(r)_\(c).jpg"))
    // CoreGraphics' origin is bottom-left: tile row 0 (south) goes at the bottom.
    let cell = CGRect(x: c * tileW, y: r * tileH, width: tileW, height: tileH)
    let w = Double(tileW) * lngStretch, h = Double(tileH) * latStretch
    mosaic.saveGState()
    mosaic.clip(to: cell)
    mosaic.draw(img, in: CGRect(x: cell.midX - w / 2, y: cell.midY - h / 2, width: w, height: h))
    mosaic.restoreGState()
}}
let px = mosaic.data!.assumingMemoryBound(to: UInt8.self)
let north = south + tileLat * Double(rows), east = west + tileLng * Double(cols)

/// Bilinear sample of the mosaic at lat/lng (buffer row 0 = north).
func sample(lat: Double, lng: Double) -> (UInt8, UInt8, UInt8) {
    let fx = (lng - west) / (east - west) * Double(W) - 0.5
    let fy = (north - lat) / (north - south) * Double(H) - 0.5
    let x0 = max(0, min(W - 2, Int(fx.rounded(.down)))), y0 = max(0, min(H - 2, Int(fy.rounded(.down))))
    let ax = max(0, min(1, fx - Double(x0))), ay = max(0, min(1, fy - Double(y0)))
    var out = [0.0, 0.0, 0.0]
    for (dx, dy, w) in [(0, 0, (1 - ax) * (1 - ay)), (1, 0, ax * (1 - ay)), (0, 1, (1 - ax) * ay), (1, 1, ax * ay)] {
        let i = ((y0 + dy) * W + (x0 + dx)) * 4
        for k in 0..<3 { out[k] += Double(px[i + k]) * w }
    }
    return (UInt8(out[0].rounded()), UInt8(out[1].rounded()), UInt8(out[2].rounded()))
}

// Course data.
struct Pt: Codable { var lat: Double; var lng: Double }
struct TeeJ: Codable { var lat: Double; var lng: Double; var yards: Int }
struct HoleJ: Codable { var number: Int; var tees: [String: TeeJ]; var green: Pt }
struct GeoJ: Codable { var tees: [[[Double]]]?; var green: [[Double]]?; var outline: [[Double]]?; var spine: [[Double]]?; var fairway: [[[Double]]]? }
let holes = try JSONDecoder().decode([HoleJ].self, from: Data(contentsOf: resDir.appendingPathComponent("holes.json")))
let geo = try JSONDecoder().decode([String: GeoJ].self, from: Data(contentsOf: resDir.appendingPathComponent("holegeo.json")))

let R = 6_371_000.0
func bearing(_ a: Pt, _ b: Pt) -> Double {
    let p1 = a.lat * .pi / 180, p2 = b.lat * .pi / 180, dl = (b.lng - a.lng) * .pi / 180
    let y = sin(dl) * cos(p2), x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
    return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
}

struct Photo: Codable {
    var hole: Int
    /// Ground point at the photo's centre.
    var lat: Double
    var lng: Double
    /// Compass bearing that points up the photo (tee to green).
    var heading: Double
    var metersPerPixel: Double
    var width: Int
    var height: Int
}

let mpp = 0.5            // about the source's own resolution
let margin = 40.0        // meters round the hole's shapes
let pastGreen = 70.0     // more past the green: the map looks up the hole with the pin low on screen
var photos: [Photo] = []
for h in holes {
    let g = geo["\(h.number)"]
    let back = h.tees.values.max { $0.yards < $1.yards }!
    let tee = Pt(lat: back.lat, lng: back.lng)
    let up = bearing(tee, h.green) * .pi / 180
    // Local meters (x east, y north) around the tee.
    let mlat = R * .pi / 180, mlng = mlat * cos(tee.lat * .pi / 180)
    func local(_ p: Pt) -> (Double, Double) { ((p.lng - tee.lng) * mlng, (p.lat - tee.lat) * mlat) }
    // Along (v, toward the green) and across (u, to the right) the hole.
    func uv(_ p: Pt) -> (Double, Double) {
        let (x, y) = local(p)
        return (x * cos(up) - y * sin(up), x * sin(up) + y * cos(up))
    }
    var pts: [Pt] = [tee, h.green] + h.tees.values.map { Pt(lat: $0.lat, lng: $0.lng) }
    for ring in [g?.outline, g?.green, g?.spine].compactMap({ $0 }) { pts += ring.map { Pt(lat: $0[0], lng: $0[1]) } }
    for rings in [g?.tees, g?.fairway].compactMap({ $0 }) { for ring in rings { pts += ring.map { Pt(lat: $0[0], lng: $0[1]) } } }
    let us = pts.map { uv($0).0 }, vs = pts.map { uv($0).1 }
    var u0 = us.min()! - margin, u1 = us.max()! + margin
    let v0 = vs.min()! - margin, v1 = vs.max()! + pastGreen
    // At least 260 m wide, centred on the shapes: the map shows up to ~150 m across and turns along doglegs.
    if u1 - u0 < 260 { let c = (u0 + u1) / 2; u0 = c - 130; u1 = c + 130 }
    let width = Int(((u1 - u0) / mpp).rounded()), height = Int(((v1 - v0) / mpp).rounded())
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: cs,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let out = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for row in 0..<height { for col in 0..<width {
        // Row 0 is the top of the photo (the far end, past the green).
        let u = u0 + (Double(col) + 0.5) * mpp, v = v1 - (Double(row) + 0.5) * mpp
        let x = u * cos(up) + v * sin(up), y = -u * sin(up) + v * cos(up)
        let (r, gg, b) = sample(lat: tee.lat + y / mlat, lng: tee.lng + x / mlng)
        let i = (row * width + col) * 4
        out[i] = r; out[i + 1] = gg; out[i + 2] = b; out[i + 3] = 255
    }}
    let img = ctx.makeImage()!
    let set = assets.appendingPathComponent("HolePhoto\(h.number).imageset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    let file = set.appendingPathComponent("hole-\(h.number).jpg")
    let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("write \(file.path)") }
    let contents = """
    {
      "images" : [ { "filename" : "hole-\(h.number).jpg", "idiom" : "universal" } ],
      "info" : { "author" : "xcode", "version" : 1 },
      "properties" : { "preserves-vector-representation" : false }
    }

    """
    try contents.write(to: set.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    // Centre of the photo on the ground.
    let uc = (u0 + u1) / 2, vc = (v0 + v1) / 2
    let cx = uc * cos(up) + vc * sin(up), cy = -uc * sin(up) + vc * cos(up)
    photos.append(Photo(hole: h.number, lat: tee.lat + cy / mlat, lng: tee.lng + cx / mlng, heading: up * 180 / .pi,
                        metersPerPixel: mpp, width: width, height: height))
    let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
    print("hole \(h.number): \(width)x\(height) px, \(bytes / 1024) KB")
}
let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
try enc.encode(photos).write(to: resDir.appendingPathComponent("holephotos.json"))
print("wrote holephotos.json")
