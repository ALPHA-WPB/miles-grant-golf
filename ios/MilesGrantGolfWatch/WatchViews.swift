import SwiftUI
import MGGKit

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        TabView {
            YardageView()
            ScoreView()
            ShotView()
        }
        .tabViewStyle(.verticalPage)
    }
}

struct YardageView: View {
    @Environment(WatchModel.self) private var model
    @State private var crown = 0.0

    var body: some View {
        let y = model.yardages
        VStack(spacing: 2) {
            if let a = model.lightningAlert {
                Label("Lightning \(Int(a.miles)) mi \(a.direction)", systemImage: "cloud.bolt.fill")
                    .font(.caption2.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 6).background(.yellow, in: Capsule())
            }
            HStack {
                Button { model.step(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain)
                    .accessibilityLabel("Previous hole")
                Spacer()
                Text("Hole \(model.hole.number) · Par \(model.hole.par)").font(.headline)
                Spacer()
                Button { model.step(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(.plain)
                    .accessibilityLabel("Next hole")
            }
            .padding(.trailing, 10) // keep clear of the vertical page dots
            Text("\(y.middle)")
                .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.5)
                .accessibilityLabel("\(y.middle) yards to the \(model.hole.pinSetAt == nil ? "middle" : "pin")")
            HStack {
                VStack { Text("\(y.front)").font(.title3.bold()); Text("Front").font(.caption2).foregroundStyle(.secondary) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Front \(y.front) yards")
                Spacer()
                VStack { Text("\(y.back)").font(.title3.bold()); Text("Back").font(.caption2).foregroundStyle(.secondary) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Back \(y.back) yards")
            }
            if !model.location.isOnCourse {
                Text("From \(model.tee.label.lowercased()) tee").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
        .focusable()
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low)
        .onChange(of: crown) { old, new in if Int(new) != Int(old) { model.step(Int(new) > Int(old) ? 1 : -1) } }
    }
}

struct ScoreView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let par = model.hole.par
        let strokes = model.scores[model.hole.number]
        VStack(spacing: 6) {
            Text("Hole \(model.hole.number) score").font(.headline)
            HStack(spacing: 14) {
                Button { model.setScore((strokes ?? par) - 1) } label: { Image(systemName: "minus") }
                    .accessibilityLabel("Remove a stroke")
                Text(strokes.map(String.init) ?? "–").font(.system(size: 44, weight: .bold, design: .rounded)).frame(minWidth: 50)
                    .accessibilityLabel(strokes == nil ? "No score yet" : "\(strokes!) stroke\(strokes! == 1 ? "" : "s")")
                Button { model.setScore((strokes ?? par - 1) + 1) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add a stroke")
            }
            if model.swings.isRunning, model.swings.count > 0, strokes == nil {
                Button("Use \(model.swings.count) swings") { model.setScore(model.swings.count) }.font(.caption)
            }
            Text("Total \(model.scores.values.reduce(0, +))").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ShotView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            Button { model.markShot() } label: {
                Label("Mark shot", systemImage: "mappin.and.ellipse").frame(maxWidth: .infinity)
            }
            .disabled(model.location.coordinate == nil)
            if let d = model.lastShotYards {
                Text("\(d) yds").font(.system(size: 36, weight: .bold, design: .rounded))
                Text("since last mark").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Tap where you hit from, walk to your ball to see the distance.")
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Toggle(isOn: Binding(get: { model.swings.isRunning }, set: { $0 ? model.swings.start() : model.swings.stop() })) {
                Text("Count swings (\(model.swings.count))").font(.caption)
            }
            .disabled(!model.swings.isAvailable)
        }
    }
}
