import Testing
import Foundation
@testable import MGGKit

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func alert(minutesAgo: Double, miles: Double = 8, bearing: Double = 225) -> LightningRule.Alert {
    LightningRule.Alert(lastStrike: t0.addingTimeInterval(-minutesAgo * 60), miles: miles, bearing: bearing, count: 3)
}

private func round(hole: Int = 7, strokes: Int = 27, toPar: Int? = 3, scored: Int = 6, updated: Date = t0) -> WidgetRound {
    WidgetRound(hole: hole, par: 4, label: "All 18", strokes: strokes, toPar: toPar, holesScored: scored, holeBearing: 0,
                updated: updated)
}

// MARK: Deep links

@Test func deepLinksRoundTrip() {
    let all: [DeepLink] = [.play(hole: nil), .play(hole: 7), .scorecard, .leaderboard, .me, .lastRound]
    for link in all { #expect(DeepLink(url: link.url) == link) }
    #expect(DeepLink.play(hole: 7).url.absoluteString == "milesgrant://play?hole=7")
    #expect(DeepLink.lastRound.url.absoluteString == "milesgrant://round/last")
    #expect(DeepLink(url: URL(string: "milesgrant://auth?token=abc")!) == nil)
    #expect(DeepLink(url: URL(string: "https://www.milesgrant.golf/play")!) == nil)
    #expect(DeepLink(url: URL(string: "milesgrant://play?hole=40")!) == .play(hole: nil))
    #expect(DeepLink.scorecard.tab == 1 && DeepLink.lastRound.tab == 1 && DeepLink.leaderboard.tab == 2)
    #expect(DeepLink.play(hole: 3).tab == 0 && DeepLink.me.tab == 3)
}

// MARK: Round

@Test func roundTextAndStaleness() {
    #expect(round().toParText == "+3")
    #expect(round(toPar: 0).toParText == "E")
    #expect(round(strokes: 0, toPar: 0, scored: 0).toParText == "–")
    #expect(round(scored: 0).thruText == "No score yet")
    #expect(round().thruText == "thru 6")
    #expect(!round().isStale(at: t0.addingTimeInterval(3600)))
    #expect(round().isStale(at: t0.addingTimeInterval(9 * 3600)))
}

@Test func roundReloadOnlyWhenContentChanges() {
    let a = round()
    #expect(!WidgetRefresh.shouldReloadRound(new: a, old: round(updated: t0.addingTimeInterval(60))))
    #expect(WidgetRefresh.shouldReloadRound(new: round(hole: 8), old: a))
    #expect(WidgetRefresh.shouldReloadRound(new: round(strokes: 31, toPar: 4, scored: 7), old: a))
    #expect(WidgetRefresh.shouldReloadRound(new: nil, old: a))
    #expect(WidgetRefresh.shouldReloadRound(new: a, old: nil))
    #expect(!WidgetRefresh.shouldReloadRound(new: nil, old: nil))
}

@Test func lastRoundFromFinishedRound() {
    let course = Course.bundled()
    var strokes: [Int: Int] = [:]
    for h in course.holes { strokes[h.number] = h.par + 1 }
    let done = FinishedRound(finishedAt: t0, type: .all18, tee: .mens, strokes: strokes, putts: [:], handicapIndex: nil)
    let last = WidgetLastRound(done, course: course)!
    #expect(last.holesPlayed == 18)
    #expect(last.gross == course.totalPar + 18)
    #expect(last.toParText == "+18")
    #expect(last.label == "All 18")
    #expect(last.scoreText == "\(course.totalPar + 18) (+18)")
    let empty = FinishedRound(type: .all18, tee: .mens, strokes: [:], putts: [:], handicapIndex: nil)
    #expect(WidgetLastRound(empty, course: course) == nil)
}

// MARK: Leaderboard

@Test func leaderboardSpotFindsYouAndSharesTies() {
    func e(_ id: String, _ avg: Double) -> LeaderboardEntry {
        LeaderboardEntry(user_id: id, full_name: id, rounds_played: 2, total_strokes: Int(avg * 2), avg_score: avg)
    }
    let board = Leaderboard(eighteen: [e("a", 80), e("b", 84.5), e("me", 84.5), e("c", 90)], nine: [e("z", 40)])
    let spot = LeaderboardSpot.find(userId: "me", in: board, now: t0)!
    #expect(spot.rank == 2 && spot.of == 4 && spot.board == .eighteen)
    #expect(spot.rankText == "#2 of 4")
    #expect(spot.averageText == "Avg 84.5")
    let nineOnly = LeaderboardSpot.find(userId: "z", in: board, now: t0)!
    #expect(nineOnly.board == .nine && nineOnly.rank == 1 && nineOnly.boardText == "9 holes")
    #expect(LeaderboardSpot.find(userId: "nobody", in: board) == nil)
}

// MARK: Round widget content

@Test func roundWidgetContentChoice() {
    let last = WidgetLastRound(finishedAt: t0.addingTimeInterval(-2 * 86400), label: "All 18", gross: 84, toPar: 12, holesPlayed: 18)
    let spot = LeaderboardSpot(board: .eighteen, rank: 3, of: 12, average: 86.4, rounds: 4, fetchedAt: t0)

    let playing = RoundWidgetContent.choose(round: round(), last: last, spot: spot, signedIn: true, now: t0)
    #expect(playing == .playing(round()))
    #expect(playing.link == .scorecard)

    // A stale round is ignored.
    let stale = RoundWidgetContent.choose(round: round(updated: t0.addingTimeInterval(-86400)), last: last, spot: spot,
                                          signedIn: true, now: t0)
    #expect(stale == .recap(last: last, spot: spot))
    #expect(stale.link == .lastRound)
    #expect(!stale.smallShowsSpot(now: t0))
    #expect(stale.smallShowsSpot(now: t0.addingTimeInterval(10 * 86400)))

    // Signed out: no leaderboard spot even if one was cached.
    #expect(RoundWidgetContent.choose(round: nil, last: nil, spot: spot, signedIn: false, now: t0) == .start(signedIn: false))
    let spotOnly = RoundWidgetContent.choose(round: nil, last: nil, spot: spot, signedIn: true, now: t0)
    #expect(spotOnly.link == .leaderboard && spotOnly.smallShowsSpot(now: t0))
    #expect(RoundWidgetContent.choose(round: nil, last: nil, spot: nil, signedIn: true, now: t0).link == .play(hole: nil))
}

// MARK: Conditions

@Test func conditionsWordsCompassAndRelative() {
    let c = WidgetConditions(wind: Wind(mph: 12.4, fromDegrees: 45, temperatureF: 83.6), lightning: nil, fetchedAt: t0)
    let d = ConditionsDisplay(conditions: c, round: nil, now: t0)
    #expect(d.windSpeedText == "12 mph")
    #expect(d.windWords == "From the NE")
    #expect(d.temperatureText == "84°")
    #expect(d.arrowDegrees == 225)        // from the NE blows toward the SW
    #expect(d.lightningTitle == "No lightning")
    #expect(d.lightningShort == "Clear")
    #expect(d.inlineText == "12 mph NE · 84°")
    #expect(!d.isOld)
    #expect(ConditionsDisplay(conditions: c, round: nil, now: t0.addingTimeInterval(3600)).isOld)

    // During a round, words and arrow are relative to the hole (hole plays due north; NE wind is into you, right to left).
    let r = ConditionsDisplay(conditions: c, round: round(), now: t0)
    #expect(r.hole == 7)
    #expect(r.windWords == "Into you, right to left")
    #expect(r.arrowDegrees == 225)
    // A stale round is ignored.
    #expect(ConditionsDisplay(conditions: c, round: round(updated: t0.addingTimeInterval(-86400)), now: t0).hole == nil)

    let calm = WidgetConditions(wind: Wind(mph: 0.5, fromDegrees: 45), lightning: nil, fetchedAt: t0)
    let cd = ConditionsDisplay(conditions: calm, round: nil, now: t0)
    #expect(cd.windWords == "Calm" && cd.temperatureText == nil && cd.inlineText == "Calm")

    let unknown = WidgetConditions(wind: Wind(mph: 5, fromDegrees: 0), lightning: nil, lightningKnown: false, fetchedAt: t0)
    #expect(ConditionsDisplay(conditions: unknown, round: nil, now: t0).lightningTitle == "Lightning: no data")
}

@Test func conditionsLightningExpiresAtAllClear() {
    let a = alert(minutesAgo: 10, miles: 7.6, bearing: 225)
    let c = WidgetConditions(wind: Wind(mph: 8, fromDegrees: 90, temperatureF: 80), lightning: a, fetchedAt: t0)
    let d = ConditionsDisplay(conditions: c, round: nil, now: t0)
    #expect(d.lightningTitle == "Lightning 8 mi SW")
    #expect(d.lightningShort == "8 mi SW")
    #expect(d.inlineText == "Lightning 8 mi SW")
    #expect(d.accessibilityText.contains("Take shelter"))
    // 20 minutes later the 30 minutes are up: the widget says clear without waiting for a fetch.
    let later = ConditionsDisplay(conditions: c, round: nil, now: t0.addingTimeInterval(20 * 60))
    #expect(later.activeLightning == nil && later.lightningTitle == "No lightning")
}

@Test func conditionsSurviveTheAppGroupRoundTrip() throws {
    let defaults = try #require(UserDefaults(suiteName: "WidgetDataTests-\(UUID().uuidString)"))
    let store = WidgetStore(defaults: defaults)
    #expect(store.conditions == nil && store.round == nil)
    let c = WidgetConditions(wind: Wind(mph: 8, fromDegrees: 90, temperatureF: 80), lightning: alert(minutesAgo: 3), fetchedAt: t0)
    store.conditions = c
    store.round = round()
    store.account = WidgetAccount(userId: "u1", name: "Richard")
    #expect(store.conditions == c)
    #expect(store.round == round())
    #expect(store.account?.userId == "u1")
    store.round = nil
    #expect(store.round == nil)
    #expect(WidgetStore(defaults: nil).round == nil)   // no App Group: nothing, no crash
}

// MARK: Refresh

@Test func conditionsRefreshEvery15MinutesSoonerWithLightning() {
    #expect(WidgetRefresh.nextConditionsReload(now: t0, lightning: nil, fetchFailed: false) == t0.addingTimeInterval(15 * 60))
    #expect(WidgetRefresh.nextConditionsReload(now: t0, lightning: nil, fetchFailed: true) == t0.addingTimeInterval(5 * 60))
    // Lightning 10 minutes ago: check again in 5 minutes.
    let recent = alert(minutesAgo: 10)
    #expect(WidgetRefresh.nextConditionsReload(now: t0, lightning: recent, fetchFailed: false) == t0.addingTimeInterval(5 * 60))
    // Lightning 28 minutes ago: all clear in 2 minutes, so reload a minute after that.
    let old = alert(minutesAgo: 28)
    let reload = WidgetRefresh.nextConditionsReload(now: t0, lightning: old, fetchFailed: false)
    #expect(reload == old.allClearAt.addingTimeInterval(60))
    #expect(WidgetRefresh.conditionsEntryDates(now: t0, lightning: old, reloadAt: reload) == [t0, old.allClearAt])
    #expect(WidgetRefresh.conditionsEntryDates(now: t0, lightning: recent, reloadAt: t0.addingTimeInterval(300)) == [t0])
    #expect(WidgetRefresh.conditionsEntryDates(now: t0, lightning: nil, reloadAt: t0.addingTimeInterval(900)) == [t0])
    // Expired alert: back to the normal interval.
    #expect(WidgetRefresh.nextConditionsReload(now: t0, lightning: alert(minutesAgo: 40), fetchFailed: false)
            == t0.addingTimeInterval(15 * 60))

    #expect(WidgetRefresh.nextRoundReload(now: t0, playing: true) == t0.addingTimeInterval(15 * 60))
    #expect(WidgetRefresh.nextRoundReload(now: t0, playing: false) == t0.addingTimeInterval(3600))
}

@Test func appReloadsConditionsOnlyWhenLightningChanges() {
    let a = alert(minutesAgo: 2, miles: 8.2, bearing: 225)
    #expect(!WidgetRefresh.shouldReloadConditions(new: nil, old: nil))
    #expect(WidgetRefresh.shouldReloadConditions(new: a, old: nil))
    #expect(WidgetRefresh.shouldReloadConditions(new: nil, old: a))
    #expect(!WidgetRefresh.shouldReloadConditions(new: alert(minutesAgo: 1, miles: 7.9, bearing: 230), old: a))
    #expect(WidgetRefresh.shouldReloadConditions(new: alert(minutesAgo: 1, miles: 6, bearing: 225), old: a))
    #expect(WidgetRefresh.shouldReloadConditions(new: alert(minutesAgo: 1, miles: 8, bearing: 180), old: a))
}
