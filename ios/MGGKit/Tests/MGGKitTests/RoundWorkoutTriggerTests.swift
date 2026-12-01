import Testing
import Foundation
@testable import MGGKit

private func state(_ rp: String?, scores: [Int: Int] = [:]) -> SyncState {
    SyncState(token: nil, tee: .mens, roundPlayerId: rp, roundId: nil, currentHole: 1, scores: scores)
}

@Test func phoneRoundStartsAndEndsWorkout() {
    var t = RoundWorkoutTrigger()
    #expect(t.update(with: state(nil), workoutActive: false) == .none)
    #expect(t.update(with: state("rp1"), workoutActive: false) == .start)
    #expect(t.update(with: state("rp1", scores: [1: 4]), workoutActive: true) == .none)
    #expect(t.update(with: state(nil), workoutActive: true) == .end)
    #expect(t.update(with: state(nil), workoutActive: false) == .none)
}

@Test func sameRoundDoesNotRestartAfterManualEnd() {
    var t = RoundWorkoutTrigger()
    #expect(t.update(with: state("rp1"), workoutActive: false) == .start)
    // Golfer ended the workout on the Watch; the app relaunches and gets the same context again.
    #expect(t.update(with: state("rp1"), workoutActive: false) == .none)
    // A new round on the phone starts it again.
    #expect(t.update(with: state("rp2"), workoutActive: false) == .start)
}

@Test func localCardCountsAsRound() {
    var t = RoundWorkoutTrigger()
    #expect(t.update(with: state(nil, scores: [1: 5]), workoutActive: false) == .start)
    #expect(t.update(with: state("rp9", scores: [1: 5]), workoutActive: true) == .none) // signed in mid-round
    #expect(t.update(with: state(nil), workoutActive: true) == .end)
}

@Test func phoneFinishWithoutWorkoutDoesNothing() {
    var t = RoundWorkoutTrigger(lastRoundKey: "rp1")
    #expect(t.update(with: state(nil), workoutActive: false) == .none)
    #expect(t.lastRoundKey == nil)
}

@Test func triggerPersists() {
    let d = UserDefaults(suiteName: "trigger-test-\(UUID())")!
    RoundWorkoutTrigger(lastRoundKey: "rp1").save(to: d)
    #expect(RoundWorkoutTrigger.load(from: d).lastRoundKey == "rp1")
}
