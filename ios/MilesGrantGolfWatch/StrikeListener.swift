import Foundation
import AVFoundation
import MGGKit

/// Sound check (beta): during a round, keeps only the last ~1.5 s of microphone audio in memory, and when a swing is
/// felt, checks it for the club striking the ball (MGGKit's StrikeSound). Nothing is ever written to disk or sent:
/// the buffer is overwritten continuously and dropped when the round ends.
///
/// The microphone is asked for at the first round start; if it's denied (or the setting is off on the iPhone) the
/// Watch uses motion only. Whether watchOS keeps the microphone running with the wrist down during a workout must be
/// checked on a real watch (see ios/QUESTIONS.md); when it stops, `isListening` goes false and motion alone decides.
final class StrikeListener: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var ring: [Float] = []
    private var writeIndex = 0
    private var filled = 0
    private var sampleRate = 16_000.0
    /// systemUptime of the newest sample in the ring.
    private var newestTime: Double = 0
    private(set) var isListening = false
    static let seconds = 1.6

    /// Asks once (the system remembers the answer). Returns whether the microphone may be used.
    static func requestPermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    static var isAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }

    func start() {
        guard !isListening, Self.isAllowed else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .allowBluetoothA2DP])
            try session.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { return }
            lock.lock()
            sampleRate = format.sampleRate
            ring = [Float](repeating: 0, count: Int(format.sampleRate * Self.seconds))
            writeIndex = 0; filled = 0
            lock.unlock()
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
                self?.append(buffer, time: time)
            }
            try engine.start()
            isListening = true
        } catch {
            stop()
        }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        lock.lock()
        ring = []; filled = 0; writeIndex = 0
        lock.unlock()
        isListening = false
    }

    private func append(_ buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard let ch = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        lock.lock(); defer { lock.unlock() }
        guard !ring.isEmpty else { return }
        for i in 0..<n {
            ring[writeIndex] = ch[i]
            writeIndex = (writeIndex + 1) % ring.count
        }
        filled = min(ring.count, filled + n)
        let start = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime) : ProcessInfo.processInfo.systemUptime
        newestTime = start + Double(n) / sampleRate
    }

    /// Checks the swing whose motion impact was at `impactUptime` (systemUptime seconds). Nil when not listening or
    /// the buffer doesn't cover it.
    func check(impactUptime: Double, fullSwing: Bool) -> StrikeSound.Result? {
        lock.lock()
        guard isListening, filled == ring.count, !ring.isEmpty else { lock.unlock(); return nil }
        // Unroll the ring, oldest first.
        let samples = Array(ring[writeIndex...] + ring[..<writeIndex])
        let rate = sampleRate, newest = newestTime
        lock.unlock()
        let bufferStart = newest - Double(samples.count) / rate
        let at = impactUptime - bufferStart
        guard at > 0.05, at < Double(samples.count) / rate - 0.05 else { return nil }
        return StrikeSound.analyze(samples, sampleRate: rate, impactAt: at, fullSwing: fullSwing)
    }
}
