import Foundation
import MGGKit

/// Anonymous usage for the admin's usage map and feature counts (owner, 2026-12-13; Privacy & Terms, "Usage map").
/// While a round is on and the phone is on the course: a GPS point about once a minute and at every hole change.
/// Feature taps are counted by name. Everything goes to POST /api/usage every five minutes and when a round ends.
/// No name, email or device id is sent with it (the sign-in header only lets the server count members apart).
extension AppModel {
    /// Counts one use of a feature (names match the website's: tap_at_ball, view_from_here, radar…).
    func usageEvent(_ name: String, hole: Int? = nil) {
        usage.addEvent(name, hole: hole)
    }

    /// A point at each hole change, even inside the minute.
    func usageHoleChanged() {
        recordUsagePoint(force: true)
    }

    func recordUsagePoint(force: Bool = false) {
        guard playing, let c = gps else { return }
        usage.addPoint(lat: c.lat, lng: c.lng, hole: currentHole, at: .now, force: force)
    }

    /// Every 15 s: a point when a minute has passed; a send every five minutes.
    func usageLoop() async {
        var lastSend = Date.now
        // The app_open count goes out soon after launch.
        try? await Task.sleep(for: .seconds(20))
        await flushUsage()
        while !Task.isCancelled {
            recordUsagePoint()
            if Date.now.timeIntervalSince(lastSend) >= UsageLog.sendEvery {
                lastSend = .now
                await flushUsage()
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// Sends what's waiting, in batches the server accepts. Keeps it for next time if the course has no signal.
    func flushUsage() async {
        guard !usageSending else { return }
        usageSending = true
        defer { usageSending = false }
        for _ in 0..<6 {
            guard let batch = usage.nextBatch(appVersion: Self.appVersion) else { return }
            do { try await api.postUsage(batch) } catch { return }
            usage.sent(batch)
        }
    }
}
