import ActivityKit
import SwiftUI
import WidgetKit
import MGGKit

/// iPhone widget extension: the Lock Screen / StandBy Live Activity for a round in progress, the
/// Dynamic Island views (required, even though Richard's 13 Pro Max has none), and the small layout
/// the Apple Watch shows in its Smart Stack; plus the Home Screen / Lock Screen widgets (HomeWidgets.swift).
@main
struct MilesGrantGolfWidgets: WidgetBundle {
    var body: some Widget {
        RoundLiveActivity()
        ConditionsWidget()
        RoundWidget()
    }
}

private let gold = Color(red: 0.831, green: 0.686, blue: 0.216)    // #d4af37
private let green = Color(red: 0.039, green: 0.110, blue: 0.071)   // #0a1c12
private let cream = Color(red: 0.941, green: 0.918, blue: 0.839)   // #f0ead6
private let warn = Color(red: 1.0, green: 0.80, blue: 0.0)

typealias RoundState = RoundActivityAttributes.ContentState

struct RoundLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RoundActivityAttributes.self) { context in
            RoundLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(green.opacity(0.92))
                .activitySystemActionForegroundColor(gold)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Hole \(s.hole)").font(.headline)
                        Text("Par \(s.par)").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(s.toParText).font(.headline).monospacedDigit()
                        Text(s.holesScored > 0 ? "thru \(s.holesScored)" : "no score").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(RoundLockScreenView.distValue(s.middle)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(gold)
                        Text(RoundLockScreenView.distUnit(s.middle)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if s.lightning { LightningLine(state: s) } else { FrontBackLine(state: s) }
                }
            } compactLeading: {
                HStack(spacing: 2) {
                    Image(systemName: s.lightning ? "bolt.fill" : "flag.fill").foregroundStyle(s.lightning ? warn : gold)
                    Text("\(s.hole)").bold()
                }
            } compactTrailing: {
                Text(DistanceText.bareShort(s.middle)).bold().monospacedDigit().foregroundStyle(gold)
            } minimal: {
                if s.lightning {
                    Image(systemName: "bolt.fill").foregroundStyle(warn)
                } else {
                    Text(DistanceText.bareShort(s.middle)).font(.caption2.bold()).monospacedDigit().foregroundStyle(gold)
                }
            }
            .keylineTint(gold)
        }
        // .small is what the Apple Watch Smart Stack (and CarPlay) shows.
        .supplementalActivityFamilies([.small, .medium])
    }
}

/// Lock Screen and StandBy (and the Watch Smart Stack, which uses the `.small` family).
struct RoundLockScreenView: View {
    @Environment(\.activityFamily) private var family
    let attributes: RoundActivityAttributes
    let state: RoundState

    var body: some View {
        Group {
            switch family {
            case .small: small
            default: medium
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// iPhone Lock Screen / StandBy: hole and par on the left, big yardage in the middle, score on the right; then
    /// the shot line (live distance from the shot start, last shot, wind, plays-like) and the swing button.
    private var medium: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "flag.fill").foregroundStyle(gold)
                        Text("Hole \(state.hole)").font(.headline)
                    }
                    Text("Par \(state.par)").font(.subheadline).foregroundStyle(cream.opacity(0.75))
                    if let w = state.windMph {
                        HStack(spacing: 3) {
                            Image(systemName: "location.north.fill").font(.caption2).rotationEffect(.degrees(state.windArrow ?? 0))
                            Text("\(w) mph").font(.caption)
                        }
                        .foregroundStyle(Color(red: 0.38, green: 0.65, blue: 0.98))
                    }
                }
                Spacer(minLength: 4)
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(Self.distValue(state.middle)).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(gold)
                            .contentTransition(.numericText(value: Double(state.middle)))
                        Text(Self.distUnit(state.middle)).font(.caption).foregroundStyle(cream.opacity(0.75))
                    }
                    if let p = state.playsLike {
                        Text("plays \(p)").font(.caption2.bold()).foregroundStyle(cream.opacity(0.85))
                    } else {
                        Text(state.live ? "to middle" : "from tee").font(.caption2).foregroundStyle(cream.opacity(0.6))
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(state.toParText).font(.title2.bold()).monospacedDigit()
                    Text(state.holesScored > 0 ? "thru \(state.holesScored)" : attributes.roundLabel)
                        .font(.caption).foregroundStyle(cream.opacity(0.75))
                }
            }
            if state.lightning {
                LightningLine(state: state)
            } else {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        // What the last tap did, so you know it worked without unlocking (owner's P6).
                        if let n = state.notice {
                            Text(n).font(.caption.bold()).foregroundStyle(gold).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if state.shotStarted == true, state.notice == nil || state.lastShot == nil {
                            Text("This shot so far").font(.caption2).foregroundStyle(cream.opacity(0.7))
                            Text(DistanceText.text(state.shotSoFar ?? 0)).font(.headline.monospacedDigit()).foregroundStyle(cream)
                        } else if let l = state.lastShot {
                            Text("Last shot").font(.caption2).foregroundStyle(cream.opacity(0.7))
                            Text(DistanceText.text(l) + (state.lastToPin.map { " · \(DistanceText.bareShort($0)) to pin" } ?? ""))
                                .font(.headline.monospacedDigit()).foregroundStyle(cream).lineLimit(1).minimumScaleFactor(0.7)
                        } else {
                            Text("F \(DistanceText.bareShort(state.front)) · B \(DistanceText.bareShort(state.back))").font(.caption.monospacedDigit()).foregroundStyle(cream.opacity(0.8))
                        }
                    }
                    Spacer(minLength: 4)
                    // Marks the shot without unlocking (runs in the app).
                    Button(intent: SwingIntent()) {
                        Text(state.shotStarted == true ? "TAP AT BALL" : "TAP BEFORE SWING")
                            .font(.system(size: 14, weight: .black)).foregroundStyle(.black)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(gold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(cream)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Yards up to 999, then miles with one decimal (same rule as the app).
    static func distValue(_ y: Int) -> String { DistanceText.parts(y).value }
    static func distUnit(_ y: Int) -> String { DistanceText.parts(y).short }

    /// Apple Watch Smart Stack: a short row of facts, readable at a glance on the wrist.
    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: state.lightning ? "bolt.fill" : "flag.fill").foregroundStyle(state.lightning ? warn : gold)
                Text("Hole \(state.hole) · Par \(state.par)").font(.caption.bold())
                Spacer(minLength: 2)
                Text(state.toParText).font(.caption.bold()).monospacedDigit()
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Self.distValue(state.middle)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(gold)
                Text(Self.distUnit(state.middle)).font(.caption2).foregroundStyle(cream.opacity(0.75))
            }
            if let mi = state.lightningMiles {
                Text("Lightning \(mi) mi \(state.lightningDirection ?? "")").font(.caption2.bold()).foregroundStyle(warn)
            } else {
                Text("F \(DistanceText.bareShort(state.front)) · B \(DistanceText.bareShort(state.back))").font(.caption2).foregroundStyle(cream.opacity(0.75)).monospacedDigit()
            }
        }
        .foregroundStyle(cream)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }

    private var spoken: String {
        var parts = ["Hole \(state.hole), par \(state.par)", "\(DistanceText.spoken(state.middle)) to the middle of the green",
                     "front \(DistanceText.bare(state.front)), back \(DistanceText.bare(state.back))"]
        if state.holesScored > 0 { parts.append("\(state.toParText == "E" ? "even" : state.toParText) through \(state.holesScored)") }
        if let mi = state.lightningMiles { parts.append("Lightning \(mi) miles \(state.lightningDirection ?? ""), take shelter") }
        return parts.joined(separator: ". ")
    }
}

struct FrontBackLine: View {
    let state: RoundState
    var body: some View {
        HStack {
            Label { Text("Front \(DistanceText.bareShort(state.front))") } icon: { Image(systemName: "arrow.down.to.line") }
            Spacer()
            Label { Text("Back \(DistanceText.bareShort(state.back))") } icon: { Image(systemName: "arrow.up.to.line") }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(cream.opacity(0.8))
        .labelStyle(.titleAndIcon)
    }
}

struct LightningLine: View {
    let state: RoundState
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill")
            Text("Lightning \(state.lightningMiles ?? 0) mi \(state.lightningDirection ?? ""). Take shelter.")
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let clear = state.allClearAt {
                Text("clear \(clear, style: .time)").font(.caption2)
            }
        }
        .font(.caption.bold())
        .foregroundStyle(.black)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(warn, in: Capsule())
    }
}

// MARK: Previews

extension RoundActivityAttributes {
    static let preview = RoundActivityAttributes(roundLabel: "All 18")
}

extension RoundActivityAttributes.ContentState {
    static let walking = RoundState(hole: 7, par: 4, yardages: GreenYardages(front: 142, middle: 156, back: 170),
                                    live: true, toPar: 3, holesScored: 6, lightning: nil)
    static let firstTee = RoundState(hole: 1, par: 5, yardages: GreenYardages(front: 470, middle: 486, back: 501),
                                     live: false, toPar: nil, holesScored: 0, lightning: nil)
    static let storm: RoundState = {
        var s = RoundState(hole: 12, par: 3, yardages: GreenYardages(front: 128, middle: 141, back: 153),
                           live: true, toPar: -1, holesScored: 11, lightning: nil)
        s.lightningMiles = 8
        s.lightningDirection = "W"
        s.allClearAt = .now.addingTimeInterval(30 * 60)
        return s
    }()
}

#Preview("Lock Screen", as: .content, using: RoundActivityAttributes.preview) {
    RoundLiveActivity()
} contentStates: {
    RoundState.walking
    RoundState.firstTee
    RoundState.storm
}

#Preview("Island compact", as: .dynamicIsland(.compact), using: RoundActivityAttributes.preview) {
    RoundLiveActivity()
} contentStates: {
    RoundState.walking
    RoundState.storm
}

#Preview("Island expanded", as: .dynamicIsland(.expanded), using: RoundActivityAttributes.preview) {
    RoundLiveActivity()
} contentStates: {
    RoundState.walking
    RoundState.storm
}

#Preview("Island minimal", as: .dynamicIsland(.minimal), using: RoundActivityAttributes.preview) {
    RoundLiveActivity()
} contentStates: {
    RoundState.walking
    RoundState.storm
}
