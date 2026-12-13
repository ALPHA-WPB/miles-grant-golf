import Testing
@testable import MGGKit

private let spot = Coordinate(lat: 27, lng: -80)
private let holes = (1...18).map { Hole(number: $0, par: $0 % 3 == 0 ? 3 : $0 % 5 == 0 ? 5 : 4, handicap: $0, tees: [:],
                                       green: spot, greenFront: spot, greenBack: spot) }
private func card(over: Int, nine: ClosedRange<Int> = 1...18) -> [Int: Int] {
    var c: [Int: Int] = [:]
    for n in nine { c[n] = holes[n - 1].par }
    var left = over, n = nine.lowerBound
    while left > 0 { c[n]! += 1; left -= 1; n = n == nine.upperBound ? nine.lowerBound : n + 1 }
    return c
}

@Test func needsThreeScores() {
    #expect(HandicapEstimate.compute(cards: [card(over: 10), card(over: 12)], holes: holes) == nil)
}

@Test func threeScoresUseTheBestMinusTwo() throws {
    let r = try #require(HandicapEstimate.compute(cards: [card(over: 20), card(over: 15), card(over: 18)], holes: holes))
    #expect(r.index == 13)
    #expect(r.used == 1 && r.of == 3)
}

@Test func twentyScoresAverageTheBestEight() throws {
    let cards = (0..<25).map { card(over: 10 + $0) }   // newest first; only the latest 20 count
    let r = try #require(HandicapEstimate.compute(cards: cards, holes: holes))
    #expect(r.of == 20 && r.used == 8)
    #expect(r.index == 13.5)   // 10…17
}

@Test func ninesPairUpAndBlowUpHolesAreCapped() throws {
    var blowUp = card(over: 0)
    blowUp[1] = 15                                     // capped at par + 5 with no index yet
    let cards = [card(over: 5, nine: 1...9), card(over: 5, nine: 10...18), blowUp, card(over: 12), card(over: 14)]
    let r = try #require(HandicapEstimate.compute(cards: cards, holes: holes))
    #expect(r.of == 4)
    #expect(r.differentials.contains(10))             // the two nines together
    #expect(r.differentials.contains(5))              // the blow-up hole counts as +5
}
