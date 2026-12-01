import Testing
import Foundation
@testable import MGGKit

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func state(hole: Int = 4, middle: Int = 300, toPar: Int? = 2, scored: Int = 3,
                   lightning: LightningRule.Alert? = nil) -> RoundActivityAttributes.ContentState {
    .init(hole: hole, par: 4, yardages: GreenYardages(front: middle - 12, middle: middle, back: middle + 14),
          live: true, toPar: toPar, holesScored: scored, lightning: lightning)
}

@Test func liveActivityThrottle() {
    let old = state()
    let f = RoundActivityAttributes.shouldUpdate
    #expect(f(old, nil, nil, t0))                                            // first state
    #expect(!f(old, old, t0, t0.addingTimeInterval(60)))                     // nothing changed
    #expect(f(state(hole: 5), old, t0, t0.addingTimeInterval(1)))            // new hole: right away
    #expect(f(state(toPar: 3, scored: 4), old, t0, t0.addingTimeInterval(1))) // new score: right away
    #expect(f(state(middle: 290), old, t0, t0.addingTimeInterval(1)))        // walked 10 yds
    #expect(!f(state(middle: 296), old, t0, t0.addingTimeInterval(5)))       // a few yards, too soon
    #expect(f(state(middle: 296), old, t0, t0.addingTimeInterval(16)))       // a few yards, 15 s later
    let strike = LightningRule.Alert(lastStrike: t0, miles: 8.4, bearing: 270, count: 3)
    #expect(f(state(lightning: strike), old, t0, t0.addingTimeInterval(1)))  // lightning: right away
}

@Test func liveActivityText() {
    #expect(RoundActivityAttributes.toParText(0) == "E")
    #expect(RoundActivityAttributes.toParText(3) == "+3")
    #expect(RoundActivityAttributes.toParText(-1) == "-1")
    #expect(state(toPar: 5, scored: 0).toPar == nil)
    #expect(state(toPar: nil, scored: 0).toParText == "–")
    let strike = LightningRule.Alert(lastStrike: t0, miles: 8.4, bearing: 270, count: 3)
    let s = state(lightning: strike)
    #expect(s.lightning && s.lightningMiles == 8 && s.lightningDirection == "W")
    #expect(s.allClearAt == t0.addingTimeInterval(30 * 60))
    #expect(RoundActivityAttributes.label(for: .front9) == "Front 9")
}
