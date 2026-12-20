import SwiftUI
import MGGKit

/// The main page (A7), top to bottom:
/// 1. the distance to today's pin on the left, the Ball here button on the right (A1-A3)
/// 2. the ticker: hole, shot, wind, front/back and the rest, scrolling right to left (A6)
/// 3. two big buttons, Scorecard and Map (picture + word), inside the safe area on every watch.
/// On the green it becomes the green view; just after Ball here it shows the shot's result where the ticker was.
struct MainPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Group {
            if model.screen == .green {
                GreenScreen()
            } else if case .atBall(let c) = model.screen {
                ShotResultScreen(callout: c)
            } else {
                PlayScreen()
            }
        }
    }
}

/// "Hole 7 · Par 4" for the top-left corner: always the full words (it shrinks to fit rather than abbreviating).
extension WatchModel {
    var holeTitle: String { "Hole \(hole.number) · Par \(hole.par)" }
}

struct PlayScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .center, spacing: 5) {
                // Tap the distance to open the map, full screen (owner, 2026-12-20).
                Button {
                    model.page = .map
                    model.touch()
                } label: {
                    PinDistance()
                        .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Opens the map")
                BallHereButton()
                    .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
            .layoutPriority(1)
            if case .atBall(let c) = model.screen {
                ShotResult(callout: c)
            } else {
                Ticker().fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 5) {
                NavButton(title: "Scorecard", systemImage: "list.bullet.rectangle.portrait") { model.page = .scorecard }
                NavButton(title: "Map", systemImage: "map.fill") { model.page = .map }
            }
            .fixedSize(horizontal: false, vertical: true)
            // Past this size the two buttons and the distance can't share the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .scenePadding(.horizontal)
        // Use the bottom of the screen too (the first version left an empty band there), but stop short of the curved
        // corners: checked against each watch's real screen outline in the screenshot matrix.
        .padding(.bottom, WatchTheme.bottomGap)
        .ignoresSafeArea(.container, edges: .bottom)
        .pageToolbar(model.holeTitle) { model.holePickerOpen = true; model.touch() }
    }
}

/// Distance to today's pin: whole yards under 1,000, else miles (A1, A2). Smaller than the old giant number so the
/// Ball here button fits beside it.
struct PinDistance: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let d = model.screen.atBallCallout.map { WatchDistance(yards: Double($0.toPin)) } ?? model.pinDistance
        // Away from the course the number is still the distance to today's pin, but it says so plainly
        // ("Not on the course" over "20.9 mi") instead of a giant "20.9 MILES TO PIN".
        let away = d != nil && !model.isOnCourse && model.screen.atBallCallout == nil
        VStack(spacing: 0) {
            if away, let d {
                Text("Not on the course")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(WatchTheme.gold)
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.7)
                FitText(d.short, size: 30, weight: .bold, minScale: 0.4)
            } else {
                FitText(d?.value ?? "–", size: 44, weight: .bold, minScale: 0.35)
                Text(d?.isMiles == true ? "MILES TO PIN" : d == nil ? "NO GPS" : "TO PIN")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(WatchTheme.gold)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { GPSSignalIcon(weak: model.gpsIsWeak) }
        .glassPanel(radius: 16, padding: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((model.gpsIsWeak ? "Weak GPS. " : "") + (away ? "Not on the course. \(d!.spoken) to the pin" : d.map { "\($0.spoken) to the pin" } ?? "No location yet"))
    }
}

/// The GPS signal: a small grey icon when it's good, amber when it's weak (accuracy worse than about 15 yd).
struct GPSSignalIcon: View {
    let weak: Bool
    var body: some View {
        Image(systemName: weak ? "location.slash.fill" : "location.fill")
            .font(.system(size: weak ? 13 : 10, weight: .bold))
            .foregroundStyle(weak ? WatchTheme.amber : Color.white.opacity(0.45))
            .padding(2)
            .accessibilityLabel(weak ? "Weak GPS" : "GPS good")
    }
}

extension MainScreen {
    var atBallCallout: ShotCallout? { if case .atBall(let c) = self { c } else { nil } }
}

/// The shot button (A3, redone after the first test): a golf ball (white with dimples, gold edge) that flashes "TAP
/// BEFORE SWING"; after that tap it flashes "TAP AT BALL", like the iPhone. Works before a round has started (the
/// first tap starts it). Pulses bigger when the golfer stops near their ball (the at-ball reminder settings).
struct BallHereButton: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        let pulsing = model.atBallFlashing
        let atBall = model.shotInFlight
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button { Task { await model.ballHereTapped() } } label: {
            TimelineView(.periodic(from: .now, by: 0.6)) { t in
                // Every 0.6 s the ball flashes gold, before the swing and at the ball (owner, 2026-12-20: no blue);
                // the words stay put.
                let flash = !reduceMotion && Int(t.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 1
                ZStack {
                    if flash {
                        shape.fill(WatchTheme.gold)
                    } else {
                        shape.fill(Color.white)
                        GolfBallDimples().clipShape(shape)
                    }
                    Text(atBall ? "TAP AT\nBALL" : "TAP\nBEFORE\nSWING")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.03, green: 0.16, blue: 0.06))   // 7.5:1 on gold, 15.8:1 on white
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: WatchTheme.minTap)
            .overlay(shape.strokeBorder(WatchTheme.gold, lineWidth: 3))
            .overlay(shape.strokeBorder(Color.white.opacity(pulsing && glow ? 0.95 : 0), lineWidth: 2).padding(3))
        }
        .buttonStyle(.plain)
        .shadow(color: WatchTheme.gold.opacity(pulsing && glow ? 0.95 : 0), radius: pulsing && glow ? 10 : 0)
        .scaleEffect(pulsing && glow ? 1.05 : 1)
        .onAppear { if pulsing { start() } }
        .onChange(of: pulsing) { _, on in if on { start() } else { glow = false } }
        .accessibilityLabel(atBall ? "Tap at your ball" : "Tap before swing")
        .accessibilityHint(atBall ? "Measures the shot to where your ball is now." : "Marks where you hit from.")
    }

    private func start() { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { glow = true } }
}

/// Golf-ball dimples: light grey rings in offset rows, drawn in code so they stay sharp at any size.
struct GolfBallDimples: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 11, r: CGFloat = 3.6
            var row = 0
            var y: CGFloat = step / 2
            while y < size.height + step {
                var x: CGFloat = (row % 2 == 0 ? step / 2 : step)
                while x < size.width + step {
                    let dot = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    ctx.fill(dot, with: .color(Color(white: 0.84)))
                    ctx.stroke(Path(ellipseIn: CGRect(x: x - r + 0.6, y: y - r + 0.6, width: r * 2 - 1.2, height: r * 2 - 1.2)),
                               with: .color(Color(white: 0.97)), lineWidth: 0.8)
                    x += step
                }
                y += step * 0.87
                row += 1
            }
        }
        .accessibilityHidden(true)
    }
}

/// "Tap at ball": the shot's result over the whole screen (owner, 2026-12-19). The distance of the shot just hit in
/// huge numbers, then to the pin (and plays-like), front and back, and the club for the next shot. It is also spoken.
/// Done (or 25 s) goes back to the main screen, where the button says "TAP BEFORE SWING" again.
struct ShotResultScreen: View {
    @Environment(WatchModel.self) private var model
    let callout: ShotCallout

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(callout.isDrive ? "Drive" : "Shot \(callout.shotNumber)")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .foregroundStyle(WatchTheme.gold)
                    FitText(callout.shotYards.map { WatchDistance(yards: Double($0)).value } ?? "–", size: 64, weight: .heavy,
                            minScale: 0.4)
                    Text(callout.shotYards.map { WatchDistance(yards: Double($0)).isMiles ? "MILES" : "YARDS" } ?? "")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(WatchTheme.gold)
                }
                .frame(maxWidth: .infinity)
                .glassPanel(radius: 18, padding: 8)
                HStack(spacing: 6) {
                    FitText("⚑ \(WatchDistance(yards: Double(callout.toPin)).short)", size: 22, weight: .bold, color: .white)
                    if callout.playsLike != callout.toPin {
                        FitText("plays \(WatchDistance(yards: Double(callout.playsLike)).short)", size: 16, weight: .bold,
                                color: WatchTheme.gold)
                    }
                }
                .frame(maxWidth: .infinity)
                .glassCapsule(h: 8, v: 4)
                FrontBackRow(front: callout.front, middle: nil, back: callout.back)
                    .frame(maxWidth: .infinity)
                    .glassCapsule(h: 8, v: 4)
                if FeatureFlags.clubSelection, let c = callout.club {
                    Text("Next: \(c.label)")
                        .font(.system(.body, design: .rounded).weight(.heavy))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(WatchTheme.gold, in: Capsule())
                }
                BottomButton(title: "Done", systemImage: "checkmark") { model.closeShotResult() }
            }
            .scenePadding(.horizontal)
        }
        .pageToolbar(model.holeTitle)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(callout.spoken)
    }
}

/// What Ball here found: "Drive 247", the club to hit next, plays-like and the sound check (beta).
struct ShotResult: View {
    @Environment(WatchModel.self) private var model
    let callout: ShotCallout

    var body: some View {
        HStack(spacing: 6) {
            FitText(callout.shortTitle, size: 18, weight: .bold, color: WatchTheme.gold)
            if FeatureFlags.clubSelection, let c = callout.club {
                Text(c.label)
                    .font(.system(.body, design: .rounded).weight(.heavy))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 7).padding(.vertical, 1)
                    .background(WatchTheme.gold, in: Capsule())
                    .foregroundStyle(.black)
            }
            if callout.playsLike != callout.toPin {
                FitText("Plays \(WatchDistance(yards: Double(callout.playsLike)).short)", size: 15, weight: .bold, color: .white)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30)
        .glassCapsule(h: 8, v: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(callout.spoken)
    }
}

// MARK: Ticker (A6)

/// One item of the ticker: a few coloured pieces of text.
struct TickerItem: Identifiable, Equatable {
    struct Piece: Equatable { var text: String; var color: Color = .white; var icon: String? = nil; var rotation: Double = 0 }
    var id: String
    var pieces: [Piece]
    var spoken: String
}

extension WatchModel {
    /// The ticker's items, in order: hole, shot and score, wind, front/back, plays-like, from the last shot.
    var tickerItems: [TickerItem] {
        var items: [TickerItem] = []
        let par = toPar.map { " · " + RoundSummary.toParText($0) + " today" } ?? ""
        items.append(TickerItem(id: "hole", pieces: [.init(text: "Hole \(hole.number) · Par \(hole.par)", color: WatchTheme.gold)],
                                spoken: "Hole \(hole.number), par \(hole.par)"))
        items.append(TickerItem(id: "shot", pieces: [.init(text: "Shot \(shotNumber)\(par)")],
                                spoken: "Shot \(shotNumber)\(par.isEmpty ? "" : ", " + par.dropFirst(3))"))
        if let w = wind {
            var p: [TickerItem.Piece] = [.init(text: "", color: WatchTheme.gold, icon: "location.north.fill",
                                               rotation: w.towardDegrees - bearingToGreen),
                                         .init(text: "Wind \(Int(w.mph.rounded())) mph")]
            if let t = w.temperatureF { p.append(.init(text: "· \(Int(t.rounded()))°", color: WatchTheme.dim)) }
            items.append(TickerItem(id: "wind", pieces: p,
                                    spoken: "Wind \(Int(w.mph.rounded())) miles per hour, \(w.relativeDescription(holeBearing: bearingToGreen))"))
        }
        if let y = frontBack {
            items.append(TickerItem(id: "fb", pieces: [
                .init(text: "Front \(WatchDistance(yards: Double(y.front)).short)", color: WatchTheme.front),
                .init(text: "Back \(WatchDistance(yards: Double(y.back)).short)", color: WatchTheme.back),
            ], spoken: "Front \(DistanceText.bare(y.front)), back \(DistanceText.bare(y.back))"))
        }
        if isOnCourse, let pl = playsLike, pl.adjustment != 0 {
            items.append(TickerItem(id: "plays", pieces: [.init(text: "Plays \(WatchDistance(yards: Double(pl.yards)).short)", color: WatchTheme.gold)],
                                    spoken: "Plays \(DistanceText.bare(pl.yards))"))
        }
        if let d = fromLastShot, isOnCourse {
            items.append(TickerItem(id: "from", pieces: [.init(text: "From shot \(WatchDistance(yards: Double(d)).short)")],
                                    spoken: "\(WatchDistance(yards: Double(d)).spoken) from your last shot"))
        }
        return items
    }
}

/// Scrolls continuously right to left like a stock ticker; touch and hold pauses it, letting go resumes. Slow by
/// default (each item fully readable for about 3 s). Off (iPhone setting): the items stand still in a row you can
/// swipe through. Everything sits on the dark glass.
struct Ticker: View {
    @Environment(WatchModel.self) private var model
    @State private var motion = TickerMotion(speed: 0, start: .now)
    @State private var itemWidths: [String: CGFloat] = [:]
    @State private var viewport: CGFloat = 0
    @State private var held = false
    private let gap: CGFloat = 18

    var body: some View {
        let items = model.tickerItems
        let speed = model.settings.tickerSpeed
        Group {
            if let perItem = speed.secondsPerItem {
                running(items, perItem: perItem)
            } else {
                still(items)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 28)
        .glassCapsule(h: 6, v: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.map(\.spoken).joined(separator: ". "))
    }

    private func running(_ items: [TickerItem], perItem: Double) -> some View {
        GeometryReader { geo in
            let cycle = items.reduce(CGFloat(0)) { $0 + (itemWidths[$1.id] ?? 80) + gap }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: held)) { ctx in
                let x = cycle > 0 ? CGFloat(motion.offset(at: ctx.date)).truncatingRemainder(dividingBy: cycle) : 0
                HStack(spacing: gap) {
                    ForEach(0..<2, id: \.self) { copy in
                        ForEach(items) { item in
                            TickerItemView(item: item)
                                .background(GeometryReader { g in
                                    Color.clear.preference(key: ItemWidths.self, value: copy == 0 ? [item.id: g.size.width] : [:])
                                })
                        }
                    }
                }
                .fixedSize()
                .offset(x: 6 - x)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                .clipped()
            }
            .onAppear { viewport = geo.size.width; retune(items, perItem: perItem) }
            .onChange(of: geo.size.width) { _, w in viewport = w; retune(items, perItem: perItem) }
        }
        .onPreferenceChange(ItemWidths.self) { w in
            itemWidths.merge(w) { _, new in new }
            retune(items, perItem: perItem)
        }
        .onChange(of: perItem) { _, p in retune(items, perItem: p) }
        .contentShape(Rectangle())
        // Touch and hold pauses; letting go resumes.
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if !held { held = true; motion.pause(at: .now); model.touch(); model.voice.noteInteraction() }
            }
            .onEnded { _ in held = false; motion.resume(at: .now) })
    }

    private func retune(_ items: [TickerItem], perItem: Double) {
        let widest = items.compactMap { itemWidths[$0.id] }.max() ?? 90
        let v = TickerMotion.speed(viewport: Double(viewport), widestItem: Double(widest), secondsPerItem: perItem)
        if abs(v - motion.speed) > 0.5 { motion.setSpeed(v, at: .now) }
    }

    private func still(_ items: [TickerItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: gap) { ForEach(items) { TickerItemView(item: $0) } }
                .padding(.horizontal, 2)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 2).onChanged { _ in model.touch() })
    }
}

private struct ItemWidths: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct TickerItemView: View {
    let item: TickerItem
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 17

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(item.pieces.enumerated()), id: \.offset) { _, p in
                if let icon = p.icon {
                    Image(systemName: icon).rotationEffect(.degrees(p.rotation)).foregroundStyle(p.color)
                }
                if !p.text.isEmpty { Text(p.text).foregroundStyle(p.color) }
            }
        }
        .font(.system(size: min(size, 24), weight: .bold, design: .rounded).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
    }
}
