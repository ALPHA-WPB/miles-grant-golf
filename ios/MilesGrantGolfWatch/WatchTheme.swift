import SwiftUI
import WatchKit
import MGGKit

/// The Watch's look: close-up grass on every page, and dark smoked-glass bubbles behind every piece of text, number,
/// icon and button so the grass never gets in the way. White text with gold (#D4AF37) accents, bold weights. Distances
/// are colour-coded the same way everywhere: front bright light blue, middle white, back bright red.
/// The colours come from MGGKit's WatchPalette, whose tests check 7:1 contrast over the brightest grass.
enum WatchTheme {
    static func color(_ c: RGB) -> Color { Color(red: c.r, green: c.g, blue: c.b) }

    static let gold = color(WatchPalette.gold)
    /// Weak GPS signal.
    static let amber = Color(red: 1.0, green: 0.70, blue: 0.0)
    static let front = color(WatchPalette.front)
    static let middle = Color.white
    static let back = color(WatchPalette.back)
    /// Secondary text (already readable on the glass; never plain white at low opacity).
    static let dim = color(WatchPalette.secondary)
    static let warn = color(WatchPalette.warn)
    /// Behind maps while they load.
    static let background = Color(red: 0.035, green: 0.06, blue: 0.045)
    static let panel = Color.white.opacity(0.08)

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

    /// The golfer's "you are here" dot on every map.
    static let here = Color(red: 0.16, green: 0.52, blue: 1.0)

    /// Smallest tap target (points).
    static let minTap: CGFloat = 44
    /// Space under the bottom row of buttons when a page uses the bottom of the screen: enough to keep the buttons'
    /// corners inside the screen's curved corners with a margin on every watch size.
    static var bottomGap: CGFloat { (WKInterfaceDevice.current().screenBounds.height * 0.09).rounded() }
}

/// Close-up turf filling the page edge to edge (an original texture made by ios/tools/make_grass.swift). Stays on in
/// Always-On; watchOS dims it as usual.
struct GrassBackground: View {
    var body: some View {
        // A clear, full-screen box with the picture laid over it: the picture fills the whole screen (corners and the
        // bottom included) without making anything else bigger.
        Color.clear
            .overlay {
                Image("Grass")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// Dark smoked glass: background blur, a heavy black tint, and a thin light edge so it reads as glass.
struct GlassShape<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Double = WatchPalette.bubbleTint

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color.black.opacity(tint))
                }
            }
            .overlay(shape.strokeBorder(Color.white.opacity(WatchPalette.bubbleEdge), lineWidth: 1))
    }
}

extension View {
    /// A glass capsule round this view (with a little padding).
    func glassCapsule(h: CGFloat = 8, v: CGFloat = 3) -> some View {
        padding(.horizontal, h).padding(.vertical, v).modifier(GlassShape(shape: Capsule()))
    }

    /// A rounded glass panel round this view.
    func glassPanel(radius: CGFloat = 14, padding p: CGFloat = 6) -> some View {
        padding(p).modifier(GlassShape(shape: RoundedRectangle(cornerRadius: radius, style: .continuous)))
    }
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Front \(front), \(middle.map { "middle \($0), " } ?? "")back \(back)")
    }

    private func label(_ k: String, _ v: Int, _ c: Color) -> some View {
        HStack(spacing: 2) {
            Text(k).font(.system(size: min(size, 26) * 0.72, weight: .bold)).foregroundStyle(c)
            Text(WatchDistance(yards: Double(v)).short)
                .font(.system(size: min(size, 26), weight: .bold, design: .rounded).monospacedDigit())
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
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "location.north.fill")
                .rotationEffect(.degrees(wind.towardDegrees - holeBearing))
                .foregroundStyle(WatchTheme.gold)
            Text("\(Int(wind.mph.rounded()))").monospacedDigit()
            Text("mph").foregroundStyle(WatchTheme.dim)
        }
        .font(.system(size: min(size, 20), weight: .bold, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour, \(wind.relativeDescription(holeBearing: holeBearing))")
    }
}

/// A big navigation button with a picture and a word (older golfers: never an icon alone), on glass, at least 44 pt.
struct NavButton: View {
    let title: String
    let systemImage: String
    var stacked = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if stacked {
                    VStack(spacing: 1) {
                        Image(systemName: systemImage).font(.system(size: 17, weight: .bold)).foregroundStyle(WatchTheme.gold)
                        Text(title).font(.system(.footnote, design: .rounded).weight(.bold))
                    }
                } else {
                    // With very large text, the word wins over the picture.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            Image(systemName: systemImage).font(.system(size: 16, weight: .bold)).foregroundStyle(WatchTheme.gold)
                            Text(title).font(.system(.body, design: .rounded).weight(.bold)).fixedSize()
                        }
                        Text(title).font(.system(.body, design: .rounded).weight(.bold))
                    }
                }
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
            .contentShape(Rectangle())
            .modifier(GlassShape(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// The large, clearly labeled Back button on every page opened from a button. Full width, so it is also the only
/// thing allowed at the bottom of a page (nothing sits in the curved corners).
struct BackButton: View {
    var title = "Back"
    let action: () -> Void

    var body: some View {
        NavButton(title: title, systemImage: "chevron.backward", stacked: false, action: action)
            .accessibilityHint("Goes back to the main screen")
    }
}

/// A full-width action button (gold when it's the main action).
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
            .font(.system(.body, design: .rounded).weight(.bold))
            .foregroundStyle(prominent ? Color.black : Color.white)
            .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
            .background(prominent ? AnyShapeStyle(WatchTheme.gold) : AnyShapeStyle(Color.black.opacity(WatchPalette.bubbleTint)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(WatchPalette.bubbleEdge)))
        }
        .buttonStyle(.plain)
        .shadow(color: WatchTheme.gold.opacity(pulsing && glow ? 0.95 : 0), radius: pulsing && glow ? 10 : 0)
        .scaleEffect(pulsing && glow ? 1.04 : 1)
        .onAppear { if pulsing { startGlow() } }
        .onChange(of: pulsing) { _, on in if on { startGlow() } else { glow = false } }
    }

    private func startGlow() {
        withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { glow = true }
    }
}
