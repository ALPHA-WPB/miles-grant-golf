import SwiftUI
import MGGKit

/// Dimmed backdrop + bottom sheet in the website's style.
struct MGSheet<Content: View>: View {
    var onDismiss: (() -> Void)?
    @ViewBuilder let content: () -> Content
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { onDismiss?() }
            VStack(spacing: 10) { content() }
                .padding(18)
                .frame(maxWidth: 520)
                .mgPanel(radius: 24, border: MG.gold.opacity(0.7), fill: MG.deep.opacity(0.98))
                .padding(10)
        }
    }
}

/// Big round hole number (website `.start-num`).
struct HoleNumberBadge: View {
    let number: Int
    var size: CGFloat = 64
    var body: some View {
        Text("\(number)").font(.system(size: size * 0.5, weight: .black)).foregroundStyle(.black)
            .frame(width: size, height: size).background(Circle().fill(MG.gold))
    }
}

/// "Moving to Hole 6?" when you walk onto the next tee (or after holing out).
struct HolePromptSheet: View {
    @Environment(AppModel.self) private var model
    let next: Int
    var onPick: () -> Void
    var body: some View {
        let h = model.course.hole(next) ?? model.hole
        let unfinished = model.scoring && !model.holeComplete && !model.skipped.contains(model.currentHole)
            && (!model.holeShots.isEmpty || model.scores[model.currentHole] != nil)
        MGSheet {
            HoleNumberBadge(number: h.number)
            (Text("Moving to ") + Text("Hole \(h.number)").foregroundStyle(MG.gold) + Text("?"))
                .font(MG.title(28)).foregroundStyle(MG.cream)
            Text("\(model.holeComplete ? "Nice — Hole \(model.currentHole) done" : "You're at the tee") · Par \(h.par) · \(h.tee(model.tee).yards) yds")
                .font(.system(size: 16)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
            if unfinished {
                Text("Hole \(model.currentHole) isn't finished yet. Its shots are kept, and you can go back to it any time.")
                    .font(.system(size: 14)).foregroundStyle(MG.amber).multilineTextAlignment(.center)
            }
            Button { model.moveTo(next) } label: { Text("✅ Yes, go to Hole \(h.number)") }
                .buttonStyle(MGGoldButtonStyle(size: 20))
            Button("Pick a different hole", action: onPick).buttonStyle(MGOutlineButtonStyle())
            Button("No, stay on Hole \(model.currentHole)") { model.declineHolePrompt() }
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(MG.mist).padding(.top, 2)
        }
    }
}

/// "Which hole are you on?" grid.
struct HolePickerSheet: View {
    @Environment(AppModel.self) private var model
    var onClose: () -> Void
    var body: some View {
        MGSheet(onDismiss: close) {
            Text("Which hole are you on?").font(MG.title(26)).foregroundStyle(MG.cream)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                // Always all 18 holes (owner, 2026-12-23: a Back 9 round showed only 10-18).
                ForEach(1...18, id: \.self) { n in
                    Button { model.pickHole(n); onClose() } label: {
                        Text("\(n)").font(.system(size: 22, weight: .heavy))
                            .foregroundStyle(n == model.currentHole ? .black : MG.cream)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(n == model.currentHole ? MG.gold : MG.panel, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(n == model.holePrompt ? MG.gold : MG.line, lineWidth: n == model.holePrompt ? 3 : 1))
                    }
                    .tapSound(.click)
                    .accessibilityLabel("Hole \(n)")
                }
            }
            Button("Cancel", action: close).buttonStyle(MGOutlineButtonStyle())
        }
    }
    private func close() {
        if model.holePrompt != nil { model.declineHolePrompt() }
        onClose()
    }
}

/// The scorecard pop-up during play (closes itself after 10 seconds, or on a tap).
struct ScorecardPopup: View {
    @Environment(AppModel.self) private var model
    var onClose: () -> Void
    @State private var countdown = 10

    var body: some View {
        let holes = Array(model.roundHoles).compactMap { model.course.hole($0) }
        let strokes = holes.reduce(0) { $0 + (model.scores[$1.number] ?? 0) }
        let par = holes.filter { model.scores[$0.number] != nil }.reduce(0) { $0 + $1.par }
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 0) {
                HStack {
                    MGLabel(text: "Scorecard", color: MG.gold, size: 15)
                    Spacer()
                    if strokes > 0 {
                        Text("\(strokes) (\(RoundSummary.toParText(strokes - par)))").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(strokes < par ? MG.player : strokes > par ? MG.red : MG.cream)
                    }
                    Button(action: onClose) { Image(systemName: "xmark").foregroundStyle(MG.mist) }.padding(.leading, 10)
                }
                .padding(.bottom, 8)
                Divider().overlay(MG.gold.opacity(0.25))
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(holes) { h in
                            let s = model.scores[h.number]
                            let skip = model.skipped.contains(h.number)
                            let d = (s != nil && !skip) ? s! - h.par : nil
                            HStack {
                                Text("\(h.number)").font(.system(size: 14, weight: h.number == model.currentHole ? .heavy : .medium))
                                    .foregroundStyle(h.number == model.currentHole ? MG.gold : MG.mist.opacity(0.6)).frame(width: 28, alignment: .leading)
                                Text("Par \(h.par)").font(.system(size: 12)).foregroundStyle(MG.mist.opacity(0.5))
                                Spacer()
                                Text(skip ? "—" : s.map(String.init) ?? "·").font(.system(size: 18, weight: .heavy))
                                    .foregroundStyle(skip ? MG.line : s != nil ? MG.cream : MG.mist.opacity(0.25)).frame(width: 40)
                                Text(d.map(RoundSummary.toParText) ?? "").font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(MG.scoreColor(d)).frame(width: 40)
                            }
                            .padding(.vertical, 6).padding(.horizontal, 4)
                            .background(h.number == model.currentHole ? MG.gold.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                Text("Tap anywhere to dismiss · closes in \(countdown)s").font(.system(size: 12).italic())
                    .foregroundStyle(MG.mist.opacity(0.5)).padding(.top, 8)
            }
            .padding(14)
            .frame(maxWidth: 420, maxHeight: 640)
            .mgPanel(radius: 18, border: MG.gold, fill: MG.deep.opacity(0.97))
            .padding(10)
        }
        .task {
            while countdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                countdown -= 1
            }
            onClose()
        }
    }
}

/// Hour-by-hour weather for the next 6 hours, plus the lightning check (website's weather panel).
struct ForecastPanel: View {
    @Environment(AppModel.self) private var model
    var onClose: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                MGLabel(text: "Next 6 hours · MG GOLF", color: MG.gold, size: 13)
                if let w = model.weather {
                    HStack(spacing: 14) {
                        Image(systemName: CourseWeather.icon(code: w.code, day: w.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 40))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(w.tempF)°").font(.system(size: 44, weight: .heavy)).foregroundStyle(MG.cream)
                            Text(CourseWeather.words(code: w.code) + (w.feelsLikeF.map { " · feels \($0)°" } ?? ""))
                                .font(.system(size: 15)).foregroundStyle(MG.mist)
                            Text("Wind \(w.windMph) mph\(w.gustMph.map { ", gusts \($0)" } ?? "")").font(.system(size: 15)).foregroundStyle(MG.mist)
                        }
                    }
                    VStack(spacing: 0) {
                        ForEach(w.nextHours()) { h in
                            HStack {
                                Text(h.label).font(.system(size: 16, weight: .bold)).foregroundStyle(MG.cream).frame(width: 60, alignment: .leading)
                                Image(systemName: CourseWeather.icon(code: h.code, day: h.isDay)).symbolRenderingMode(.multicolor)
                                    .frame(width: 30)
                                Text("\(h.tempF)°").font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.cream).frame(width: 48)
                                Text("\(h.rainChance)%").font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(h.rainChance >= 40 ? MG.blue : MG.mist).frame(width: 48)
                                Spacer()
                                Text("\(h.windMph)–\(h.gustMph) mph").font(.system(size: 14)).foregroundStyle(MG.mist)
                            }
                            .padding(.vertical, 7)
                            Divider().overlay(MG.line)
                        }
                    }
                } else {
                    ProgressView().tint(MG.gold)
                }
                lightningLine
                Text("Tap anywhere to close").font(.system(size: 12)).foregroundStyle(MG.muted)
            }
            .padding(18)
            .frame(maxWidth: 440)
            .mgPanel(radius: 20, border: MG.gold, fill: MG.deep.opacity(0.95))
            .tourTarget("forecast")
            .padding(12)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
    }

    @ViewBuilder private var lightningLine: some View {
        if let a = model.lightningAlert {
            Text("⚡ Lightning \(Int(a.miles)) mi \(a.direction) — all clear \(a.allClearAt.formatted(date: .omitted, time: .shortened)) if no more strikes")
                .font(.system(size: 14, weight: .bold)).foregroundStyle(.black).padding(8)
                .background(MG.amber, in: RoundedRectangle(cornerRadius: 10))
        } else if model.lightningCheckedAt != nil {
            Text("⚡ No lightning within \(Int(LightningRule.radiusMiles)) miles").font(.system(size: 14, weight: .semibold)).foregroundStyle(MG.player)
        } else {
            Text("⚡ Checking for lightning…").font(.system(size: 14)).foregroundStyle(MG.mist)
        }
    }
}
