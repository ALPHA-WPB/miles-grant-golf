import AppIntents
import Foundation
import MGGKit

// Siri and Shortcuts: "Hey Siri, how far to the green in Miles Grant", "I made a 5 in Miles Grant", ...
// Every intent runs in the app's process without opening it (the app may be launched in the background
// just for the intent), on the same AppModel the screens use. Wording lives in MGGKit's `Voice`.
// Phrases are in MilesGrantGolfShortcuts at the bottom; Apple requires the app name in each one.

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

extension AppModel {
    /// Gets the shared model ready when an intent is the first thing to run after a background launch.
    func prepareForIntent() async {
        restoreRoundOnce()
        // Today's pins are loaded at launch; if the app was started just for this, fetch them (briefly).
        if !course.holes.contains(where: { $0.greenCenter != nil }) {
            await withinSeconds(2) { await self.refreshPins() }
        }
    }

    /// Runs `work` but stops waiting after `seconds` (it keeps going in the background); Siri times out
    /// long before a slow network does, and the course has patchy coverage.
    func withinSeconds(_ seconds: Double, _ work: @escaping @MainActor () async -> Void) async {
        let job = Task { @MainActor in await work() }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await job.value }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)) }
            await group.next()
            group.cancelAll()
        }
    }

    var standingText: String {
        Voice.standing(totalStrokes: totalStrokes, parForScored: parForScoredHoles, holesScored: scores.count)
    }
}

/// "How far to the green": front, middle and back (and today's pin) for the current hole.
struct HowFarToGreenIntent: AppIntent {
    static let title: LocalizedStringResource = "How Far to the Green"
    static let description = IntentDescription(
        "Says the yardage to the front, middle and back of the current hole's green (and today's pin when it's set), from where you're standing, or from your tee when you're not on the course.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let model = AppModel.shared
        await model.prepareForIntent()
        let spot = await model.location.spotForIntent()
        let y = Voice.Yardage(course: model.course, hole: model.hole, spot: spot, tee: model.tee)
        return .result(value: y.pin ?? y.middle, dialog: IntentDialog(stringLiteral: y.spoken))
    }
}

/// "I made a 5" / "Score 4 on hole 7": strokes for the current (or a given) hole of the round in progress.
struct RecordScoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Score"
    static let description = IntentDescription(
        "Records your strokes on the current hole, or on the hole you name, in the round in progress.")

    @Parameter(title: "Strokes", requestValueDialog: "How many strokes?")
    var strokes: SpokenStrokes

    @Parameter(title: "Hole", description: "Leave empty for the hole you're on.")
    var hole: SpokenHole?

    static var parameterSummary: some ParameterSummary {
        When(\.$hole, .hasAnyValue) {
            Summary("Score \(\.$strokes) on hole \(\.$hole)")
        } otherwise: {
            Summary("Score \(\.$strokes) on this hole") { \.$hole }
        }
    }

    init() {}
    init(strokes: SpokenStrokes, hole: SpokenHole? = nil) { self.strokes = strokes; self.hole = hole }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.shared
        await model.prepareForIntent()
        guard model.playing else {
            return .result(dialog: "There's no round going. Open Miles Grant and start a round first, then tell me your score.")
        }
        let number = hole?.rawValue ?? model.currentHole
        let s = strokes.rawValue
        // Saved on the phone straight away; the upload gets a few seconds before Siri answers
        // (it retries on its own if there's no signal).
        await model.withinSeconds(4) { await model.setScore(hole: number, strokes: s) }
        let par = model.course.hole(number)?.par ?? 4
        var text = Voice.scoreRecorded(hole: number, strokes: s, par: par, totalStrokes: model.totalStrokes,
                                       parForScored: model.parForScoredHoles, holesScored: model.scores.count)
        if model.round != nil, model.unsyncedHoles.contains(number) {
            text += " It's saved on your phone and will send when you have signal."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

/// "What's my score": strokes so far and where that stands against par.
struct MyScoreIntent: AppIntent {
    static let title: LocalizedStringResource = "What's My Score"
    static let description = IntentDescription("Says your total strokes so far this round and how that compares to par.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let model = AppModel.shared
        await model.prepareForIntent()
        let text = Voice.score(totalStrokes: model.totalStrokes, parForScored: model.parForScoredHoles,
                               holesScored: model.scores.count)
        return .result(value: model.totalStrokes, dialog: IntentDialog(stringLiteral: text))
    }
}

/// "Next hole": moves the app (and the Watch and Lock Screen) to the next hole.
struct NextHoleIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Hole"
    static let description = IntentDescription("Moves to the next hole (18 goes back to 1).")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.shared
        await model.prepareForIntent()
        model.goToHole(Voice.nextHole(after: model.currentHole))
        return .result(dialog: IntentDialog(stringLiteral: Voice.hole(model.hole, tee: model.tee)))
    }
}

/// "Go to hole 12".
struct GoToHoleIntent: AppIntent {
    static let title: LocalizedStringResource = "Go to Hole"
    static let description = IntentDescription("Moves to the hole you name.")

    @Parameter(title: "Hole", requestValueDialog: "Which hole?")
    var hole: SpokenHole

    static var parameterSummary: some ParameterSummary { Summary("Go to hole \(\.$hole)") }

    init() {}
    init(hole: SpokenHole) { self.hole = hole }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.shared
        await model.prepareForIntent()
        model.goToHole(hole.rawValue)
        return .result(dialog: IntentDialog(stringLiteral: Voice.hole(model.hole, tee: model.tee)))
    }
}

/// "Is there lightning": the same 20-mile / 30-minute rule as the app's banner and alerts.
struct LightningStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Is There Lightning"
    static let description = IntentDescription(
        "Says whether lightning has struck within 20 miles of the course in the last 30 minutes, and when it will be all clear.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.shared
        let fresh = model.lightningCheckedAt.map { Date.now.timeIntervalSince($0) < 90 } ?? false
        if !fresh {
            if let r = try? await model.api.lightning(), r.ok {
                model.lightningAlert = LightningRule.alert(from: r.strikes ?? [])
                model.lightningCheckedAt = .now
            } else if model.lightningCheckedAt == nil
                        || Date.now.timeIntervalSince(model.lightningCheckedAt!) > LightningRule.holdSeconds {
                return .result(dialog: "I couldn't check for lightning just now. Check your connection and try again.")
            }
        }
        return .result(dialog: IntentDialog(stringLiteral: Voice.lightning(model.lightningAlert)))
    }
}

/// Voice phrases that work as soon as the app is installed (no Shortcuts setup).
struct MilesGrantGolfShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: HowFarToGreenIntent(),
            phrases: [
                "How far to the green in \(.applicationName)",
                "How far is the green in \(.applicationName)",
                "How far in \(.applicationName)",
                "\(.applicationName) yardage",
                "Yardage in \(.applicationName)",
                "Get my yardage in \(.applicationName)",
            ],
            shortTitle: "Yardage",
            systemImageName: "flag"
        )
        AppShortcut(
            intent: RecordScoreIntent(),
            phrases: [
                "I made a \(\.$strokes) in \(.applicationName)",
                "I got a \(\.$strokes) in \(.applicationName)",
                "Score \(\.$strokes) in \(.applicationName)",
                "Score \(\.$strokes) on this hole in \(.applicationName)",
                // One parameter per phrase (Apple's rule), so a named hole asks "How many strokes?" next.
                "Score hole \(\.$hole) in \(.applicationName)",
                "Score on hole \(\.$hole) in \(.applicationName)",
                "\(.applicationName) score \(\.$strokes)",
                "Record my score in \(.applicationName)",
                "Score this hole in \(.applicationName)",
            ],
            shortTitle: "Record Score",
            systemImageName: "pencil.and.list.clipboard"
        )
        AppShortcut(
            intent: MyScoreIntent(),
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
            intent: NextHoleIntent(),
            phrases: [
                "Next hole in \(.applicationName)",
                "Go to the next hole in \(.applicationName)",
                "\(.applicationName) next hole",
            ],
            shortTitle: "Next Hole",
            systemImageName: "arrow.right.circle"
        )
        AppShortcut(
            intent: GoToHoleIntent(),
            phrases: [
                "Go to hole \(\.$hole) in \(.applicationName)",
                "Show hole \(\.$hole) in \(.applicationName)",
                "\(.applicationName) hole \(\.$hole)",
                "Change hole in \(.applicationName)",
            ],
            shortTitle: "Go to Hole",
            systemImageName: "flag.2.crossed"
        )
        AppShortcut(
            intent: LightningStatusIntent(),
            phrases: [
                "Is there lightning in \(.applicationName)",
                "Is there lightning near \(.applicationName)",
                "Check lightning in \(.applicationName)",
                "\(.applicationName) lightning",
            ],
            shortTitle: "Lightning",
            systemImageName: "cloud.bolt"
        )
    }
}
