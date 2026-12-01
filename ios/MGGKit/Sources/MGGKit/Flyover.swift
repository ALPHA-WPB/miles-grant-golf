import Foundation
import simd

/// The camera path for a "fly down the hole" view: starts behind and above the tee (the same spot as the 3D view's
/// opening camera), glides along the line to the green while coming down, and stops just short of the green looking
/// at the flag. Works in local meters: x east, y north, z up (height above sea level, from `ground`).
public struct Flyover: Sendable {
    public struct Pose: Sendable, Equatable {
        public var position: SIMD3<Double>
        public var target: SIMD3<Double>
    }

    public let tee: SIMD2<Double>
    public let green: SIMD2<Double>
    /// Seconds for the whole flight: longer holes fly longer, between 5 and 12 seconds.
    public let duration: Double
    /// The camera never goes lower than this above the ground under it.
    public static let minClearance = 8.0
    private let ground: @Sendable (SIMD2<Double>) -> Double

    public init(tee: SIMD2<Double>, green: SIMD2<Double>, ground: @escaping @Sendable (SIMD2<Double>) -> Double) {
        self.tee = tee
        self.green = green
        self.ground = ground
        duration = min(12, max(5, max(1, simd_length(green - tee)) / 45))
    }

    public var length: Double { max(1, simd_length(green - tee)) }
    private var direction: SIMD2<Double> { (green - tee) / length }

    /// Behind the tee, as in the opening view.
    public var startBack: Double { max(40, length * 0.25) }
    public var startHeight: Double { max(25, length * 0.18) }
    /// How far short of the green the flight stops, and how high it ends up there.
    public var endShort: Double { min(35, length * 0.2) }
    public static let endHeight = 12.0

    /// Where the camera is and what it looks at, `t` from 0 (start) to 1 (end). Eased so it starts and stops gently.
    public func pose(at t: Double) -> Pose {
        let s = Self.ease(min(1, max(0, t)))
        let startXY = tee - direction * startBack
        let endXY = green - direction * endShort
        let xy = startXY + (endXY - startXY) * s
        // Height above the ground eases from the opening height down to the closing height.
        let above = startHeight + (Self.endHeight - startHeight) * s
        let base: Double = s == 0 ? ground(tee) : ground(xy)
        let z = max(base + above, highestGround(around: xy) + Self.minClearance)
        // Look a little ahead at first (the landing area), ending on the flag.
        let landing = tee + (green - tee) * 0.6
        let targetXY = landing + (green - landing) * s
        let target = SIMD3(targetXY.x, targetXY.y, ground(targetXY))
        return Pose(position: SIMD3(xy.x, xy.y, z), target: target)
    }

    /// Highest ground within a few meters ahead and behind, so the camera clears ridges and mounds.
    private func highestGround(around xy: SIMD2<Double>) -> Double {
        [-6.0, 0, 6, 12].map { ground(xy + direction * $0) }.max() ?? ground(xy)
    }

    /// Smoothstep: slow at both ends.
    public static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}
