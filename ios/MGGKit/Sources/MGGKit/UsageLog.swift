import Foundation

/// The anonymous usage the app sends to POST /api/usage (owner, 2026-12-13): GPS points from on the course while a
/// round is on, for the admin's heat map, and counts of which features are used. Nothing names a person or a device.
/// This type holds the rules; the app adds the clock and the network. Matches `worker/usage.js`.
public struct UsageLog: Sendable, Equatable {
    /// The course's box (the same box the server checks). Points outside it are never kept.
    public static let south = 27.140, north = 27.156, west = -80.190, east = -80.166
    /// One point a minute while a round is on, plus one at each hole change.
    public static let pointEvery: TimeInterval = 60
    /// A send every five minutes (and at the end of a round).
    public static let sendEvery: TimeInterval = 300
    /// What the server takes in one post.
    public static let maxPoints = 120, maxEvents = 60
    /// Held while offline, at most this many (oldest dropped first).
    public static let keepPoints = 600, keepEvents = 300

    public private(set) var points: [UsageBatch.Point] = []
    public private(set) var events: [UsageBatch.Event] = []
    public private(set) var lastPointAt: Date?

    public init() {}

    public static func onCourse(lat: Double, lng: Double) -> Bool {
        lat > south && lat < north && lng > west && lng < east
    }

    /// Event names the server accepts: lowercase letters, numbers and _ . : - (1-40 long).
    public static func validName(_ n: String) -> Bool {
        (1...40).contains(n.count) && n.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || "_.:-".contains($0) }
    }

    /// Keeps a point if it's on the course and (unless `force`, used at a hole change) a minute has passed.
    /// Rounded to 5 decimals (about 1 m), as the server stores it.
    @discardableResult
    public mutating func addPoint(lat: Double, lng: Double, hole: Int?, at now: Date, force: Bool = false) -> Bool {
        guard Self.onCourse(lat: lat, lng: lng) else { return false }
        if !force, let last = lastPointAt, now.timeIntervalSince(last) < Self.pointEvery - 1 { return false }
        let r = { (v: Double) in (v * 1e5).rounded() / 1e5 }
        points.append(.init(lat: r(lat), lng: r(lng), hole: hole.flatMap { (1...18).contains($0) ? $0 : nil }))
        if points.count > Self.keepPoints { points.removeFirst(points.count - Self.keepPoints) }
        lastPointAt = now
        return true
    }

    public mutating func addEvent(_ name: String, hole: Int? = nil) {
        guard Self.validName(name) else { return }
        events.append(.init(name: name, hole: hole.flatMap { (1...18).contains($0) ? $0 : nil }))
        if events.count > Self.keepEvents { events.removeFirst(events.count - Self.keepEvents) }
    }

    /// The next post (oldest first, within the server's limits), or nil when there is nothing to send.
    public func nextBatch(appVersion: String?) -> UsageBatch? {
        let b = UsageBatch(points: Array(points.prefix(Self.maxPoints)), events: Array(events.prefix(Self.maxEvents)), appVersion: appVersion)
        return b.isEmpty ? nil : b
    }

    /// After a post went through, drops what it carried.
    public mutating func sent(_ b: UsageBatch) {
        points.removeFirst(min(points.count, b.points.count))
        events.removeFirst(min(events.count, b.events.count))
    }

    public var isEmpty: Bool { points.isEmpty && events.isEmpty }
}
