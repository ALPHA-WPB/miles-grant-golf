import Testing
import Foundation
@testable import MGGKit

@Test func puttsClampToStrokes() {
    #expect(Putts.clamp(2, strokes: 4) == 2)
    #expect(Putts.clamp(5, strokes: 3) == 3)
    #expect(Putts.clamp(-1, strokes: 3) == 0)
    #expect(Putts.clamp(nil, strokes: 3) == nil)
    #expect(Putts.clamp(2, strokes: nil) == nil)
}

@Test func playingHandicapRounding() {
    #expect(Handicap.playingHandicap(index: 12.4, holeCount: 18) == 12)
    #expect(Handicap.playingHandicap(index: 12.5, holeCount: 18) == 13)
    #expect(Handicap.playingHandicap(index: 12.4, holeCount: 9) == 6)
    #expect(Handicap.playingHandicap(index: -1.6, holeCount: 18) == -2)
    #expect(Handicap.playingHandicap(index: 70, holeCount: 18) == 54)
}

@Test func strokesGoToHardestHolesFirst() {
    let course = Course.bundled()
    let s = Handicap.strokes(playingHandicap: 10, holes: course.holes)
    #expect(s.values.reduce(0, +) == 10)
    for hole in course.holes { #expect(s[hole.number] == (hole.handicap <= 10 ? 1 : 0)) }
    #expect(s[6] == 1)   // hole 6 is stroke index 1
    #expect(s[11] == 0)  // hole 11 is stroke index 18
}

@Test func handicapOver18GivesSecondStrokes() {
    let course = Course.bundled()
    let s = Handicap.strokes(playingHandicap: 20, holes: course.holes)
    #expect(s.values.reduce(0, +) == 20)
    #expect(s[6] == 2 && s[17] == 2)   // stroke index 1 and 2
    #expect(s[11] == 1)
}

@Test func plusHandicapGivesStrokesBackOnEasiestHoles() {
    let course = Course.bundled()
    let s = Handicap.strokes(playingHandicap: -2, holes: course.holes)
    #expect(s[11] == -1)  // stroke index 18
    #expect(s[7] == -1)   // stroke index 17
    #expect(s.values.reduce(0, +) == -2)
}

@Test func nineHoleStrokesRankWithinTheNine() {
    let course = Course.bundled()
    let front = course.holes.filter { $0.number <= 9 }
    let s = Handicap.strokes(playingHandicap: 5, holes: front)
    // Front-nine stroke indexes 1, 3, 5, 7, 9 are holes 6, 1, 4, 9, 5.
    #expect(Set(s.filter { $0.value == 1 }.keys) == [6, 1, 4, 9, 5])
}

@Test func roundSummaryGrossNetPuttsAndNines() {
    let course = Course.bundled()
    var strokes: [Int: Int] = [:]
    for h in course.holes { strokes[h.number] = h.par + 1 }  // bogey golf: 82 on a par 64
    let putts: [Int: Int] = [1: 2, 2: 1, 10: 3]
    let s = RoundSummary(course: course, type: .all18, strokes: strokes, putts: putts, handicapIndex: 18.2)
    #expect(s.playingHandicap == 18)
    #expect(s.total.gross == 82)
    #expect(s.total.par == 64)
    #expect(s.total.toPar == 18)
    #expect(s.total.net == 64)
    #expect(s.total.netToPar == 0)
    #expect(s.total.putts == 6)
    #expect(s.total.puttsHoles == 3)
    #expect(s.front?.gross == course.holes.prefix(9).reduce(0) { $0 + $1.par + 1 })
    #expect(s.front?.putts == 3)
    #expect(s.back?.putts == 3)
    #expect((s.front?.net ?? 0) + (s.back?.net ?? 0) == 64)
    #expect(s.net(hole: 6, strokes: 5) == 4)
}

@Test func roundSummaryWithoutHandicapHasNoNet() {
    let course = Course.bundled()
    let s = RoundSummary(course: course, type: .front9, strokes: [1: 6, 2: 3], putts: [:], handicapIndex: nil)
    #expect(s.total.net == nil)
    #expect(s.total.putts == nil)
    #expect(s.back == nil)
    #expect(s.holesInPlay == Array(1...9))
}

@Test func openRoundOnBackNineUsesNineHoleHandicap() {
    let course = Course.bundled()
    let strokes = Dictionary(uniqueKeysWithValues: (10...18).map { ($0, 5) })
    let s = RoundSummary(course: course, type: .open, strokes: strokes, putts: [:], handicapIndex: 10)
    #expect(s.roundType == .back9)
    #expect(s.playingHandicap == 5)
    #expect(s.total.net == 45 - 5)
}

@Test func finishedRoundRoundTrips() throws {
    let r = FinishedRound(type: .all18, tee: .mens, strokes: [1: 5], putts: [1: 2], handicapIndex: 9.4)
    let back = try JSONDecoder().decode(FinishedRound.self, from: JSONEncoder().encode(r))
    #expect(back == r)
    #expect(back.summary(course: .bundled()).total.gross == 5)
}
