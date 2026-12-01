import AppIntents
import Foundation
import MGGKit

// Siri on the Watch: "How far to the green in Miles Grant", "I made a 5 in Miles Grant", "What's my score
// in Miles Grant", "Next hole in Miles Grant", "Is there lightning in Miles Grant". Same wording as the
// iPhone (MGGKit's `Voice`), run on WatchModel.shared. The Action button intents (ActionButtonIntents.swift)
// are separate and unchanged. The enums below match the iPhone app's SiriIntents.swift.

/// Strokes on a hole, as Siri hears them ("I made a 5", "I made a five"). An enum so it can go in an App
/// Shortcut phrase (phrases only take enums and entities); 1-12 keeps Siri's matching sharp.
enum SpokenStrokes: Int, AppEnum {
    case s1 = 1, s2 = 2, s3 = 3, s4 = 4, s5 = 5, s6 = 6, s7 = 7, s8 = 8, s9 = 9, s10 = 10, s11 = 11, s12 = 12

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Strokes"
    static let caseDisplayRepresentations: [SpokenStrokes: DisplayRepresentation] = [
        .s1: DisplayRepresentation(title: "1", synonyms: ["one"]),
        .s2: DisplayRepresentation(title: "2", synonyms: ["two"]),
        .s3: DisplayRepresentation(title: "3", synonyms: ["three"]),
        .s4: DisplayRepresentation(title: "4", synonyms: ["four"]),
        .s5: DisplayRepresentation(title: "5", synonyms: ["five"]),
        .s6: DisplayRepresentation(title: "6", synonyms: ["six"]),
        .s7: DisplayRepresentation(title: "7", synonyms: ["seven"]),
        .s8: DisplayRepresentation(title: "8", synonyms: ["eight"]),
        .s9: DisplayRepresentation(title: "9", synonyms: ["nine"]),
        .s10: DisplayRepresentation(title: "10", synonyms: ["ten"]),
        .s11: DisplayRepresentation(title: "11", synonyms: ["eleven"]),
        .s12: DisplayRepresentation(title: "12", synonyms: ["twelve"]),
    ]
}

/// A hole of the course, as Siri hears it ("hole 7", "seven").
enum SpokenHole: Int, AppEnum {
    case h1 = 1, h2 = 2, h3 = 3, h4 = 4, h5 = 5, h6 = 6, h7 = 7, h8 = 8, h9 = 9, h10 = 10, h11 = 11, h12 = 12, h13 = 13, h14 = 14, h15 = 15, h16 = 16, h17 = 17, h18 = 18

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Hole"
    static let caseDisplayRepresentations: [SpokenHole: DisplayRepresentation] = [
        .h1: DisplayRepresentation(title: "1", synonyms: ["one"]),
        .h2: DisplayRepresentation(title: "2", synonyms: ["two"]),
        .h3: DisplayRepresentation(title: "3", synonyms: ["three"]),
        .h4: DisplayRepresentation(title: "4", synonyms: ["four"]),
        .h5: DisplayRepresentation(title: "5", synonyms: ["five"]),
        .h6: DisplayRepresentation(title: "6", synonyms: ["six"]),
        .h7: DisplayRepresentation(title: "7", synonyms: ["seven"]),
        .h8: DisplayRepresentation(title: "8", synonyms: ["eight"]),
        .h9: DisplayRepresentation(title: "9", synonyms: ["nine"]),
        .h10: DisplayRepresentation(title: "10", synonyms: ["ten"]),
        .h11: DisplayRepresentation(title: "11", synonyms: ["eleven"]),
        .h12: DisplayRepresentation(title: "12", synonyms: ["twelve"]),
        .h13: DisplayRepresentation(title: "13", synonyms: ["thirteen"]),
        .h14: DisplayRepresentation(title: "14", synonyms: ["fourteen"]),
        .h15: DisplayRepresentation(title: "15", synonyms: ["fifteen"]),
        .h16: DisplayRepresentation(title: "16", synonyms: ["sixteen"]),
        .h17: DisplayRepresentation(title: "17", synonyms: ["seventeen"]),
        .h18: DisplayRepresentation(title: "18", synonyms: ["eighteen"]),
    ]
}

/// "How far to the green": front, middle and back (and today's pin) for the hole on the Watch.
struct WatchHowFarIntent: AppIntent {
    static let title: LocalizedStringResource = "How Far to the Green"
    static let description = IntentDescription(
        "Says the yardage to the front, middle and back of the current hole's green (and today's pin when it's set).")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let model = WatchModel.shared
        let spot: Coordinate? = if let here = model.here { here } else { await model.location.spotForIntent() }
        let y = Voice.Yardage(course: model.course, hole: model.hole, spot: spot, tee: model.tee)
        return .result(value: y.pin ?? y.middle, dialog: IntentDialog(stringLiteral: y.spoken))
    }
}

/// "I made a 5": strokes for the hole on the Watch (sent to the phone like a score typed on the Watch).
struct WatchRecordScoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Score"
    static let description = IntentDescription("Records your strokes on the hole you're on.")

    @Parameter(title: "Strokes", requestValueDialog: "How many strokes?")
    var strokes: SpokenStrokes

    static var parameterSummary: some ParameterSummary { Summary("Score \(\.$strokes) on this hole") }

    init() {}
    init(strokes: SpokenStrokes) { self.strokes = strokes }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchModel.shared
        model.setScore(strokes.rawValue)
        let total = model.scores.values.reduce(0, +)
        let par = model.scores.keys.compactMap { model.course.hole($0)?.par }.reduce(0, +)
        let text = Voice.scoreRecorded(hole: model.currentHole, strokes: strokes.rawValue, par: model.hole.par,
                                       totalStrokes: total, parForScored: par, holesScored: model.scores.count)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// "What's my score": strokes so far and where that stands against par.
struct WatchMyScoreIntent: AppIntent {
    static let title: LocalizedStringResource = "What's My Score"
    static let description = IntentDescription("Says your total strokes so far this round and how that compares to par.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let model = WatchModel.shared
        let total = model.scores.values.reduce(0, +)
        let par = model.scores.keys.compactMap { model.course.hole($0)?.par }.reduce(0, +)
        let text = Voice.score(totalStrokes: total, parForScored: par, holesScored: model.scores.count)
        return .result(value: total, dialog: IntentDialog(stringLiteral: text))
    }
}

/// "Next hole" on the Watch (18 goes back to 1, like the Digital Crown).
struct WatchNextHoleIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Hole"
    static let description = IntentDescription("Moves the Watch to the next hole.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchModel.shared
        model.currentHole = Voice.nextHole(after: model.currentHole)
        return .result(dialog: IntentDialog(stringLiteral: Voice.hole(model.hole, tee: model.tee)))
    }
}

/// "Go to hole 12" on the Watch.
struct WatchGoToHoleIntent: AppIntent {
    static let title: LocalizedStringResource = "Go to Hole"
    static let description = IntentDescription("Moves the Watch to the hole you name.")

    @Parameter(title: "Hole", requestValueDialog: "Which hole?")
    var hole: SpokenHole

    static var parameterSummary: some ParameterSummary { Summary("Go to hole \(\.$hole)") }

    init() {}
    init(hole: SpokenHole) { self.hole = hole }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchModel.shared
        model.currentHole = hole.rawValue
        return .result(dialog: IntentDialog(stringLiteral: Voice.hole(model.hole, tee: model.tee)))
    }
}

/// "Is there lightning": checked fresh (the Watch's own check runs once a minute while the app is open).
struct WatchLightningIntent: AppIntent {
    static let title: LocalizedStringResource = "Is There Lightning"
    static let description = IntentDescription(
        "Says whether lightning has struck within 20 miles of the course in the last 30 minutes.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchModel.shared
        guard let r = try? await APIClient().lightning(), r.ok else {
            return .result(dialog: "I couldn't check for lightning just now. Check your connection and try again.")
        }
        model.lightningAlert = LightningRule.alert(from: r.strikes ?? [])
        return .result(dialog: IntentDialog(stringLiteral: Voice.lightning(model.lightningAlert)))
    }
}

/// Voice phrases that work on the Watch with no setup.
struct MilesGrantWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WatchHowFarIntent(),
            phrases: [
                "How far to the green in \(.applicationName)",
                "How far is the green in \(.applicationName)",
                "How far in \(.applicationName)",
                "\(.applicationName) yardage",
                "Yardage in \(.applicationName)",
            ],
            shortTitle: "Yardage",
            systemImageName: "flag"
        )
        AppShortcut(
            intent: WatchRecordScoreIntent(),
            phrases: [
                "I made a \(\.$strokes) in \(.applicationName)",
                "I got a \(\.$strokes) in \(.applicationName)",
                "Score \(\.$strokes) in \(.applicationName)",
                "Score \(\.$strokes) on this hole in \(.applicationName)",
                "\(.applicationName) score \(\.$strokes)",
                "Record my score in \(.applicationName)",
            ],
            shortTitle: "Record Score",
            systemImageName: "pencil.and.list.clipboard"
        )
        AppShortcut(
            intent: WatchMyScoreIntent(),
            phrases: [
                "What's my score in \(.applicationName)",
                "What is my score in \(.applicationName)",
                "How am I doing in \(.applicationName)",
                "\(.applicationName) score",
            ],
            shortTitle: "My Score",
            systemImageName: "list.number"
        )
        AppShortcut(
            intent: WatchNextHoleIntent(),
            phrases: [
                "Next hole in \(.applicationName)",
                "Go to the next hole in \(.applicationName)",
                "\(.applicationName) next hole",
            ],
            shortTitle: "Next Hole",
            systemImageName: "arrow.right.circle"
        )
        AppShortcut(
            intent: WatchGoToHoleIntent(),
            phrases: [
                "Go to hole \(\.$hole) in \(.applicationName)",
                "Show hole \(\.$hole) in \(.applicationName)",
                "\(.applicationName) hole \(\.$hole)",
            ],
            shortTitle: "Go to Hole",
            systemImageName: "flag.2.crossed"
        )
        AppShortcut(
            intent: WatchLightningIntent(),
            phrases: [
                "Is there lightning in \(.applicationName)",
                "Check lightning in \(.applicationName)",
                "\(.applicationName) lightning",
            ],
            shortTitle: "Lightning",
            systemImageName: "cloud.bolt"
        )
    }
}
