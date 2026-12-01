import SwiftUI
import HealthKit
import WatchKit
import MGGKit

@main
struct MilesGrantGolfWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @State private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .tint(Color(red: 0.831, green: 0.686, blue: 0.216))
                .task { await model.start() }
        }
    }
}

/// System entry points for the round workout.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The app was relaunched (after a crash or being killed) while its workout was still running.
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await RoundWorkout.shared.recover() }
    }

    /// The iPhone asked to start the workout (HKHealthStore.startWatchApp(with:)); see QUESTIONS.md.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WatchModel.shared.startRoundWorkout() }
    }
}
