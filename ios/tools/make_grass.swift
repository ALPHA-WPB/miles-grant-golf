// Makes the Watch app's grass background: an original, procedurally drawn, seamless top-down turf texture.
// No photo is used. The output is released as CC0 along with the rest of this script's output.
//
//   swift ios/tools/make_grass.swift <out.jpg> [size=1024] [seed=7]
//
// It also prints the brightest luminance of the texture after a blur like the Watch's glass bubbles use, which
// MGGKit's WatchPalette.grassBrightestBlurred records (the 7:1 contrast check in the tests depends on it).
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: make_grass.swift out.jpg [size] [seed]"); exit(1) }
let out = URL(fileURLWithPath: args[1])
let size = args.count > 2 ? Int(args[2])! : 1024
var seed: UInt64 = args.count > 3 ? UInt64(args[3])! : 7

// Small deterministic PRNG (splitmix64) so the texture is reproducible.
func rnd() -> Double {
    seed &+= 0x9E3779B97F4A7C15
    var z = seed
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
}
func r(_ a: Double, _ b: Double) -> Double { a + (b - a) * rnd() }

let W = size, H = size
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Seamless low-frequency light variation: a sum of sines whose periods divide the tile.
var waves: [(kx: Double, ky: Double, ph: Double, a: Double)] = []
for _ in 0..<6 { waves.append((Double(Int(r(1, 4))), Double(Int(r(1, 4))), r(0, 2 * .pi), r(0.3, 1))) }
func shade(_ x: Double, _ y: Double) -> Double {
    var s = 0.0, t = 0.0
    for w in waves {
        s += w.a * sin(2 * .pi * (w.kx * x / Double(W) + w.ky * y / Double(H)) + w.ph)
        t += w.a
    }
    return s / t   // -1...1
}

// Base: dark soil-and-thatch green.
ctx.setFillColor(CGColor(colorSpace: cs, components: [0.07, 0.20, 0.06, 1])!)
ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

/// One blade, seen from above: a thin tapered sliver with a lighter midrib. Drawn again across the tile's edges so the
/// texture wraps without a seam.
func blade(x: Double, y: Double, len: Double, angle: Double, width: Double, color: (Double, Double, Double)) {
    let dx = cos(angle), dy = sin(angle)
    let nx = -dy, ny = dx
    let bend = r(-0.25, 0.25) * len
    for ox in [-W, 0, W] { for oy in [-H, 0, H] {
        let bx = x + Double(ox), by = y + Double(oy)
        let tipX = bx + dx * len + nx * bend * 0.3, tipY = by + dy * len + ny * bend * 0.3
        guard max(bx, tipX) > -40, min(bx, tipX) < Double(W) + 40, max(by, tipY) > -40, min(by, tipY) < Double(H) + 40 else { continue }
        let midX = bx + dx * len * 0.5 + nx * bend * 0.2, midY = by + dy * len * 0.5 + ny * bend * 0.2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: bx + nx * width, y: by + ny * width))
        p.addQuadCurve(to: CGPoint(x: tipX, y: tipY), control: CGPoint(x: midX + nx * width * 0.8, y: midY + ny * width * 0.8))
        p.addQuadCurve(to: CGPoint(x: bx - nx * width, y: by - ny * width), control: CGPoint(x: midX - nx * width * 0.8, y: midY - ny * width * 0.8))
        p.closeSubpath()
        ctx.addPath(p)
        ctx.setFillColor(CGColor(colorSpace: cs, components: [color.0, color.1, color.2, 1])!)
        ctx.fillPath()
        // Midrib highlight.
        let rib = CGMutablePath()
        rib.move(to: CGPoint(x: bx, y: by))
        rib.addQuadCurve(to: CGPoint(x: tipX, y: tipY), control: CGPoint(x: midX, y: midY))
        ctx.addPath(rib)
        ctx.setStrokeColor(CGColor(colorSpace: cs, components: [min(1, color.0 * 1.25 + 0.03), min(1, color.1 * 1.18 + 0.04), min(1, color.2 * 1.2 + 0.02), 0.55])!)
        ctx.setLineWidth(max(0.4, width * 0.35))
        ctx.strokePath()
    }}
}

// Layers from the bottom of the turf (dark, shaded) to the top (lit). Density scales with the tile area.
let scale = Double(W * H) / (1024.0 * 1024.0)
let layers: [(count: Int, light: ClosedRange<Double>, len: ClosedRange<Double>)] = [
    (Int(26_000 * scale), 0.30...0.55, 14...30),
    (Int(22_000 * scale), 0.50...0.80, 16...36),
    (Int(14_000 * scale), 0.75...1.00, 18...40),
]
for layer in layers {
    for _ in 0..<layer.count {
        let x = r(0, Double(W)), y = r(0, Double(H))
        let s = shade(x, y)                                     // broad light/dark patches
        let light = r(layer.light.lowerBound, layer.light.upperBound) * (0.86 + 0.14 * s)
        let len = r(layer.len.lowerBound, layer.len.upperBound)
        // Mostly upright blades seen end-on are short; leaning ones are long. Directions vary everywhere.
        let angle = r(0, 2 * .pi)
        let width = r(1.1, 2.3)
        var c: (Double, Double, Double)
        if rnd() < 0.035 {
            // A few thin tan / straw dead blades.
            let t = r(0.75, 1.0)
            c = (0.62 * t, 0.55 * t, 0.30 * t)
        } else {
            let hue = r(-1, 1)                                   // yellow-green ... blue-green
            c = ((0.16 + 0.08 * hue) * light, (0.52 + 0.10 * r(-1, 1)) * light, (0.10 - 0.04 * hue) * light)
        }
        blade(x: x, y: y, len: len * (rnd() < 0.5 ? 0.55 : 1), angle: angle, width: width, color: c)
    }
}

let img = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
guard CGImageDestinationFinalize(dest) else { print("write failed"); exit(1) }

// Brightest luminance after a blur like the glass bubbles' (box blur, radius in pixels), and the raw brightest.
let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
var lum = [Double](repeating: 0, count: W * H)
var rawMax = 0.0
for i in 0..<(W * H) {
    let R = Double(data[i * 4]) / 255, G = Double(data[i * 4 + 1]) / 255, B = Double(data[i * 4 + 2]) / 255
    lum[i] = 0.2126 * lin(R) + 0.7152 * lin(G) + 0.0722 * lin(B)
    rawMax = max(rawMax, lum[i])
}
func boxBlur(_ a: [Double], radius: Int) -> [Double] {
    var tmp = a, outp = a
    for y in 0..<H { for x in 0..<W {
        var s = 0.0
        for k in -radius...radius { s += a[y * W + ((x + k) % W + W) % W] }
        tmp[y * W + x] = s / Double(2 * radius + 1)
    }}
    for y in 0..<H { for x in 0..<W {
        var s = 0.0
        for k in -radius...radius { s += tmp[(((y + k) % H + H) % H) * W + x] }
        outp[y * W + x] = s / Double(2 * radius + 1)
    }}
    return outp
}
let blurred = boxBlur(lum, radius: 12)
let mean = lum.reduce(0, +) / Double(lum.count)
print(String(format: "size %dx%d  mean luminance %.4f  raw max %.4f  blurred(r=12px) max %.4f", W, H, mean, rawMax, blurred.max()!))
