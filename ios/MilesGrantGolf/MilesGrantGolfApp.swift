import SwiftUI
import MGGKit

@main
struct MilesGrantGolfApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(.mgGold)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}

extension Color {
    /// Same palette as the website.
    static let mgGold = Color(red: 0.831, green: 0.686, blue: 0.216)      // #d4af37
    static let mgGreen = Color(red: 0.039, green: 0.110, blue: 0.071)     // #0a1c12
    static let mgCream = Color(red: 0.941, green: 0.918, blue: 0.839)     // #f0ead6
}
