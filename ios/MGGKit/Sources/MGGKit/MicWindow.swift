import Foundation

/// Swing-triggered listening: the microphone is never on for the whole round. It opens when the live motion stream
/// sees a backswing start, keeps about a second of sound around the impact, and closes as soon as the swing has been
/// checked (or after a few seconds if no swing followed). The sound is analysed in memory and erased at once.
///
/// The batched 800 Hz sensors arrive in one-second batches (too late to open the microphone in time), so the trigger
/// runs on the 100 Hz live device-motion stream, which arrives within a few milliseconds.
public struct BackswingTrigger: Sendable, Equatable {
    public struct Tuning: Sendable, Equatable {
        /// Turn about gravity (rad/s, either direction) that starts a full backswing. Walking, putts and most chips stay
        /// below it (the microphone only checks full swings).
        public var startRate = 2.5
        /// Held this long, the same way round.
        public var holdSeconds = 0.10
        /// No new trigger this soon after one (s).
        public var refractory = 2.5
        public init() {}
    }

    public var tuning = Tuning()
    private var since: Double?
    private var direction = 0.0
    private var lastTrigger = -Double.infinity

    public init(tuning: Tuning = Tuning()) { self.tuning = tuning }

    /// Live motion samples in time order. Returns the time (sample clock) a backswing was recognised, if one was.
    public mutating func feed(_ samples: [MotionSample]) -> Double? {
        var fired: Double?
        for s in samples {
            let w = s.aboutGravity
            if abs(w) >= tuning.startRate {
                let d = w > 0 ? 1.0 : -1.0
                if since == nil || d != direction { since = s.t; direction = d }
                if let st = since, s.t - st >= tuning.holdSeconds, s.t - lastTrigger >= tuning.refractory {
                    lastTrigger = s.t
                    fired = fired ?? s.t
                }
            } else {
                since = nil
            }
        }
        return fired
    }

    public mutating func reset() { since = nil; direction = 0; lastTrigger = -.infinity }
}

/// When the microphone is open. Times are seconds on the system-uptime clock.
public struct MicWindow: Sendable, Equatable {
    /// With no swing found this long after the trigger, close anyway (s). A full backswing plus downswing is about
    /// 1.2 s, and the batched motion that confirms the swing arrives up to a second after the impact.
    public static let maxOpen = 3.5
    /// Sound kept in memory: enough to cover the impact with room either side (s).
    public static let bufferSeconds = 2.5
    /// Around the impact, the part that is analysed (s): half a second either side.
    public static let aroundImpact = 1.0

    public private(set) var openedAt: Double?

    public init() {}

    public var isOpen: Bool { openedAt != nil }

    /// A backswing started: open (returns true when the microphone should start now).
    public mutating func backswing(at t: Double) -> Bool {
        guard openedAt == nil else { return false }
        openedAt = t
        return true
    }

    /// The swing was checked (or rejected): close now.
    public mutating func close() { openedAt = nil }

    /// Close when nothing came of the trigger.
    public func shouldClose(at now: Double) -> Bool {
        guard let o = openedAt else { return false }
        return now - o >= Self.maxOpen
    }
}
