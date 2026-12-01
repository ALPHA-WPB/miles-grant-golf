import Foundation

/// Which APNs server a device token belongs to. Debug builds from Xcode get sandbox tokens; TestFlight and
/// App Store builds get production tokens. The Worker sends to the matching server (see docs/apns.md).
public enum PushEnvironment: String, Codable, Sendable {
    case sandbox, production

    public static var current: PushEnvironment {
        #if DEBUG
        .sandbox
        #else
        .production
        #endif
    }
}

public enum PushToken {
    /// APNs device token bytes → the lowercase hex string the Worker stores.
    public static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}

extension LightningWatcher.Event {
    /// Same keys the Worker puts in a push's `mgg.event`: "started", "closer-1" (under 10 mi),
    /// "closer-2" (under 5 mi), "allClear". Used to show each moment once when both the app's own check and
    /// a server push notice it.
    public var key: String {
        switch self {
        case .started: "started"
        case .closer(let a): "closer-\(LightningWatcher.bands.filter { a.miles < $0 }.count)"
        case .allClear: "allClear"
        }
    }
}

/// Remembers which lightning moments were already shown (from either source) so the other source's
/// copy of the same moment, arriving a little earlier or later, is not shown again.
public struct LightningDedupe: Sendable {
    public static let window: TimeInterval = 15 * 60
    private var shown: [String: Date] = [:]

    public init() {}

    /// True the first time a key is seen in the window (and records it); false for a repeat.
    public mutating func shouldShow(_ key: String, at now: Date = .now) -> Bool {
        shown = shown.filter { now.timeIntervalSince($0.value) < Self.window }
        if shown[key] != nil { return false }
        shown[key] = now
        return true
    }

    /// The lightning event key in a push payload (`{"mgg": {"type": "lightning", "event": "..."}}`), if any.
    public static func key(fromPush userInfo: [AnyHashable: Any]) -> String? {
        guard let mgg = userInfo["mgg"] as? [String: Any], mgg["type"] as? String == "lightning" else { return nil }
        return mgg["event"] as? String
    }
}
