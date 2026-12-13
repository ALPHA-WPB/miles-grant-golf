import Foundation
import AVFoundation
import MGGKit

/// Sound check (beta), swing-triggered: the microphone is never on for the round. It opens when the live motion sees a
/// full backswing start (`open`), keeps at most the last ~2.5 s in memory while the swing happens, and closes as soon
/// as MGGKit's StrikeSound has checked the impact (`close`), or after a few seconds if no swing followed. The samples
/// are overwritten on close. Nothing is ever written to a file or sent to the phone or the internet, and nothing is
/// listened for but the strike (no speech recognition, transcription or voice analysis). Only the grade is kept.
///
/// Whether the microphone starts fast enough in the backswing, and whether watchOS lets it start with the wrist down
/// during the workout, are checked on a real watch (ios/STATUS.json "watchTryOnCourse").
final class StrikeListener: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var ring: [Float] = []
    private var writeIndex = 0
    private var filled = 0
    private var sampleRate = 16_000.0
    /// systemUptime of the newest sample in the ring.
    private var newestTime: Double = 0
    /// systemUptime when the last `open` was asked for; the first sound's delay after it is the start-up time.
    private var openAskedAt: Double = 0
    private(set) var lastStartupSeconds: Double?
    private(set) var isListening = false
    private var prepared = false

    /// Asks once (the system remembers the answer). Returns whether the microphone may be used.
    static func requestPermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    static var isAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }

    /// At round start: set the audio session up (without starting it) so `open` is quick.
    func prepare() {
        guard !prepared, Self.isAllowed else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .measurement,
                                                         options: [.mixWithOthers, .allowBluetoothA2DP])
        prepared = true
    }

    /// A full backswing started: listen for this swing.
    func open() {
        guard !isListening, Self.isAllowed else { return }
        prepare()
        openAskedAt = ProcessInfo.processInfo.systemUptime
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { close(); return }
            lock.lock()
            sampleRate = format.sampleRate
            ring = [Float](repeating: 0, count: Int(format.sampleRate * MicWindow.bufferSeconds))
            writeIndex = 0; filled = 0; newestTime = 0
            lastStartupSeconds = nil
            lock.unlock()
            input.installTap(onBus: 0, bufferSize: 512, format: format) { [weak self] buffer, time in
                self?.append(buffer, time: time)
            }
            try engine.start()
            isListening = true
        } catch {
            close()
        }
    }

    /// Stop listening and erase what was heard.
    func close() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        lock.lock()
        for i in ring.indices { ring[i] = 0 }
        ring = []; filled = 0; writeIndex = 0
        lock.unlock()
        if isListening { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        isListening = false
    }

    /// End of the round (or the setting turned off).
    func release() {
        close()
        prepared = false
    }

    private func append(_ buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard let ch = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        lock.lock(); defer { lock.unlock() }
        guard !ring.isEmpty else { return }
        let start = time.isHostTimeValid ? AVAudioTime.seconds(forHostTime: time.hostTime) : ProcessInfo.processInfo.systemUptime
        if lastStartupSeconds == nil { lastStartupSeconds = start - openAskedAt }
        for i in 0..<n {
            ring[writeIndex] = ch[i]
            writeIndex = (writeIndex + 1) % ring.count
        }
        filled = min(ring.count, filled + n)
        newestTime = start + Double(n) / sampleRate
    }

    /// Checks the swing whose motion impact was at `impactUptime` (systemUptime seconds). Nil when not listening or
    /// the sound doesn't cover the impact.
    func check(impactUptime: Double, fullSwing: Bool) -> StrikeSound.Result? {
        lock.lock()
        guard isListening, filled > 0, !ring.isEmpty else { lock.unlock(); return nil }
        // Unroll the ring, oldest first (only the part filled so far).
        let all = Array(ring[writeIndex...] + ring[..<writeIndex])
        let samples = Array(all.suffix(filled))
        let rate = sampleRate, newest = newestTime
        lock.unlock()
        let bufferStart = newest - Double(samples.count) / rate
        let at = impactUptime - bufferStart
        guard at > 0.05, at < Double(samples.count) / rate - 0.05 else { return nil }
        return StrikeSound.analyze(samples, sampleRate: rate, impactAt: at, fullSwing: fullSwing)
    }
}
