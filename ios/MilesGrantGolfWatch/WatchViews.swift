import SwiftUI
import WatchKit
import MGGKit

/// Screen size class: the 49mm Ultra (and other large faces) get bigger numbers and an extra row.
enum WatchSize {
    static let isLarge = WKInterfaceDevice.current().screenBounds.height >= 240
    static func pick<T>(_ small: T, _ large: T) -> T { isLarge ? large : small }
}

private let gold = Color(red: 0.831, green: 0.686, blue: 0.216)

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    /// Which page shows first (`-watchPage 1` in DEBUG screenshots); swiping changes it as usual.
    @State private var page = UserDefaults.standard.integer(forKey: "watchPage")

    var body: some View {
        TabView(selection: $page) {
            YardageView().tag(0)
            ScoreView().tag(1)
            ShotView().tag(2)
            RoundWorkoutView().tag(3)
        }
        .tabViewStyle(.verticalPage)
        .overlay(alignment: .top) { ShotToastView() }
    }
}

/// Confirmation after the Action button marks a shot (shown over any page for about two seconds).
struct ShotToastView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let toast = model.shotToast {
            Label(toast.text, systemImage: toast.ok ? "mappin.and.ellipse" : "location.slash")
                .font(.headline).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(toast.ok ? gold : .orange, in: Capsule())
                .padding(.top, 2)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.updatesFrequently)
                .task(id: toast.id) {
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "watchShotToast") { return } // stays up for screenshots
                    #endif
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { if model.shotToast?.id == toast.id { model.shotToast = nil } }
                }
        }
    }
}

/// Start / End the round as a golf workout. While it runs the app keeps GPS and swing counting going
/// with the wrist down and logs heart rate, calories and steps to Health.
struct RoundWorkoutView: View {
    @Environment(WatchModel.self) private var model
    @State private var confirmEnd = false

    var body: some View {
        let w = model.workout
        let large = WatchSize.isLarge
        VStack(spacing: WatchSize.pick(4, 8)) {
            if w.isActive || w.phase == .ending {
                HStack(spacing: 4) {
                    Image(systemName: "figure.golf")
                    Text(w.phase == .paused ? "Paused" : w.phase == .ending ? "Saving…" : "Round workout")
                }
                .font(large ? .headline : .footnote.bold()).foregroundStyle(gold)
                .padding(.trailing, 10)
                if let start = w.startDate {
                    Text(timerInterval: start...Date.distantFuture, countsDown: false)
                        .font(.system(size: WatchSize.pick(30, 40), weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                HStack {
                    stat(w.heartRate.map { "\(Int($0.rounded()))" } ?? "--", "BPM", "heart.fill", .red)
                    Spacer(minLength: 0)
                    stat("\(Int(w.activeCalories.rounded()))", "CAL", "flame.fill", .orange)
                    Spacer(minLength: 0)
                    stat("\(Int(w.steps.rounded()))", "STEPS", "shoeprints.fill", .cyan)
                }
                .padding(.horizontal, 4)
                Button(role: .destructive) { confirmEnd = true } label: {
                    Label("End round", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .tint(.red)
                .disabled(w.phase == .ending)
                .confirmationDialog("End the round workout?", isPresented: $confirmEnd) {
                    Button("End and save to Health", role: .destructive) { model.endRoundWorkout() }
                } message: {
                    Text("Scores stay on the scorecard.")
                }
            } else {
                Image(systemName: "figure.golf").font(.system(size: WatchSize.pick(26, 34))).foregroundStyle(gold)
                Button { Task { await model.startRoundWorkout() } } label: {
                    Label("Start round", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .tint(.green)
                .disabled(!RoundWorkout.isAvailable || w.phase == .starting)
                .padding(.trailing, 10)
                Text(w.problem ?? "Runs as a golf workout: GPS stays on with your wrist down, and heart rate, calories and steps go to Health.")
                    .font(large ? .footnote : .caption2).foregroundStyle(w.problem == nil ? Color.secondary : Color.orange)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 2)
    }

    private func stat(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value).font(WatchSize.pick(Font.body, Font.title3).bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Label(label, systemImage: icon).font(.system(size: 9, weight: .semibold)).foregroundStyle(color).labelStyle(.titleAndIcon)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(value) \(label.lowercased())")
    }
}

struct YardageView: View {
    @Environment(WatchModel.self) private var model
    @State private var crown = 0.0
    /// Plays-like breakdown sheet. DEBUG: `-watchPlaysLikeOpen YES` opens it.
    @State private var showPlaysLike = UserDefaults.standard.bool(forKey: "watchPlaysLikeOpen")

    var body: some View {
        let y = model.yardages
        let large = WatchSize.isLarge
        VStack(spacing: WatchSize.pick(0, 4)) {
            if let a = model.lightningAlert {
                Label("Lightning \(Int(a.miles)) mi \(a.direction)", systemImage: "cloud.bolt.fill")
                    .font(.caption2.bold()).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 6).background(.yellow, in: Capsule())
                    .padding(.trailing, 10)
            }
            HStack(spacing: 2) {
                Button { model.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 28) }
                    .buttonStyle(.plain).accessibilityLabel("Previous hole")
                Spacer(minLength: 0)
                Text("Hole \(model.hole.number) · Par \(model.hole.par)")
                    .font(large ? .title3.bold() : .headline).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button { model.step(1) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 28) }
                    .buttonStyle(.plain).accessibilityLabel("Next hole")
            }
            .padding(.trailing, 10) // keep clear of the vertical page dots
            Text("\(y.middle)")
                .font(.system(size: WatchSize.pick(60, 84), weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                .accessibilityLabel("\(y.middle) yards to the \(model.hole.pinSetAt == nil ? "middle" : "pin")")
            if let p = model.playsLike {
                Button { showPlaysLike = true } label: {
                    Text("Plays \(p.yards)").font(WatchSize.pick(Font.caption2, Font.footnote).weight(.semibold))
                        .monospacedDigit().foregroundStyle(gold).lineLimit(1)
                }
                .buttonStyle(.plain)
                .padding(.top, WatchSize.pick(-6, -8))
                .accessibilityLabel("Plays like \(p.yards) yards")
                .accessibilityHint("Shows what changes the distance")
            }
            HStack {
                yardage(y.front, "Front")
                Spacer()
                if large { yardage(model.hole.tee(model.tee).yards, "Hole") }
                if large { Spacer() }
                yardage(y.back, "Back")
            }
            .padding(.horizontal, WatchSize.pick(6, 10))
            HStack(spacing: 6) {
                if !model.isOnCourse {
                    Text("From \(model.tee.label.lowercased()) tee").foregroundStyle(.secondary).lineLimit(1)
                }
                if let w = model.wind { WatchWindLabel(wind: w, heading: model.bearingToGreen) }
            }
            .font(large ? .footnote : .caption2)
            .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        // The page is short on height: use the strip above the bottom edge too (the content is centered,
        // so the rounded corners never cut into it) so the big number doesn't have to shrink.
        .ignoresSafeArea(.container, edges: .bottom)
        .padding(.bottom, WatchSize.pick(2, 4))
        .focusable()
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low)
        .onChange(of: crown) { old, new in if Int(new) != Int(old) { model.step(Int(new) > Int(old) ? 1 : -1) } }
        .task { await WatchTerrain.shared.load() }
        .sheet(isPresented: $showPlaysLike) {
            if let p = model.playsLike { PlaysLikeSheet(playsLike: p) }
        }
    }

    private func yardage(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text("\(value)").font(WatchSize.pick(Font.title3, Font.title2).bold()).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(label) \(value) yards")
    }
}

/// Strokes (required) and putts (optional) for the current hole. Tap a number to point the Digital
/// Crown at it; the crown starts on strokes.
struct ScoreView: View {
    @Environment(WatchModel.self) private var model
    private enum Field { case strokes, putts }
    @FocusState private var focus: Field?
    @State private var crownStrokes = 4.0
    @State private var crownPutts = 2.0

    var body: some View {
        let par = model.hole.par
        let hole = model.hole.number
        let strokes = model.scores[hole]
        let putts = model.putts[hole]
        let large = WatchSize.isLarge
        VStack(spacing: WatchSize.pick(4, 8)) {
            HStack(spacing: 4) {
                Text("Hole \(hole) · Par \(par)").font(large ? .title3.bold() : .headline).lineLimit(1).minimumScaleFactor(0.7)
                if model.pendingHoles.contains(hole) { WaitingToSend(compact: !large) }
            }
            .padding(.trailing, 10)

            strokesRow(strokes: strokes, par: par)
            puttsRow(strokes: strokes, putts: putts)

            if strokes == nil, !model.shots.isEmpty || (model.swings.isRunning && model.swings.count > 0) {
                let n = model.shots.isEmpty ? model.swings.count : model.shots.count
                Button("Use \(n) \(model.shots.isEmpty ? "swings" : "shots")") { model.setScore(n) }.font(.caption)
            }
            totals.font(large ? .footnote : .caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 2)
        .defaultFocus($focus, .strokes)
        .onAppear { sync() }
        .onChange(of: hole) { sync() }
        .onChange(of: strokes) { sync() }
        .onChange(of: putts) { sync() }
        // Only a turn of the crown moves it off the saved value (sync() puts it back exactly).
        .onChange(of: crownStrokes) { _, v in
            if Int(v.rounded()) != strokes ?? par { model.setScore(Int(v.rounded())) }
        }
        .onChange(of: crownPutts) { _, v in
            guard let strokes else { return }
            if Int(v.rounded()) != putts ?? min(2, strokes) { model.setPutts(Int(v.rounded())) }
        }
    }

    private func strokesRow(strokes: Int?, par: Int) -> some View {
        return HStack(spacing: 6) {
            stepButton("minus", "Remove a stroke") { model.setScore((strokes ?? par) - 1) }
            Text(strokes.map(String.init) ?? "–")
                .font(.system(size: WatchSize.pick(40, 54), weight: .bold, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: WatchSize.pick(46, 60))
                .background(field(focus == .strokes))
                .focusable().focused($focus, equals: .strokes)
                .digitalCrownRotation($crownStrokes, from: 1, through: Double(WatchModel.maxStrokes), by: 1,
                                      sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                .onTapGesture { focus = .strokes }
                .accessibilityLabel(strokes.map { "\($0) stroke\($0 == 1 ? "" : "s")" } ?? "No score yet")
            stepButton("plus", "Add a stroke") { model.setScore((strokes ?? par - 1) + 1) }
        }
    }

    /// Putts are optional and need strokes first.
    private func puttsRow(strokes: Int?, putts: Int?) -> some View {
        return HStack(spacing: 6) {
            stepButton("minus", "Remove a putt", small: true) {
                // From 0, minus clears putts back to "not entered".
                if let p = putts { model.setPutts(p == 0 ? nil : p - 1) } else { model.setPutts(1) }
            }
            HStack(spacing: 4) {
                Text("Putts").font(.caption2).foregroundStyle(.secondary)
                Text(putts.map(String.init) ?? "–").font(WatchSize.pick(Font.title3, Font.title2).bold()).monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: WatchSize.pick(30, 38))
            .background(field(focus == .putts))
            .focusable(strokes != nil).focused($focus, equals: .putts)
            .digitalCrownRotation($crownPutts, from: 0, through: Double(max(strokes ?? 1, 1)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onTapGesture { if strokes != nil { focus = .putts } }
            .accessibilityLabel(putts.map { "\($0) putt\($0 == 1 ? "" : "s")" } ?? "Putts not entered")
            stepButton("plus", "Add a putt", small: true) { model.setPutts(putts.map { $0 + 1 } ?? 2) }
        }
        .disabled(strokes == nil)
        .opacity(strokes == nil ? 0.4 : 1)
    }

    /// Keep the crown values on what's saved (after a button, a hole change or a phone update).
    private func sync() {
        let h = model.hole.number
        crownStrokes = Double(model.scores[h] ?? model.hole.par)
        crownPutts = Double(model.putts[h] ?? min(2, model.scores[h] ?? 2))
    }

    private var totals: some View {
        let strokes = model.scores.values.reduce(0, +)
        let playedPar = model.scores.keys.compactMap { model.course.hole($0)?.par }.reduce(0, +)
        let toPar = strokes - playedPar
        let putts = model.putts.values.reduce(0, +)
        return Group {
            if model.scores.isEmpty {
                Text("No scores yet")
            } else {
                Text("Total \(strokes) (\(toPar == 0 ? "E" : toPar > 0 ? "+\(toPar)" : "\(toPar)"))"
                     + (model.putts.isEmpty ? "" : " · \(putts) putts"))
            }
        }
    }

    private func field(_ focused: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? gold : .clear, lineWidth: 2)
    }

    private func stepButton(_ icon: String, _ label: String, small: Bool = false, action: @escaping () -> Void) -> some View {
        let size: CGFloat = small ? WatchSize.pick(32, 40) : WatchSize.pick(38, 48)
        return Button(action: action) {
            Image(systemName: icon).font(small ? .footnote.bold() : .body.bold())
                .frame(width: size, height: size)
                .background(Color.gray.opacity(0.3), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Small orange marker: a score on this Watch hasn't reached the phone yet (it is queued and goes later).
struct WaitingToSend: View {
    var compact = false
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "arrow.up.circle.dotted")
            if !compact { Text("Waiting") }
        }
        .font(.caption2.bold())
        .foregroundStyle(.orange)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Waiting to send to the phone")
    }
}

/// Shots on this hole: found automatically from swings (practice swings dropped, swings on the green
/// counted as putts) or marked by hand. Tap a shot to pick its club with the Digital Crown.
struct ShotView: View {
    @Environment(WatchModel.self) private var model
    @State private var picking: TrackedShot?

    var body: some View {
        let large = WatchSize.isLarge
        let shots = model.shots
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: WatchSize.pick(4, 6)) {
                Button { model.markShot() } label: {
                    Label(shots.isEmpty ? "Mark shot" : "Mark shot \(shots.count + 1)", systemImage: "mappin.and.ellipse")
                        .frame(maxWidth: .infinity)
                }
                .disabled(model.here == nil)
                .padding(.trailing, 10)

                if model.here == nil {
                    Label("Waiting for GPS", systemImage: "location.slash")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if let d = model.lastShotYards, d > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(d)").font(.system(size: WatchSize.pick(30, 40), weight: .bold, design: .rounded)).monospacedDigit()
                        Text("yds from shot \(shots.count)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityElement(children: .combine)
                }

                holeSection(model.hole.number, shots, current: true)
                if let prev = model.tracker.log.previousHole {
                    holeSection(prev, model.tracker.log.shots(hole: prev), current: false)
                }

                Toggle(isOn: Binding(get: { model.swings.isRunning }, set: { $0 ? model.swings.start() : model.swings.stop() })) {
                    Text("Auto-detect shots").font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                }
                .disabled(!model.swings.isAvailable)
                Text(model.swings.isRunning ? "Swings become shots where you stand. On during a round workout."
                     : "Turn on, or start the round workout, to add shots from your swings.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .id("end")
            }
            .padding(.horizontal, 2)
        }
        #if DEBUG
        .task {
            // Screenshots: `-watchShotsScroll YES` shows the bottom of the list, `-watchClubPicker YES` the picker.
            if UserDefaults.standard.bool(forKey: "watchShotsScroll") {
                try? await Task.sleep(for: .milliseconds(500)); proxy.scrollTo("end", anchor: .bottom)
            }
            if UserDefaults.standard.bool(forKey: "watchClubPicker") { picking = model.shots.first }
        }
        #endif
        }
        .sheet(item: $picking) { shot in ClubPicker(shot: shot) }
        .font(large ? .body : .footnote)
    }

    @ViewBuilder
    private func holeSection(_ hole: Int, _ shots: [TrackedShot], current: Bool) -> some View {
        HStack {
            Text(current ? "Hole \(hole)" : "Hole \(hole) · done").font(.caption.bold()).foregroundStyle(gold)
            Spacer()
            if !shots.isEmpty { Text("\(shots.count) shot\(shots.count == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary) }
        }
        .padding(.top, 2).padding(.trailing, 10)
        if shots.isEmpty {
            Text("No shots yet").font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(Array(shots.enumerated()), id: \.element.id) { i, shot in
            Button { picking = shot } label: { ShotRow(number: i + 1, shot: shot) }
                .buttonStyle(.plain)
        }
    }
}

/// "1  ⛳ 245 yds  Driver" — a club not picked yet shows as a gold "Club".
struct ShotRow: View {
    let number: Int
    let shot: TrackedShot

    var body: some View {
        HStack(spacing: 6) {
            Text("\(number)").font(.caption.bold()).monospacedDigit()
                .frame(width: 20, height: 20).background(Color.gray.opacity(0.3), in: Circle())
            Image(systemName: shot.kind == .putt ? "flag.fill" : shot.source == .manual ? "hand.tap.fill" : "figure.golf")
                .font(.caption2).foregroundStyle(.secondary).frame(width: 14)
            Text(shot.yards.map { "\($0) yds" } ?? "–").monospacedDigit().lineLimit(1)
            Spacer(minLength: 2)
            Text(shot.club?.label ?? "Club").font(.caption.bold())
                .foregroundStyle(shot.club == nil ? gold : .primary).lineLimit(1)
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint("Pick a club")
    }

    private var label: String {
        var parts = ["Shot \(number)", shot.kind == .putt ? "putt" : shot.source == .manual ? "marked" : "auto"]
        parts.append(shot.yards.map { "\($0) yards" } ?? "distance not known yet")
        parts.append(shot.club.map(\.spokenName) ?? "no club")
        return parts.joined(separator: ", ")
    }
}

/// Club for one shot, chosen with the Digital Crown (or cleared). Also removes a false shot.
struct ClubPicker: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let shot: TrackedShot
    @State private var club: Club?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 4) {
            Text(shot.yards.map { "Shot · \($0) yds" } ?? "Shot").font(.caption).foregroundStyle(.secondary)
            Picker("Club", selection: $club) {
                Text("No club").tag(Club?.none)
                ForEach(Club.allCases) { c in Text(c.label).tag(Club?.some(c)) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(height: WatchSize.pick(70, 90))
            HStack {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Remove this shot")
                Button("Done") { dismiss() }.tint(gold)
            }
        }
        .onAppear { club = shot.club }
        .onChange(of: club) { _, new in if new != shot.club { model.setClub(new, for: shot) } }
        .confirmationDialog("Remove this shot?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) { model.deleteShot(shot); dismiss() }
        } message: { Text("Use this for a swing that wasn't a shot.") }
    }
}

/// What makes up the plays-like number: "+2 uphill", "+6 into the wind", aim hint.
struct PlaysLikeSheet: View {
    let playsLike: PlaysLike

    var body: some View {
        let p = playsLike
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Plays like \(p.yards)").font(.headline).foregroundStyle(gold)
                Text("\(p.actualYards) yds actual").font(.footnote).foregroundStyle(.secondary)
                if p.breakdown.isEmpty { Text("No slope, wind or temperature change").font(.footnote) }
                ForEach(p.breakdown, id: \.self) { Text($0).font(.body).monospacedDigit() }
                if let aim = p.aimHint { Label(aim, systemImage: "scope").font(.footnote) }
                if p.elevation == nil { Text("Ground height unknown here").font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Small arrow (up = helping toward the green) and the wind speed. No moving lines on the Watch, to save battery.
struct WatchWindLabel: View {
    let wind: Wind
    let heading: Double

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "location.north.fill")
                .rotationEffect(.degrees(wind.arrowDegrees(heading: heading)))
                .opacity(wind.mph < 1 ? 0 : 1)
            Text("\(Int(wind.mph.rounded())) mph").monospacedDigit()
        }
        .foregroundStyle(.cyan)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wind \(Int(wind.mph.rounded())) miles per hour, \(wind.relativeDescription(holeBearing: heading).lowercased())")
    }
}
