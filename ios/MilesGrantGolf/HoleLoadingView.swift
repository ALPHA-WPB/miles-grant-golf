import SwiftUI
import UIKit
import MGGKit

/// Shown over the map while a hole's 3D scene is being built (owner's change list 3, P9). It covers only the map:
/// the hole bar, score card and tabs stay as they are, and PlayScreen dims the map's buttons until it is done.
/// The loader sits in the open middle, between the left and right button columns (`insets`).
///
/// The ball's spin and the ring run as Core Animation on the render server, so they stay smooth even while the
/// phone is busy building the hole; the percentage follows the same curve.
///
/// Background: top-down mown turf, original artwork drawn in code here (no photo, no stock, nothing to license).
struct HoleLoadingView: View {
    let hole: Hole
    var tee: TeeKind = .mens
    /// The open part of the map, in screen points: below the top cards, above the bottom cards, between the columns.
    var openTop: CGFloat = 280
    var openBottom: CGFloat = 580
    var side: CGFloat = 66
    /// The automatic fly-through will play once it is built (change list 9: not every time any more).
    var flyNext = true
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Eases toward 97 % (the scene appears the moment it is ready, so the ring never has to finish).
    static func progress(_ t: Double) -> Double { 0.97 * (1 - exp(-t / 2.2)) }

    var body: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .global)
            let top = max(0, openTop - f.minY), bottom = max(0, f.maxY - openBottom)
            let open = CGSize(width: max(120, geo.size.width - 2 * side), height: max(160, geo.size.height - top - bottom))
            // Loader is 240 wide and about 370 tall at full size; shrink it to fit the open area.
            let k = min(1, open.width / 240, open.height / 370)
            VStack(spacing: 14) {
                ZStack {
                    LoaderRing(reduceMotion: reduceMotion).frame(width: 208, height: 208)
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let pct = Self.progress(tl.date.timeIntervalSince(start))
                        (Text("\(Int((pct * 100).rounded()))").font(.system(size: 26, weight: .black))
                         + Text("%").font(.system(size: 15, weight: .black)))
                            .outlined(fill: MG.deep, stroke: .white, width: 2)
                            .offset(y: 78)
                            .accessibilityLabel("Loading hole \(hole.number), \(Int((pct * 100).rounded())) percent")
                    }
                }
                .frame(width: 240, height: 240)
                VStack(spacing: 4) {
                    Text("Hole \(hole.number)").font(MG.title(34)).outlined(fill: MG.deep, stroke: .white, width: 2.5)
                    Text("Par \(hole.par)" + ((hole.tees[tee.rawValue]?.yards).map { " · \($0) yds" } ?? ""))
                        .font(.system(size: 16, weight: .heavy)).outlined(fill: MG.deep, stroke: .white, width: 2)
                    Text(flyNext ? "Loading the fly-through…" : "Loading the hole…").font(.system(size: 13, weight: .bold))
                        .outlined(fill: MG.deep, stroke: .white, width: 1.5)
                        .padding(.top, 4)
                }
            }
            .scaleEffect(k)
            .frame(width: open.width, height: open.height)
            .position(x: side + open.width / 2, y: top + open.height / 2)
        }
        .background { TurfBackground().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
    }
}

// MARK: Ball and ring

/// The gold ring creeping round and the Miles Grant ball spinning and bobbing inside it, as Core Animation.
private struct LoaderRing: UIViewRepresentable {
    var reduceMotion: Bool

    func makeUIView(context: Context) -> RingView { RingView(reduceMotion: reduceMotion) }
    func updateUIView(_ view: RingView, context: Context) {}

    final class RingView: UIView {
        private let track = CAShapeLayer(), ring = CAShapeLayer(), ringGlow = CALayer(), ball = CALayer(), bob = CALayer()
        private let reduceMotion: Bool
        private var started = false

        init(reduceMotion: Bool) {
            self.reduceMotion = reduceMotion
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            for l in [track, ring] {
                l.fillColor = UIColor.clear.cgColor
                l.lineWidth = 10
                l.lineCap = .round
                layer.addSublayer(l)
            }
            track.strokeColor = UIColor.white.withAlphaComponent(0.25).cgColor
            ring.strokeColor = UIColor(red: 0.83, green: 0.69, blue: 0.22, alpha: 1).cgColor
            ring.shadowColor = UIColor(red: 0.96, green: 0.86, blue: 0.51, alpha: 1).cgColor
            ring.shadowOpacity = 0.8
            ring.shadowRadius = 6
            ring.shadowOffset = .zero
            ring.strokeEnd = 0
            bob.addSublayer(ball)
            layer.addSublayer(bob)
            ball.shadowColor = UIColor.black.cgColor
            ball.shadowOpacity = 0.45
            ball.shadowRadius = 10
            ball.shadowOffset = CGSize(width: 0, height: 8)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            let r = min(bounds.width, bounds.height) / 2 - 6
            let c = CGPoint(x: bounds.midX, y: bounds.midY)
            let path = UIBezierPath(arcCenter: c, radius: r, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
            track.frame = bounds; ring.frame = bounds
            track.path = path; ring.path = path
            let ballSize: CGFloat = 118
            bob.frame = CGRect(x: c.x - ballSize / 2, y: c.y - ballSize / 2 - 30, width: ballSize, height: ballSize)
            ball.frame = bob.bounds
            if ball.contents == nil { ball.contents = Self.ballImage(size: ballSize)?.cgImage }
            if !started, bounds.width > 0, window != nil { start() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if !started, bounds.width > 0, window != nil { start() }
        }

        private func start() {
            started = true
            // Ring: the same easing curve as the percentage, sampled finely so it glides.
            let ringAnim = CAKeyframeAnimation(keyPath: "strokeEnd")
            let span = 14.0
            ringAnim.values = (0...70).map { HoleLoadingView.progress(span * Double($0) / 70) }
            ringAnim.keyTimes = (0...70).map { NSNumber(value: Double($0) / 70) }
            ringAnim.duration = span
            ringAnim.calculationMode = .cubic
            ringAnim.fillMode = .forwards
            ringAnim.isRemovedOnCompletion = false
            ring.add(ringAnim, forKey: "progress")
            guard !reduceMotion else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.duration = 1.4
            spin.repeatCount = .infinity
            ball.add(spin, forKey: "spin")
            let up = CABasicAnimation(keyPath: "transform.translation.y")
            up.fromValue = 0
            up.toValue = -3
            up.duration = 0.8
            up.autoreverses = true
            up.repeatCount = .infinity
            up.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bob.add(up, forKey: "bob")
        }

        @MainActor private static func ballImage(size: CGFloat) -> UIImage? {
            let r = ImageRenderer(content: GolfBallView(logo: true).frame(width: size, height: size))
            r.scale = 3
            return r.uiImage
        }
    }
}

// MARK: Turf

/// Top-down mown turf: blade-level grain on a seamless tile, wide light and dark mowing stripes, and a soft shade
/// at the edges so the loader reads in the middle. Original, generated here (no photo or stock image).
struct TurfBackground: View {
    @State private var tile: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.20, green: 0.42, blue: 0.20)
                if let tile {
                    Image(uiImage: tile).resizable(resizingMode: .tile)
                }
                // Mowing stripes, 34 pt wide, running up the screen like a fairway seen from the tee.
                HStack(spacing: 0) {
                    ForEach(0..<Int(geo.size.width / 34) + 2, id: \.self) { i in
                        Rectangle().fill(i.isMultiple(of: 2) ? Color.white.opacity(0.07) : Color.black.opacity(0.07))
                            .frame(width: 34)
                    }
                }
                .frame(width: geo.size.width, alignment: .leading)
                RadialGradient(colors: [.clear, .black.opacity(0.35)], center: .center,
                               startRadius: geo.size.width * 0.35, endRadius: geo.size.height * 0.75)
            }
        }
        .task {
            if tile == nil { tile = await Task.detached(priority: .userInitiated) { Self.makeTile() }.value }
        }
    }

    /// A 512-pixel seamless tile of short grass blades in a dozen greens (drawn at 1x, shown at 3x density).
    nonisolated static func makeTile() -> UIImage {
        let side: CGFloat = 512
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        format.preferredRange = .standard
        let pt = side / 3
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func rnd() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 33) / CGFloat(1 << 31)
        }
        return UIGraphicsImageRenderer(size: CGSize(width: pt, height: pt), format: format).image { ctx in
            let g = ctx.cgContext
            g.setFillColor(UIColor(red: 0.21, green: 0.43, blue: 0.20, alpha: 1).cgColor)
            g.fill(CGRect(x: 0, y: 0, width: pt, height: pt))
            g.setLineCap(.round)
            for _ in 0..<5200 {
                let x = rnd() * pt, y = rnd() * pt
                let len = 1.2 + rnd() * 2.6, lean = (rnd() - 0.5) * 0.9
                let shade = rnd()
                let c = UIColor(red: 0.14 + 0.16 * shade, green: 0.33 + 0.22 * shade, blue: 0.12 + 0.10 * shade, alpha: 0.55 + 0.4 * rnd())
                g.setStrokeColor(c.cgColor)
                g.setLineWidth(0.25 + rnd() * 0.3)
                // Drawn again across each edge it crosses, so the tile repeats without seams.
                for dx in [-pt, 0, pt] where x + dx > -4 && x + dx < pt + 4 {
                    for dy in [-pt, 0, pt] where y + dy > -4 && y + dy < pt + 4 {
                        g.move(to: CGPoint(x: x + dx, y: y + dy))
                        g.addLine(to: CGPoint(x: x + dx + lean, y: y + dy - len))
                        g.strokePath()
                    }
                }
            }
        }
    }
}

// MARK: Outlined text

extension View {
    /// Text in `fill` with a `stroke`-coloured outline `width` points thick (eight offset copies behind it).
    func outlined(fill: Color, stroke: Color, width: CGFloat) -> some View {
        modifier(OutlinedText(fill: fill, stroke: stroke, width: width))
    }
}

private struct OutlinedText: ViewModifier {
    let fill: Color, stroke: Color, width: CGFloat
    func body(content: Content) -> some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4
                content.foregroundStyle(stroke).offset(x: width * cos(a), y: width * sin(a))
            }
            content.foregroundStyle(fill)
        }
    }
}
