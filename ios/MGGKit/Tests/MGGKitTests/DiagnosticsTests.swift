import Testing
import Foundation
@testable import MGGKit

@Test func frameSummaryLeavesOutRestingGaps() throws {
    // 120 frames at 60 fps, 6 slow frames at 25 ms, and two long rests (the view stops drawing when nothing moves).
    let dts = Array(repeating: 1.0 / 60, count: 120) + Array(repeating: 0.025, count: 6) + [2.0, 5.0]
    let s = try #require(FrameSummary.from(dts))
    #expect(s.frames == 126)
    #expect(s.fpsAvg > 55 && s.fpsAvg < 60)
    #expect(abs(s.fpsLow - 40) < 0.5)          // the slowest 1% are the 25 ms frames
    #expect(abs(s.frameMsP95 - 25) < 0.5 || abs(s.frameMsP95 - 16.7) < 0.5)
}

@Test func frameSummaryNeedsEnoughFrames() {
    #expect(FrameSummary.from(Array(repeating: 1.0 / 60, count: 10)) == nil)
    #expect(FrameSummary.from([]) == nil)
}

@Test func diagnosticsQueueCapsAndBatches() {
    var q = DiagnosticsQueue()
    for i in 0..<(DiagnosticsQueue.cap + 20) { q.add(DiagReport(kind: "perf", hole: i % 18 + 1)) }
    #expect(q.reports.count == DiagnosticsQueue.cap)
    let device = DiagDevice(deviceModel: "iPhone14,3", osVersion: "26.1", appVersion: "1.0 (1)")
    var batches = 0, sent = 0
    while let b = q.take(device: device) {
        #expect(b.reports.count <= DiagnosticsQueue.perPost)
        batches += 1; sent += b.reports.count
    }
    #expect(sent == DiagnosticsQueue.cap)
    #expect(batches == 6)
    #expect(q.reports.isEmpty)
}

@Test func diagnosticsJSONMatchesTheServer() throws {
    let b = DiagBatch(device: DiagDevice(deviceModel: "iPhone14,3", osVersion: "26.1", appVersion: "1.0", mode: "pro", textSize: "L"),
                      reports: [DiagReport(kind: "perf", hole: 4, fpsAvg: 58, thermal: 1, detail: String(repeating: "x", count: 3000))])
    let json = try #require(String(data: JSONEncoder().encode(b), encoding: .utf8))
    for key in ["\"deviceModel\"", "\"osVersion\"", "\"appVersion\"", "\"fpsAvg\"", "\"thermal\"", "\"reports\""] { #expect(json.contains(key)) }
    #expect(b.reports[0].detail?.count == 2000)
    // The admin summary decodes with fields missing (an empty table early on).
    let empty = try JSONDecoder().decode(AdminDiagnostics.self, from: Data(#"{"days":30,"pending":true,"totals":{"samples":0},"users":[]}"#.utf8))
    #expect(empty.pending == true && empty.users?.isEmpty == true)
}
