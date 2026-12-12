import SwiftUI
import MGGKit

/// Animated wind lines drawn over the hole map. They travel the way the wind blows on screen
/// (up the screen = helping toward the green, down = into you, sideways = crosswind) and move
/// faster in stronger wind. Touches pass through to the map.
struct WindOverlay: View {
    let wind: Wind
    /// Compass heading at the top of the map right now.
    let mapHeading: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Fixed pseudo-random streak starts so the pattern is stable between frames.
    private static let seeds: [(Double, Double, Double)] = (0..<48).map { i in
        let x = Double((i * 7919) % 997) / 997
        let y = Double((i * 104_729) % 991) / 991
        let len = 0.6 + Double((i * 31) % 10) / 25
        return (x, y, len)
    }

    var body: some View {
        if wind.mph >= 1 {
            TimelineView(.animation(paused: reduceMotion)) { context in
                Canvas { ctx, size in
                    draw(in: &ctx, size: size, time: context.date.timeIntervalSinceReferenceDate)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, time: Double) {
        let v = wind.screenVector(mapHeading: mapHeading)
        let span = max(size.width, size.height) + 120
        let travel = time * wind.lineSpeed
        let length = 34 + min(wind.mph, 30) * 2
        let opacity = min(0.95, 0.7 + wind.mph / 60)
        // Perpendicular, for spreading streaks across the screen.
        let p = (dx: -v.dy, dy: v.dx)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        for (sx, sy, lenScale) in Self.seeds {
            let across = (sx - 0.5) * span
            let along = ((sy * span + travel).truncatingRemainder(dividingBy: span)) - span / 2
            let head = CGPoint(x: center.x + p.dx * across + v.dx * along,
                               y: center.y + p.dy * across + v.dy * along)
            let l = length * lenScale
            let tail = CGPoint(x: head.x - v.dx * l, y: head.y - v.dy * l)
            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            // Fade in from the tail so each streak reads as moving toward its head.
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [.white.opacity(0), .white.opacity(opacity)]), startPoint: tail, endPoint: head)
            // A soft dark edge keeps the white streaks readable over sand and light fairway.
            ctx.stroke(path, with: .color(.black.opacity(0.25)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }
}

/// Small badge with the wind speed and an arrow pointing the way it blows on screen.
struct WindBadge: View {
    let wind: Wind
    let mapHeading: Double
    let holeBearing: Double

    var body: some View {
        let v = wind.screenVector(mapHeading: mapHeading)
        HStack(spacing: 6) {
            Image(systemName: "arrow.up")
                .rotationEffect(.radians(atan2(v.dx, -v.dy)))
                .opacity(wind.mph < 1 ? 0 : 1)
            Text("\(Int(wind.mph.rounded())) mph").monospacedDigit()
        }
        .font(.caption.bold())
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour, \(wind.relativeDescription(holeBearing: holeBearing).lowercased())")
    }
}
