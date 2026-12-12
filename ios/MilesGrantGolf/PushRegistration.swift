import UIKit
import MGGKit

/// Receives the APNs device token from UIKit. The token can arrive before the app model is ready, so the
/// latest one is kept until someone listens.
@MainActor
final class PushCenter {
    static let shared = PushCenter()
    private(set) var token: String?
    var onToken: ((String) -> Void)? { didSet { if let token { onToken?(token) } } }

    func received(_ data: Data) {
        let hex = PushToken.hex(data)
        token = hex
        onToken?(hex)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        MainActor.assumeIsolated { PushCenter.shared.received(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // No push (e.g. no network, or a build without the push entitlement): the app's own lightning
        // check still alerts while it runs.
        print("Push registration failed: \(error.localizedDescription)")
    }
}

extension AppModel {
    /// The APNs server this build's tokens belong to: sandbox for Xcode debug builds, production for
    /// TestFlight and the App Store.
    static var pushEnvironment: PushEnvironment {
        #if DEBUG
        .sandbox
        #else
        .production
        #endif
    }

    /// Asks iOS for a push token if the golfer already allowed alerts (never prompts). Called at launch
    /// and after the permission prompt when a round starts.
    func registerForPushIfAllowed() async {
        PushCenter.shared.onToken = { [weak self] token in
            Task { await self?.sendPushToken(token) }
        }
        guard await LightningNotifier.isAuthorized() else { return }
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Tells the Worker where to push lightning alerts. Re-sent after sign-in or sign-out so the server links
    /// the device to the right account (or none). Until the server says OK, the app's own alerts cover it.
    func sendPushToken(_ token: String? = PushCenter.shared.token) async {
        guard let token else { return }
        // A failed re-send (offline) leaves the earlier answer alone: the server still has the token.
        if (try? await api.registerPush(token: token, environment: Self.pushEnvironment, playing: pushPlaying,
                                        appVersion: Self.appVersion, osVersion: Self.osVersion)) != nil {
            lightningNotifier.serverPushActive = true
        }
    }
}
