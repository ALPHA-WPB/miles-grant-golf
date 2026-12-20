import SwiftUI
import AVFoundation

/// The owner's opening scene, drawn natively (owner's design, docs/claude/opening-scene-reference.js): the course
/// photo, clouds drifting one screen every 25 s inside the sky, the pond's fountain (jet, mist, loose droplets),
/// ripples spreading over the water, and up to three birds. Reduce Motion shows one still frame.
struct OpeningSceneView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let course = Bundle.main.url(forResource: "course", withExtension: "jpg").flatMap { UIImage(contentsOfFile: $0.path) }
    private static let cloud = Bundle.main.url(forResource: "cloud", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) }

    var body: some View {
        GeometryReader { geo in
            if reduceMotion {
                Canvas { ctx, size in OpeningScene.render(&ctx, size: size, time: 7, moving: false, course: Self.course, cloud: Self.cloud) }
            } else {
                TimelineView(.animation) { tl in
                    Canvas { ctx, size in
                        OpeningScene.render(&ctx, size: size, time: tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600),
                                            moving: true, course: Self.course, cloud: Self.cloud)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

enum OpeningScene {
    private static let span = 1600.0, depth = 1000.0, tau = Double.pi * 2
    private static func wrap(_ v: Double, _ r: Double) -> Double { (v.truncatingRemainder(dividingBy: r) + r).truncatingRemainder(dividingBy: r) }
    private static func seeded(_ n: Double) -> Double { let x = sin((n + 1) * 127.1) * 43758.5453; return x - floor(x) }

    private struct Cloud { var offset, altitude, size, opacity: Double }
    private static let clouds = [Cloud(offset: 0.02, altitude: 0.07, size: 0.46, opacity: 0.68), Cloud(offset: 0.33, altitude: 0.135, size: 0.30, opacity: 0.42),
                                 Cloud(offset: 0.62, altitude: 0.045, size: 0.52, opacity: 0.61), Cloud(offset: 0.86, altitude: 0.19, size: 0.28, opacity: 0.38)]
    private struct Bird { var left: Bool; var phase, flutter, altitude, period, size: Double }
    private static let birds = [Bird(left: false, phase: 0.17, flutter: 0.55, altitude: 0.26, period: 15, size: 1.06),
                                Bird(left: true, phase: 0.49, flutter: 0.22, altitude: 0.33, period: 23, size: 0.66),
                                Bird(left: false, phase: 0.78, flutter: 0.06, altitude: 0.39, period: 32, size: 0.37)]
    private static let fountain = CGPoint(x: 1016, y: 654)
    private struct Drop { var phase, life, height, spread, nozzle: Double; var layer: Int }
    private static let water: [Drop] = (0..<850).map { i in
        let inner = i < 375, s = Double(i * 7), sweep = 2 * seeded(s + 1) - 1
        return Drop(phase: seeded(s), life: 1.45 + seeded(s + 2) * (inner ? 0.47 : 0.79),
                    height: (inner ? 144 : 96) + seeded(s + 3) * (inner ? 42 : 102),
                    spread: sweep * (inner ? 18 + 13 * seeded(s + 4) : 58 + 73 * seeded(s + 4)),
                    nozzle: (2 * seeded(s + 5) - 1) * (inner ? 6.5 : 4), layer: Int(seeded(s + 6) * 4))
    }
    private static let shoreline: [CGPoint] = [[45, 609], [300, 608], [660, 609], [1110, 606], [1485, 609], [1512, 632], [1514, 680], [1488, 707],
        [1437, 718], [1100, 724], [820, 721], [600, 721], [298, 719], [251, 675], [190, 689], [156, 716], [43, 713], [47, 672]].map { CGPoint(x: $0[0], y: $0[1]) }
    private static let sky: [CGPoint] = [[170, 0], [1450, 0], [1390, 175], [1340, 282], [1310, 333], [1190, 330], [1020, 347], [890, 340], [690, 328],
        [590, 305], [490, 280], [402, 268], [325, 266], [260, 230], [245, 143], [170, 143]].map { CGPoint(x: $0[0], y: $0[1]) }

    /// Fills the screen with the photo, keeping the fountain side in view (the design's 0.64 horizontal anchor).
    static func cover(_ size: CGSize, _ img: CGSize) -> CGRect {
        let fit = max(size.width / img.width, size.height / img.height)
        let w = img.width * fit, h = img.height * fit
        return CGRect(x: (size.width - w) * 0.64, y: (size.height - h) / 2, width: w, height: h)
    }

    static func render(_ ctx: inout GraphicsContext, size: CGSize, time: Double, moving: Bool, course: UIImage?, cloud: UIImage?) {
        guard let course else { ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(MG.deep)); return }
        let vp = cover(size, course.size)
        ctx.draw(Image(uiImage: course), in: vp)
        let t = moving ? time : 7
        if let cloud {
            var c = ctx
            var p = Path()
            for (i, pt) in sky.enumerated() {
                let q = CGPoint(x: vp.minX + pt.x * vp.width / span, y: vp.minY + pt.y * vp.height / depth)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            c.clip(to: p)
            let img = Image(uiImage: cloud)
            for b in clouds {
                let w = size.width * b.size, h = w * 0.27
                let x = wrap(b.offset + t / 25, 1) * size.width
                let y = size.height * b.altitude - h * 0.48
                c.opacity = b.opacity
                c.draw(img, in: CGRect(x: x - w / 2, y: y, width: w, height: h))
                if x - w / 2 < 0 { c.draw(img, in: CGRect(x: x + size.width - w / 2, y: y, width: w, height: h)) }
                if x + w / 2 > size.width { c.draw(img, in: CGRect(x: x - size.width - w / 2, y: y, width: w, height: h)) }
            }
        }
        var s = ctx
        s.translateBy(x: vp.minX, y: vp.minY)
        s.scaleBy(x: vp.width / span, y: vp.height / depth)
        pond(&s, t)
        drawFountain(&s, t)
        if moving { flight(&ctx, size, time) }
    }

    private static func pond(_ ctx: inout GraphicsContext, _ time: Double) {
        var c = ctx
        var shore = Path()
        shore.addLines(shoreline)
        shore.closeSubpath()
        c.clip(to: shore)
        c.fill(Path(CGRect(x: 0, y: 607, width: span, height: 119)), with: .color(Color(red: 0, green: 0.4, blue: 0.8).opacity(0.12)))
        for i in 0..<6 {
            let age = wrap(time / 3.6 + Double(i) / 6, 1)
            let r = 7 + 155 * age
            let o = sin(.pi * age) * (1 - age) * 0.69
            c.stroke(Path(ellipseIn: CGRect(x: fountain.x - r, y: fountain.y + 1 - r * 0.19, width: 2 * r, height: 2 * r * 0.19)),
                     with: .color(Color(red: 0.635, green: 0.875, blue: 0.976).opacity(o)), lineWidth: 2.05 - 0.73 * age)
            let r2 = r + 2
            c.stroke(Path(ellipseIn: CGRect(x: fountain.x - r2, y: fountain.y + 2.4 - r2 * 0.19, width: 2 * r2, height: 2 * r2 * 0.19)),
                     with: .color(Color(red: 0.078, green: 0.263, blue: 0.384).opacity(o * 0.55)), lineWidth: 1)
        }
    }

    private static func drawFountain(_ ctx: inout GraphicsContext, _ time: Double) {
        var c = ctx
        c.translateBy(x: fountain.x, y: fountain.y)
        let foam = Color(red: 0.878, green: 0.961, blue: 1)
        for i in 0..<28 {
            let d = Double(i)
            let age = wrap(time * 0.85 + seeded(d + 8900), 1)
            let side = 2 * seeded(d + 8930) - 1, front = 2 * seeded(d + 9000) - 1
            let w = 5 + age * 8, h = 1 + age * 1.3
            c.fill(Path(ellipseIn: CGRect(x: side * (12 + age * 45) - w, y: front * (4 + age * 7) - h, width: 2 * w, height: 2 * h)),
                   with: .color(foam.opacity(0.23 * (1 - age))))
        }
        let spray = Color(red: 0.918, green: 0.976, blue: 1)
        for i in 0..<12 {
            let d = Double(i)
            let age = wrap(time * 2.3 + d / 12, 1)
            let w = 4 + 2 * age, h = 2.4 + 2.8 * age
            c.fill(Path(ellipseIn: CGRect(x: (2 * seeded(d + 9200) - 1) * (3 + 8 * age) - w, y: -26 * age - h, width: 2 * w, height: 2 * h)),
                   with: .color(spray.opacity(0.25 * (1 - age))))
        }
        let mist = Color(red: 0.902, green: 0.961, blue: 0.984)
        for i in 0..<108 {
            let seed = 10000 + Double(i) * 5
            let age = wrap(time / (1.3 + seeded(seed + 1) * 0.6) + seeded(seed), 1)
            let crest = 139 + 46 * seeded(seed + 2)
            let spread = (2 * seeded(seed + 3) - 1) * (9 + 25 * seeded(seed + 4))
            let x = spread * age + 3 * age * age
            let y = -4 * crest * age * (1 - age)
            let fade = min(1, age * 25, (1 - age) * 24)
            let o = fade * (0.11 + 0.085 * seeded(seed + 2))
            let w = 3.1 + age * 3, h = 3.8 + abs(0.5 - age) * 5.2
            c.fill(Path(ellipseIn: CGRect(x: x - w, y: y - h, width: 2 * w, height: 2 * h)), with: .color(mist.opacity(o)))
        }
        var layers = [Path(), Path(), Path(), Path()]
        for d in water {
            let p = wrap(time / d.life + d.phase, 1)
            if p < 0.035 || p > 0.984 { continue }
            let trail = min(0.019, p * 0.46), back = p - trail
            let x = d.nozzle + d.spread * p + 5 * p * p, y = -4 * d.height * p * (1 - p)
            let px = d.nozzle + d.spread * back + 5 * back * back, py = -4 * d.height * back * (1 - back)
            layers[d.layer].move(to: CGPoint(x: px, y: py))
            layers[d.layer].addLine(to: CGPoint(x: x, y: y))
        }
        let weights: [(Double, Double)] = [(2.5, 0.26), (1.95, 0.43), (1.46, 0.60), (1.02, 0.77)]
        let drop = Color(red: 0.918, green: 0.973, blue: 1)
        for (i, path) in layers.enumerated() {
            c.stroke(path, with: .color(drop.opacity(weights[i].1)), style: StrokeStyle(lineWidth: weights[i].0, lineCap: .butt))
        }
    }

    private static func flight(_ ctx: inout GraphicsContext, _ size: CGSize, _ time: Double) {
        let scale = min(1.25, max(0.85, size.width / 950))
        for b in birds {
            let p = wrap(time / b.period + b.phase, 1)
            let x = b.left ? size.width + 30 - p * (size.width + 60) : -30 + p * (size.width + 60)
            let y = (b.altitude + 0.036 * sin(p * tau + b.phase * 3)) * size.height
            let flap = sin(time * (7 + b.flutter * 5) + b.phase * 7)
            var c = ctx
            c.translateBy(x: x, y: y)
            c.scaleBy(x: scale * b.size * (b.left ? -1 : 1), y: scale * b.size)
            c.rotate(by: .radians(-0.12 + 0.16 * sin(p * tau)))
            var path = Path()
            for side in [-1.0, 1.0] {
                path.move(to: CGPoint(x: 0, y: 1))
                path.addQuadCurve(to: CGPoint(x: 13 * side, y: -2 - flap * 8), control: CGPoint(x: 5 * side, y: -4 - flap * 6))
                path.addQuadCurve(to: CGPoint(x: 1.5 * side, y: 2.1), control: CGPoint(x: 8 * side, y: 1 - flap * 5))
                path.closeSubpath()
            }
            path.addEllipse(in: CGRect(x: -2.5, y: -0.5, width: 8, height: 3))
            c.fill(path, with: .color(Color(red: 0.976, green: 0.988, blue: 1)))
        }
    }
}

/// The app's sounds (owner, list 4 items 2 and 3; made by ios/tools/make_sounds.py). All follow the Sound on/off pill.
/// They play with the playback session mixed with other audio, so "Sound on" is heard even with the ring switch on
/// silent (the owner's bug: turning Sound on played nothing) and music keeps playing.
@MainActor
enum OpeningSound {
    private static var players: [String: AVAudioPlayer] = [:]
    private static var loop: AVAudioPlayer?
    static var enabled: Bool { UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true }
    /// The app is open on screen (scenePhase .active). Owner, 2026-12-20: no sound at all otherwise, including the
    /// opening screen's fountain and birds after the screen dims, locks or the app goes to the background.
    private(set) static var onScreen = UIApplication.shared.applicationState == .active
    /// The fountain was asked for (the opening screen is showing); it resumes when the app is back on screen.
    private static var loopWanted = false

    /// Called from the app's scenePhase: off the screen, every sound stops at once and none can start.
    static func setOnScreen(_ on: Bool) {
        onScreen = on
        if on {
            if loopWanted && enabled { session(); loop?.play() }
        } else {
            loop?.pause()
            for p in players.values where p.isPlaying { p.stop() }
            Speech.shared.stop()
            TourVoice.shared.stop()
        }
        #if DEBUG
        NSLog("MGGSOUND onScreen %d fountain %d", on ? 1 : 0, (loop?.isPlaying ?? false) ? 1 : 0)
        #endif
    }

    private static func player(_ name: String) -> AVAudioPlayer? {
        if let p = players[name] { return p }
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
        p.prepareToPlay()
        players[name] = p
        return p
    }

    private static func session() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playback { try? s.setCategory(.playback, options: [.mixWithOthers]) }
        try? s.setActive(true)
    }

    static func play(_ name: String, volume: Float = 1) {
        guard enabled, onScreen, let p = player(name) else { return }
        session()
        p.volume = volume
        p.currentTime = 0
        p.play()
    }

    /// The fountain under the opening picture, looping quietly until stopLoop().
    static func startLoop(_ name: String, volume: Float) {
        loopWanted = true
        guard enabled, let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return }
        if loop == nil { loop = try? AVAudioPlayer(contentsOf: url) }
        loop?.numberOfLoops = -1
        loop?.volume = volume
        guard onScreen else { return }
        session()
        loop?.play()
    }

    static func stopLoop() { loopWanted = false; loop?.stop() }

    /// Opening-screen birds: a short chirp after 12 s, then 15 s, 12 s… cycling birds A, B, C. Cancel the task to stop.
    static func birds() async {
        var i = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(i % 2 == 0 ? 12 : 15))
            if Task.isCancelled { return }
            play(["bird_a", "bird_b", "bird_c"][i % 3], volume: 0.7)
            i += 1
        }
    }

    /// The opening picture's ambience: fountain plus birds, while `active`.
    static func ambience(_ on: Bool) {
        if on { startLoop("fountain", volume: 0.45) } else { stopLoop() }
    }
}

/// Tap sounds for buttons (owner, list 4 item 3).
enum TapSound: String {
    case click, tab, mapbutton, shot, whoosh
}

/// Looks like a plain button and plays its sound when it fires.
struct TapSoundStyle: PrimitiveButtonStyle {
    var sound: TapSound = .click
    init(_ sound: TapSound = .click) { self.sound = sound }
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            OpeningSound.play(sound.rawValue, volume: sound == .whoosh ? 0.8 : 0.55)
            configuration.trigger()
        } label: { configuration.label }
        .buttonStyle(.plain)
    }
}

extension View {
    func tapSound(_ s: TapSound = .click) -> some View { buttonStyle(TapSoundStyle(s)) }
}
