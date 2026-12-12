import Foundation

/// Sound check (beta): did the club really hit a ball, and how did it sound? Pure analysis of a short mono buffer
/// (about 1.5 s around the swing) that the Watch keeps only in memory and throws away. Nothing is saved or sent.
///
/// - A real hit is a loud, very short broadband transient lined up (within about ±30 ms) with the motion impact spike.
///   A practice swing has only a "whoosh". Another golfer's hit can have a transient too, but it won't line up with
///   this golfer's motion, so it is ignored.
/// - Grade (heuristics to calibrate, not ground truth): Pure = one crisp transient, fast decay, energy high up;
///   off-centre = harsher, lower-pitched, more ringing (clubface ring below about 3-3.8 kHz); Thin = sharp, thin, clicky;
///   Fat = dull low thud, often two-part or smeared (ground first); Miss = full swing with no transient.
public enum StrikeSound {
    public struct Thresholds: Codable, Equatable, Sendable {
        /// Onset: 1 ms frame energy this many dB above the median of the previous 200 ms...
        public var onsetRiseDB = 18.0
        /// ...and at least this loud (RMS, full scale 1.0).
        public var minPeak = 0.05
        /// The transient must be this close to the motion impact (s).
        public var alignWindow = 0.030
        /// A hit decays 20 dB within this long (s); longer is a whoosh or wind.
        public var maxDecay = 0.060
        /// Share of energy above the split frequency for a "bright" (pure) strike.
        public var brightShare = 0.45
        /// Share below which a strike is "dull" (fat).
        public var dullShare = 0.22
        /// Decay (s) beyond which the face is ringing (off-centre).
        public var ringDecay = 0.030
        /// A second onset this soon after the first (s) makes a two-part (fat) strike.
        public var doubleMin = 0.004, doubleMax = 0.040
        /// Show a grade only at this confidence or more.
        public var showConfidence = 0.7
        public init() {}
    }

    public struct Result: Equatable, Sendable {
        /// A transient lined up with the motion impact.
        public var hit: Bool
        /// Offset of the transient from the motion impact (s), when one was found anywhere in the buffer.
        public var offset: Double?
        public var grade: StrikeGrade?
        public var confidence: Double
        public var features: Features?
    }

    public struct Features: Codable, Equatable, Sendable {
        public var peak: Double
        public var decaySeconds: Double
        /// Share of the transient's energy above about 3.5 kHz.
        public var highShare: Double
        public var twoPart: Bool
        public var riseDB: Double
    }

    /// Analyzes `samples` (mono, -1...1) at `sampleRate`. `impactAt` is the motion impact's time measured from the
    /// buffer's first sample (s). `fullSwing` says a transient was expected (no transient on a full swing = Miss).
    public static func analyze(_ samples: [Float], sampleRate: Double, impactAt: Double, fullSwing: Bool,
                               thresholds th: Thresholds = Thresholds()) -> Result {
        let frame = max(1, Int(sampleRate / 1000))        // 1 ms frames
        let n = samples.count / frame
        guard n > 20 else { return Result(hit: false, offset: nil, grade: nil, confidence: 0, features: nil) }
        var energy = [Double](repeating: 0, count: n)
        for f in 0..<n {
            var e = 0.0
            for i in (f * frame)..<((f + 1) * frame) { let v = Double(samples[i]); e += v * v }
            energy[f] = e / Double(frame)
        }
        func db(_ e: Double) -> Double { 10 * log10(max(e, 1e-12)) }

        // Onsets: big rise over the recent background.
        var onsets: [(frame: Int, rise: Double)] = []
        var f = 5
        while f < n {
            let from = max(0, f - 200)
            let bg = median(Array(energy[from..<f]))
            let rise = db(energy[f]) - db(bg)
            if rise >= th.onsetRiseDB, energy[f].squareRoot() >= th.minPeak {
                onsets.append((f, rise))
                f += 50                                    // one transient, then look again 50 ms later
            } else {
                f += 1
            }
        }
        let impactFrame = impactAt * 1000
        guard let best = onsets.min(by: { abs(Double($0.frame) - impactFrame) < abs(Double($1.frame) - impactFrame) }) else {
            return Result(hit: false, offset: nil, grade: fullSwing ? .miss : nil, confidence: fullSwing ? 0.75 : 0, features: nil)
        }
        let offset = (Double(best.frame) - impactFrame) / 1000
        let aligned = abs(offset) <= th.alignWindow

        // Peak and decay (frames until 20 dB below the peak).
        var pk = best.frame
        for k in best.frame..<min(n, best.frame + 5) where energy[k] > energy[pk] { pk = k }
        let peakE = energy[pk]
        var end = pk
        while end < n - 1, db(energy[end]) > db(peakE) - 20 { end += 1 }
        let decay = Double(end - pk) / 1000
        // Two-part: a second rise soon after the first (ground then ball).
        var twoPart = false
        let a = pk + Int(th.doubleMin * 1000), b = min(n - 1, pk + Int(th.doubleMax * 1000))
        if a < b {
            var lowest = energy[a]
            for k in a...b {
                lowest = min(lowest, energy[k])
                if db(energy[k]) - db(lowest) >= 9, db(energy[k]) >= db(peakE) - 8 { twoPart = true; break }
            }
        }
        // High band share: first difference (a simple high-pass, rising about 6 dB per octave) over the raw energy,
        // across the 5 ms after the onset. With 16 kHz audio the split lands near 3.5 kHz.
        let s0 = best.frame * frame, s1 = min(samples.count, s0 + 5 * frame)
        var hiE = 0.0, allE = 0.0
        if s1 > s0 + 1 {
            for i in (s0 + 1)..<s1 {
                let v = Double(samples[i]), d = Double(samples[i] - samples[i - 1])
                allE += v * v; hiE += d * d / 4
            }
        }
        let highShare = allE > 0 ? min(1, hiE / allE) : 0
        let features = Features(peak: peakE.squareRoot(), decaySeconds: decay, highShare: highShare, twoPart: twoPart,
                                riseDB: best.rise)

        guard aligned, decay <= th.maxDecay else {
            // Something else's sound (another golfer, a cart): not this golfer's strike.
            return Result(hit: false, offset: offset, grade: fullSwing ? .miss : nil, confidence: fullSwing ? 0.6 : 0,
                          features: features)
        }
        let grade: StrikeGrade
        var conf = 0.6 + min(0.3, (best.rise - th.onsetRiseDB) / 60)
        if twoPart || highShare < th.dullShare {
            grade = .fat; conf += twoPart && highShare < th.dullShare ? 0.1 : 0
        } else if decay > th.ringDecay {
            grade = .good; conf -= 0.1                  // off-centre: rings longer, lower
        } else if highShare >= th.brightShare && decay <= th.ringDecay / 2 && features.peak < th.minPeak * 3 {
            grade = .thin                               // very bright, very short, but not loud: clicky
        } else if highShare >= th.brightShare {
            grade = .pure
        } else {
            grade = .good
        }
        return Result(hit: true, offset: offset, grade: grade, confidence: min(1, conf), features: features)
    }

    /// The grade to show, or nil when not confident enough (the screen then shows none).
    public static func shownGrade(_ r: Result, thresholds th: Thresholds = Thresholds()) -> StrikeGrade? {
        r.confidence >= th.showConfidence ? r.grade : nil
    }

    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 1e-12 }
        let s = v.sorted()
        return s[s.count / 2]
    }
}
