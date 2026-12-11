import SwiftUI

/// The website's look (www.milesgrant.golf): dark green panels with gold borders, cream text, gold accents.
/// Every Play-screen control uses these so the app matches the website screen for screen.
enum MG {
    static let gold = Color(red: 0.831, green: 0.686, blue: 0.216)        // #d4af37
    static let goldSoft = Color(red: 0.788, green: 0.659, blue: 0.298)    // #c9a84c
    static let cream = Color(red: 0.941, green: 0.918, blue: 0.839)       // #f0ead6
    static let mist = Color(red: 0.784, green: 0.847, blue: 0.800)        // #c8d8cc
    static let muted = Color(red: 0.478, green: 0.620, blue: 0.518)       // #7a9e84
    static let deep = Color(red: 0.039, green: 0.110, blue: 0.071)        // #0a1c12
    static let panel = Color(red: 0.055, green: 0.157, blue: 0.098)       // #0e2819
    static let line = Color(red: 0.176, green: 0.353, blue: 0.239)        // #2d5a3d
    static let player = Color(red: 0.290, green: 0.871, blue: 0.502)      // #4ade80
    static let red = Color(red: 0.973, green: 0.443, blue: 0.443)         // #f87171
    static let orange = Color(red: 0.984, green: 0.573, blue: 0.235)      // #fb923c
    static let blue = Color(red: 0.376, green: 0.647, blue: 0.980)        // #60a5fa
    static let amber = Color(red: 0.984, green: 0.749, blue: 0.141)       // #fbbf24

    /// Title font, like the website's Playfair Display headings.
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif) }

    /// Colour for a hole score against par (same scale as the website's hole grid).
    static func scoreColor(_ toPar: Int?) -> Color {
        guard let d = toPar else { return line }
        if d <= -2 { return blue }
        if d == -1 { return player }
        if d == 0 { return goldSoft }
        if d == 1 { return orange }
        return red
    }
}

/// The website's floating panel: translucent dark green, rounded, thin gold border.
struct MGPanel: ViewModifier {
    var radius: CGFloat = 16
    var border: Color = MG.gold.opacity(0.55)
    var fill: Color = MG.deep.opacity(0.86)
    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(border, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
    }
}

extension View {
    func mgPanel(radius: CGFloat = 16, border: Color = MG.gold.opacity(0.55), fill: Color = MG.deep.opacity(0.86)) -> some View {
        modifier(MGPanel(radius: radius, border: border, fill: fill))
    }
}

/// Small caps label used on the website's boxes ("TO PIN", "SHOTS", "RADAR").
struct MGLabel: View {
    let text: String
    var color: Color = MG.mist
    var size: CGFloat = 11
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .heavy))
            .tracking(0.6)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Full-width gold button (website "Start on Hole 1", "Got it").
struct MGGoldButtonStyle: ButtonStyle {
    var size: CGFloat = 20
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .black))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(MG.gold.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Outline button on a dark panel (website "Keep playing", "Pick a different hole").
struct MGOutlineButtonStyle: ButtonStyle {
    var color: Color = MG.mist
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Color.white.opacity(configuration.isPressed ? 0.10 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MG.line, lineWidth: 1))
    }
}

extension View {
    /// Website look for the app's lists and forms (Scorecard, Me, Leaderboard, History, Round summary):
    /// the dark green page behind rows drawn as `MG.panel`, gold accents.
    func mgList() -> some View {
        self.scrollContentBackground(.hidden)
            .background(MG.deep.ignoresSafeArea())
            .tint(MG.gold)
    }
}
