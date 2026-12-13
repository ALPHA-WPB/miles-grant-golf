import Testing
import Foundation
@testable import MGGKit

@Test func voiceYardageFromTeeAndFromCourse() {
    var course = Course.bundled()
    let h7 = course.hole(7)!

    // Off the course (or no GPS): measured from the tee, and it says so.
    let fromTee = Voice.Yardage(course: course, hole: h7, spot: nil, tee: .mens)
    #expect(fromTee.fromTee == .mens)
    #expect(fromTee.pin == nil)
    #expect(fromTee.front < fromTee.middle && fromTee.middle < fromTee.back)
    #expect(fromTee.spoken.hasPrefix("Hole 7: \(fromTee.middle) to the middle, \(fromTee.front) to the front"))
    #expect(fromTee.spoken.hasSuffix("From the white tee."))
    // Far away (New York): still measured from you, said in miles.
    let far = Voice.Yardage(course: course, hole: h7, spot: Coordinate(lat: 40.7, lng: -74.0), tee: .mens)
    #expect(far.fromTee == nil && far.middle > 1760 * 900)
    #expect(far.spoken.hasSuffix("miles to the green.") && far.short.hasSuffix(" mi"))
    #expect(DistanceText.text(142) == "142 yds" && DistanceText.text(1760 * 3 + 700) == "3.4 mi")

    // On the course, halfway up the hole: from that spot, no tee sentence.
    let t = h7.tee(.mens).coordinate
    let mid = Coordinate(lat: (t.lat + h7.green.lat) / 2, lng: (t.lng + h7.green.lng) / 2)
    let here = Voice.Yardage(course: course, hole: h7, spot: mid, tee: .mens)
    #expect(here.fromTee == nil)
    #expect(here.middle < fromTee.middle)
    #expect(!here.spoken.contains("tee"))

    // With today's pin set: the pin is spoken, the middle stays the middle of the green.
    let pin = Pin(hole: 7, lat: h7.green.lat + 0.00008, lng: h7.green.lng, accuracy_m: 3, set_at: "2026-12-01T12:00:00Z")
    course.apply(pins: [pin])
    let withPin = Voice.Yardage(course: course, hole: course.hole(7)!, spot: nil, tee: .mens)
    #expect(withPin.middle == fromTee.middle)
    #expect(withPin.pin != nil && withPin.pin != withPin.middle)
    #expect(withPin.spoken.contains("The pin is \(withPin.pin!)."))
    #expect(withPin.short.hasPrefix("\(withPin.pin!) · F "))

    let fixed = Voice.Yardage(hole: 3, front: 130, middle: 142, back: 155, pin: 147)
    #expect(fixed.spoken == "Hole 3: 142 to the middle, 130 to the front, 155 to the back. The pin is 147.")
}

@Test func voiceScoreNamesAndStanding() {
    #expect(Voice.scoreName(strokes: 1, par: 3) == "Hole in one")
    #expect(Voice.scoreName(strokes: 2, par: 5) == "Albatross")
    #expect(Voice.scoreName(strokes: 3, par: 5) == "Eagle")
    #expect(Voice.scoreName(strokes: 3, par: 4) == "Birdie")
    #expect(Voice.scoreName(strokes: 4, par: 4) == "Par")
    #expect(Voice.scoreName(strokes: 5, par: 4) == "Bogey")
    #expect(Voice.scoreName(strokes: 7, par: 4) == "Triple bogey")
    #expect(Voice.scoreName(strokes: 8, par: 4) == nil)

    #expect(Voice.scoreRecorded(hole: 7, strokes: 5, par: 4, totalStrokes: 31, parForScored: 28, holesScored: 7)
            == "Got it: 5 on hole 7, a bogey. You're 3 over par through 7.")
    #expect(Voice.scoreRecorded(hole: 2, strokes: 3, par: 5, totalStrokes: 7, parForScored: 9, holesScored: 2)
            == "Got it: 3 on hole 2, an eagle. You're 2 under par through 2.")
    #expect(Voice.scoreRecorded(hole: 4, strokes: 1, par: 3, totalStrokes: 1, parForScored: 3, holesScored: 1)
            == "Got it: 1 on hole 4, a hole in one! You're 2 under par through 1.")
    #expect(Voice.scoreRecorded(hole: 1, strokes: 9, par: 4, totalStrokes: 9, parForScored: 4, holesScored: 1)
            == "Got it: 9 on hole 1. You're 5 over par through 1.")

    #expect(Voice.standing(totalStrokes: 72, parForScored: 72, holesScored: 18) == "You're even par for 18 holes.")
    #expect(Voice.score(totalStrokes: 42, parForScored: 36, holesScored: 9)
            == "You've taken 42 strokes on 9 holes. You're 6 over par.")
    #expect(Voice.score(totalStrokes: 3, parForScored: 4, holesScored: 1)
            == "You've taken 3 strokes on 1 hole. You're 1 under par.")
    #expect(Voice.score(totalStrokes: 0, parForScored: 0, holesScored: 0) == "No scores yet this round.")
}

@Test func voiceHolesAndNumbers() {
    let course = Course.bundled()
    let h12 = course.hole(12)!
    #expect(Voice.hole(h12, tee: .champ) == "Hole 12, par \(h12.par), \(h12.tee(.champ).yards) yards from the blue tee.")
    #expect(Voice.nextHole(after: 1) == 2)
    #expect(Voice.nextHole(after: 18) == 1)

    #expect(Voice.numberWord(5) == "five")
    #expect(Voice.numberWord(12) == "twelve")
    #expect(Voice.numberWord(0) == nil && Voice.numberWord(21) == nil)
    #expect(Voice.number(from: " Seven ") == 7)
    #expect(Voice.number(from: "18") == 18)
    #expect(Voice.number(from: "eighteen") == 18)
    #expect(Voice.number(from: "par") == nil)
}

@Test func voiceLightning() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(Voice.lightning(nil, now: now).hasPrefix("No lightning within 20 miles"))

    let strike = Strike(t: (now.timeIntervalSince1970 - 4 * 60) * 1000, mi: 12.4, brg: 225)
    let alert = try #require(LightningRule.alert(from: [strike], now: now))
    #expect(Voice.lightning(alert, now: now)
            == "Lightning 12 miles to the southwest, 4 minutes ago. Take shelter. All clear in 26 minutes if no more strikes come within 20 miles.")

    let close = Strike(t: now.timeIntervalSince1970 * 1000, mi: 1.2, brg: 0)
    let a2 = try #require(LightningRule.alert(from: [close], now: now))
    #expect(Voice.lightning(a2, now: now).hasPrefix("Lightning 1 mile to the north, just now."))
    #expect(Voice.directionWord("NE") == "northeast")
}
