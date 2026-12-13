import Foundation
import SwiftUI
import UIKit
import MetricKit
import MGGKit

/// Frame times from the 3D view's render thread, plus memory, heat, Low Power Mode and GPS accuracy sampled every
/// 2 s (owner, change list 5). Feeds the live "Show performance" overlay (Me > Admin) and the per-hole reports.
/// Cheap: one lock and one array append per frame.
final class PerfMonitor: @unchecked Sendable {
    static let shared = PerfMonitor()
    private let lock = NSLock()
    private var intervals: [Double] = []
    private var recent: [Double] = []
    private var lastFrame = Date.distantPast
    private var memSum = 0.0, memCount = 0, memPeak = 0.0, memNow = 0.0
    private var thermalWorst = 0, thermalNow = 0
    private var lowPowerSeen = false
    private var gpsSum = 0.0, gpsCount = 0

    /// From FrameStats on the render thread, once per drawn frame.
    func frame(_ dt: Double) {
        lock.lock(); defer { lock.unlock() }
        lastFrame = Date()
        guard dt > 0 else { return }
        if dt <= 0.25 {
            intervals.append(dt)
            if intervals.count > 40_000 { intervals.removeFirst(20_000) }
        }
        recent.append(dt)
        if recent.count > 60 { recent.removeFirst(recent.count - 60) }
    }

    func sample(memMb: Double, thermal: Int, lowPower: Bool, gpsAccM: Double?) {
        lock.lock(); defer { lock.unlock() }
        if memMb > 0 { memSum += memMb; memCount += 1; memPeak = max(memPeak, memMb); memNow = memMb }
        thermalNow = thermal
        thermalWorst = max(thermalWorst, thermal)
        if lowPower { lowPowerSeen = true }
        if let g = gpsAccM, g >= 0, g < 1000 { gpsSum += g; gpsCount += 1 }
    }

    struct Live { var fps: Double?; var frameMs: Double?; var memMb: Double; var thermal: Int }
    /// For the overlay. fps is nil while the 3D view is resting (it only draws while something moves).
    func live() -> Live {
        lock.lock(); defer { lock.unlock() }
        let drawing = Date().timeIntervalSince(lastFrame) < 0.5
        let dts = recent.suffix(30).filter { $0 <= 0.25 }
        guard drawing, dts.count >= 5 else { return Live(fps: nil, frameMs: nil, memMb: memNow, thermal: thermalNow) }
        let avg = dts.reduce(0, +) / Double(dts.count)
        return Live(fps: 1 / avg, frameMs: avg * 1000, memMb: memNow, thermal: thermalNow)
    }

    /// The numbers since the last call (one hole), as a "perf" report; nil if nothing was drawn or sampled.
    func takeHole(_ hole: Int?) -> DiagReport? {
        lock.lock(); defer { lock.unlock() }
        defer {
            intervals.removeAll(keepingCapacity: true)
            memSum = 0; memCount = 0; memPeak = 0; thermalWorst = thermalNow; lowPowerSeen = false; gpsSum = 0; gpsCount = 0
        }
        let f = FrameSummary.from(intervals)
        guard f != nil || memCount > 0 else { return nil }
        return DiagReport(kind: "perf", hole: hole, fpsAvg: f?.fpsAvg, fpsMin: f?.fpsLow, frameMsP95: f?.frameMsP95,
                          memMb: memCount > 0 ? (memSum / Double(memCount)).rounded() : nil,
                          memPeakMb: memCount > 0 ? memPeak.rounded() : nil, thermal: thermalWorst,
                          lowPower: lowPowerSeen ? 1 : 0, gpsAccM: gpsCount > 0 ? (gpsSum / Double(gpsCount) * 10).rounded() / 10 : nil)
    }
}

/// Collects and sends the reports (see MGGKit/Diagnostics.swift). Never asks for a permission, never blocks the screen;
/// a failed send is dropped. Battery level is read only during a round.
@MainActor
final class DiagnosticsCollector: NSObject {
    private var queue = DiagnosticsQueue()
    private var sending = false
    private var roundStart: Date?
    private var batteryStart: Float = -1
    private var lowPowerSeconds = 0.0
    private var roundGps: [Double] = []
    private weak var model: AppModel?

    func start(model: AppModel) {
        self.model = model
        MXMetricManager.shared.add(self)
        // Once a day: just the device, so Admin sees which phones and versions are in use.
        let day = ISO8601DateFormatter.string(from: .now, timeZone: .current, formatOptions: [.withFullDate])
        if UserDefaults.standard.string(forKey: "diagLaunchDay") != day {
            UserDefaults.standard.set(day, forKey: "diagLaunchDay")
            queue.add(DiagReport(kind: "launch"))
        }
        Task { await sampleLoop() }
    }

    private func sampleLoop() async {
        var flushIn = 10
        while !Task.isCancelled {
            let p = ProcessInfo.processInfo
            let playing = model?.playing == true
            let acc = playing ? model?.location.accuracyMeters : nil
            PerfMonitor.shared.sample(memMb: FrameStats.footprintMB(), thermal: Self.thermal(p.thermalState),
                                      lowPower: p.isLowPowerModeEnabled, gpsAccM: acc)
            if playing {
                if p.isLowPowerModeEnabled { lowPowerSeconds += 2 }
                if let acc, acc >= 0, acc < 1000 { roundGps.append(acc) }
            }
            flushIn -= 1
            if flushIn <= 0 { flushIn = 10; await flush() }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    static func thermal(_ s: ProcessInfo.ThermalState) -> Int {
        switch s {
        case .nominal: 0
        case .fair: 1
        case .serious: 2
        case .critical: 3
        @unknown default: 0
        }
    }

    func holeChanged(from hole: Int) {
        guard model?.playing == true else { _ = PerfMonitor.shared.takeHole(nil); return }
        if let r = PerfMonitor.shared.takeHole(hole) { queue.add(r) }
        Task { await flush() }
    }

    func roundStarted() {
        _ = PerfMonitor.shared.takeHole(nil)
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryStart = UIDevice.current.batteryLevel
        roundStart = .now
        lowPowerSeconds = 0
        roundGps = []
    }

    func roundEnded(hole: Int, roundId: String?) {
        if let r = PerfMonitor.shared.takeHole(hole) { queue.add(r) }
        if let start = roundStart {
            let d = UIDevice.current
            let end = d.batteryLevel
            // Charging (or the Simulator's unknown level) makes the battery number meaningless.
            let used: Double? = batteryStart >= 0 && end >= 0 && d.batteryState == .unplugged
                ? max(0, Double(batteryStart - end) * 100).rounded() : nil
            let gps = roundGps.isEmpty ? nil : (roundGps.reduce(0, +) / Double(roundGps.count) * 10).rounded() / 10
            queue.add(DiagReport(kind: "round", lowPower: Int((lowPowerSeconds / 60).rounded()), gpsAccM: gps, batteryUsed: used,
                                 minutes: (Date.now.timeIntervalSince(start) / 60).rounded(), roundId: roundId))
        }
        roundStart = nil
        UIDevice.current.isBatteryMonitoringEnabled = false
        Task { await flush() }
    }

    func flush() async {
        guard !sending, let api = model?.api else { return }
        sending = true
        defer { sending = false }
        while let batch = queue.take(device: Self.device) {
            do { try await api.postDiagnostics(batch) } catch { return }   // dropped: diagnostics never retry for ever
        }
    }

    fileprivate func add(_ reports: [DiagReport]) {
        for r in reports { queue.add(r) }
        Task { await flush() }
    }

    static var device: DiagDevice {
        var u = utsname(); uname(&u)
        let model = withUnsafeBytes(of: &u.machine) { b in String(decoding: b.prefix(while: { $0 != 0 }), as: UTF8.self) }
        return DiagDevice(deviceModel: model, osVersion: AppModel.osVersion, appVersion: AppModel.appVersion ?? "?",
                          mode: UserDefaults.standard.string(forKey: "appMode"),
                          textSize: textSize(UIApplication.shared.preferredContentSizeCategory))
    }

    static func textSize(_ c: UIContentSizeCategory) -> String {
        switch c {
        case .extraSmall: "XS"
        case .small: "S"
        case .medium: "M"
        case .large: "L (default)"
        case .extraLarge: "XL"
        case .extraExtraLarge: "XXL"
        case .extraExtraExtraLarge: "XXXL"
        case .accessibilityMedium: "AX1"
        case .accessibilityLarge: "AX2"
        case .accessibilityExtraLarge: "AX3"
        case .accessibilityExtraExtraLarge: "AX4"
        case .accessibilityExtraExtraExtraLarge: "AX5"
        default: c.rawValue
        }
    }
}

extension DiagnosticsCollector: MXMetricManagerSubscriber {
    /// Crash, freeze, CPU and disk reports from iOS (delivered after the fact, often on the next open).
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var out: [DiagReport] = []
        for p in payloads {
            for c in p.crashDiagnostics ?? [] {
                let m = c.metaData
                var bits: [String] = []
                if let t = c.exceptionType { bits.append("exception \(t)") }
                if let s = c.signal { bits.append("signal \(s)") }
                if let r = c.terminationReason { bits.append(r) }
                if let e = c.exceptionReason { bits.append("\(e.exceptionName): \(e.composedMessage)") }
                bits.append("on \(m.deviceType) \(m.osVersion), app \(m.applicationBuildVersion)")
                out.append(DiagReport(kind: "crash", detail: bits.joined(separator: " · ")))
            }
            for h in p.hangDiagnostics ?? [] {
                let secs = h.hangDuration.converted(to: .seconds).value
                out.append(DiagReport(kind: "hang", detail: String(format: "froze for %.1f s, app %@", secs, h.metaData.applicationBuildVersion)))
            }
            for c in p.cpuExceptionDiagnostics ?? [] {
                out.append(DiagReport(kind: "cpu", detail: String(format: "%.0f s of CPU in %.0f s", c.totalCPUTime.converted(to: .seconds).value,
                                                                      c.totalSampledTime.converted(to: .seconds).value)))
            }
            for d in p.diskWriteExceptionDiagnostics ?? [] {
                out.append(DiagReport(kind: "disk", detail: String(format: "wrote %.0f MB", d.totalWritesCaused.converted(to: .megabytes).value)))
            }
        }
        guard !out.isEmpty else { return }
        Task { @MainActor in self.add(out) }
    }
}

/// Me > Admin > "Show performance": live fps, frame time, app memory and heat over the 3D view.
struct PerfOverlay: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let l = PerfMonitor.shared.live()
            HStack(spacing: 7) {
                Text(l.fps.map { String(format: "%.0f fps", $0) } ?? "– fps")
                    .foregroundStyle(Self.fpsColor(l.fps))
                Text(l.frameMs.map { String(format: "%.1f ms", $0) } ?? "rest")
                Text(String(format: "%.0f MB", l.memMb))
                Text(Self.heatName(l.thermal)).foregroundStyle(Self.heatColor(l.thermal))
            }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.black.opacity(0.72), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 1))
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Performance")
    }

    static func fpsColor(_ f: Double?) -> Color {
        guard let f else { return .white }
        return f >= 55 ? .green : f >= 40 ? .yellow : .red
    }
    static func heatName(_ t: Int) -> String { ["cool", "warm", "hot", "very hot"][min(max(t, 0), 3)] }
    static func heatColor(_ t: Int) -> Color { t >= 3 ? .red : t == 2 ? .orange : .white }
}
