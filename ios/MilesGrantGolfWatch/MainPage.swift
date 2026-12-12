import SwiftUI
import MGGKit

/// The smart main page: changes by itself as the golfer plays (MGGKit's PlayStateMachine decides).
/// At most about three lines of text, a giant yardage readable at arm's length, and the bottom-most thing is
/// either a full-width button or nothing (no text in the curved corners).
struct MainPage: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Group {
            switch model.screen {
            case .tee: TeeScreen()
            case .moving: MovingScreen()
            case .stopped: StoppedScreen()
            case .atBall(let c): AtBallScreen(callout: c)
            case .green: GreenScreen()
            case .holeDone: StoppedScreen()
            }
        }
        .containerBackground(WatchTheme.background.gradient, for: .tabView)
    }
}

/// "H7 · Par 4" for the top-left corner.
extension WatchModel {
    var holeTitle: String { "H\(hole.number) · Par \(hole.par)" }
}

/// Giant number sized from the space it has, shrinking (never wrapping) when it must.
struct GiantNumber: View {
    let value: Int?
    var color: Color = .white
    var fraction: CGFloat = 0.46

    var body: some View {
        GeometryReader { geo in
            FitText(value.map(String.init) ?? "–", size: min(geo.size.width * fraction, geo.size.height * 0.95),
                    weight: .bold, color: color, minScale: 0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel(value.map { "\($0) yards" } ?? "No distance")
    }
}

// MARK: On the tee

struct TeeScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let y = model.yardages
        VStack(spacing: 2) {
            GiantNumber(value: y.middle)
                .frame(minHeight: 40)
                .layoutPriority(1)
            FrontBackRow(front: y.front, middle: nil, back: y.back)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { playsLike; wind }
                playsLike
            }
            Spacer(minLength: 2)
            BottomButton(title: "Tap at ball", systemImage: "figure.golf") {
                Task { await model.atBallTapped() }
            }
        }
        .scenePadding(.horizontal)
        .pageToolbar(model.holeTitle)
    }

    @ViewBuilder private var playsLike: some View {
        if let pl = model.playsLike, pl.adjustment != 0 {
            FitText("Plays \(pl.yards)", size: 16, weight: .medium, color: WatchTheme.gold)
        }
    }

    @ViewBuilder private var wind: some View {
        if let w = model.wind { WindBadge(wind: w, holeBearing: model.bearingToGreen) }
    }
}

// MARK: Moving

/// Walking or riding after a shot: live distance from the last shot on top, a strip below that turns over every
/// 1.75 s (iPhone setting) and can be swiped left/right (a swipe pauses it for 10 s).
struct MovingScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var rotator = StripRotator(count: 3, interval: 1.75, start: .now)

    var body: some View {
        VStack(spacing: 2) {
            if let d = model.fromLastShot {
                Text("FROM SHOT").font(.system(.caption2, design: .rounded).weight(.semibold))
                    .foregroundStyle(WatchTheme.dim).lineLimit(1).minimumScaleFactor(0.6)
                GiantNumber(value: d, color: WatchTheme.gold, fraction: 0.4)
                    .frame(minHeight: 36)
                    .layoutPriority(1)
            } else {
                GiantNumber(value: model.yardages.middle, fraction: 0.4)
                    .frame(minHeight: 36)
                    .layoutPriority(1)
            }
            strip
            if model.settings.alwaysShowAtBall {
                Spacer(minLength: 2)
                BottomButton(title: "At ball", systemImage: "scope") { Task { await model.atBallTapped() } }
            }
        }
        .scenePadding(.horizontal)
        .pageToolbar(model.holeTitle)
        .onAppear { rotator.setInterval(model.settings.stripSpeed.seconds, at: .now) }
        .onChange(of: model.settings.stripSpeed) { _, s in rotator.setInterval(s.seconds, at: .now) }
    }

    private var strip: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let i = rotator.index(at: ctx.date)
            stripItem(i)
                .frame(maxWidth: .infinity, minHeight: 30)
                .id(i)
                .transition(.push(from: .trailing))
                .animation(.easeInOut(duration: 0.25), value: i)
        }
        .contentShape(Rectangle())
        // Horizontal swipes only: the Crown and vertical swipes belong to the pages.
        .gesture(DragGesture(minimumDistance: 15).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) else { return }
            let now = Date.now
            let i = rotator.index(at: now)
            rotator.swipe(to: v.translation.width < 0 ? i + 1 : i - 1, at: now)
            model.voice.noteInteraction()
        })
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { dir in
            let i = rotator.index(at: .now)
            rotator.swipe(to: dir == .increment ? i + 1 : i - 1, at: .now)
        }
    }

    @ViewBuilder private func stripItem(_ i: Int) -> some View {
        switch i {
        case 0:
            let y = model.yardages
            FrontBackRow(front: y.front, middle: y.middle, back: y.back)
        case 1:
            let par = model.toPar.map { RoundSummary.toParText($0) + " today" }
            FitText(["Hole \(model.hole.number)", "Shot \(model.shotNumber)", par].compactMap { $0 }.joined(separator: " · "),
                    size: 17, weight: .medium)
        default:
            if let w = model.wind {
                HStack(spacing: 8) {
                    WindBadge(wind: w, holeBearing: model.bearingToGreen)
                    if let t = w.temperatureF { FitText("\(Int(t.rounded()))°", size: 17, weight: .medium) }
                }
            } else {
                FitText("Wind –", size: 17, weight: .medium, color: WatchTheme.dim)
            }
        }
    }
}

// MARK: Stopped (probably at the ball)

struct StoppedScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 2) {
            GiantNumber(value: model.yardages.middle)
                .frame(minHeight: 40)
                .layoutPriority(1)
            if let d = model.fromLastShot {
                FitText("From shot \(d)", size: 17, weight: .medium, color: WatchTheme.gold)
            }
            Spacer(minLength: 2)
            BottomButton(title: "At ball", systemImage: "scope", pulsing: model.atBallFlashing) {
                Task { await model.atBallTapped() }
            }
        }
        .scenePadding(.horizontal)
        .pageToolbar(model.holeTitle)
    }
}

// MARK: At ball result

struct AtBallScreen: View {
    @Environment(WatchModel.self) private var model
    let callout: ShotCallout

    var body: some View {
        VStack(spacing: 2) {
            FitText(callout.shortTitle, size: 19, weight: .semibold, color: WatchTheme.gold)
            GiantNumber(value: callout.toPin, fraction: 0.4)
                .frame(minHeight: 34)
                .layoutPriority(1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { frontBack; club }
                VStack(spacing: 0) { frontBack; club }
            }
            if callout.playsLike != callout.toPin || model.lastStrike != nil {
                FitText([callout.playsLike != callout.toPin ? "Plays \(callout.playsLike)" : nil,
                         model.lastStrike.map { "Sound: \($0.label) (beta)" }].compactMap { $0 }.joined(separator: " · "),
                        size: 14, weight: .medium, color: WatchTheme.dim)
            }
        }
        .scenePadding(.horizontal)
        .pageToolbar(model.holeTitle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(callout.spoken)
    }

    private var frontBack: some View {
        FrontBackRow(front: callout.front, middle: nil, back: callout.back)
    }

    @ViewBuilder private var club: some View {
        if let c = callout.club {
            Text(c.label)
                .font(.system(.body, design: .rounded).weight(.bold))
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 8).padding(.vertical, 1)
                .background(WatchTheme.gold, in: Capsule())
                .foregroundStyle(.black)
        }
    }
}
