import ActivityKit
import Foundation
import os
import MGGKit

/// Starts, updates and ends the round's Lock Screen Live Activity (drawn by the MilesGrantGolfWidgets
/// extension). Updates are throttled by `RoundActivityAttributes.shouldUpdate`.
@MainActor
final class LiveActivityController {
    private let log = Logger(subsystem: "golf.milesgrant.app", category: "LiveActivity")
    private var activity: Activity<RoundActivityAttributes>?
    private var lastState: RoundActivityAttributes.ContentState?
    private var lastSent: Date?
    /// The golfer swiped it away (or the system ended it) this round.
    private var dismissed = false
    /// Owner, 2026-12-14 (15 min), 2026-12-20 (10 min): the Lock Screen card, and background GPS with its blue
    /// indicator by the clock, go 10 minutes after the app was last used, closed or a shot was marked, and come
    /// back when the app is used again.
    static let idleLimit: TimeInterval = 10 * 60
    private(set) var lastUsed = Date.now
    private var appActive = true
    /// Ended for 10 minutes without use (not swiped away): it may come back when the app is opened.
    private var endedIdle = false

    /// No app use and no shot for `idleLimit` while the app is in the background.
    var isIdle: Bool { !appActive && Date.now.timeIntervalSince(lastUsed) >= Self.idleLimit }

    /// A round action (a shot marked, also from the Lock Screen) counts as use: the 10 minutes start again.
    func noteUse() {
        lastUsed = .now
        endedIdle = false
    }

    /// The app came to the front (true) or went to the background or closed (false).
    func setAppActive(_ active: Bool) {
        appActive = active
        lastUsed = .now
        if active { endedIdle = false; return }
        // Closing the app restarts the 10 minutes on the card itself.
        if let activity, let state = lastState {
            let content = ActivityContent(state: state, staleDate: lastUsed.addingTimeInterval(Self.idleLimit))
            let id = activity.id
            Task.detached { await Self.running(id)?.update(content) }
        }
    }

    /// Shows `state` (starting the activity if needed). Cheap to call often; small changes are skipped.
    /// If the golfer swipes the activity away, it stays away until the next round.
    func show(_ state: RoundActivityAttributes.ContentState, label: String) {
        if appActive { lastUsed = .now }
        // 10 minutes without the app (background GPS keeps calling in): take the card off the Lock Screen.
        if !appActive, Date.now.timeIntervalSince(lastUsed) >= Self.idleLimit {
            if !endedIdle { endIdle() }
            return
        }
        if endedIdle { return }
        if activity == nil && !dismissed { adoptRunning() }
        guard let activity else {
            if !dismissed { start(state, label: label) }
            return
        }
        switch activity.activityState {
        case .active, .stale: break
        case .dismissed, .ended:
            dismissed = true
            self.activity = nil
            return
        default: return
        }
        let now = Date.now
        guard RoundActivityAttributes.shouldUpdate(state, over: lastState, lastSent: lastSent, now: now) else { return }
        lastState = state
        lastSent = now
        // The system marks it stale (and may take it away) if the app is suspended past the limit.
        let content = ActivityContent(state: state, staleDate: lastUsed.addingTimeInterval(Self.idleLimit))
        let id = activity.id
        Task.detached { await Self.running(id)?.update(content) }
    }

    /// Ends the activity. With a final state (round finished) the last hole and score stay up for a while;
    /// without one (a new round is starting) it goes right away.
    func end(final state: RoundActivityAttributes.ContentState?) {
        let running = Activity<RoundActivityAttributes>.activities
        activity = nil
        lastState = nil
        lastSent = nil
        dismissed = false
        guard !running.isEmpty else { return }
        let content = state.map { ActivityContent(state: $0, staleDate: nil) }
        // Gone as soon as the round ends (owner, 2026-12-14).
        let policy: ActivityUIDismissalPolicy = .immediate
        for id in running.map(\.id) {
            Task.detached { await Self.running(id)?.end(content, dismissalPolicy: policy) }
        }
        log.info("Live Activity ended")
    }

    private func endIdle() {
        endedIdle = true
        let running = Activity<RoundActivityAttributes>.activities
        activity = nil
        lastState = nil
        lastSent = nil
        for id in running.map(\.id) {
            Task.detached { await Self.running(id)?.end(nil, dismissalPolicy: .immediate) }
        }
        log.info("Live Activity ended after 10 minutes without the app")
    }

    /// Looks the activity up again off the main actor (`Activity` isn't Sendable, so it isn't passed across).
    nonisolated private static func running(_ id: String) -> Activity<RoundActivityAttributes>? {
        Activity<RoundActivityAttributes>.activities.first { $0.id == id }
    }

    private func start(_ state: RoundActivityAttributes.ContentState, label: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.info("Live Activities are turned off for this app")
            return
        }
        do {
            let now = Date.now
            let content = ActivityContent(state: state, staleDate: lastUsed.addingTimeInterval(Self.idleLimit))
            activity = try Activity.request(attributes: RoundActivityAttributes(roundLabel: label), content: content, pushType: nil)
            lastState = state
            lastSent = now
            log.info("Live Activity started: \(self.activity?.id ?? "?", privacy: .public) hole \(state.hole) \(state.middle) yds")
        } catch {
            log.error("Live Activity request failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// After a relaunch mid-round, pick up the activity that's still on the Lock Screen instead of adding another.
    private func adoptRunning() {
        let running = Activity<RoundActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        guard let first = running.first else { return }
        activity = first
        lastState = nil
        lastSent = nil
        for id in running.dropFirst().map(\.id) {
            Task.detached { await Self.running(id)?.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
