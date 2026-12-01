import Foundation
import UserNotifications

/// Posts a local notification for each `LightningWatcher` event, including while the app is open.
/// Used by both the iPhone and the Watch app.
///
/// On the iPhone the Worker can also push the same moments (docs/apns.md). Once the phone is registered for
/// those (`serverPushActive`), local notifications are only posted while the app is in the foreground, and
/// a moment already shown by one source is not shown again by the other (`LightningDedupe`).
@MainActor
public final class LightningNotifier: NSObject, UNUserNotificationCenterDelegate {
    private var watcher = LightningWatcher()
    private var dedupe = LightningDedupe()

    /// The Worker accepted this device's push token, so it will push lightning alerts itself.
    public var serverPushActive = false
    /// The app is on screen (set from the scene phase). Defaults to true for the Watch, which doesn't set it.
    public var appIsActive = true

    public override init() { super.init() }

    /// Call at launch. Lets alerts show while the app is open; never shows a permission prompt.
    public func attach() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Ask for permission to alert. Call when a round starts, so the golfer sees the prompt at a
    /// moment it makes sense (the system shows it the first time only; later calls do nothing).
    /// Returns whether alerts are allowed.
    @discardableResult
    public func requestPermission() async -> Bool {
        attach()
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Whether the golfer has allowed alerts (never shows a prompt).
    public static func isAuthorized() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus != .denied && s.authorizationStatus != .notDetermined
    }

    /// Feed every lightning check here. Returns the event (if any) so the caller can also buzz.
    @discardableResult
    public func update(_ alert: LightningRule.Alert?) -> LightningWatcher.Event? {
        guard let event = watcher.update(alert) else { return nil }
        if Self.shouldPostLocal(serverPushActive: serverPushActive, appIsActive: appIsActive),
           dedupe.shouldShow(event.key) {
            Task { await post(event) }
        }
        return event
    }

    private func post(_ event: LightningWatcher.Event) async {
        // A push for the same moment may have arrived while the app was closed (the app never saw it).
        let since = Date.now.addingTimeInterval(-LightningDedupe.window)
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        if delivered.contains(where: { $0.date > since && LightningDedupe.key(fromPush: $0.request.content.userInfo) == event.key }) {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.body
        content.sound = .default
        content.threadIdentifier = "lightning"
        if case .allClear = event {} else { content.interruptionLevel = .timeSensitive }
        // Same id as the server push's apns-collapse-id, so a newer lightning message replaces the older one.
        let request = UNNotificationRequest(identifier: "lightning", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// With server push on, the server covers the background; the app adds its own (often quicker) alert
    /// only while it's open. Without server push, the app alerts whenever its check runs.
    public nonisolated static func shouldPostLocal(serverPushActive: Bool, appIsActive: Bool) -> Bool {
        !serverPushActive || appIsActive
    }

    /// A lightning push arrived while the app was open: show it unless the app already showed that moment.
    private func shouldPresentPush(key: String) -> Bool { dedupe.shouldShow(key) }

    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let isRemote = notification.request.trigger is UNPushNotificationTrigger
        guard isRemote, let key = LightningDedupe.key(fromPush: notification.request.content.userInfo) else {
            return [.banner, .sound, .list]
        }
        return await shouldPresentPush(key: key) ? [.banner, .sound, .list] : []
    }
}
