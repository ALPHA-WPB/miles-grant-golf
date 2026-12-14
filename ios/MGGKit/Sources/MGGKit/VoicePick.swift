import Foundation

/// Which installed voice the Watch speaks with (owner, 2026-12-14: ONE voice everywhere, a British male, never
/// switching between male and female). The same rule as the iPhone's VoiceChoice: the best en-GB male voice
/// (Premium, then Enhanced, then standard; Daniel or Arthur first). If the watch has no en-GB male voice, fall back to
/// any en-GB voice, then any English voice, and say so (the Watch logs it). Pure, so it can be tested without
/// AVFoundation's voice list.
public enum VoicePick {
    /// British male names Apple ships, best first (the iPhone's list).
    public static let preferred = ["Daniel", "Arthur", "Oliver", "Malcolm", "Jamie"]

    public enum Gender: Sendable { case male, female, unspecified }
    public enum Quality: Int, Comparable, Sendable {
        case premium = 0, enhanced = 1, standard = 2
        public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    }

    /// One installed voice, as AVSpeechSynthesisVoice describes it.
    public struct Candidate: Equatable, Sendable {
        public var id: String
        public var name: String
        public var language: String
        public var gender: Gender
        public var quality: Quality
        public var novelty: Bool
        public init(id: String, name: String, language: String, gender: Gender, quality: Quality, novelty: Bool = false) {
            self.id = id; self.name = name; self.language = language; self.gender = gender; self.quality = quality
            self.novelty = novelty
        }
    }

    /// How good the pick is: only `.britishMale` is what the owner asked for.
    public enum Tier: String, Sendable { case britishMale, britishOther, englishOther }

    public struct Choice: Equatable, Sendable {
        public var id: String
        public var name: String
        public var tier: Tier
    }

    public static func isBritishMale(_ c: Candidate) -> Bool { c.language == "en-GB" && c.gender == .male && !c.novelty }

    /// The voice to use, or nil if the watch has no English voice at all (then the system default speaks).
    public static func choose(_ all: [Candidate]) -> Choice? {
        let usable = all.filter { !$0.novelty }
        func best(_ cs: [Candidate]) -> Candidate? {
            func name(_ c: Candidate) -> Int { preferred.firstIndex { c.name.hasPrefix($0) } ?? preferred.count }
            // A male voice beats an unspecified one beats a female one, within the same language group.
            func g(_ c: Candidate) -> Int { c.gender == .male ? 0 : c.gender == .unspecified ? 1 : 2 }
            return cs.min { (g($0), $0.quality.rawValue, name($0), $0.name) < (g($1), $1.quality.rawValue, name($1), $1.name) }
        }
        if let c = best(usable.filter(isBritishMale)) { return Choice(id: c.id, name: c.name, tier: .britishMale) }
        if let c = best(usable.filter { $0.language == "en-GB" }) { return Choice(id: c.id, name: c.name, tier: .britishOther) }
        if let c = best(usable.filter { $0.language.hasPrefix("en") }) { return Choice(id: c.id, name: c.name, tier: .englishOther) }
        return nil
    }
}
