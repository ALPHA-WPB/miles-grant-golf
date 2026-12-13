import Foundation

/// Which kind of tree stands where, and how big it is drawn: the website's tree set (src/components/trees.js) in
/// numbers, shared by the iPhone's 3D drawing and the fly-through planner so the camera always misses what is drawn.
/// Picks come from the tree's position (`rand`, the website's treeRand), so a tree looks the same from every hole
/// and on both the website and the phone.
public enum TreeForms {
    /// 0..1 from a position (to a millionth of a degree) and a salt: the website's `treeRand`, bit for bit.
    public static func rand(_ lng: Double, _ lat: Double, _ salt: Int) -> Double {
        func i32(_ x: Double) -> UInt32 { UInt32(bitPattern: Int32(truncatingIfNeeded: Int64((x + 0.5).rounded(.down)))) }
        var h = (i32(lng * 1e6) &* 0x9E37_79B1) ^ (i32(lat * 1e6) &* 0x85EB_CA77)
            ^ (UInt32(bitPattern: Int32(truncatingIfNeeded: salt) &+ 1) &* 0xC2B2_AE3D)
        h ^= h >> 15; h = h &* 0x2C1B_3C6D; h ^= h >> 12; h = h &* 0x297A_2D39; h ^= h >> 15
        return Double(h) / 4_294_967_296
    }

    // MARK: Palms

    public enum Palm: String, CaseIterable, Sendable {
        case sabal, coconut, queen, royal, washingtonia, date, foxtail, bismarck, christmas
    }

    /// A palm kind's numbers (the website's PALMS table): how common it is, how its height spreads when it was never
    /// measured, and the reach of its crown.
    public struct PalmSpec: Sendable {
        public var name: String
        public var share, tall, short: Double
        public var hMul: ClosedRange<Double>
        public var size: ClosedRange<Double>
        public var fan: Bool
        /// Frond length (feather) or stalk + leaf (fan), meters before the size factor.
        public var reach: Double
        /// How far the lowest (old or dead) fronds hang below the top of the trunk, meters before the size factor.
        public var droop: Double
    }

    public static func spec(_ p: Palm) -> PalmSpec {
        switch p {
        case .sabal: PalmSpec(name: "Cabbage palm", share: 26, tall: 1, short: 1.5, hMul: 0.6...1.15, size: 0.85...1.15, fan: true, reach: 2.8, droop: 2.2)
        case .coconut: PalmSpec(name: "Coconut palm", share: 18, tall: 1.5, short: 0.6, hMul: 0.85...1.45, size: 0.9...1.15, fan: false, reach: 4.6, droop: 4.0)
        case .queen: PalmSpec(name: "Queen palm", share: 16, tall: 1, short: 0.5, hMul: 0.85...1.3, size: 0.9...1.15, fan: false, reach: 4.2, droop: 4.2)
        case .royal: PalmSpec(name: "Royal palm", share: 10, tall: 3, short: 0.2, hMul: 1.15...1.7, size: 0.95...1.2, fan: false, reach: 4.0, droop: 3.2)
        case .washingtonia: PalmSpec(name: "Mexican fan palm", share: 8, tall: 4, short: 0, hMul: 1.3...1.95, size: 0.85...1.1, fan: true, reach: 2.4, droop: 3.4)
        case .date: PalmSpec(name: "Date palm", share: 8, tall: 0.3, short: 2, hMul: 0.6...0.95, size: 0.9...1.15, fan: false, reach: 3.2, droop: 2.4)
        case .foxtail: PalmSpec(name: "Foxtail palm", share: 6, tall: 0.5, short: 1, hMul: 0.75...1.1, size: 0.9...1.1, fan: false, reach: 3.1, droop: 2.6)
        case .bismarck: PalmSpec(name: "Bismarck palm", share: 4, tall: 0.2, short: 3, hMul: 0.55...0.9, size: 0.9...1.15, fan: true, reach: 3.9, droop: 2.4)
        case .christmas: PalmSpec(name: "Christmas palm", share: 4, tall: 0, short: 4, hMul: 0.5...0.72, size: 0.9...1.1, fan: false, reach: 2.0, droop: 1.5)
        }
    }

    /// Which palm stands here (the website's palmKind): half take the kind of their ~24 m grove, the rest their own.
    public static func palmKind(lng: Double, lat: Double, height h0: Double) -> Palm {
        let kinds = Palm.allCases
        let weights = kinds.map { k -> Double in
            let s = spec(k)
            return s.share * (h0 >= 9.5 ? s.tall : h0 < 6 ? s.short : 1)
        }
        let total = weights.reduce(0, +)
        func pick(_ u: Double) -> Palm {
            var x = u * total
            for (i, w) in weights.enumerated() { x -= w; if x <= 0 { return kinds[i] } }
            return kinds[0]
        }
        if rand(lng, lat, 31) < 0.5 {
            let gx = (lng * 4100 + 0.5).rounded(.down), gy = (lat * 4600 + 0.5).rounded(.down)
            return pick(rand(gx / 1e6, gy / 1e6, 77))
        }
        return pick(rand(lng, lat, 32))
    }

    // MARK: Broadleaf

    public enum Broadleaf: String, CaseIterable, Sendable {
        case oak_round, oak_spread, banyan, upright, vase, ball, seagrape, pine, oak_tall

        public var name: String {
            switch self {
            case .oak_round: "Live oak"
            case .oak_spread: "Spreading live oak"
            case .banyan: "Banyan"
            case .upright: "Mahogany"
            case .vase: "Gumbo limbo"
            case .ball: "Black olive"
            case .seagrape: "Sea grape"
            case .pine: "Pine"
            case .oak_tall: "Laurel oak"
            }
        }

        /// Where the leaves start, as a share of the tree's height.
        public var crownStart: Double {
            switch self {
            case .oak_round: 0.32
            case .oak_spread: 0.28
            case .banyan: 0.26
            case .upright: 0.42
            case .vase: 0.38
            case .ball: 0.3
            case .seagrape: 0.12
            case .pine: 0.5
            case .oak_tall: 0.42
            }
        }
    }

    /// Which broadleaf form suits a tree of crown radius r and height h (meters): the website's broadleafForm.
    public static func broadleafForm(lng: Double, lat: Double, radius r: Double, height h: Double) -> Broadleaf {
        let u = rand(lng, lat, 41), slim = h / (2 * r)
        if r >= 6.5 { return u < 0.6 ? .banyan : .oak_spread }
        if slim >= 1.6 && h >= 8 { return u < 0.7 ? .pine : .upright }
        if r >= 4.5 { return u < 0.38 ? .oak_spread : u < 0.7 ? .oak_round : u < 0.85 ? .oak_tall : .upright }
        if r >= 3 {
            if slim > 1.15 { return u < 0.45 ? .upright : u < 0.8 ? .oak_tall : .pine }
            return u < 0.36 ? .oak_round : u < 0.56 ? .oak_tall : u < 0.72 ? .vase : u < 0.88 ? .upright : .oak_spread
        }
        if slim > 1.4 { return u < 0.5 ? .upright : u < 0.8 ? .oak_tall : .pine }
        return u < 0.32 ? .ball : u < 0.56 ? .seagrape : u < 0.76 ? .vase : .oak_round
    }

    // MARK: Size as drawn

    /// One tree as the phone draws it: kind, height, crown reach and where the crown starts (meters above its base).
    public struct Drawn: Sendable {
        public var palm: Palm?
        public var form: Broadleaf?
        public var height: Double
        public var crownRadius: Double
        public var crownBottom: Double
        /// Palms: the crown's size factor (frond lengths are multiplied by it).
        public var size: Double
        public var trunkRadius: Double
    }

    /// The drawn size of a tree from its data (`h`, `r`, `type`). Palms whose height was never measured (7.0, 7.8 or
    /// 8.6 m in the data) spread over their kind's range; measured ones keep their height to within 4 %.
    public static func drawn(lng: Double, lat: Double, height: Double?, radius: Double?, palm: Bool) -> Drawn {
        let h0 = max(2, height ?? 6), r0 = max(0.8, radius ?? 2)
        func R(_ s: Int) -> Double { rand(lng, lat, s) }
        if palm {
            let kind = palmKind(lng: lng, lat: lat, height: h0)
            let s = spec(kind)
            let guessed = [7.0, 7.8, 8.6].contains { abs(h0 - $0) < 0.01 }
            let h = h0 * (guessed ? s.hMul.lowerBound + (s.hMul.upperBound - s.hMul.lowerBound) * R(34) : 0.96 + 0.08 * R(34))
            let size = (s.size.lowerBound + (s.size.upperBound - s.size.lowerBound) * R(37)) * min(1.2, max(0.8, (h / 7.5).squareRoot()))
            let reach = s.reach * size
            return Drawn(palm: kind, form: nil, height: h, crownRadius: reach * 0.95,
                         crownBottom: max(0.5, h - s.droop * size), size: size, trunkRadius: 0.35)
        }
        let form = broadleafForm(lng: lng, lat: lat, radius: r0, height: h0)
        return Drawn(palm: nil, form: form, height: h0, crownRadius: r0 * 1.05, crownBottom: h0 * form.crownStart, size: 1,
                     trunkRadius: form == .banyan ? r0 * 0.5 : max(0.25, r0 * 0.1))   // a banyan's prop roots stand under its dome
    }
}
