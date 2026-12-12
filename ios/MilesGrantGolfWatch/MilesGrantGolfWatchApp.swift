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
                .tint(WatchTheme.gold)
                .preferredColorScheme(.dark)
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

    /// The iPhone asked to start the workout (HKHealthStore.startWatchApp(with:)).
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WatchModel.shared.startRoundWorkout() }
    }
}
