import Foundation

/// Per-user performance and diagnostics (owner, change list 5): numbers iOS gives an app with no permission prompt
/// (frame rate, memory, heat, Low Power Mode, battery level during a round, GPS accuracy the app already has, text size,
/// MetricKit crash and freeze reports). Sent to POST /api/diagnostics; shown to admins in Admin > Performance.
public struct DiagDevice: Codable, Sendable, Equatable {
    public var deviceModel: String
    public var osVersion: String
    public var appVersion: String
    public var mode: String?
    public var textSize: String?
    public var gfxLevel: String?
    public init(deviceModel: String, osVersion: String, appVersion: String, mode: String? = nil, textSize: String? = nil,
                gfxLevel: String? = nil) {
        self.deviceModel = deviceModel; self.osVersion = osVersion; self.appVersion = appVersion
        self.mode = mode; self.textSize = textSize; self.gfxLevel = gfxLevel
    }
}

public struct DiagReport: Codable, Sendable, Equatable {
    /// perf (one per hole played), round (end of round), launch (once a day), crash / hang / cpu / disk (MetricKit).
    public var kind: String
    public var hole: Int?
    public var fpsAvg: Double?
    public var fpsMin: Double?
    public var frameMsP95: Double?
    public var memMb: Double?
    public var memPeakMb: Double?
    /// 0 nominal, 1 fair, 2 serious, 3 critical (the worst seen).
    public var thermal: Int?
    /// perf: 1 if Low Power Mode was on; round: minutes in Low Power Mode.
    public var lowPower: Int?
    public var gpsAccM: Double?
    public var batteryUsed: Double?
    public var minutes: Double?
    public var roundId: String?
    public var detail: String?
    public init(kind: String, hole: Int? = nil, fpsAvg: Double? = nil, fpsMin: Double? = nil, frameMsP95: Double? = nil,
                memMb: Double? = nil, memPeakMb: Double? = nil, thermal: Int? = nil, lowPower: Int? = nil, gpsAccM: Double? = nil,
                batteryUsed: Double? = nil, minutes: Double? = nil, roundId: String? = nil, detail: String? = nil) {
        self.kind = kind; self.hole = hole; self.fpsAvg = fpsAvg; self.fpsMin = fpsMin; self.frameMsP95 = frameMsP95
        self.memMb = memMb; self.memPeakMb = memPeakMb; self.thermal = thermal; self.lowPower = lowPower; self.gpsAccM = gpsAccM
        self.batteryUsed = batteryUsed; self.minutes = minutes; self.roundId = roundId
        self.detail = detail.map { String($0.prefix(2000)) }
    }
}

public struct DiagBatch: Codable, Sendable, Equatable {
    public var device: DiagDevice
    public var reports: [DiagReport]
}

/// Frame times while the 3D view is drawing, summed up per hole.
public struct FrameSummary: Sendable, Equatable {
    public var fpsAvg: Double
    /// The "1% low": frames per second at the slowest 1% of frames.
    public var fpsLow: Double
    public var frameMsP95: Double
    public var frames: Int

    /// From frame intervals in seconds. Gaps over a quarter second are the view resting (it only draws while something
    /// moves), not slow frames, and are left out. Nil with fewer than 30 frames.
    public static func from(_ intervals: [Double]) -> FrameSummary? {
        let dts = intervals.filter { $0 > 0 && $0 <= 0.25 }.sorted()
        guard dts.count >= 30 else { return nil }
        let total = dts.reduce(0, +)
        func pct(_ p: Double) -> Double { dts[min(dts.count - 1, Int((Double(dts.count - 1) * p).rounded()))] }
        return FrameSummary(fpsAvg: (Double(dts.count) / total * 10).rounded() / 10,
                            fpsLow: (1 / pct(0.99) * 10).rounded() / 10,
                            frameMsP95: (pct(0.95) * 10_000).rounded() / 10,
                            frames: dts.count)
    }
}

/// Reports waiting to go out. Capped so a phone that never gets signal can't grow it without end (oldest go first);
/// sent 50 at a time, and dropped if a send fails (diagnostics are never worth retrying for ever).
public struct DiagnosticsQueue: Sendable, Equatable {
    public static let cap = 300
    public static let perPost = 50
    public private(set) var reports: [DiagReport] = []
    public init() {}

    public mutating func add(_ r: DiagReport) {
        reports.append(r)
        if reports.count > Self.cap { reports.removeFirst(reports.count - Self.cap) }
    }

    /// Takes the next batch off the queue (nil when empty).
    public mutating func take(device: DiagDevice) -> DiagBatch? {
        guard !reports.isEmpty else { return nil }
        let n = min(Self.perPost, reports.count)
        let batch = DiagBatch(device: device, reports: Array(reports.prefix(n)))
        reports.removeFirst(n)
        return batch
    }
}

// MARK: - Admin > Performance (GET /api/admin/diagnostics)

public struct DiagPerf: Codable, Sendable, Hashable {
    public var samples: Int?
    public var fps_avg: Double?
    public var fps_low: Double?
    public var frame_ms_p95: Double?
    public var mem_mb: Double?
    public var mem_peak_mb: Double?
    public var hot_share: Double?
    public var worst_heat: String?
}

public struct AdminDiagnostics: Codable, Sendable {
    public struct Totals: Codable, Sendable {
        public var samples: Int?
        public var fps_avg: Double?
        public var fps_low: Double?
        public var frame_ms_p95: Double?
        public var mem_mb: Double?
        public var mem_peak_mb: Double?
        public var hot_share: Double?
        public var worst_heat: String?
        public var rounds: Int?
        public var battery_per_round: Double?
        public var crashes: Int?
        public var freezes: Int?
        public var low_power_rounds: Int?
    }
    public struct Device: Codable, Sendable, Hashable {
        public var device_model: String?
        public var samples: Int?
        public var fps_avg: Double?
        public var fps_low: Double?
        public var mem_mb: Double?
        public var mem_peak_mb: Double?
        public var hot_share: Double?
        public var worst_heat: String?
    }
    public struct Hole: Codable, Sendable, Hashable {
        public var hole: Int
        public var samples: Int?
        public var fps_avg: Double?
        public var fps_low: Double?
        public var mem_mb: Double?
        public var gps_acc_m: Double?
    }
    public struct Version: Codable, Sendable, Hashable {
        public var app_version: String?
        public var samples: Int?
        public var fps_avg: Double?
        public var crashes: Int?
        public var freezes: Int?
    }
    public struct Problem: Codable, Sendable, Hashable {
        public var kind: String
        public var name: String?
        public var device_model: String?
        public var os_version: String?
        public var app_version: String?
        public var detail: String?
        public var at: String?
    }
    public struct Person: Codable, Sendable, Hashable, Identifiable {
        public var user_id: String?
        public var name: String?
        public var device_model: String?
        public var os_version: String?
        public var app_version: String?
        public var mode: String?
        public var text_size: String?
        public var samples: Int?
        public var fps_avg: Double?
        public var fps_low: Double?
        public var frame_ms_p95: Double?
        public var mem_mb: Double?
        public var mem_peak_mb: Double?
        public var hot_share: Double?
        public var worst_heat: String?
        public var rounds: Int?
        public var battery_per_round: Double?
        public var gps_acc_m: Double?
        public var low_power_rounds: Int?
        public var crashes: Int?
        public var freezes: Int?
        public var last_seen: String?
        public var id: String { user_id ?? "guests" }
    }
    public var days: Int?
    public var pending: Bool?
    public var totals: Totals?
    public var by_device: [Device]?
    public var by_hole: [Hole]?
    public var by_app_version: [Version]?
    public var recent_problems: [Problem]?
    public var users: [Person]?
    public init() {}
}

extension APIClient {
    public func postDiagnostics(_ batch: DiagBatch) async throws {
        struct OK: Decodable {}
        let _: OK = try await send("/api/diagnostics", method: "POST", body: batch)
    }

    public func adminDiagnostics(days: Int = 30, user: String? = nil) async throws -> AdminDiagnostics {
        var path = "/api/admin/diagnostics?days=\(days)"
        if let user, let u = user.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { path += "&user=\(u)" }
        return try await send(path)
    }
}
