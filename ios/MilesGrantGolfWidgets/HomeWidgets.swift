import SwiftUI
import WidgetKit
import MGGKit

// Home Screen, StandBy and Lock Screen widgets. Faces are `ConditionsWidgetView` / `RoundWidgetView` in MGGKit;
// wording and refresh rules are `ConditionsDisplay`, `RoundWidgetContent` and `WidgetRefresh` (tested there).

private let families: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]

/// Short timeouts: WidgetKit gives a timeline request only a few seconds of network.
private let widgetSession: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 10
    c.timeoutIntervalForResource = 15
    return URLSession(configuration: c)
}()

/// Wraps a face with the Home Screen background (none on the Lock Screen) and the tap link.
private struct WidgetChrome<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    let link: DeepLink
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .widgetURL(link.url)
            .containerBackground(for: .widget) {
                switch family {
                case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: WidgetPalette.background
                default: Color.clear
                }
            }
    }
}

// MARK: - Course conditions

struct ConditionsEntry: TimelineEntry {
    let date: Date
    let conditions: WidgetConditions
    let round: WidgetRound?
    var display: ConditionsDisplay { ConditionsDisplay(conditions: conditions, round: round, now: date) }
}

struct ConditionsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ConditionsEntry {
        ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ConditionsEntry) -> Void) {
        let store = WidgetStore()
        if context.isPreview || store.conditions == nil {
            completion(ConditionsEntry(date: .now, conditions: store.conditions ?? WidgetSamples.clear(), round: nil))
        } else {
            completion(ConditionsEntry(date: .now, conditions: store.conditions!, round: store.round))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConditionsEntry>) -> Void) {
        let done = UncheckedSendable(completion)
        Task {
            let timeline = await Self.timeline()
            done.value(timeline)
        }
    }

    /// Fetches wind (Open-Meteo) and lightning (the Worker) at the same time; falls back to the last good values.
    static func timeline(now: Date = .now) async -> Timeline<ConditionsEntry> {
        let store = WidgetStore()
        let cached = store.conditions
        async let windResult = try? Wind.fetch(session: widgetSession)
        async let strikesResult = try? APIClient(session: widgetSession).lightning()
        let (wind, strikes) = await (windResult, strikesResult)

        let lightningOK = strikes?.ok == true
        let alert: LightningRule.Alert? = lightningOK
            ? LightningRule.alert(from: strikes?.strikes ?? [], now: now)
            : cached?.lightning   // keep a known alert through a failed check (it expires by itself)
        let failed = wind == nil || !lightningOK
        let conditions: WidgetConditions
        if let wind {
            conditions = WidgetConditions(wind: wind, lightning: alert, lightningKnown: lightningOK || alert != nil, fetchedAt: now)
            store.conditions = conditions
        } else if var old = cached {
            if lightningOK { old.lightning = alert; old.lightningKnown = true }
            conditions = old
        } else {
            conditions = WidgetConditions(wind: Wind(mph: 0, fromDegrees: 0), lightning: alert,
                                          lightningKnown: lightningOK, fetchedAt: .distantPast)
        }

        let reload = WidgetRefresh.nextConditionsReload(now: now, lightning: alert, fetchFailed: failed)
        let round = store.round
        let entries = WidgetRefresh.conditionsEntryDates(now: now, lightning: alert, reloadAt: reload)
            .map { ConditionsEntry(date: $0, conditions: conditions, round: round) }
        return Timeline(entries: entries, policy: .after(reload))
    }
}

struct ConditionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.conditions, provider: ConditionsProvider()) { entry in
            ConditionsEntryView(entry: entry)
        }
        .configurationDisplayName("Course conditions")
        .description("Wind, temperature and lightning at Miles Grant.")
        .supportedFamilies(families)
    }
}

struct ConditionsEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ConditionsEntry

    var body: some View {
        WidgetChrome(link: .play(hole: entry.display.hole)) {
            ConditionsWidgetView(display: entry.display, family: family)
        }
    }
}

// MARK: - Your round

struct RoundEntry: TimelineEntry {
    let date: Date
    let content: RoundWidgetContent
    let signedIn: Bool
}

struct RoundProvider: TimelineProvider {
    func placeholder(in context: Context) -> RoundEntry {
        RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (RoundEntry) -> Void) {
        let entry = Self.entry(now: .now, spot: WidgetStore().spot)
        if context.isPreview, case .start = entry.content {
            completion(RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: WidgetSamples.spot()), signedIn: true))
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RoundEntry>) -> Void) {
        let done = UncheckedSendable(completion)
        Task {
            let timeline = await Self.timeline()
            done.value(timeline)
        }
    }

    static func entry(now: Date, spot: LeaderboardSpot?) -> RoundEntry {
        let store = WidgetStore()
        let signedIn = store.account != nil
        let content = RoundWidgetContent.choose(round: store.round, last: store.lastRound, spot: spot, signedIn: signedIn, now: now)
        return RoundEntry(date: now, content: content, signedIn: signedIn)
    }

    /// During a round the app's data is enough. Otherwise, when signed in, look yourself up on the public
    /// leaderboard (no token needed), keeping the last spot found if the fetch fails.
    static func timeline(now: Date = .now) async -> Timeline<RoundEntry> {
        let store = WidgetStore()
        var spot = store.spot
        let playing = store.round.map { !$0.isStale(at: now) } ?? false
        if !playing, let account = store.account {
            if let board = try? await APIClient(session: widgetSession).leaderboard() {
                spot = LeaderboardSpot.find(userId: account.userId, in: board, now: now)
                store.spot = spot
            }
        }
        var entries = [entry(now: now, spot: spot)]
        // The round stops counting as in progress once stale; show the recap from then on.
        if playing, let r = store.round {
            let staleAt = r.updated.addingTimeInterval(WidgetRound.staleAfter + 1)
            entries.append(entry(now: staleAt, spot: spot))
        }
        return Timeline(entries: entries, policy: .after(WidgetRefresh.nextRoundReload(now: now, playing: playing)))
    }
}

struct RoundWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.round, provider: RoundProvider()) { entry in
            RoundEntryView(entry: entry)
        }
        .configurationDisplayName("Your round")
        .description("Hole and score during a round; your last round and leaderboard spot otherwise.")
        .supportedFamilies(families)
    }
}

struct RoundEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RoundEntry

    var body: some View {
        WidgetChrome(link: entry.content.link) {
            RoundWidgetView(content: entry.content, family: family, signedIn: entry.signedIn, now: entry.date)
        }
    }
}

/// WidgetKit's completion handlers aren't marked Sendable; they are safe to call from any thread.
private struct UncheckedSendable<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

// MARK: - Previews (one per family and state)

#Preview("Conditions small", as: .systemSmall) { ConditionsWidget() } timeline: {
    ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: nil)
    ConditionsEntry(date: .now, conditions: WidgetSamples.lightning(), round: WidgetSamples.round())
}
#Preview("Conditions medium", as: .systemMedium) { ConditionsWidget() } timeline: {
    ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: nil)
    ConditionsEntry(date: .now, conditions: WidgetSamples.lightning(), round: WidgetSamples.round())
}
#Preview("Conditions circular", as: .accessoryCircular) { ConditionsWidget() } timeline: {
    ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: nil)
    ConditionsEntry(date: .now, conditions: WidgetSamples.lightning(), round: nil)
}
#Preview("Conditions rectangular", as: .accessoryRectangular) { ConditionsWidget() } timeline: {
    ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: WidgetSamples.round())
    ConditionsEntry(date: .now, conditions: WidgetSamples.lightning(), round: nil)
}
#Preview("Conditions inline", as: .accessoryInline) { ConditionsWidget() } timeline: {
    ConditionsEntry(date: .now, conditions: WidgetSamples.clear(), round: nil)
    ConditionsEntry(date: .now, conditions: WidgetSamples.lightning(), round: nil)
}

#Preview("Round small", as: .systemSmall) { RoundWidget() } timeline: {
    RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: WidgetSamples.spot()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: nil, spot: WidgetSamples.spot()), signedIn: true)
    RoundEntry(date: .now, content: .start(signedIn: false), signedIn: false)
}
#Preview("Round medium", as: .systemMedium) { RoundWidget() } timeline: {
    RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: WidgetSamples.spot()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: nil), signedIn: false)
    RoundEntry(date: .now, content: .start(signedIn: false), signedIn: false)
}
#Preview("Round circular", as: .accessoryCircular) { RoundWidget() } timeline: {
    RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: WidgetSamples.spot()), signedIn: true)
    RoundEntry(date: .now, content: .start(signedIn: false), signedIn: false)
}
#Preview("Round rectangular", as: .accessoryRectangular) { RoundWidget() } timeline: {
    RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: WidgetSamples.spot()), signedIn: true)
    RoundEntry(date: .now, content: .start(signedIn: false), signedIn: false)
}
#Preview("Round inline", as: .accessoryInline) { RoundWidget() } timeline: {
    RoundEntry(date: .now, content: .playing(WidgetSamples.round()), signedIn: true)
    RoundEntry(date: .now, content: .recap(last: WidgetSamples.last(), spot: nil), signedIn: true)
}
