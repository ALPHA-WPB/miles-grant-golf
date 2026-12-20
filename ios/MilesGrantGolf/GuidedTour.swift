import SwiftUI
import AVFoundation
import ActivityKit
import CoreLocation
import UserNotifications
import MGGKit

/// The guided tour (owner, 2026-12-13 redo): it opens on "What would you like to learn?" with topics, or everything
/// (about five minutes). Every step draws a moving arrow from the card to the exact button and flashes a border
/// around it; the card is solid so nothing shows through its text or buttons. Screens mark their parts with
/// `.tourTarget("swing")` and so on. Some steps act on the Play screen (a demo measurement, View from here, the
/// forecast) through `.mggTourAction`. Each step is read out in the chosen voice.
struct TourStep: Identifiable, Equatable {
    var id: String
    var topic: TourTopic
    /// Parts to point at; the first ones on screen get arrows. Empty: a picture or permissions card in the middle.
    var targets: [String] = []
    var title: String
    var text: String
    /// A picture in the card (asset name).
    var image: String? = nil
    /// Sent to the Play screen when the step opens (see PlayScreen.tourAction).
    var action: String? = nil
    var permissions = false
    /// The step shows something on the hole itself: a lighter dim so it can be seen.
    var showsHole = false
    /// Keep the card at the bottom (View from here: the view fills the middle of the screen).
    var cardBottom = false
}

enum TourTopic: String, CaseIterable, Identifiable {
    case start = "Getting started"
    case shot = "Measuring a shot"
    case measure = "Tap to measure"
    case holes = "Changing holes"
    case scoring = "Scoring"
    case buttons = "Map buttons"
    case weather = "Weather & radar"
    case distances = "Distances"
    case pin = "Setting the pin"
    case fly = "Fly-through & angle"
    case lock = "Lock Screen"
    case account = "Your account"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .start: "hand.wave.fill"
        case .shot: "figure.golf"
        case .measure: "hand.tap.fill"
        case .holes: "arrow.left.arrow.right"
        case .scoring: "list.clipboard.fill"
        case .buttons: "square.grid.2x2.fill"
        case .weather: "cloud.sun.rain.fill"
        case .distances: "ruler.fill"
        case .pin: "flag.fill"
        case .fly: "play.circle.fill"
        case .lock: "lock.iphone"
        case .account: "person.crop.circle.fill"
        }
    }
}

enum Tour {
    static let steps: [TourStep] = [
        TourStep(id: "permissions", topic: .start, title: "Allow what the app needs",
                 text: "Location (While Using the App) gives your distances, and keeps them on the Lock Screen during a round. Notifications warn you about lightning. Motion lets you look around in View from here. Live Activities put your yardage on the Lock Screen. Tap a button below, or change them any time in iPhone Settings.",
                 permissions: true),
        TourStep(id: "swing", topic: .shot, targets: ["swing"], title: "Measure every shot",
                 text: "Tap this big button just before you swing: it marks where your ball is. Walk to your ball and tap it again. You'll see and hear how far it went and what's left to the pin, and it's ready for your next shot."),
        TourStep(id: "overview", topic: .measure, targets: ["map"], title: "The whole hole",
                 text: "This is the whole hole from above: the tee at the bottom, the green at the top. You can tap anywhere on it to measure.",
                 action: "overview", showsHole: true),
        TourStep(id: "measure", topic: .measure, targets: ["tapspot", "rangefinder"], title: "Tap to measure",
                 text: "Tap a spot, like this one on the fairway. The box shows how far it is from the tee, or from you once you're on the hole, and what it leaves you to the pin. Tap the X to clear it.",
                 action: "measure", showsHole: true),
        TourStep(id: "viewfrom", topic: .measure, targets: ["viewfrom"], title: "View from here",
                 text: "Tap View from here to stand on that spot and look at the green, like this. Turn or tilt your phone to look around. It goes back to the whole hole by itself, or tap Close view.",
                 action: "viewFrom", showsHole: true, cardBottom: true),
        TourStep(id: "holes", topic: .holes, targets: ["holeprev", "holenext", "holechange"], title: "Change holes",
                 text: "Use the arrows at the top to go to the previous or next hole, or tap the hole name to pick any hole. When you walk to the next tee, the app offers to move you on."),
        TourStep(id: "inhole", topic: .scoring, targets: ["inhole"], title: "In the hole",
                 text: "When your ball drops, tap In the hole. Fix the count with minus and plus first if it's off. Your score is saved and you move to the next tee."),
        TourStep(id: "scorecard", topic: .scoring, targets: ["scorecard"], title: "Your scorecard",
                 text: "The Scorecard tab shows every hole, your putts and your shots. Finish your round there to see your summary."),
        TourStep(id: "slope", topic: .buttons, targets: ["slope"], title: "Green slope",
                 text: "Slope shows which way the green falls: colours for how steep, arrows pointing downhill. It comes on by itself near the green. Tap to show or hide it."),
        TourStep(id: "sound", topic: .buttons, targets: ["sound"], title: "Sound",
                 text: "Turns the spoken distances on or off. Choose the voice you like in Me, under Voice."),
        TourStep(id: "sat", topic: .buttons, targets: ["sat"], title: "Satellite or 3D",
                 text: "Switches between the satellite photo and the 3D hole. The button shows the view you'll switch to."),
        TourStep(id: "help", topic: .buttons, targets: ["help"], title: "Help",
                 text: "Opens how the app works, and this tour, any time."),
        TourStep(id: "weathertab", topic: .weather, targets: ["weather"], title: "Weather tab",
                 text: "The Weather tab has the full forecast, wind, the rain radar and lightning around the course."),
        TourStep(id: "radar", topic: .weather, targets: ["radar"], title: "Radar",
                 text: "Tap Radar for a satellite view of the area with the live rain radar for the last hour, and any lightning. The course is the gold dot.",
                 image: "TourRadar"),
        TourStep(id: "rain", topic: .weather, targets: ["rain"], title: "When it will rain",
                 text: "How long until rain is expected at the course: Now, in minutes, or in hours."),
        TourStep(id: "wind", topic: .weather, targets: ["wind"], title: "Wind",
                 text: "Wind speed in miles per hour. The arrow points the way the wind is blowing, and turns as you turn your phone."),
        TourStep(id: "temp", topic: .weather, targets: ["forecast"], title: "Temperature",
                 text: "The Feels button shows what it feels like now. Tap it, or the wind or rain, to see the next 6 hours like this: temperature, rain chance and wind.",
                 action: "forecast", cardBottom: true),
        TourStep(id: "topin", topic: .distances, targets: ["topin"], title: "Distance to the pin",
                 text: "The big number is yards to today's pin from where you stand, from your phone's GPS."),
        TourStep(id: "frontback", topic: .distances, targets: ["frontback"], title: "Front and back",
                 text: "F is the front edge of the green and B the back edge, so you know how much green you have to work with."),
        TourStep(id: "playslike", topic: .distances, targets: ["playslike"], title: "Plays like",
                 text: "What the shot really plays after wind, temperature and the rise or fall to the green. Tap it to see why. It's off in Tournament mode."),
        TourStep(id: "pin", topic: .pin, targets: ["setpin", "pinrequest"], title: "Pin moved?",
                 text: "If you notice the pin has moved, stand right over the cup. On the green, tap Pin moved? Request new pin and hold still: the phone measures the spot twice to check it. It's sent to us to confirm, then everyone gets the new pin.",
                 action: "pin"),
        TourStep(id: "fly", topic: .fly, targets: ["fly"], title: "Fly-through",
                 text: "Replays the flight down the hole, from the tee over the fairway to the green, then shows the whole hole."),
        TourStep(id: "angle", topic: .fly, targets: ["angle"], title: "Angle",
                 text: "Changes how you look at the hole: Top, Standard, Low and Ground. Pinch to zoom, drag to move, and use two fingers to turn and tilt."),
        TourStep(id: "lock", topic: .lock, title: "On your Lock Screen",
                 text: "During a round your hole, yardage and wind stay on the Lock Screen. Tap the button there before you swing and again at your ball, without unlocking: it shows and says how far you hit it and what's left.",
                 image: "TourLockScreen"),
        TourStep(id: "me", topic: .account, targets: ["me"], title: "Me: your account",
                 text: "Everything about you: member or guest, handicap, tees, club tracking, green slope, Tournament mode (hides plays-like and club suggestions), voice, alerts, your Apple Watch, round history and friends. Tap any of them to change it. You can sign out or delete your account there too."),
    ]

    static func steps(for topic: TourTopic) -> [TourStep] { steps.filter { $0.topic == topic } }

    static var todayKey: String { Date().formatted(.iso8601.year().month().day()) }

    /// Ask at most once a day, unless "Don't ask again" was ticked.
    static var shouldAsk: Bool {
        let d = UserDefaults.standard
        return !d.bool(forKey: "tourNever") && d.string(forKey: "tourAskedDay") != todayKey
    }

    static func markAsked(never: Bool) {
        UserDefaults.standard.set(todayKey, forKey: "tourAskedDay")
        if never { UserDefaults.standard.set(true, forKey: "tourNever") }
    }
}

extension Notification.Name {
    /// A tour step asks the Play screen to show something (object: the action name).
    static let mggTourAction = Notification.Name("mggTourAction")
}

struct TourTargetKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func tourTarget(_ id: String) -> some View {
        // Transform, not set: a marked view inside another marked view (the hole arrows inside the hole bar) keeps its own.
        transformAnchorPreference(key: TourTargetKey.self, value: .bounds) { $0[id] = $1 }
    }
}

/// Reads the tour aloud in the chosen voice (VoiceChoice: Profile > Voice, else the best English female voice).
@MainActor
final class TourVoice {
    static let shared = TourVoice()
    private let synth = AVSpeechSynthesizer()
    func say(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        guard UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true, OpeningSound.onScreen else { return }
        let u = AVSpeechUtterance(string: text)
        u.voice = VoiceChoice.voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        u.pitchMultiplier = 1.02
        u.preUtteranceDelay = 0.15
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}

/// "What would you like to learn?": a chip per topic, or everything.
struct TourMenu: View {
    var onPick: (_ steps: [TourStep]) -> Void
    var onNo: (_ never: Bool) -> Void
    /// Asked by the app (shows "Don't ask again") rather than opened from Help.
    var asked = true
    @State private var never = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(MG.gold)
                    Text("What would you like to learn?").font(MG.title(24)).foregroundStyle(MG.cream)
                        .multilineTextAlignment(.center)
                    Text("Pick a topic, or see everything (about five minutes).")
                        .font(.system(size: 15)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(TourTopic.allCases) { t in
                            Button { onPick(Tour.steps(for: t)) } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: t.icon).font(.system(size: 14, weight: .bold)).foregroundStyle(MG.gold).frame(width: 20)
                                    Text(t.rawValue).font(.system(size: 14, weight: .bold)).foregroundStyle(MG.cream)
                                        .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 46)
                                .background(MG.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MG.gold.opacity(0.5), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("Show me everything") { onPick(Tour.steps) }.buttonStyle(MGGoldButtonStyle(size: 18))
                    Button("Not now") { onNo(never) }.buttonStyle(MGOutlineButtonStyle(color: MG.cream))
                    if asked {
                        Button { never.toggle() } label: {
                            Label("Don't ask again", systemImage: never ? "checkmark.square.fill" : "square")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(never ? MG.gold : MG.mist)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(never ? .isSelected : [])
                    }
                }
                .padding(20)
                .background(MG.deep, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(MG.gold, lineWidth: 1.5))
                .frame(maxWidth: 400)
                .padding(.horizontal, 18).padding(.vertical, 60)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { NotificationCenter.default.post(name: .mggTourAction, object: "menu") }
    }
}

/// One tour at a time: dims the screen, cuts a window round each part, flashes its border and draws a moving arrow
/// from the card to it.
struct TourOverlay: View {
    let steps: [TourStep]
    let anchors: [String: Anchor<CGRect>]
    var onTopics: () -> Void
    var onDone: () -> Void
    @State private var index = 0
    @State private var cardRect: CGRect = .zero
    /// Flips back and forth for ever: the borders flash and the arrow heads bob (cheap looping animations, so
    /// nothing is redrawn frame by frame).
    @State private var pulse = false
    /// 0 to 1 as each step's arrows draw themselves in.
    @State private var grow: CGFloat = 0

    private var step: TourStep { steps[min(index, steps.count - 1)] }

    var body: some View {
        GeometryReader { geo in
            let rects = targetRects(geo)
            ZStack(alignment: .topLeading) {
                dim(rects, size: geo.size, opacity: step.showsHole ? 0.35 : 0.7)
                highlights(rects).allowsHitTesting(false)
                card(step)
                    .frame(width: min(geo.size.width - 28, 400))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("tour")) } action: { cardRect = $0 }
                    .position(x: geo.size.width / 2, y: cardCenterY(rects, height: geo.size.height))
                    .zIndex(2)
            }
            .coordinateSpace(.named("tour"))
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: index)
        .onAppear {
            open(step)
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onChange(of: index) { _, _ in open(step) }
        .onDisappear {
            TourVoice.shared.stop()
            NotificationCenter.default.post(name: .mggTourAction, object: "end")
        }
    }

    private func targetRects(_ geo: GeometryProxy) -> [CGRect] {
        var out: [CGRect] = []
        for id in step.targets {
            guard let a = anchors[id] else { continue }
            let r: CGRect = geo[a]
            if r.width > 1, r.height > 1, r.maxY > 0, r.minY < geo.size.height { out.append(r) }
        }
        return out
    }

    /// The card sits just past the parts it points at (below parts in the top half, above parts in the bottom
    /// half) so the arrows are short and the card never covers them; in the middle when there's nothing to point at.
    private func cardCenterY(_ rects: [CGRect], height h: CGFloat) -> CGFloat {
        let ch = cardRect.height > 0 ? cardRect.height : 260
        let top: CGFloat = 62, bottom: CGFloat = 38, gap: CGFloat = 54
        if step.cardBottom { return h - bottom - ch / 2 }
        guard let first = rects.first else { return h / 2 }
        let union = rects.dropFirst().reduce(first) { $0.union($1) }
        if union.midY < h / 2 {
            let y = min(union.maxY + gap, h - bottom - ch)
            return max(top, y) + ch / 2
        } else {
            let y = max(union.minY - gap, top + ch)
            return min(h - bottom, y) - ch / 2
        }
    }

    /// Dim, with a window round each part. A tap on the dim goes to the next step.
    private func dim(_ rects: [CGRect], size: CGSize, opacity: Double) -> some View {
        Path { p in
            p.addRect(CGRect(origin: .zero, size: size).insetBy(dx: -100, dy: -100))
            for r in rects { p.addRoundedRect(in: r.insetBy(dx: -7, dy: -7), cornerSize: CGSize(width: 14, height: 14)) }
        }
        .fill(Color.black.opacity(opacity), style: FillStyle(eoFill: true))
        .contentShape(Rectangle())
        .onTapGesture { next() }
    }

    /// Flashing borders round the parts and the arrows to them.
    private func highlights(_ rects: [CGRect]) -> some View {
        let boxes = rects.map { $0.insetBy(dx: -7, dy: -7) }
        return ZStack(alignment: .topLeading) {
            ForEach(boxes.indices, id: \.self) { i in
                FlashBorder(box: boxes[i], on: pulse)
            }
            if cardRect != .zero {
                // No arrow to a part the card overlaps (the 6-hour panel): its flashing border is enough.
                let pointed = boxes.prefix(3).filter { !$0.intersects(cardRect) }
                ForEach(pointed.indices, id: \.self) { i in
                    TourArrow(from: cardRect, to: pointed[i], grow: grow, bob: pulse)
                }
            }
        }
    }

    private func open(_ s: TourStep) {
        grow = 0
        withAnimation(.easeOut(duration: 0.5).delay(0.25)) { grow = 1 }
        NotificationCenter.default.post(name: .mggTourAction, object: s.action ?? "none")
        TourVoice.shared.say(s.title + ". " + s.text)
    }

    private func next() {
        if index + 1 >= steps.count { onDone() } else { index += 1 }
    }

    /// Solid card (no glass: things behind it showed through as a dark circle on Next).
    private func card(_ s: TourStep) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.topic.rawValue.uppercased()).font(.system(size: 11, weight: .heavy)).tracking(0.6).foregroundStyle(MG.mist)
                Spacer()
                Text("\(index + 1) of \(steps.count)").font(.system(size: 13, weight: .bold)).foregroundStyle(MG.mist)
            }
            Text(s.title).font(.system(size: 21, weight: .heavy)).foregroundStyle(MG.gold)
            Text(s.text).font(.system(size: 16)).foregroundStyle(MG.cream).fixedSize(horizontal: false, vertical: true)
            if let image = s.image {
                Image(image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: image == "TourRadar" ? 230 : 150)
                    .accessibilityLabel(image == "TourRadar" ? "Picture of the radar on a satellite map" : "Picture of the Lock Screen during a round")
            }
            if s.permissions { TourPermissions() }
            HStack(spacing: 10) {
                Button("Topics", action: onTopics).font(.system(size: 15, weight: .bold)).foregroundStyle(MG.mist)
                Button("Skip", action: onDone).font(.system(size: 15, weight: .bold)).foregroundStyle(MG.mist)
                Spacer()
                if index > 0 {
                    Button { index -= 1 } label: {
                        Text("Back").font(.system(size: 16, weight: .bold)).foregroundStyle(MG.cream)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(MG.panel, in: Capsule())
                            .overlay(Capsule().stroke(MG.cream.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Button(action: next) {
                    Text(index + 1 == steps.count ? "Done" : "Next").font(.system(size: 17, weight: .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 22).padding(.vertical, 10)
                        .background(MG.gold, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(MG.deep, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(MG.gold, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
    }
}

private struct FlashBorder: View {
    let box: CGRect
    let on: Bool
    var body: some View {
        // A wide faint stroke under a sharp one makes the glow; only its opacity animates.
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(MG.gold.opacity(0.3), lineWidth: 10)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(MG.gold, lineWidth: 3.5)
        }
            .opacity(on ? 1 : 0.3)
            .frame(width: box.width, height: box.height)
            .offset(x: box.minX, y: box.minY)
    }
}

/// A gold dashed arrow from the card's edge to a part: it draws itself in, then its dashes march toward the part and
/// the head nudges forward, so the eye follows it.
struct TourArrow: View {
    let from: CGRect
    let to: CGRect
    let grow: CGFloat
    let bob: Bool

    var body: some View {
        let (s0, e0, c0) = Self.points(from: from, to: to)
        // Drawn in its own small box (not a full-screen layer): it redraws 30 times a second.
        let box = CGRect(x: min(s0.x, e0.x, c0.x), y: min(s0.y, e0.y, c0.y),
                         width: abs(max(s0.x, e0.x, c0.x) - min(s0.x, e0.x, c0.x)),
                         height: abs(max(s0.y, e0.y, c0.y) - min(s0.y, e0.y, c0.y))).insetBy(dx: -24, dy: -24)
        let o = box.origin
        let s = CGPoint(x: s0.x - o.x, y: s0.y - o.y), e = CGPoint(x: e0.x - o.x, y: e0.y - o.y), c = CGPoint(x: c0.x - o.x, y: c0.y - o.y)
        let path = Path { p in p.move(to: s); p.addQuadCurve(to: e, control: c) }
        let dir = CGPoint(x: e.x - c.x, y: e.y - c.y)
        let len = max(1, hypot(dir.x, dir.y))
        let u = CGPoint(x: dir.x / len, y: dir.y / len)
        let tip = e
        let head = Path { p in
            let back = CGPoint(x: tip.x - u.x * 16, y: tip.y - u.y * 16)
            p.move(to: tip)
            p.addLine(to: CGPoint(x: back.x - u.y * 9, y: back.y + u.x * 9))
            p.addLine(to: CGPoint(x: back.x + u.y * 9, y: back.y - u.x * 9))
            p.closeSubpath()
        }
        ZStack(alignment: .topLeading) {
            path.trim(from: 0, to: grow).stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            path.trim(from: 0, to: grow).stroke(MG.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [11, 7]))
            // The head bobs toward the part (a move, not a redraw).
            ZStack {
                head.fill(MG.gold)
                head.stroke(Color.black.opacity(0.55), lineWidth: 1.5)
            }
            .offset(x: u.x * (bob ? 4 : -3), y: u.y * (bob ? 4 : -3))
            .opacity(grow > 0.95 ? 1 : 0)
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .offset(x: o.x, y: o.y)
    }

    /// Start on the card edge facing the part, end just outside the part, bend a little to the side.
    static func points(from card: CGRect, to r: CGRect) -> (CGPoint, CGPoint, CGPoint) {
        let s: CGPoint
        if r.midY < card.minY {
            s = CGPoint(x: min(max(r.midX, card.minX + 28), card.maxX - 28), y: card.minY - 2)
        } else if r.midY > card.maxY {
            s = CGPoint(x: min(max(r.midX, card.minX + 28), card.maxX - 28), y: card.maxY + 2)
        } else {
            s = CGPoint(x: r.midX < card.midX ? card.minX - 2 : card.maxX + 2, y: min(max(r.midY, card.minY + 20), card.maxY - 20))
        }
        let e: CGPoint
        if s.y >= r.maxY { e = CGPoint(x: r.midX, y: r.maxY + 4) }
        else if s.y <= r.minY { e = CGPoint(x: r.midX, y: r.minY - 4) }
        else { e = CGPoint(x: s.x < r.minX ? r.minX - 4 : r.maxX + 4, y: r.midY) }
        let mid = CGPoint(x: (s.x + e.x) / 2, y: (s.y + e.y) / 2)
        let dx = e.x - s.x, dy = e.y - s.y
        let bend: CGFloat = 0.18
        let c = CGPoint(x: mid.x - dy * bend, y: mid.y + dx * bend)
        return (s, e, c)
    }
}

/// Location, notifications, motion and Live Activities: what each is for, whether it's on, and a button.
struct TourPermissions: View {
    @Environment(AppModel.self) private var model
    @State private var notes: UNAuthorizationStatus = .notDetermined
    @State private var activities = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        let loc = model.location.authorization
        VStack(spacing: 6) {
            row("location.fill", "Location", on: loc == .authorizedWhenInUse || loc == .authorizedAlways,
                button: loc == .notDetermined ? "Allow" : "Settings") {
                if loc == .notDetermined { model.location.start() } else { openSettings() }
            }
            row("bell.badge.fill", "Notifications", on: notes == .authorized || notes == .provisional,
                button: notes == .notDetermined ? "Allow" : "Settings") {
                if notes == .notDetermined {
                    Task {
                        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                        await refresh()
                    }
                } else { openSettings() }
            }
            row("lock.iphone", "Live Activities", on: activities, button: "Settings") { openSettings() }
            row("gyroscope", "Motion", on: nil, button: nil) {}
        }
        .task { await refresh() }
    }

    private func refresh() async {
        notes = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        activities = ActivityAuthorizationInfo().areActivitiesEnabled
    }

    private func openSettings() {
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    /// `on` nil: asked the first time it's used (Motion, in View from here).
    private func row(_ icon: String, _ name: String, on: Bool?, button: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(MG.gold).frame(width: 22)
            Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(MG.cream)
            Spacer()
            if let on {
                Text(on ? "On" : "Off").font(.system(size: 13, weight: .heavy)).foregroundStyle(on ? MG.player : MG.amber)
            } else {
                Text("Asked when used").font(.system(size: 12)).foregroundStyle(MG.mist)
            }
            if let button, on != true {
                Button(button, action: action)
                    .font(.system(size: 13, weight: .heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(MG.gold, in: Capsule())
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(MG.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// A finger-tap ring that keeps pulsing on the tour's demo spot.
struct TourTapRing: View {
    @State private var on = false
    var body: some View {
        ZStack {
            Circle().stroke(MG.gold, lineWidth: 3).frame(width: 68, height: 68)
                .scaleEffect(on ? 1 : 0.3).opacity(on ? 0 : 1)
            Circle().fill(MG.gold.opacity(0.35)).frame(width: 30, height: 30)
            Image(systemName: "hand.point.up.left.fill").font(.system(size: 26)).foregroundStyle(.white)
                .background(Image(systemName: "hand.point.up.left.fill").font(.system(size: 28)).foregroundStyle(.black.opacity(0.5)))
                .offset(x: 14, y: on ? 20 : 26)
        }
        .frame(width: 70, height: 70)
        .onAppear { withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { on = true } }
        .tourTarget("tapspot")
    }
}
