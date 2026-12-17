import Foundation
import WatchConnectivity
import MGGKit

/// Keeps the Watch app in step with the phone (sign-in token, tee, hole, round) and receives scores
/// and shots entered on the Watch.
final class PhoneSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onWatchScore: (@MainActor (WatchScore) -> Void)?
    /// A hole's shots tracked on the Watch (swings and marks).
    var onWatchShots: (@MainActor (WatchShots) -> Void)?
    /// The Watch's whole synced state (rounds, holes, cards, shots, settings): see WatchBridge.
    var onWatchSync: (@MainActor (WatchSync) -> Void)?
    /// The phone's latest location, for the Watch's "Tap before swing" when the Watch's own GPS is poor.
    var currentLocation: (@MainActor () -> SpotSample?)?
    private var pending: SyncState?
    private var pendingV2: (WatchSync, Bool)?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ state: SyncState) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { pending = state; return }
        guard s.isPaired, s.isWatchAppInstalled else { return }
        lastLegacy = state.dictionary()
        try? s.updateApplicationContext(context())
    }

    /// The Watch sync state (MGGKit WatchSync), alongside the older SyncState in the same application context.
    /// `queued`: also queue it (transferUserInfo) so it arrives even if the Watch is away; sent as a message too when
    /// the Watch is reachable.
    func send(_ m: WatchSync, queued: Bool) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { pendingV2 = (m, queued); return }
        guard s.isPaired, s.isWatchAppInstalled else { return }
        lastV2 = m.dictionary()
        try? s.updateApplicationContext(context())
        if queued {
            for t in s.outstandingUserInfoTransfers where t.userInfo[WatchSync.key] != nil { t.cancel() }
            s.transferUserInfo(lastV2)
        }
        if s.isReachable { s.sendMessage(lastV2, replyHandler: nil, errorHandler: nil) }
    }

    private var lastLegacy: [String: Any] = [:]
    private var lastV2: [String: Any] = [:]
    private func context() -> [String: Any] { lastLegacy.merging(lastV2) { _, new in new } }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if let p = pending { pending = nil; send(p) }
        if let p = pendingV2 { pendingV2 = nil; send(p.0, queued: p.1) }
        if let m = WatchSync(dictionary: session.receivedApplicationContext) {
            Task { @MainActor in self.onWatchSync?(m) }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { receive(context) }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }

    /// Messages that want an answer: the Watch asking where the phone is (PhoneLocationMessage).
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        guard PhoneLocationMessage.isRequest(message) else { receive(message); replyHandler([:]); return }
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in reply(PhoneLocationMessage.reply(self.currentLocation?())) }
    }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }

    private func receive(_ dict: [String: Any]) {
        if let m = WatchSync(dictionary: dict) {
            Task { @MainActor in self.onWatchSync?(m) }
            return
        }
        if let score = WatchScore(dictionary: dict) {
            Task { @MainActor in self.onWatchScore?(score) }
        } else if let shots = WatchShots(dictionary: dict) {
            Task { @MainActor in self.onWatchShots?(shots) }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
