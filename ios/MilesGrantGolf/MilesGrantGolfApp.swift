import SwiftUI
import MGGKit

@main
struct MilesGrantGolfApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel.shared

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
            }
    }
}

extension Color {
    /// Same palette as the website.
    static let mgGold = Color(red: 0.831, green: 0.686, blue: 0.216)      // #d4af37
    static let mgGreen = Color(red: 0.039, green: 0.110, blue: 0.071)     // #0a1c12
    static let mgCream = Color(red: 0.941, green: 0.918, blue: 0.839)     // #f0ead6
}
