import Foundation
import UserNotifications

/// Posts a local notification for each `LightningWatcher` event, including while the app is open.
/// Used by both the iPhone and the Watch app.
@MainActor
public final class LightningNotifier: NSObject, UNUserNotificationCenterDelegate {
    private var watcher = LightningWatcher()

    public override init() { super.init() }

    /// Call at launch. Lets alerts show while the app is open; never shows a permission prompt.
    public func attach() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Ask for permission to alert. Call when a round starts, so the golfer sees the prompt at a
    /// moment it makes sense (the system shows it the first time only; later calls do nothing).
    public func requestPermission() async {
        attach()
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Feed every lightning check here. Returns the event (if any) so the caller can also buzz.
    @discardableResult
    public func update(_ alert: LightningRule.Alert?) -> LightningWatcher.Event? {
        guard let event = watcher.update(alert) else { return nil }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.body
        content.sound = .default
        if case .allClear = event {} else { content.interruptionLevel = .timeSensitive }
        // Same id, so a newer lightning message replaces the older one.
        let request = UNNotificationRequest(identifier: "lightning", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        return event
    }

    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
