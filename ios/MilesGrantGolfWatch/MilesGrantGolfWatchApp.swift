import SwiftUI
import MGGKit

@main
struct MilesGrantGolfWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .tint(Color(red: 0.831, green: 0.686, blue: 0.216))
                .task { await model.start() }
        }
    }
}
