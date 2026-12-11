import SwiftUI
import MGGKit

/// The Play screen, laid out like the website's: the hole fills the whole phone (3D first, or the satellite
/// map), with everything floating on top. Hole bar and Help along the top, To Pin and Shots on the left,
/// a slim button strip on the right (Temp, Wind, Rain, Radar, Sat, 3D, Card), the 3D controls bottom left,
/// the gold swing button bottom right, and the score dock above the tab bar while keeping score.
/// Tap the map to hide everything for 5 seconds.
struct PlayScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mapMode") private var mapMode = "3d"
    @State private var view3D = Hole3DController()
    @State private var topHeight: CGFloat = 70
    @State private var dockHeight: CGFloat = 90
    @State private var recenter = 0
    @State private var focused = false
    @State private var focusTask: Task<Void, Never>?
    @State private var showPicker = false
    @State private var showForecast = false
    @State private var showScorecard = false
    @State private var showPlaysLike = false
    @State private var showPinSetter = false
    @State private var confirmPickUp = false
    var onFinish: () -> Void = {}
    var onHelp: () -> Void = {}

    private var is3D: Bool { mapMode == "3d" && !model.radarOn }

    var body: some View {
        let hole = model.hole
        ZStack {
            stage(hole)
                .ignoresSafeArea()

            overlays(hole)
                .opacity(focused ? 0 : 1)
                .allowsHitTesting(!focused)
                .animation(.easeInOut(duration: 0.35), value: focused)

            if let flash = model.shotFlash {
                ShotFlashView(info: flash) { model.shotFlash = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .zIndex(5)
            }
            if showScorecard {
                ScorecardPopup { showScorecard = false }
                    .transition(.opacity)
                    .zIndex(6)
            }
            if let next = model.holePrompt, model.shotFlash == nil, !showPicker {
                HolePromptSheet(next: next, onPick: { showPicker = true })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(7)
            }
            if showPicker {
                HolePickerSheet { showPicker = false }
                    .transition(.opacity)
                    .zIndex(8)
            }
            if showForecast {
                ForecastPanel { showForecast = false }
                    .transition(.opacity)
                    .zIndex(9)
            }
        }
        .animation(.snappy, value: model.holePrompt)
        .animation(.snappy, value: showPicker)
        .animation(.snappy, value: model.shotFlash)
        .sheet(isPresented: $showPinSetter) { PinSetterView() }
        .task(id: model.shotFlash?.id) {
            guard model.shotFlash != nil else { return }
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { model.shotFlash = nil }
        }
        .task(id: "\(hole.number)-\(model.tee.rawValue)-\(hole.green.lat)-\(is3D)") {
            guard is3D else { return }
            await view3D.load(hole: hole, tee: model.tee, wind: model.wind, reduceMotion: reduceMotion)
            view3D.update(me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom)
        }
        .onChange(of: model.wind) { _, w in view3D.setWind(w) }
        .onChange(of: overlayKey) { _, _ in view3D.update(me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom) }
        .task(id: "\(hole.number)-\(is3D)") {
            HoleDrawingStore.pruneStale()
            guard !is3D else { return }
            while !Task.isCancelled {
                await MapConnectivity.shared.check(hole: hole)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }       // website keeps the screen awake too
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var overlayKey: String {
        let g = model.gps.map { "\(Int($0.lat * 1e5)),\(Int($0.lng * 1e5))" } ?? "-"
        return "\(g)-\(model.holeShots.count)-\(model.shotFrom != nil)-\(view3D.loadedHole ?? 0)"
    }

    // MARK: The hole, edge to edge

    @ViewBuilder private func stage(_ hole: Hole) -> some View {
        if is3D {
            ZStack {
                Color(red: 0.62, green: 0.79, blue: 0.92)
                if view3D.scene != nil {
                    Hole3DSceneView(controller: view3D,
                                    onLongPress: { p in view3D.measure(at: p, me: model.gps, hole: hole, tee: model.tee) },
                                    onTap: { if view3D.rangefinder != nil { view3D.rangefinder = nil } else { tapMap() } })
                } else if view3D.failed {
                    VStack(spacing: 10) {
                        Image(systemName: "cube.transparent").font(.largeTitle)
                        Text("3D view unavailable for this hole").font(.headline)
                        Button("Show the satellite map") { mapMode = "2d" }.buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(MG.deep)
                } else {
                    HoleLoadingView(hole: hole)
                }
                if let r = view3D.rangefinder { RangefinderBadge(result: r) }
            }
        } else if !MapConnectivity.shared.online || MapConnectivity.shared.tiles == .failed {
            // No signal: the hole drawn from the app's own course data (an app extra the website doesn't have).
            HoleDrawingView(hole: hole, tee: model.tee, me: model.gps, heading: .constant(0))
                .safeAreaPadding(.top, topHeight + 20)
                .safeAreaPadding(.bottom, dockHeight + 40)
                .onTapGesture(perform: tapMap)
        } else {
            SatelliteHoleMap(hole: hole, tee: model.tee, me: model.gps, shots: model.holeShots, shotFrom: model.shotFrom,
                             radar: model.radarOn ? model.radar : nil,
                             padding: UIEdgeInsets(top: topHeight + 20, left: 24, bottom: dockHeight + 40, right: 24),
                             recenter: recenter, onTap: tapMap)
        }
    }

    private func tapMap() {
        focusTask?.cancel()
        if focused { focused = false; recenter += 1; return }
        focused = true
        focusTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { focused = false; recenter += 1 }
        }
    }

    // MARK: Floating controls

    /// Top block (hole bar, boxes, strip) pinned to the top and bottom block (3D pad, swing button, score dock)
    /// pinned to the bottom as two layers, so on a short phone they can't push each other off the screen.
    private func overlays(_ hole: Hole) -> some View {
        ZStack {
            VStack(spacing: 0) {
                topBlock(hole)
                Spacer(minLength: 0)
            }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                bottomBlock(hole)
            }
        }
    }

    @ViewBuilder private func topBlock(_ hole: Hole) -> some View {
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    HoleBar(hole: hole, onPick: { showPicker = true })
                    Button(action: onHelp) {
                        VStack(spacing: 0) {
                            Text("?").font(MG.title(22)).foregroundStyle(MG.gold)
                            MGLabel(text: "Help", color: MG.cream, size: 10)
                        }
                        .frame(width: 58, height: 62)
                        .mgPanel(radius: 18, border: MG.gold)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("How this app works")
                }
                if let alert = model.lightningAlert { LightningBanner(alert: alert) }
                if model.longestToday > 0 { LongestPill(yards: model.longestToday) }
            }
            .padding(.horizontal, 10)
            .background(GeometryReader { g in Color.clear.onAppear { topHeight = g.size.height }
                .onChange(of: g.size.height) { _, h in topHeight = h } })

            HStack(alignment: .top, spacing: 0) {
                sideBoxes(hole)
                Spacer(minLength: 8)
                edgeStrip
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
    }

    @ViewBuilder private func bottomBlock(_ hole: Hole) -> some View {
            Group {
                if is3D, view3D.scene != nil {
                    Hole3DControls(controller: view3D) {
                        if !model.holeComplete { SwingButton() }
                    }
                } else {
                    HStack(alignment: .bottom) {
                        if !is3D { recenterButton }
                        Spacer(minLength: 6)
                        if !model.holeComplete { SwingButton() }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            dock(hole)
    }

    /// Satellite map only: frame the hole again.
    private var recenterButton: some View {
                        Button { recenter += 1 } label: {
                            Image(systemName: "scope").font(.system(size: 20, weight: .bold)).foregroundStyle(MG.gold)
                                .frame(width: 52, height: 52).mgPanel(radius: 26, border: MG.gold)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Recenter the hole")
    }

    private func sideBoxes(_ hole: Hole) -> some View {
        VStack(spacing: 8) {
            // To pin
            VStack(spacing: 2) {
                MGLabel(text: "⛳ To pin")
                if let d = model.yardsToPin {
                    Text("\(d)").font(.system(size: 48, weight: .heavy, design: .rounded)).foregroundStyle(MG.gold)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("yards").font(.system(size: 15, weight: .semibold)).foregroundStyle(MG.cream)
                } else {
                    Text("—").font(.system(size: 40, weight: .heavy)).foregroundStyle(MG.muted)
                    Text(model.location.coordinate == nil ? "No GPS" : "off hole").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MG.mist)
                }
                if model.yardsToFront != nil || model.yardsToBack != nil {
                    HStack(spacing: 4) {
                        Text("F \(model.yardsToFront.map(String.init) ?? "—")").foregroundStyle(MG.player)
                        Text("·").foregroundStyle(MG.mist.opacity(0.5))
                        Text("B \(model.yardsToBack.map(String.init) ?? "—")").foregroundStyle(MG.mist)
                    }
                    .font(.system(size: 14, weight: .bold))
                }
                if let p = model.playsLike, model.yardsToPin != nil, abs(p.adjustment) >= 2 {
                    Button { showPlaysLike.toggle() } label: {
                        Text("≈ plays \(p.yards)").font(.system(size: 13, weight: .heavy)).foregroundStyle(MG.amber)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showPlaysLike) { PlaysLikeDetail(p: p).presentationCompactAdaptation(.popover) }
                    .accessibilityLabel("Plays like \(p.yards) yards. Tap for the breakdown")
                }
                if let age = model.pinAge {
                    Text("Pin \(age)").font(.system(size: 10, weight: .bold)).foregroundStyle(MG.mist.opacity(0.7))
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 6)
            .frame(width: 128)
            .mgPanel(radius: 16)
            .accessibilityElement(children: .combine)

            // Shots
            VStack(spacing: 4) {
                MGLabel(text: model.holeShots.isEmpty ? "Shots" : "Shots · \(model.holeShots.count)")
                if model.holeShots.isEmpty {
                    Capsule().fill(MG.muted).frame(width: 34, height: 3).padding(.vertical, 10)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(model.holeShots.enumerated()), id: \.offset) { i, s in
                                HStack {
                                    Text("#\(i + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(MG.mist.opacity(0.6))
                                    Spacer()
                                    Text("\(s.yards)").font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.player)
                                    Text("yds").font(.system(size: 10)).foregroundStyle(MG.mist.opacity(0.5))
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 8)
            .frame(width: 128)
            .mgPanel(radius: 16)

            if model.scoring {
                Button { showScorecard = true } label: {
                    Label("Card", systemImage: "list.number").font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.cream)
                        .frame(width: 128, height: 40).mgPanel(radius: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show the scorecard")
            }
            if model.isAdmin {
                Button { showPinSetter = true } label: {
                    Text("📍 Set pin").font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.gold)
                        .frame(width: 128, height: 44).mgPanel(radius: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Set today's pin on hole \(hole.number)")
            }
        }
    }

    private var edgeStrip: some View {
        VStack(spacing: 6) {
            if let w = model.weather {
                stripButton(label: "Temp", value: "\(w.tempF)°") { showForecast = true }
            }
            if let wind = model.wind {
                let heading = Geo.bearing(model.hole.tee(model.tee).coordinate, model.hole.green)
                stripButton(label: nil, value: "\(Int(wind.mph.rounded()))", icon: AnyView(
                    Image(systemName: "location.north.fill").font(.system(size: 13))
                        .rotationEffect(.degrees(wind.arrowDegrees(heading: heading)))
                        .foregroundStyle(MG.blue))) { showForecast = true }
                    .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour, \(wind.relativeDescription(holeBearing: heading).lowercased())")
            }
            if let w = model.weather {
                stripButton(label: "Rain", value: rainText(w.rainMinutes), valueColor: rainColor(w.rainMinutes)) { showForecast = true }
            }
            stripButton(label: "Radar", value: nil, icon: AnyView(Image(systemName: model.radarOn ? "cloud.rain.fill" : "dot.radiowaves.left.and.right")
                .font(.system(size: 16)).foregroundStyle(model.radarOn ? MG.blue : MG.cream)), on: model.radarOn) {
                model.radarOn.toggle()
            }
            stripButton(label: "Sat", value: nil, icon: AnyView(Image(systemName: "globe.americas.fill").font(.system(size: 15))
                .foregroundStyle(MG.cream)), on: !is3D) { model.radarOn = false; mapMode = "2d" }
            stripButton(label: "3D", value: nil, icon: AnyView(Image(systemName: "flag.fill").font(.system(size: 14))
                .foregroundStyle(is3D ? .black : MG.cream)), on: is3D) { model.radarOn = false; mapMode = "3d" }
        }
        .frame(width: 58)
    }

    private func rainText(_ m: Int?) -> String {
        guard let m else { return "48h+" }
        if m == 0 { return "Now" }
        return m < 60 ? "\(m)m" : "\(Int((Double(m) / 60).rounded()))h"
    }

    private func rainColor(_ m: Int?) -> Color {
        guard let m else { return MG.mist }
        return m == 0 ? MG.red : m < 60 ? MG.amber : MG.mist
    }

    private func stripButton(label: String?, value: String?, valueColor: Color = MG.cream, icon: AnyView? = nil,
                             on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let icon { icon }
                if let label { MGLabel(text: label, color: on ? .black : MG.mist, size: 10) }
                if let value {
                    Text(value).font(.system(size: 16, weight: .heavy)).foregroundStyle(on ? .black : valueColor)
                        .minimumScaleFactor(0.6).lineLimit(1)
                }
            }
            .frame(width: 58, height: 48)
            .mgPanel(radius: 14, border: on ? MG.gold : MG.gold.opacity(0.55), fill: on ? MG.gold : MG.deep.opacity(0.86))
        }
        .buttonStyle(.plain)
    }

    // MARK: Score dock (while keeping score)

    @ViewBuilder private func dock(_ hole: Hole) -> some View {
        VStack(spacing: 6) {
            if model.scoring && model.holeComplete {
                if model.currentHole < model.roundHoles.upperBound {
                    Button { model.nextHole() } label: { Text("Hole \(model.currentHole + 1) →") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                } else {
                    Button(action: onFinish) { Text("🏁 Finish round") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                }
            }
            if model.scoring { scorePanel(hole) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .background(GeometryReader { g in Color.clear.onAppear { dockHeight = g.size.height + 60 }
            .onChange(of: g.size.height) { _, h in dockHeight = h + 60 } })
    }

    private func scorePanel(_ hole: Hole) -> some View {
        let skipped = model.skipped.contains(hole.number)
        let score = model.displayScore
        let diff = score.map { $0 - hole.par }
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(MG.player).frame(width: 8, height: 8)
                Text("Score").font(.system(size: 16, weight: .bold)).foregroundStyle(MG.cream)
                if let d = diff, !skipped {
                    Text(RoundSummary.toParText(d)).font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(MG.scoreColor(d).opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(MG.scoreColor(d))
                }
                if skipped {
                    Text("picked up").font(.system(size: 14).italic()).foregroundStyle(MG.muted)
                } else if !confirmPickUp {
                    Button("pick up") { confirmPickUp = true }.font(.system(size: 13)).foregroundStyle(MG.mist)
                }
                Spacer(minLength: 0)
                if skipped {
                    Button("undo") { model.unskipHole() }.font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                } else {
                    HStack(spacing: 0) {
                        stepButton("minus") { model.adjustScore(-1) }.accessibilityLabel("Remove a stroke")
                        Text(score.map(String.init) ?? "·").font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.cream)
                            .frame(width: 40, height: 38).background(MG.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(MG.line, lineWidth: 0.5))
                        stepButton("plus") { model.adjustScore(1) }.accessibilityLabel("Add a stroke")
                    }
                    Button { model.cupIn() } label: {
                        Text("🏆 In \(model.scores[hole.number] ?? model.shotBasedScore)")
                            .font(.system(size: 15, weight: .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 10).frame(height: 38)
                            .background(MG.gold, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("In the cup, score \(model.scores[hole.number] ?? model.shotBasedScore)")
                }
            }
            if confirmPickUp {
                HStack(spacing: 8) {
                    Text("Pick up this hole?").font(.system(size: 15)).foregroundStyle(MG.mist)
                    Spacer()
                    Button("Pick up") { model.skipHole(); confirmPickUp = false }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(MG.red)
                    Button("Cancel") { confirmPickUp = false }.font(.system(size: 15)).foregroundStyle(MG.mist)
                }
            }
            if model.scores[hole.number] != nil { PuttsRow(hole: hole) }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .mgPanel(radius: 14, border: MG.line)
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(MG.gold)
                .frame(width: 38, height: 38)
        }
        .buttonStyle(.plain)
    }
}

/// Optional putts under the score (an app extra the website doesn't have yet).
struct PuttsRow: View {
    @Environment(AppModel.self) private var model
    let hole: Hole
    var body: some View {
        let putts = model.putts[hole.number]
        let strokes = model.scores[hole.number]
        HStack {
            Text("Putts").font(.system(size: 14)).foregroundStyle(MG.mist)
            Text("optional").font(.system(size: 11)).foregroundStyle(MG.muted)
            Spacer()
            Button { model.setPutts(hole: hole.number, putts: putts.flatMap { $0 == 0 ? nil : $0 - 1 }) } label: {
                Image(systemName: "minus.circle").font(.system(size: 20))
            }
            .disabled(putts == nil)
            .accessibilityLabel("Remove a putt")
            Text(putts.map(String.init) ?? "–").font(.system(size: 17, weight: .bold)).frame(minWidth: 24).foregroundStyle(MG.cream)
            Button { model.setPutts(hole: hole.number, putts: (putts ?? 1) + 1) } label: {
                Image(systemName: "plus.circle").font(.system(size: 20))
            }
            .disabled((putts ?? 0) >= (strokes ?? 0))
            .accessibilityLabel("Add a putt")
        }
        .foregroundStyle(MG.gold)
    }
}

/// "‹  Hole 1 · Par 5 / 491 yds · Change ▾  ›" across the top.
struct HoleBar: View {
    @Environment(AppModel.self) private var model
    let hole: Hole
    var onPick: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", enabled: model.currentHole > model.roundHoles.lowerBound) { model.previousHole() }
                .accessibilityLabel("Previous hole")
            Divider().frame(height: 46).overlay(MG.gold.opacity(0.4))
            Button(action: onPick) {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Text("Hole \(hole.number)").foregroundStyle(MG.gold)
                        Text("· Par \(hole.par)").foregroundStyle(MG.cream).font(MG.title(20))
                    }
                    .font(MG.title(26))
                    Text("\(hole.tee(model.tee).yards) yds · Change ▾").font(.system(size: 16, weight: .semibold)).foregroundStyle(MG.cream)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hole \(hole.number), par \(hole.par), \(hole.tee(model.tee).yards) yards. Change hole")
            Divider().frame(height: 46).overlay(MG.gold.opacity(0.4))
            arrow("chevron.right", enabled: model.currentHole < model.roundHoles.upperBound) { model.nextHole() }
                .accessibilityLabel("Next hole")
        }
        .frame(height: 62)
        .mgPanel(radius: 22, border: MG.gold)
    }

    private func arrow(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 24, weight: .bold))
                .foregroundStyle(enabled ? MG.cream : MG.muted.opacity(0.5))
                .frame(width: 52, height: 62)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// "🏆 LONGEST TODAY 247 yds"
struct LongestPill: View {
    let yards: Int
    var body: some View {
        HStack(spacing: 8) {
            Text("🏆 LONGEST TODAY").font(.system(size: 12, weight: .heavy)).foregroundStyle(MG.cream)
            Text("\(yards)").font(.system(size: 22, weight: .black)).foregroundStyle(MG.gold)
            + Text(" yds").font(.system(size: 13)).foregroundStyle(MG.cream)
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
        .mgPanel(radius: 14)
    }
}

/// The big gold ball: "Tap before swing", then "Tap at ball".
struct SwingButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let hasGPS = model.gps != nil
        let active = model.shotFrom != nil
        Button { model.markShot() } label: {
            Text(!hasGPS ? (model.location.coordinate == nil ? "Finding GPS…" : "GPS too rough")
                 : active ? "TAP AT\nBALL" : "TAP\nBEFORE\nSWING")
                .font(.system(size: hasGPS ? 18 : 14, weight: .black))
                .multilineTextAlignment(.center)
                .foregroundStyle(hasGPS ? .black : MG.mist)
                .frame(width: 112, height: 112)
                .background(Circle().fill(!hasGPS ? MG.panel : active ? MG.player : MG.gold))
                .overlay(Circle().stroke(active ? .white : MG.gold, lineWidth: active ? 4 : 2))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(!hasGPS)
        .accessibilityLabel(active ? "Tap at your ball" : "Tap before swing")
    }
}

/// The big card after a shot (closes itself after 7 seconds, or on a tap).
struct ShotFlashView: View {
    let info: ShotFlashInfo
    var onClose: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 6) {
                MGLabel(text: "Shot \(info.shotNumber)", color: MG.mist, size: 15)
                Text("\(info.yards)").font(.system(size: 96, weight: .black, design: .rounded)).foregroundStyle(MG.player)
                Text("yards").font(.system(size: 22, weight: .bold)).foregroundStyle(MG.cream)
                Divider().overlay(MG.gold.opacity(0.4)).padding(.vertical, 6)
                Text("\(info.toPin) yds to the pin").font(.system(size: 24, weight: .heavy)).foregroundStyle(MG.gold)
                Text("Tap anywhere to close").font(.system(size: 13)).foregroundStyle(MG.muted).padding(.top, 4)
            }
            .padding(28)
            .frame(maxWidth: 320)
            .mgPanel(radius: 26, border: MG.gold, fill: MG.deep.opacity(0.97))
            .onTapGesture(perform: onClose)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }
}

/// Plays-like breakdown ("+4 uphill · +6 into the wind").
struct PlaysLikeDetail: View {
    let p: PlaysLike
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Plays like \(p.yards)").font(.headline).foregroundStyle(MG.gold)
            Text("\(p.actualYards) yds actual").font(.subheadline).foregroundStyle(.secondary)
            ForEach(p.breakdown + (p.aimHint.map { [$0] } ?? []), id: \.self) { Text($0).font(.body) }
            Text("Counts slope (LiDAR), wind and temperature.").font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(minWidth: 220)
    }
}

/// Distance readout for the press-and-hold rangefinder in 3D.
struct RangefinderBadge: View {
    let result: Hole3DController.Rangefinder
    var body: some View {
        GeometryReader { _ in
            VStack(spacing: 2) {
                Text("\(result.fromYou) yds").font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.gold)
                Text(result.fromTee ? "from the tee" : "from you").font(.system(size: 11, weight: .semibold)).foregroundStyle(MG.mist)
                Text("\(result.toPin) to pin").font(.system(size: 15, weight: .bold)).foregroundStyle(MG.cream)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .mgPanel(radius: 12, border: MG.gold)
            .position(x: result.point.x, y: max(60, result.point.y - 50))
            Circle().stroke(MG.gold, lineWidth: 3).frame(width: 18, height: 18).position(result.point)
        }
        .allowsHitTesting(false)
    }
}

/// Shown while a hole's 3D scene is being built.
struct HoleLoadingView: View {
    let hole: Hole
    var body: some View {
        VStack(spacing: 12) {
            Text("Hole \(hole.number)").font(MG.title(40)).foregroundStyle(MG.gold)
            Text("Par \(hole.par)").font(.system(size: 20, weight: .bold)).foregroundStyle(MG.cream)
            ProgressView().tint(MG.gold).padding(.top, 8)
            Text("Building the 3D hole…").font(.system(size: 15)).foregroundStyle(MG.mist)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.043, green: 0.133, blue: 0.082))
    }
}
