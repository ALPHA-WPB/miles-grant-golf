import Testing
@testable import MGGKit

@Suite struct VoicePickTests {
    typealias C = VoicePick.Candidate

    let kate = C(id: "kate", name: "Kate", language: "en-GB", gender: .female, quality: .premium)
    let samantha = C(id: "sam", name: "Samantha", language: "en-US", gender: .female, quality: .enhanced)
    let danielStd = C(id: "daniel", name: "Daniel", language: "en-GB", gender: .male, quality: .standard)
    let danielEnh = C(id: "danielE", name: "Daniel (Enhanced)", language: "en-GB", gender: .male, quality: .enhanced)
    let arthurPrem = C(id: "arthurP", name: "Arthur (Premium)", language: "en-GB", gender: .male, quality: .premium)
    let oliver = C(id: "oliver", name: "Oliver", language: "en-GB", gender: .male, quality: .standard)
    let fred = C(id: "fred", name: "Fred", language: "en-US", gender: .male, quality: .standard)
    let novelty = C(id: "bells", name: "Bells", language: "en-GB", gender: .male, quality: .premium, novelty: true)

    @Test func britishMaleOnlyEvenWhenAFemaleVoiceIsBetterQuality() {
        let c = VoicePick.choose([kate, samantha, danielStd, fred])
        #expect(c == .init(id: "daniel", name: "Daniel", tier: .britishMale))
    }

    @Test func premiumThenEnhancedThenStandard() {
        #expect(VoicePick.choose([danielStd, danielEnh, arthurPrem])?.id == "arthurP")
        #expect(VoicePick.choose([danielStd, danielEnh])?.id == "danielE")
    }

    @Test func danielBeforeOtherNamesAtTheSameQuality() {
        #expect(VoicePick.choose([oliver, danielStd])?.id == "daniel")
    }

    @Test func noveltyVoicesNeverChosen() {
        #expect(VoicePick.choose([novelty, danielStd])?.id == "daniel")
        #expect(VoicePick.choose([novelty]) == nil)
    }

    @Test func fallsBackToAnyBritishThenAnyEnglish() {
        #expect(VoicePick.choose([kate, samantha, fred]) == .init(id: "kate", name: "Kate", tier: .britishOther))
        // No British voice: an English male before an English female.
        #expect(VoicePick.choose([samantha, fred]) == .init(id: "fred", name: "Fred", tier: .englishOther))
        #expect(VoicePick.choose([C(id: "x", name: "Anna", language: "de-DE", gender: .female, quality: .premium)]) == nil)
    }
}
