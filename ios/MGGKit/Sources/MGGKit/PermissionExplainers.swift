import Foundation

/// The plain-words screens the Watch shows right before each of Apple's permission prompts, the first time a round
/// starts. One screen per prompt, one button ("Continue") that always goes straight on to Apple's prompt: no skip, no
/// "Allow" or "Enable" wording (App Review rejects screens that let people dodge the system prompt or that word it like
/// that). The golfer says yes or no in Apple's own prompt. The same words are used in the usage-description strings,
/// the iPhone's Watch settings (Privacy) and docs/privacy-policy.md.
///
/// Which prompts the Watch app actually triggers on watchOS 11 (checked against the code):
/// - Location: `CLLocationManager.requestWhenInUseAuthorization` (yardages, maps, shot spots).
/// - Health: `HKHealthStore.requestAuthorization` for the golf workout (heart rate, calories, steps).
/// - Motion & Fitness: `CMMotionActivityManager` (walking/riding) and `CMBatchedSensorManager` (800 Hz swing data)
///   both need it. Plain `CMMotionManager` device motion (older watches) doesn't ask.
/// - Microphone: `AVAudioApplication.requestRecordPermission` (shot sound check).
/// - Notifications: `UNUserNotificationCenter.requestAuthorization` (lightning warnings when the app isn't open).
public enum WatchPermission: String, CaseIterable, Codable, Sendable, Identifiable {
    case location, health, motion, microphone, notifications

    public var id: String { rawValue }

    /// The order they're asked in at the first round start. Location comes first: nothing works without it.
    public static let order: [WatchPermission] = [.location, .health, .motion, .microphone, .notifications]

    /// The explainer screen's title.
    public var title: String {
        switch self {
        case .location: "Yardages"
        case .health: "Keep working with your wrist down"
        case .motion: "Automatic shot marking"
        case .microphone: "Shot sound check"
        case .notifications: "Lightning warnings"
        }
    }

    public var systemImage: String {
        switch self {
        case .location: "location.fill"
        case .health: "heart.fill"
        case .motion: "figure.golf"
        case .microphone: "mic.fill"
        case .notifications: "bolt.fill"
        }
    }

    /// What it's for, in plain words.
    public var what: String {
        switch self {
        case .location:
            "Miles Grant uses your watch's location during your round to show how far you are from the pin, mark where each shot was, and draw you on the hole maps."
        case .health:
            "Miles Grant runs your round as a golf workout, so yardages and shot marking keep working when you lower your wrist. Heart rate, calories and steps go to the Health app."
        case .motion:
            "Miles Grant can notice when you swing and mark where your ball was, so you don't have to tap. It uses your watch's motion sensors during your round."
        case .microphone:
            "Miles Grant can listen for the click of your club hitting the ball, to tell a real shot from a practice swing and rate how clean the strike sounded."
        case .notifications:
            "Miles Grant can tap your wrist when lightning is near the course, even when the app isn't on screen."
        }
    }

    /// Promises about the data (empty when there's nothing more to say).
    public var promise: String? {
        switch self {
        case .microphone:
            "The microphone turns on only for a moment while you swing. The sound stays on your watch, is never recorded, saved or sent anywhere, and is not used to listen to conversations."
        case .location:
            "Your location stays on your watch and phone. Only your scores go to the Miles Grant website."
        default:
            nil
        }
    }

    /// What still works after a no (and what stops).
    public var ifNo: String {
        switch self {
        case .location:
            "If you say no, the watch can't show distances or maps. You can still keep score."
        case .health:
            "If you say no, yardages, maps and scores still work while the screen is on. With your wrist down the watch may pause them, and the round isn't saved as a workout."
        case .motion:
            "If you say no, everything else still works. You just tap the golf ball button yourself for each shot."
        case .microphone:
            "If you say no, everything else still works. You just won't get the shot sound rating, and now and then a practice swing may count as a shot (you can undo it)."
        case .notifications:
            "If you say no, lightning still shows on the watch while the app is open."
        }
    }

    /// The only button on the screen.
    public static let buttonTitle = "Continue"

    /// Everything the golfer reads on the screen (for the wording checks).
    public var allText: [String] { [title, what, promise, ifNo, Self.buttonTitle].compactMap { $0 } }

    /// Words the screens must never use (App Review).
    public static let bannedWords = ["allow", "enable", "not now", "skip", "later"]
}

/// Which explainers still need showing: one per permission Apple hasn't asked about yet, in order. Features the golfer
/// turned off on the iPhone (microphone, auto swing detection) aren't asked about until they're turned on.
public struct PermissionPlan: Equatable, Sendable {
    public var pending: [WatchPermission]

    /// `undetermined`: the permissions Apple hasn't asked about yet on this watch.
    public init(undetermined: Set<WatchPermission>, settings: WatchSettings) {
        pending = WatchPermission.order.filter { p in
            guard undetermined.contains(p) else { return false }
            switch p {
            case .microphone: return settings.microphone
            case .motion: return settings.autoSwingDetection
            default: return true
            }
        }
    }

    public var isDone: Bool { pending.isEmpty }
    public var current: WatchPermission? { pending.first }
    /// After Apple's prompt for the current one was answered (either way).
    public mutating func answered() { if !pending.isEmpty { pending.removeFirst() } }
}

/// What a permission's state means for the iPhone's Watch settings (Privacy).
public enum PermissionState: String, Codable, Sendable {
    case notAsked, granted, declined

    public var label: String {
        switch self {
        case .notAsked: "Not asked yet"
        case .granted: "On"
        case .declined: "Declined"
        }
    }
}
