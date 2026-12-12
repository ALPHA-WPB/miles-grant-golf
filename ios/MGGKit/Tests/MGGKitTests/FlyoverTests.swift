import Testing
import Foundation
@testable import MGGKit

private let flat: @Sendable (SIMD2<Double>) -> Double = { _ in 2 }

@Test func flyoverStartsBehindTeeAndEndsShortOfGreen() {
    // A 400 m hole running due north.
    let f = Flyover(tee: SIMD2(0, 0), green: SIMD2(0, 400), ground: flat)
    let start = f.pose(at: 0)
    #expect(abs(start.position.y - -100) < 1e-9)          // 25% of 400 behind the tee
    #expect(abs(start.position.z - (2 + 72)) < 1e-9)     // 18% of 400 above the ground
    let end = f.pose(at: 1)
    #expect(abs(end.position.y - 365) < 1e-9)            // 35 m short
    #expect(abs(end.position.z - (2 + Flyover.endHeight)) < 1e-9)
    #expect(end.target == SIMD3(0, 400, 2))              // looking at the flag
    #expect(f.duration > 5 && f.duration < 12)
}

@Test func flyoverClearsHillsAndClampsDuration() {
    // A 30 m mound halfway down a 300 m hole.
    let mound: @Sendable (SIMD2<Double>) -> Double = { p in abs(p.y - 150) < 20 ? 30 : 0 }
    let f = Flyover(tee: SIMD2(0, 0), green: SIMD2(0, 300), ground: mound)
    for i in 0...50 {
        let p = f.pose(at: Double(i) / 50)
        #expect(p.position.z >= mound(SIMD2(p.position.x, p.position.y)) + Flyover.minClearance)
    }
    #expect(Flyover(tee: SIMD2(0, 0), green: SIMD2(0, 90), ground: flat).duration == 5)
    #expect(Flyover(tee: SIMD2(0, 0), green: SIMD2(600, 0), ground: flat).duration == 12)
    // Eased: no movement right at the ends.
    #expect(Flyover.ease(0) == 0 && Flyover.ease(1) == 1 && Flyover.ease(0.5) == 0.5)
}
