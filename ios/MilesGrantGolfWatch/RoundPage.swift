import SwiftUI
import MGGKit

/// Round & workout: start/end the round, heart rate, calories, steps, and the only two quick toggles on the Watch
/// (Voice mute, Auto swing detection). Everything else is set on the iPhone.
struct RoundPage: View {
    @Environment(WatchModel.self) private var model
    @State private var confirmEnd = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if model.roundActive {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        FitText(elapsed(at: ctx.date), size: 28, weight: .bold, color: WatchTheme.gold)
                    }
                    stats
                } else {
                    FitText("No round yet", size: 20, weight: .semibold, color: WatchTheme.gold)
                    Text("Starts by itself on the 1st or 10th tee, or from your iPhone.")
                        .font(.footnote).foregroundStyle(WatchTheme.dim).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle(isOn: Binding(get: { model.settings.voiceMuted }, set: { model.setVoiceMuted($0) })) {
                    Label("Mute voice", systemImage: "speaker.slash").lineLimit(1).minimumScaleFactor(0.6)
                }
                Toggle(isOn: Binding(get: { model.settings.autoSwingDetection }, set: { model.setAutoSwing($0) })) {
                    Label("Auto swing", systemImage: "figure.golf").lineLimit(1).minimumScaleFactor(0.6)
                }
                if let p = model.workout.problem {
                    Text(p).font(.footnote).foregroundStyle(WatchTheme.warn).fixedSize(horizontal: false, vertical: true)
                }
                #if DEBUG
                Button("Save swing trace") { Task { _ = await model.sensors.captureTrace(label: "swing", expected: nil) } }
                    .font(.footnote)
                #endif
                if model.roundActive {
                    BottomButton(title: "End round", systemImage: "flag.checkered", prominent: false) { confirmEnd = true }
                } else {
                    BottomButton(title: "Start round", systemImage: "play.fill") {
                        Task { await model.startRound(hole: model.currentHole, auto: false) }
                    }
                }
            }
            .scenePadding(.horizontal)
        }
        .pageToolbar("Round")
        .containerBackground(WatchTheme.background.gradient, for: .tabView)
        .confirmationDialog("End the round?", isPresented: $confirmEnd) {
            Button("End round", role: .destructive) { Task { await model.endRound() } }
            Button("Keep playing", role: .cancel) {}
        }
    }

    private var stats: some View {
        let w = model.workout
        return Grid(horizontalSpacing: 6, verticalSpacing: 2) {
            GridRow {
                stat(w.heartRate.map { "\(Int($0.rounded()))" } ?? "–", "BPM", "heart.fill", WatchTheme.back)
                stat("\(Int(w.activeCalories.rounded()))", "CAL", "flame.fill", WatchTheme.gold)
                stat("\(Int(w.steps.rounded()))", "STEPS", "shoeprints.fill", WatchTheme.front)
            }
        }
    }

    private func stat(_ v: String, _ unit: String, _ icon: String, _ c: Color) -> some View {
        VStack(spacing: 0) {
            Image(systemName: icon).foregroundStyle(c).font(.caption2)
            FitText(v, size: 18, weight: .bold)
            Text(unit).font(.system(size: 9, weight: .medium)).foregroundStyle(WatchTheme.dim).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(v) \(unit.lowercased())")
    }

    private func elapsed(at now: Date) -> String {
        let start = model.workout.startDate ?? model.sync.round?.startedAt ?? now
        let s = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}
