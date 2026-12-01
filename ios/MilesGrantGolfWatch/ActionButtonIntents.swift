import AppIntents
import Foundation

// Apple Watch Ultra Action button (see Apple's "Responding to the Action button on Apple Watch Ultra").
// Setup on the Watch: Settings > Action Button > Action: Workout, App: Miles Grant.
// - First press: StartGolfRoundIntent launches the app and starts the round workout.
// - Any press while the round workout runs: the donated "next action", MarkShotIntent, marks a shot.
// - Action + side button together: pause / resume the workout.
// These must live in the Watch app itself (not an App Intents extension).

/// The kinds of workout the app offers the Action button: just a round of golf.
enum GolfWorkoutStyle: String, AppEnum {
    case round

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let caseDisplayRepresentations: [GolfWorkoutStyle: DisplayRepresentation] = [
        .round: DisplayRepresentation(title: "Round of golf", subtitle: "Press again to mark a shot"),
    ]
}

struct StartGolfRoundIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Start Round"
    static var suggestedWorkouts: [StartGolfRoundIntent] { [StartGolfRoundIntent()] }

    @Parameter(title: "Workout")
    var workoutStyle: GolfWorkoutStyle

    init() { workoutStyle = .round }

    var displayRepresentation: DisplayRepresentation {
        GolfWorkoutStyle.caseDisplayRepresentations[workoutStyle] ?? DisplayRepresentation(title: "Round of golf")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await WatchModel.shared.startRoundWorkout()
        return .result()
    }
}

/// The Action button's next action during a round: mark a shot where you're standing.
struct MarkShotIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark Shot"
    static let description = IntentDescription("Marks a shot at your current spot during a round.")

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchModel.shared.markShotFromButton()
        return .result()
    }
}

struct PauseGolfRoundIntent: PauseWorkoutIntent {
    static let title: LocalizedStringResource = "Pause Round"

    @MainActor
    func perform() async throws -> some IntentResult {
        RoundWorkout.shared.pause()
        return .result()
    }
}

struct ResumeGolfRoundIntent: ResumeWorkoutIntent {
    static let title: LocalizedStringResource = "Resume Round"

    @MainActor
    func perform() async throws -> some IntentResult {
        RoundWorkout.shared.resume()
        return .result()
    }
}
