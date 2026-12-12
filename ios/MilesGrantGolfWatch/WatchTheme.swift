import SwiftUI
import MGGKit

/// The website's look on the wrist: dark background, gold (#D4AF37) accents. Distances are colour-coded the same way
/// on every screen: front blue, middle white, back red.
enum WatchTheme {
    static let gold = Color(red: 0.831, green: 0.686, blue: 0.216)
    static let background = Color(red: 0.035, green: 0.06, blue: 0.045)
    static let panel = Color.white.opacity(0.08)
    static let front = Color(red: 0.42, green: 0.72, blue: 1.0)
    static let middle = Color.white
    static let back = Color(red: 1.0, green: 0.42, blue: 0.40)
    static let dim = Color.white.opacity(0.62)
    static let warn = Color(red: 1.0, green: 0.27, blue: 0.23)

    /// Green-view heat map: one colour per 3-inch band, low (blue-green) to high (orange). Fixed, never stretched.
    static let bands: [Color] = [
        Color(red: 0.10, green: 0.35, blue: 0.55), Color(red: 0.10, green: 0.50, blue: 0.55),
        Color(red: 0.14, green: 0.60, blue: 0.40), Color(red: 0.40, green: 0.68, blue: 0.26),
        Color(red: 0.68, green: 0.74, blue: 0.20), Color(red: 0.88, green: 0.70, blue: 0.18),
        Color(red: 0.93, green: 0.52, blue: 0.16), Color(red: 0.90, green: 0.32, blue: 0.16),
    ]

    static let fairway = Color(red: 0.24, green: 0.55, blue: 0.24)
    static let rough = Color(red: 0.12, green: 0.30, blue: 0.14)
    static let greenSurface = Color(red: 0.36, green: 0.74, blue: 0.36)
    static let tee = Color(red: 0.30, green: 0.62, blue: 0.30)
    static let bunker = Color(red: 0.88, green: 0.80, blue: 0.58)
    static let water = Color(red: 0.16, green: 0.42, blue: 0.70)
}

/// A number that must fit its space: one line, shrinking rather than wrapping or running under a corner.
struct FitText: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight = .semibold
    var color: Color = .white
    var design: Font.Design = .rounded
    var minScale: CGFloat = 0.4

    init(_ text: String, size: CGFloat, weight: Font.Weight = .semibold, color: Color = .white,
         design: Font.Design = .rounded, minScale: CGFloat = 0.4) {
        self.text = text; self.size = size; self.weight = weight; self.color = color; self.design = design
        self.minScale = minScale
    }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: design).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(minScale)
            .allowsTightening(true)
    }
}

/// Front / middle / back in their colours, in one row that shrinks to fit.
struct FrontBackRow: View {
    let front: Int
    let middle: Int?
    let back: Int
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 18

    var body: some View {
        HStack(spacing: 6) {
            label("F", front, WatchTheme.front)
            if let middle { label("M", middle, WatchTheme.middle) }
            label("B", back, WatchTheme.back)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Front \(front), \(middle.map { "middle \($0), " } ?? "")back \(back)")
    }

    private func label(_ k: String, _ v: Int, _ c: Color) -> some View {
        HStack(spacing: 2) {
            Text(k).font(.system(size: min(size, 26) * 0.7, weight: .medium)).foregroundStyle(c.opacity(0.8))
            Text("\(v)").font(.system(size: min(size, 26), weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(c)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// The wind arrow (pointing where the wind blows, relative to the hole) and mph.
struct WindBadge: View {
    let wind: Wind
    let holeBearing: Double
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "location.north.fill")
                .rotationEffect(.degrees(wind.towardDegrees - holeBearing))
                .foregroundStyle(WatchTheme.gold)
            Text("\(Int(wind.mph.rounded()))").monospacedDigit()
            Text("mph").foregroundStyle(WatchTheme.dim)
        }
        .font(.system(size: min(size, 20), weight: .semibold, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour, \(wind.relativeDescription(holeBearing: holeBearing))")
    }
}

/// A full-width bottom button (the only thing allowed at the bottom, so nothing sits in the curved corners).
struct BottomButton: View {
    let title: String
    var systemImage: String?
    var prominent = true
    var pulsing = false
    let action: () -> Void
    @State private var glow = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(prominent ? WatchTheme.gold : Color.white.opacity(0.18))
        .foregroundStyle(prominent ? Color.black : Color.white)
        .shadow(color: WatchTheme.gold.opacity(pulsing && glow ? 0.9 : 0), radius: pulsing && glow ? 10 : 0)
        .scaleEffect(pulsing && glow ? 1.04 : 1)
        .onAppear { if pulsing { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { glow = true } } }
        .onChange(of: pulsing) { _, on in
            if on { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { glow = true } } else { glow = false }
        }
    }
}
