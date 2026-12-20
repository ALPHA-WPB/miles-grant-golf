import SwiftUI
import MGGKit

@main
struct MilesGrantGolfApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel.shared

    init() {
        // Website-style navigation titles (Scorecard, Me, Leaderboard): gold serif on the dark green page.
        let gold = UIColor(red: 0.831, green: 0.686, blue: 0.216, alpha: 1)
        let deep = UIColor(red: 0.039, green: 0.110, blue: 0.071, alpha: 1)
        func serif(_ style: UIFont.TextStyle, _ size: CGFloat) -> UIFont {
            let d = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
            let bold = d.withDesign(.serif)?.withSymbolicTraits(.traitBold) ?? d
            return UIFont(descriptor: bold, size: size)
        }
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithOpaqueBackground()
        scrolled.backgroundColor = deep
        for a in [edge, scrolled] {
            a.largeTitleTextAttributes = [.foregroundColor: gold, .font: serif(.largeTitle, 34)]
            a.titleTextAttributes = [.foregroundColor: gold, .font: serif(.headline, 18)]
        }
        let bar = UINavigationBar.appearance()
        bar.standardAppearance = scrolled
        bar.compactAppearance = scrolled
        bar.scrollEdgeAppearance = edge
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // Screenshot harness for the Home / Lock Screen widgets (no GPS, no network): -MGGWidgetGallery YES
            if UserDefaults.standard.bool(forKey: "MGGWidgetGallery") { WidgetGallery() } else { app }
            #else
            app
            #endif
        }
    }

    private var app: some View {
        RootView()
            .environment(model)
            .tint(.mgGold)
            .preferredColorScheme(.dark)
            .task { await model.start() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                // With server push on, the app's own lightning notifications only fire while it's open.
                model.lightningNotifier.appIsActive = phase == .active
                // No sound unless the app is open on screen (owner, 2026-12-20).
                OpeningSound.setOnScreen(phase == .active)
                // The Lock Screen card's 15-minute clock (owner, 2026-12-14); it comes back when the app is used again.
                if phase != .inactive {
                    model.liveActivity.setAppActive(phase == .active)
                    if phase == .active { model.refreshLiveActivity() }
                }
                // Coming back to a round left for 2 hours ends it (it may have been days).
                if phase == .active { Task { await model.endIdleRoundIfNeeded() } }
                if phase == .background { Task { await model.diagnostics.flush() } }
            }
    }
}

extension Color {
    /// Same palette as the website.
    static let mgGold = Color(red: 0.831, green: 0.686, blue: 0.216)      // #d4af37
    static let mgGreen = Color(red: 0.039, green: 0.110, blue: 0.071)     // #0a1c12
    static let mgCream = Color(red: 0.941, green: 0.918, blue: 0.839)     // #f0ead6
}
