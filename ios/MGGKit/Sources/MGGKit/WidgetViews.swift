#if os(iOS) && canImport(WidgetKit)
import SwiftUI
import WidgetKit

// The Home Screen and Lock Screen widget faces. They live here (iPhone only) so the widget extension draws them
// and the app's DEBUG widget gallery (`-MGGWidgetGallery YES`) can screenshot every family without WidgetKit
// hosting. The extension adds the container background and the tap link.

public enum WidgetPalette {
    public static let gold = Color(red: 0.831, green: 0.686, blue: 0.216)    // #d4af37
    public static let green = Color(red: 0.039, green: 0.110, blue: 0.071)   // #0a1c12
    public static let greenLight = Color(red: 0.086, green: 0.200, blue: 0.129)
    public static let cream = Color(red: 0.941, green: 0.918, blue: 0.839)   // #f0ead6
    public static let warn = Color(red: 1.0, green: 0.80, blue: 0.0)

    /// Background for the Home Screen families (and StandBy).
    public static var background: some View {
        LinearGradient(colors: [greenLight, green], startPoint: .top, endPoint: .bottom)
    }
}

private let gold = WidgetPalette.gold
private let cream = WidgetPalette.cream
private let warn = WidgetPalette.warn

/// Wind arrow pointing the way the air moves (rotated clockwise from straight up).
struct WindArrow: View {
    let degrees: Double
    var body: some View {
        Image(systemName: "arrow.up")
            .rotationEffect(.degrees(degrees))
            .accessibilityHidden(true)
    }
}

// MARK: - Course conditions

public struct ConditionsWidgetView: View {
    let display: ConditionsDisplay
    let family: WidgetFamily

    public init(display: ConditionsDisplay, family: WidgetFamily) {
        self.display = display
        self.family = family
    }

    public var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(display.accessibilityText)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: medium
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: "flag.fill").font(.system(size: 10, weight: .bold))
            Text(display.hole.map { "HOLE \($0)" } ?? "MILES GRANT")
                .font(.system(size: 11, weight: .bold)).tracking(0.6)
            Spacer(minLength: 0)
            if display.isOld {
                Text(display.conditions.fetchedAt, style: .time).font(.system(size: 10)).foregroundStyle(cream.opacity(0.6))
            }
        }
        .foregroundStyle(gold)
        .lineLimit(1)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                WindArrow(degrees: display.arrowDegrees).font(.system(size: 22, weight: .bold)).foregroundStyle(gold)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                Text("\(Int(display.conditions.windMph.rounded()))")
                    .font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit()
                Text("mph").font(.system(size: 13, weight: .semibold)).foregroundStyle(cream.opacity(0.7))
                Spacer(minLength: 0)
            }
            .foregroundStyle(cream)
            HStack {
                Text(display.windWords).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if let t = display.temperatureText { Text(t).bold() }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(cream.opacity(0.85))
            Spacer(minLength: 0)
            lightningPill(compact: true)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                header
                HStack(alignment: .center, spacing: 8) {
                    ZStack {
                        Circle().strokeBorder(gold.opacity(0.45), lineWidth: 1.5)
                        WindArrow(degrees: display.arrowDegrees).font(.system(size: 22, weight: .bold)).foregroundStyle(gold)
                    }
                    .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(display.windSpeedText).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(display.windWords).font(.system(size: 13, weight: .medium)).foregroundStyle(cream.opacity(0.85))
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(cream)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                    Text(display.temperatureText ?? "–").bold()
                    if display.holeBearing != nil {
                        Text("· from the \(display.windFromText)").foregroundStyle(cream.opacity(0.6))
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(cream)
            }
            lightningPanel.frame(width: 128)
        }
    }

    /// Yellow while lightning is near; a calm line when clear.
    @ViewBuilder private func lightningPill(compact: Bool) -> some View {
        if let a = display.activeLightning {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Image(systemName: "cloud.bolt.fill")
                    Text(display.lightningShort).bold()
                }
                .font(.system(size: 13))
                (Text("Clear ") + Text(a.allClearAt, style: .time)).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(warn, in: RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(spacing: 4) {
                Image(systemName: display.conditions.lightningKnown ? "checkmark.shield.fill" : "questionmark.circle")
                    .foregroundStyle(display.conditions.lightningKnown ? .green : cream.opacity(0.6))
                Text(display.lightningTitle).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(cream.opacity(0.85))
        }
    }

    @ViewBuilder private var lightningPanel: some View {
        if let a = display.activeLightning {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "cloud.bolt.fill").font(.system(size: 18))
                    Text("Lightning").font(.system(size: 13, weight: .semibold))
                }
                Text(display.lightningShort).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Take shelter").font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
                (Text("All clear ") + Text(a.allClearAt, style: .time)).font(.system(size: 12, weight: .medium))
                Text(a.allClearAt, style: .relative).font(.system(size: 11)).monospacedDigit().opacity(0.75)
            }
            .foregroundStyle(.black)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(warn, in: RoundedRectangle(cornerRadius: 14))
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: display.conditions.lightningKnown ? "checkmark.shield.fill" : "questionmark.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(display.conditions.lightningKnown ? .green : cream.opacity(0.6))
                Text(display.lightningTitle).font(.system(size: 15, weight: .bold)).foregroundStyle(cream)
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text(display.conditions.lightningKnown ? display.clearDetail : "Couldn't check")
                    .font(.system(size: 12)).foregroundStyle(cream.opacity(0.7))
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let a = display.activeLightning {
                VStack(spacing: 0) {
                    Image(systemName: "bolt.fill").font(.system(size: 16, weight: .bold)).widgetAccentable()
                    Text("\(Int(a.miles.rounded()))").font(.system(size: 18, weight: .bold, design: .rounded))
                    Text("mi \(a.direction)").font(.system(size: 9, weight: .semibold))
                }
            } else {
                VStack(spacing: -1) {
                    WindArrow(degrees: display.arrowDegrees).font(.system(size: 14, weight: .bold)).widgetAccentable()
                    Text("\(Int(display.conditions.windMph.rounded()))")
                        .font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("mph").font(.system(size: 9, weight: .semibold))
                }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                WindArrow(degrees: display.arrowDegrees).font(.system(size: 12, weight: .bold)).widgetAccentable()
                Text(display.windSpeedText).font(.headline)
                if let t = display.temperatureText { Text("· \(t)").font(.headline) }
            }
            Text(display.windWords).font(.caption).lineLimit(1)
            HStack(spacing: 3) {
                Image(systemName: display.activeLightning == nil ? "bolt.slash" : "bolt.fill")
                Text(display.lightningTitle).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.caption.weight(display.activeLightning == nil ? .regular : .bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inline: some View {
        Label {
            Text(display.inlineText)
        } icon: {
            Image(systemName: display.activeLightning == nil ? "wind" : "cloud.bolt.fill")
        }
    }
}

// MARK: - Your round

public struct RoundWidgetView: View {
    let content: RoundWidgetContent
    let family: WidgetFamily
    let signedIn: Bool
    let now: Date

    public init(content: RoundWidgetContent, family: WidgetFamily, signedIn: Bool, now: Date) {
        self.content = content
        self.family = family
        self.signedIn = signedIn
        self.now = now
    }

    public var body: some View {
        view
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }

    @ViewBuilder private var view: some View {
        switch (content, family) {
        case (.playing(let r), .systemSmall): playingSmall(r)
        case (.playing(let r), .accessoryCircular): circular(top: "H\(r.hole)", big: r.toParText, bottom: r.holesScored > 0 ? "thru \(r.holesScored)" : "par \(r.par)")
        case (.playing(let r), .accessoryRectangular):
            rectangular(icon: "flag.fill", title: "Hole \(r.hole) · Par \(r.par)", line: "\(r.toParText) \(r.thruText)",
                        detail: r.holesScored > 0 ? "\(r.strokes) strokes · \(r.label)" : r.label)
        case (.playing(let r), .accessoryInline): inline(icon: "flag.fill", "Hole \(r.hole) · \(r.toParText) \(r.thruText)")
        case (.playing(let r), _): playingMedium(r)

        case (.recap(let last, let spot), .systemSmall):
            if content.smallShowsSpot(now: now), let spot { spotSmall(spot) } else if let last { lastSmall(last) }
        case (.recap(let last, let spot), .accessoryCircular):
            if content.smallShowsSpot(now: now), let spot { circular(top: "RANK", big: "#\(spot.rank)", bottom: "of \(spot.of)") }
            else if let last { circular(top: "LAST", big: "\(last.gross)", bottom: last.toParText) }
        case (.recap(let last, let spot), .accessoryRectangular):
            if let last {
                rectangular(icon: "flag.checkered", title: "Last round", line: last.scoreText,
                            detail: spot.map { "\($0.rankText) · \($0.averageText)" } ?? "\(last.label) · \(dateText(last.finishedAt))")
            } else if let spot {
                rectangular(icon: "trophy.fill", title: "Leaderboard", line: spot.rankText, detail: "\(spot.averageText) · \(spot.boardText)")
            }
        case (.recap(let last, let spot), .accessoryInline):
            if let last { inline(icon: "flag.checkered", "Last round \(last.scoreText)") }
            else if let spot { inline(icon: "trophy.fill", "Leaderboard \(spot.rankText)") }
        case (.recap(let last, let spot), _): recapMedium(last, spot)

        case (.start, .accessoryCircular):
            ZStack { AccessoryWidgetBackground(); Image(systemName: "flag.fill").font(.system(size: 22, weight: .bold)).widgetAccentable() }
        case (.start, .accessoryRectangular):
            rectangular(icon: "flag.fill", title: "Miles Grant", line: "Start a round", detail: "Yardages and scoring")
        case (.start, .accessoryInline): inline(icon: "flag.fill", "Miles Grant Golf")
        case (.start, .systemSmall): startSmall
        case (.start, _): startMedium
        }
    }

    private func caption(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .bold)).tracking(0.6).foregroundStyle(gold).lineLimit(1)
    }

    private func dateText(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    // Playing

    private func playingSmall(_ r: WidgetRound) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "flag.fill").font(.system(size: 10, weight: .bold))
                caption("HOLE \(r.hole) · PAR \(r.par)")
            }
            .foregroundStyle(gold)
            Spacer(minLength: 0)
            Text(r.toParText).font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(gold).minimumScaleFactor(0.6)
            Text(r.thruText).font(.system(size: 14, weight: .semibold)).foregroundStyle(cream)
            Spacer(minLength: 0)
            Text(r.holesScored > 0 ? "\(r.strokes) strokes · \(r.label)" : r.label)
                .font(.system(size: 11)).foregroundStyle(cream.opacity(0.65)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playingMedium(_ r: WidgetRound) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text("HOLE").font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(gold)
                Text("\(r.hole)").font(.system(size: 50, weight: .bold, design: .rounded)).foregroundStyle(cream)
                Text("Par \(r.par)").font(.system(size: 13, weight: .semibold)).foregroundStyle(cream.opacity(0.7))
            }
            .frame(width: 96)
            .frame(maxHeight: .infinity)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                caption(r.label.uppercased() + " · IN PROGRESS")
                Text(r.toParText).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(gold)
                Text(r.thruText).font(.system(size: 15, weight: .semibold)).foregroundStyle(cream)
                if r.holesScored > 0 {
                    Text("\(r.strokes) strokes").font(.system(size: 13)).foregroundStyle(cream.opacity(0.7))
                }
                Spacer(minLength: 0)
                Text("Tap to score").font(.system(size: 11)).foregroundStyle(cream.opacity(0.5))
            }
            Spacer(minLength: 0)
        }
    }

    // Recap

    private func lastSmall(_ l: WidgetLastRound) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            caption("LAST ROUND")
            Spacer(minLength: 0)
            Text("\(l.gross)").font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(cream)
            Text("\(l.toParText) · \(l.label)").font(.system(size: 14, weight: .semibold)).foregroundStyle(gold)
            Spacer(minLength: 0)
            Text(dateText(l.finishedAt)).font(.system(size: 11)).foregroundStyle(cream.opacity(0.65))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spotSmall(_ s: LeaderboardSpot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "trophy.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(gold)
                caption("LEADERBOARD")
            }
            Spacer(minLength: 0)
            Text("#\(s.rank)").font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(gold)
            Text("of \(s.of) · \(s.boardText)").font(.system(size: 14, weight: .semibold)).foregroundStyle(cream)
            Spacer(minLength: 0)
            Text("\(s.averageText) · \(s.rounds) round\(s.rounds == 1 ? "" : "s")")
                .font(.system(size: 11)).foregroundStyle(cream.opacity(0.65)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recapMedium(_ last: WidgetLastRound?, _ spot: LeaderboardSpot?) -> some View {
        HStack(spacing: 12) {
            Group {
                if let last { lastSmall(last) } else {
                    VStack(alignment: .leading, spacing: 4) {
                        caption("LAST ROUND")
                        Spacer(minLength: 0)
                        Text("No round on this phone yet").font(.system(size: 13)).foregroundStyle(cream.opacity(0.7))
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Rectangle().fill(cream.opacity(0.15)).frame(width: 1)
            Group {
                if let spot { spotSmall(spot) } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: "trophy.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(gold)
                            caption("LEADERBOARD")
                        }
                        Spacer(minLength: 0)
                        Text(signedIn ? "Finish a full round or a nine to get on the board" : "Sign in to see your spot")
                            .font(.system(size: 13)).foregroundStyle(cream.opacity(0.7))
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // Start

    private var startSmall: some View {
        VStack(alignment: .leading, spacing: 4) {
            caption("MILES GRANT")
            Spacer(minLength: 0)
            Image(systemName: "flag.fill").font(.system(size: 30, weight: .bold)).foregroundStyle(gold)
            Text("Start a round").font(.system(size: 17, weight: .bold)).foregroundStyle(cream)
            Text(signedIn ? "Yardages and scoring" : "Sign in for the leaderboard")
                .font(.system(size: 11)).foregroundStyle(cream.opacity(0.65)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var startMedium: some View {
        HStack(spacing: 14) {
            Image(systemName: "flag.fill").font(.system(size: 40, weight: .bold)).foregroundStyle(gold)
                .frame(width: 70, height: 70)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 3) {
                caption("MILES GRANT")
                Text("Start a round").font(.system(size: 20, weight: .bold)).foregroundStyle(cream)
                Text("Yardages, scoring and lightning alerts. "
                     + (signedIn ? "Your score shows here as you play." : "Sign in to see your leaderboard spot."))
                    .font(.system(size: 12)).foregroundStyle(cream.opacity(0.7)).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
    }

    // Lock Screen

    private func circular(top: String, big: String, bottom: String) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Text(top).font(.system(size: 10, weight: .semibold))
                Text(big).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6).widgetAccentable()
                Text(bottom).font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
        }
    }

    private func rectangular(icon: String, title: String, line: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: icon).widgetAccentable()
                Text(title)
            }
            .font(.caption.weight(.semibold))
            Text(line).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            Text(detail).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon) }
    }

    private var spoken: String {
        switch content {
        case .playing(let r):
            "Round in progress. Hole \(r.hole), par \(r.par). "
                + (r.holesScored > 0 ? "\(r.toParText == "E" ? "Even" : r.toParText) through \(r.holesScored)." : "No score yet.")
        case .recap(let last, let spot):
            [last.map { "Last round \($0.gross), \($0.toParText == "E" ? "even" : $0.toParText)" },
             spot.map { "Leaderboard rank \($0.rank) of \($0.of)" }].compactMap { $0 }.joined(separator: ". ")
        case .start: "Miles Grant Golf. Start a round."
        }
    }
}

// MARK: - Samples (previews and the DEBUG gallery)

public enum WidgetSamples {
    public static func round(now: Date = .now) -> WidgetRound {
        WidgetRound(hole: 7, par: 4, label: "All 18", strokes: 27, toPar: 3, holesScored: 6, holeBearing: 12, updated: now)
    }
    public static func last(now: Date = .now) -> WidgetLastRound {
        WidgetLastRound(finishedAt: now.addingTimeInterval(-2 * 86400), label: "All 18", gross: 84, toPar: 12, holesPlayed: 18)
    }
    public static func spot(now: Date = .now) -> LeaderboardSpot {
        LeaderboardSpot(board: .eighteen, rank: 3, of: 12, average: 86.4, rounds: 4, fetchedAt: now)
    }
    public static func clear(now: Date = .now) -> WidgetConditions {
        WidgetConditions(wind: Wind(mph: 12, fromDegrees: 45, temperatureF: 84), lightning: nil, fetchedAt: now)
    }
    public static func lightning(now: Date = .now) -> WidgetConditions {
        let a = LightningRule.Alert(lastStrike: now.addingTimeInterval(-6 * 60), miles: 8, bearing: 225, count: 5)
        return WidgetConditions(wind: Wind(mph: 18, fromDegrees: 200, temperatureF: 79), lightning: a, fetchedAt: now)
    }
}
#endif
