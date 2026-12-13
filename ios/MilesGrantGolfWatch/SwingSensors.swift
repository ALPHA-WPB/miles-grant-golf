import Foundation
import CoreMotion
import MGGKit

/// Feeds the wrist's motion to MGGKit's swing classifier while the round workout runs.
///
/// - Series 8 and later, Ultra: `CMBatchedSensorManager`, accelerometer at 800 Hz and device motion at 200 Hz, delivered
///   in one-second batches. It only works during a workout session (the round is one), which is also what keeps it going
///   with the wrist down. Apple's WWDC23 golf example uses exactly this.
/// - SE 2 and Series 6/7: `CMMotionManager` device motion at 100 Hz (lower confidence; the microphone matters more).
/// Either wrist works: the classifier measures the turn relative to the downswing's own direction.
final class SwingSensors: @unchecked Sendable {
    /// Detections, on the main actor, with the wall-clock time of impact.
    var onSwing: (@MainActor (SwingDetection, Date) -> Void)?
    /// A full backswing just started (systemUptime), from the live 100 Hz stream: opens the microphone for this swing.
    var onBackswing: (@MainActor (Double) -> Void)?
    /// Live backswing trigger (only touched on `queue`).
    private final class Trigger: @unchecked Sendable { var t = BackswingTrigger() }
    private let trigger = Trigger()

    private let engine = SwingEngine()
    private let batched = CMBatchedSensorManager()
    private let legacy = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "golf.milesgrant.swings"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()
    private var tasks: [Task<Void, Never>] = []
    private(set) var isRunning = false

    /// True on watches with the 800 Hz batched sensors (Series 8+, Ultra).
    static var hasHighRate: Bool { CMBatchedSensorManager.isAccelerometerSupported && CMBatchedSensorManager.isDeviceMotionSupported }
    static var isAvailable: Bool { hasHighRate || CMMotionManager().isDeviceMotionAvailable }

    func setThresholds(_ t: SwingThresholds) { Task { await engine.setThresholds(t) } }

    /// Start with the round workout (batched sensors need the session running).
    func start() {
        guard !isRunning else { return }
        isRunning = true
        Task { await engine.reset() }
        if Self.hasHighRate {
            // The tasks reach the manager through `self` (Sendable) rather than capturing the non-Sendable manager.
            tasks.append(Task.detached(priority: .userInitiated) { [weak self] in
                guard let updates = self?.batched.deviceMotionUpdates() else { return }
                do {
                    for try await batch in updates {
                        let samples = batch.map { d in
                            MotionSample(t: d.timestamp, rx: d.rotationRate.x, ry: d.rotationRate.y, rz: d.rotationRate.z,
                                         gx: d.gravity.x, gy: d.gravity.y, gz: d.gravity.z,
                                         ax: d.userAcceleration.x, ay: d.userAcceleration.y, az: d.userAcceleration.z)
                        }
                        await self?.handle(motion: samples, accel: [])
                    }
                } catch {}
            })
            tasks.append(Task.detached(priority: .userInitiated) { [weak self] in
                guard let updates = self?.batched.accelerometerUpdates() else { return }
                do {
                    for try await batch in updates {
                        let samples = batch.map { AccelSample(t: $0.timestamp, x: $0.acceleration.x, y: $0.acceleration.y, z: $0.acceleration.z) }
                        await self?.handle(motion: [], accel: samples)
                    }
                } catch {}
            })
            // The batches above arrive a second at a time: too late to open the microphone in the backswing. A live
            // 100 Hz device-motion stream alongside only watches for the backswing start.
            if legacy.isDeviceMotionAvailable {
                legacy.deviceMotionUpdateInterval = 1.0 / 100
                legacy.startDeviceMotionUpdates(to: queue) { [weak self] d, _ in
                    guard let d, let self else { return }
                    self.live(MotionSample(t: d.timestamp, rx: d.rotationRate.x, ry: d.rotationRate.y, rz: d.rotationRate.z,
                                           gx: d.gravity.x, gy: d.gravity.y, gz: d.gravity.z, ax: 0, ay: 0, az: 0))
                }
            }
        } else if legacy.isDeviceMotionAvailable {
            legacy.deviceMotionUpdateInterval = 1.0 / 100
            // Batches of 25 (a quarter second); the handler runs on one serial queue.
            final class Batch: @unchecked Sendable { var motion: [MotionSample] = []; var accel: [AccelSample] = [] }
            let batch = Batch()
            legacy.startDeviceMotionUpdates(to: queue) { [weak self] d, _ in
                guard let d else { return }
                let sample = MotionSample(t: d.timestamp, rx: d.rotationRate.x, ry: d.rotationRate.y, rz: d.rotationRate.z,
                                          gx: d.gravity.x, gy: d.gravity.y, gz: d.gravity.z,
                                          ax: d.userAcceleration.x, ay: d.userAcceleration.y, az: d.userAcceleration.z)
                self?.live(sample)
                batch.motion.append(sample)
                // No separate accelerometer here: total acceleration from device motion, at the same 100 Hz.
                batch.accel.append(AccelSample(t: d.timestamp, x: d.userAcceleration.x + d.gravity.x,
                                               y: d.userAcceleration.y + d.gravity.y, z: d.userAcceleration.z + d.gravity.z))
                if batch.motion.count >= 25 {
                    let m = batch.motion, a = batch.accel
                    batch.motion.removeAll(keepingCapacity: true); batch.accel.removeAll(keepingCapacity: true)
                    Task { await self?.handle(motion: m, accel: a) }
                }
            }
        }
    }

    /// One live sample (on `queue`): tell the model as soon as a backswing starts.
    private func live(_ s: MotionSample) {
        guard let t = trigger.t.feed([s]) else { return }
        // Sample time and systemUptime share the same clock.
        Task { @MainActor [weak self] in self?.onBackswing?(t) }
    }

    func stop() {
        trigger.t.reset()
        tasks.forEach { $0.cancel() }
        tasks = []
        batched.stopDeviceMotionUpdates()
        batched.stopAccelerometerUpdates()
        legacy.stopDeviceMotionUpdates()
        isRunning = false
    }

    private func handle(motion: [MotionSample], accel: [AccelSample]) async {
        let found = await engine.feed(motion: motion, accel: accel)
        guard !found.isEmpty else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        for d in found {
            let when = Date.now.addingTimeInterval(d.time - uptime)
            await MainActor.run { [weak self] in self?.onSwing?(d, when) }
        }
    }

    #if DEBUG
    /// DEBUG only: keep the last 12 s of raw motion so a swing can be saved as a trace for the tests.
    func captureTrace(label: String, expected: SwingClass?) async -> URL? {
        let trace = await engine.recent(label: label, expected: expected)
        guard let data = try? JSONEncoder().encode(trace) else { return nil }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Traces")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(label)-\(Int(Date.now.timeIntervalSince1970)).json")
        try? data.write(to: url)
        return url
    }
    #endif
}

/// The classifier's stream, off the main thread.
actor SwingEngine {
    private var stream = SwingStream()
    #if DEBUG
    private var recentMotion: [MotionSample] = []
    private var recentAccel: [AccelSample] = []
    #endif

    func setThresholds(_ t: SwingThresholds) { stream.thresholds = t }
    func reset() { stream.reset() }

    func feed(motion: [MotionSample], accel: [AccelSample]) -> [SwingDetection] {
        #if DEBUG
        recentMotion += motion; recentAccel += accel
        if let last = recentMotion.last?.t {
            recentMotion.removeAll { $0.t < last - 12 }
            recentAccel.removeAll { $0.t < last - 12 }
        }
        #endif
        return stream.feed(motion: motion, accel: accel)
    }

    #if DEBUG
    func recent(label: String, expected: SwingClass?) -> SwingTrace {
        SwingTrace(label: label, expected: expected, motion: recentMotion, accel: recentAccel)
    }
    #endif
}

/// Walking / riding from Core Motion's activity (helps the moving/stopped switch between GPS fixes).
@MainActor
final class ActivityWatcher {
    private let manager = CMMotionActivityManager()
    private(set) var moving: Bool?
    private(set) var automotive = false

    func start() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        manager.startActivityUpdates(to: .main) { [weak self] a in
            guard let a else { return }
            let moving = a.walking || a.running || a.automotive || a.cycling
            let automotive = a.automotive
            MainActor.assumeIsolated {
                self?.moving = moving
                self?.automotive = automotive
            }
        }
    }

    func stop() { manager.stopActivityUpdates() }
}
