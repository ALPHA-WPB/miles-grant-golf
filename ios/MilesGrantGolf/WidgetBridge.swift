import Foundation
import WidgetKit
import MGGKit

/// Hands the round in progress, the last round and the account id to the Home / Lock Screen widgets through the
/// App Group, and asks WidgetKit to redraw only when what they show changed (reloads are rationed).
/// No session token is shared: the widgets only fetch public data (wind, lightning, leaderboard).
@MainActor
final class WidgetBridge {
    private let store = WidgetStore()

    /// - Parameter account: who is signed in; `nil` with `keepAccount` while signed in but the profile hasn't
    ///   loaded yet (launch, offline), so the widget doesn't flash to signed-out.
    func publish(round: WidgetRound?, last: WidgetLastRound?, account: WidgetAccount?, keepAccount: Bool) {
        let oldRound = store.round
        var reloadRound = WidgetRefresh.shouldReloadRound(new: round, old: oldRound)
        if round != oldRound { store.round = round }
        if store.lastRound != last { store.lastRound = last; reloadRound = true }
        if !(keepAccount && account == nil), store.account != account {
            store.account = account
            store.spot = nil
            reloadRound = true
        }
        if reloadRound { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.round) }
        // Wind words on the conditions widget follow the hole you're on.
        if round?.hole != oldRound?.hole { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.conditions) }
    }

    /// After the app's own wind / lightning checks: cache them for the widget, and redraw it right away when
    /// lightning starts, ends or moves (the widget refreshes wind on its own every 15 minutes).
    func publish(wind: Wind?, lightning: LightningRule.Alert?) {
        let old = store.conditions
        if let wind {
            store.conditions = WidgetConditions(wind: wind, lightning: lightning, fetchedAt: .now)
        } else if var cached = old {
            cached.lightning = lightning
            cached.lightningKnown = true
            store.conditions = cached
        }
        if WidgetRefresh.shouldReloadConditions(new: lightning, old: old?.lightning) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.conditions)
        }
    }
}
