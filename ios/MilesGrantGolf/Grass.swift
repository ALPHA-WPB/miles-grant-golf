import SwiftUI
import UIKit

/// Real-looking golf-course grass for backgrounds (owner, 2026-12-12: "the background should be like real golf
/// course green grass"): a tile of thousands of drawn grass blades, repeated, with wide mowing stripes on top.
/// The tile is drawn once (512 px, about 1 MB) and shared. `scrim` darkens it so text on top stays easy to read.
struct GrassBackground: View {
    var scrim: Double = 0.45
    var stripes = true

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // The Watch's grass (ios/Shared/grass-c.jpg, the owner's pick): tiled so blades are about a fifth of the
                // screen wide, as on the Watch. Falls back to the drawn tile if the picture is missing.
                if let photo = GrassTile.photo {
                    Rectangle().fill(ImagePaint(image: Image(uiImage: photo), scale: GrassTile.photoScale(width: geo.size.width)))
                } else {
                    Rectangle().fill(ImagePaint(image: Image(uiImage: GrassTile.image), scale: 0.5))
                }
                if stripes {
                    // Mowing stripes: wide light and dark bands, slightly angled like a fairway seen from the tee.
                    HStack(spacing: 0) {
                        ForEach(0..<Int(geo.size.width / 70 + 4), id: \.self) { i in
                            Rectangle().fill(i % 2 == 0 ? Color.white.opacity(0.05) : Color.black.opacity(0.05))
                                .frame(width: 70)
                        }
                    }
                    .frame(width: geo.size.width * 1.6, height: geo.size.height * 1.6)
                    .rotationEffect(.degrees(-12))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                // Gentle light from the top, shade at the bottom.
                LinearGradient(colors: [.white.opacity(0.06), .clear, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom)
                Color.black.opacity(scrim)
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

enum GrassTile {
    /// 1025 x 1255 seamless picture, about 5 MB decoded, loaded once.
    static let photo: UIImage? = UIImage(named: "Grass")
    /// The picture is one Watch Ultra screen drawn 2.5 times bigger, so fitting its width to the view gives the
    /// Watch's blade size (blades about a fifth of the screen wide).
    static func photoScale(width: CGFloat) -> CGFloat {
        guard let photo else { return 0.5 }
        return max(0.2, min(1, width / photo.size.width))
    }
    static let image: UIImage = {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            var rng = GrassRandom(seed: 1972)
            // Base turf.
            UIColor(red: 0.17, green: 0.42, blue: 0.16, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            // Soft patches of lighter and darker turf.
            for _ in 0..<60 {
                let r = CGFloat(rng.next(in: 20...70))
                let x = CGFloat(rng.next(in: 0...512)), y = CGFloat(rng.next(in: 0...512))
                let light = rng.next(in: 0...1) > 0.5
                (light ? UIColor(red: 0.30, green: 0.55, blue: 0.20, alpha: 0.18) : UIColor(red: 0.08, green: 0.26, blue: 0.08, alpha: 0.2)).setFill()
                for dx in [-512.0, 0, 512] { for dy in [-512.0, 0, 512] {
                    c.fillEllipse(in: CGRect(x: x - r + dx, y: y - r + dy, width: 2 * r, height: 2 * r))
                } }
            }
            // Blades: short strokes leaning a little, many greens, drawn wrapped so the tile repeats without seams.
            let greens: [(CGFloat, CGFloat, CGFloat)] = [(0.12, 0.36, 0.10), (0.20, 0.48, 0.15), (0.27, 0.56, 0.18),
                                                         (0.35, 0.62, 0.22), (0.10, 0.30, 0.09), (0.42, 0.68, 0.26)]
            c.setLineCap(.round)
            for _ in 0..<14000 {
                let g = greens[Int(rng.next(in: 0...Double(greens.count - 1)).rounded())]
                let a = rng.next(in: 0.45...0.95)
                c.setStrokeColor(UIColor(red: g.0, green: g.1, blue: g.2, alpha: a).cgColor)
                c.setLineWidth(CGFloat(rng.next(in: 0.8...1.8)))
                let x = rng.next(in: 0...512), y = rng.next(in: 0...512)
                let len = rng.next(in: 4...11), lean = rng.next(in: -0.45...0.45)
                for dx in [-512.0, 0, 512] { for dy in [-512.0, 0, 512] {
                    let px = x + dx, py = y + dy
                    guard px > -12, px < 524, py > -12, py < 524 else { continue }
                    c.move(to: CGPoint(x: px, y: py))
                    c.addLine(to: CGPoint(x: px + sin(lean) * len, y: py - cos(lean) * len))
                    c.strokePath()
                } }
            }
        }
    }()
}

/// Small repeatable random numbers, so the grass looks the same every launch.
struct GrassRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return range.lowerBound + Double(state % 1_000_000) / 1_000_000 * (range.upperBound - range.lowerBound)
    }
}

/// Gold confetti falling for a few seconds (shot callouts, round summary).
struct ConfettiView: View {
    var count = 70
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSince(start)
                guard t < 5 else { return }
                var rng = GrassRandom(seed: 7)
                let colors: [Color] = [MG.gold, MG.cream, MG.player, .white, MG.amber, MG.red]
                for i in 0..<count {
                    let x0 = rng.next(in: 0...1) * size.width
                    let speed = rng.next(in: 110...260)
                    let delay = rng.next(in: 0...0.8)
                    let tt = max(0, t - delay)
                    let y = -20 + tt * speed
                    guard y < size.height + 20 else { continue }
                    let x = x0 + sin(tt * rng.next(in: 2...5) + Double(i)) * 18
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(tt * rng.next(in: 2...7)))
                    c.opacity = min(1, max(0, 1 - (t - 3.8)))
                    c.fill(Path(CGRect(x: -4, y: -2.5, width: 8, height: 5)), with: .color(colors[i % colors.count]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
