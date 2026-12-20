import Testing
@testable import MGGKit

// Owner, 2026-12-20: yards only up to 999; from 1,000 yards on, shown AND spoken in miles with one decimal.
@Test func distancesSwitchToMilesAt1000Yards() {
    #expect(DistanceText.text(999) == "999 yds")
    #expect(DistanceText.text(1000) == "0.6 mi")
    #expect(DistanceText.spoken(999) == "999 yards")
    #expect(DistanceText.spoken(1500) == "0.9 miles")
    #expect(DistanceText.spoken(1760 * 1200) == "1200.0 miles")
    #expect(DistanceText.bare(152) == "152" && DistanceText.bare(5000) == "2.8 miles")
    #expect(DistanceText.bareShort(152) == "152" && DistanceText.bareShort(5000) == "2.8 mi")
    // Same switch as the Watch screen.
    #expect(WatchDistance(yards: 1500).spoken == DistanceText.spoken(1500))
}

@Test func farAwayVoiceSaysMilesNotThousandsOfYards() {
    let y = Voice.Yardage(hole: 3, front: 1400, middle: 1450, back: 1500)
    #expect(y.spoken == "Hole 3: 0.8 miles to the green.")
    #expect(y.short == "0.8 mi")

    let far = ShotCallout(shotNumber: 2, shotYards: 3520, isDrive: false, toPin: 8800, playsLike: 8800,
                          front: 8780, back: 8820, club: nil)
    #expect(far.spoken.hasPrefix("Shot 2, 2.0 miles. 5.0 miles to the pin. Front 5.0 miles, back 5.0 miles."))
    #expect(!far.spoken.contains("yards"))
    #expect(far.shortTitle == "Shot 2 · 2.0 mi")

    let near = ShotCallout(shotNumber: 2, shotYards: 162, isDrive: false, toPin: 140, playsLike: 146,
                           front: 128, back: 152, club: nil)
    #expect(near.spoken.hasPrefix("Shot 2, 162 yards. 140 to the pin, plays 146. Front 128, back 152."))
}

@Test func voiceNeverSaysFourDigitYards() {
    // Middle under 1,000 but the back over it: each number follows the rule on its own.
    let y = Voice.Yardage(hole: 5, front: 980, middle: 995, back: 1010)
    #expect(y.spoken.hasPrefix("Hole 5: 995 to the middle, 980 to the front, 0.6 miles to the back."))
    #expect(y.short == "995 · F 980 · B 0.6 mi")
    for yards in [1000, 1759, 1760, 36_731] {
        #expect(!DistanceText.spoken(yards).contains("yard"))
        #expect(DistanceText.text(yards).hasSuffix(" mi"))
    }
}
