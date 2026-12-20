import SwiftUI
import WidgetKit
import MGGKit

/// Watch face complication: hole number and yardage to the middle of the green (or the pin).
/// The Watch app writes a `ComplicationSnapshot` to the shared App Group and asks WidgetKit to reload.
/// With no recent round it shows the gold flag and simply opens the app.
@main
struct MilesGrantGolfWatchWidgets: WidgetBundle {
    var body: some Widget { YardageComplication() }
}

struct YardageEntry: TimelineEntry {
    let date: Date
    let snapshot: ComplicationSnapshot?
}

struct YardageProvider: TimelineProvider {
    static let sample = ComplicationSnapshot(hole: 7, par: 4, yardages: GreenYardages(front: 142, middle: 156, back: 170),
                                             live: true, updated: .now)

    func placeholder(in context: Context) -> YardageEntry { YardageEntry(date: .now, snapshot: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (YardageEntry) -> Void) {
        let s = ComplicationSnapshot.load(from: ComplicationSnapshot.sharedDefaults)
        completion(YardageEntry(date: .now, snapshot: context.isPreview ? (s ?? Self.sample) : s))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<YardageEntry>) -> Void) {
        let now = Date.now
        guard let s = ComplicationSnapshot.load(from: ComplicationSnapshot.sharedDefaults), !s.isStale(at: now) else {
            completion(Timeline(entries: [YardageEntry(date: now, snapshot: nil)], policy: .never))
            return
        }
        // Show the yardage now, then fall back to the flag once it goes stale. The app reloads on changes.
        let staleAt = s.updated.addingTimeInterval(ComplicationSnapshot.staleAfter)
        completion(Timeline(entries: [YardageEntry(date: now, snapshot: s), YardageEntry(date: staleAt, snapshot: nil)],
                            policy: .never))
    }
}

private let gold = Color(red: 0.831, green: 0.686, blue: 0.216)

struct YardageComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: YardageEntry

    var body: some View {
        Group {
            if let s = entry.snapshot { yardage(s) } else { idle }
        }
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private func yardage(_ s: ComplicationSnapshot) -> some View {
        switch family {
        case .accessoryInline:
            Text("H\(s.hole) · \(DistanceText.text(s.middle))")
        case .accessoryCorner:
            Text(DistanceText.bareShort(s.middle)).font(.title3.bold()).monospacedDigit()
                .widgetLabel { Text("Hole \(s.hole)") }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Image(systemName: "flag.fill").foregroundStyle(gold)
                    Text("Hole \(s.hole) · Par \(s.par)").font(.headline)
                }
                Text(DistanceText.text(s.middle)).font(.title2.bold()).monospacedDigit().widgetAccentable()
                Text("F \(DistanceText.bareShort(s.front)) · B \(DistanceText.bareShort(s.back))\(s.live ? "" : " · from tee")")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default: // circular
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: -2) {
                    Text("H\(s.hole)").font(.system(size: 11, weight: .semibold))
                    Text(DistanceText.bareShort(s.middle)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).widgetAccentable()
                }
            }
        }
    }

    @ViewBuilder private var idle: some View {
        switch family {
        case .accessoryInline:
            Text("MG GOLF")
        case .accessoryRectangular:
            HStack {
                Image(systemName: "flag.fill").foregroundStyle(gold)
                Text("MG GOLF").font(.headline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryCorner:
            Image(systemName: "flag.fill").font(.title3).foregroundStyle(gold)
                .widgetLabel { Text("MG GOLF") }
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "flag.fill").font(.title3).foregroundStyle(gold).widgetAccentable()
            }
        }
    }

    private var spoken: String {
        guard let s = entry.snapshot else { return "MG GOLF" }
        return "Hole \(s.hole), \(DistanceText.spoken(s.middle)) to the green"
    }
}

struct YardageComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "golf.milesgrant.yardage", provider: YardageProvider()) { entry in
            YardageComplicationView(entry: entry)
        }
        .configurationDisplayName("Yardage")
        .description("Hole and yardage to the green.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

#Preview(as: .accessoryRectangular) {
    YardageComplication()
} timeline: {
    YardageEntry(date: .now, snapshot: YardageProvider.sample)
    YardageEntry(date: .now, snapshot: nil)
}
