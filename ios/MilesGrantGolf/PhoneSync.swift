import Foundation
import WatchConnectivity
import MGGKit

/// Keeps the Watch app in step with the phone (sign-in token, tee, hole, round) and receives scores
/// and shots entered on the Watch.
final class PhoneSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onWatchScore: (@MainActor (WatchScore) -> Void)?
    /// A hole's shots tracked on the Watch (swings and marks).
    var onWatchShots: (@MainActor (WatchShots) -> Void)?
    private var pending: SyncState?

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
        try? s.updateApplicationContext(state.dictionary())
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        if let p = pending { pending = nil; send(p) }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }

    private func receive(_ dict: [String: Any]) {
        if let score = WatchScore(dictionary: dict) {
            Task { @MainActor in self.onWatchScore?(score) }
        } else if let shots = WatchShots(dictionary: dict) {
            Task { @MainActor in self.onWatchShots?(shots) }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}
