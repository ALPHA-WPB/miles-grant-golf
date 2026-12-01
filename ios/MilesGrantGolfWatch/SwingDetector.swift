import Foundation
import CoreMotion
import Observation

/// Simple swing detection: a golf swing shows up as a short, sharp spike in wrist acceleration
/// (well above walking or waving). Counts spikes while running, with a cool-down so one swing
/// (backswing + downswing + follow-through) counts once. Each swing becomes an automatic shot
/// (ShotTracker in MGGKit filters practice swings) and the count suggests a stroke count.
@MainActor
@Observable
final class SwingDetector {
    private(set) var count = 0
    private(set) var isRunning = false
    private(set) var lastPeakG: Double = 0

    /// Peak user acceleration (in g) that counts as a swing. Full swings are typically 4–8 g at the
    /// wrist; putts are much gentler and are not counted.
    var thresholdG = 3.0
    var coolDown: TimeInterval = 2.5

    /// Called on each counted swing (the Watch turns it into a shot at the current GPS spot).
    var onSwing: ((Date) -> Void)?

    private let motion = CMMotionManager()
    private var lastSwing = Date.distantPast

    var isAvailable: Bool { motion.isDeviceMotionAvailable }

    func start() {
        guard motion.isDeviceMotionAvailable, !isRunning else { return }
        isRunning = true
        motion.deviceMotionUpdateInterval = 1.0 / 50
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.userAcceleration else { return }
            let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            MainActor.assumeIsolated { self.handle(g) }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        isRunning = false
    }

    func reset() { count = 0; lastPeakG = 0 }

    private func handle(_ g: Double) {
        guard g >= thresholdG, Date().timeIntervalSince(lastSwing) > coolDown else { return }
        lastSwing = Date()
        lastPeakG = g
        count += 1
        onSwing?(lastSwing)
    }
}
