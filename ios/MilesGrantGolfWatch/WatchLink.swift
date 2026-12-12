import Foundation
import WatchConnectivity
import MGGKit

/// WatchConnectivity on the Watch. Sends the whole synced state (MGGKit `WatchSync`) on every change:
/// `updateApplicationContext` (latest state), `transferUserInfo` (queued: scores and shots survive the phone being
/// away), and `sendMessage` when the phone is reachable. Also still reads the phone's older `SyncState` context
/// (token, tee, server round) so an iPhone app from before this build keeps working with it.
final class WatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onSync: (@MainActor (WatchSync) -> Void)?
    var onLegacy: (@MainActor (SyncState) -> Void)?
    var onReachable: (@MainActor (Bool) -> Void)?

    var isReachable: Bool { WCSession.isSupported() && WCSession.default.isReachable }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// `queued`: also queue it with transferUserInfo (scores, shots, round start/end).
    func send(_ m: WatchSync, queued: Bool) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        let dict = m.dictionary()
        guard !dict.isEmpty else { return }
        try? s.updateApplicationContext(dict)
        if queued {
            // Only the newest full state needs to arrive.
            for t in s.outstandingUserInfoTransfers where t.userInfo[WatchSync.key] != nil { t.cancel() }
            s.transferUserInfo(dict)
        }
        if s.isReachable { s.sendMessage(dict, replyHandler: nil, errorHandler: nil) }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        deliver(session.receivedApplicationContext)
        let r = session.isReachable
        Task { @MainActor in self.onReachable?(r) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        let r = session.isReachable
        Task { @MainActor in self.onReachable?(r) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { deliver(context) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { deliver(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { deliver(message) }

    private func deliver(_ dict: [String: Any]) {
        if let m = WatchSync(dictionary: dict) {
            Task { @MainActor in self.onSync?(m) }
        }
        if let s = SyncState(dictionary: dict) {
            Task { @MainActor in self.onLegacy?(s) }
        }
    }
}
