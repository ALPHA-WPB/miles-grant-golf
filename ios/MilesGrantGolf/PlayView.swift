import SwiftUI
import MapKit
import MGGKit

struct PlayView: View {
    @Environment(AppModel.self) private var model
    @State private var showStart = false
    @State private var mapHeading = 0.0
    @AppStorage("show3D") private var show3D = false
    /// Satellite (falls back to the drawing with no signal) or always the course drawing. DEBUG: `-mapStyle drawing`.
    @AppStorage("mapStyle") private var mapStyle: HoleMapStyle = .satellite
    private var connectivity: MapConnectivity { MapConnectivity.shared }
    /// Plays-like breakdown shown under the yardage (tap to toggle). DEBUG: `-MGGPlaysLikeOpen YES` opens it.
    @State private var showPlaysLike = UserDefaults.standard.bool(forKey: "MGGPlaysLikeOpen")

    var body: some View {
        @Bindable var model = model
        let hole = model.hole
        let source = MapSource.decide(style: mapStyle, online: connectivity.online, tiles: connectivity.tiles)
        ZStack(alignment: .top) {
            Group {
                if show3D {
                    Course3DView(hole: hole, tee: model.tee, wind: model.wind)
                } else {
                    ZStack {
                        if source.drawing {
                            HoleDrawingView(hole: hole, tee: model.tee, me: model.location.coordinate, heading: $mapHeading)
                                .transition(.opacity)
                        } else {
                            HoleMapView(hole: hole, tee: model.tee, me: model.location.coordinate, heading: $mapHeading)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.35), value: source.drawing)
                    .overlay { if let w = model.wind { WindOverlay(wind: w, mapHeading: mapHeading).ignoresSafeArea() } }
                }
            }
            // Keep the tee and green clear of the header and yardage cards drawn on top.
            .safeAreaPadding(.top, 90)
            .safeAreaPadding(.bottom, 270)
            .ignoresSafeArea(edges: .top)

            VStack(spacing: 8) {
                if let alert = model.lightningAlert { LightningBanner(alert: alert) }
                header(hole)
                HStack(alignment: .top) {
                    if let w = model.wind {
                        let bearing = Geo.bearing(hole.tee(model.tee).coordinate, hole.green)
                        // The 3D camera looks from the tee to the green, so "up" there is the hole's bearing.
                        WindBadge(wind: w, mapHeading: show3D ? bearing : mapHeading, holeBearing: bearing)
                    }
                    if !show3D && source.offlineBadge {
                        OfflineMapBadge().transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                    Spacer()
                    if !show3D { mapStyleMenu }
                    Picker("View", selection: $show3D) {
                        Text("Map").tag(false)
                        Text("3D").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                    .accessibilityLabel("Hole view")
                }
                Spacer()
                yardageCard
                if model.round != nil || !model.scores.isEmpty { scoreStepper(hole) }
                else {
                    Button { showStart = true } label: {
                        Label("Start a round", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            .animation(.easeInOut(duration: 0.3), value: source.offlineBadge)
        }
        .task {
            HoleDrawingStore.pruneStale()
            #if DEBUG
            // `-MGGHole N` opens hole N (screenshots of the hole map).
            let n = UserDefaults.standard.integer(forKey: "MGGHole")
            if (1...18).contains(n) { model.currentHole = n }
            #endif
        }
        // While the satellite map is wanted, keep checking that its tiles load (MapConnectivity throttles this).
        .task(id: "\(hole.number)-\(connectivity.online)-\(show3D)-\(mapStyle.rawValue)") {
            guard !show3D, mapStyle == .satellite else { return }
            while !Task.isCancelled {
                await connectivity.check(hole: hole)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .confirmationDialog("Start a round", isPresented: $showStart) {
            Button("All 18") { Task { await model.startRound(type: .all18) } }
            Button("Front 9") { Task { await model.startRound(type: .front9) } }
            Button("Back 9") { Task { await model.startRound(type: .back9) } }
            Button("Just play (no card)") { Task { await model.startRound(type: .open) } }
        } message: {
            Text(model.user == nil ? "You're not signed in, so scores stay on this phone." : "Scores save to your account.")
        }
    }

    /// Satellite or course drawing, next to the Map/3D switch.
    private var mapStyleMenu: some View {
        Menu {
            Picker("Map", selection: $mapStyle) {
                Label(HoleMapStyle.satellite.label, systemImage: "globe.americas.fill").tag(HoleMapStyle.satellite)
                Label(HoleMapStyle.drawing.label, systemImage: "map").tag(HoleMapStyle.drawing)
            }
            Text("Satellite switches to the drawing by itself when there's no signal.")
        } label: {
            Image(systemName: mapStyle == .drawing ? "map" : "globe.americas.fill")
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Map style")
        .accessibilityValue(mapStyle.label)
    }

    private func header(_ hole: Hole) -> some View {
        HStack {
            Button { step(-1) } label: { Image(systemName: "chevron.left.circle.fill").font(.title) }
                .accessibilityLabel("Previous hole")
            Spacer()
            VStack(spacing: 0) {
                Text("Hole \(hole.number)").font(.title2.bold())
                Text("Par \(hole.par) · \(hole.tee(model.tee).yards) yds · Hcp \(hole.handicap)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hole \(hole.number), par \(hole.par), \(hole.tee(model.tee).yards) yards, handicap \(hole.handicap)")
            Spacer()
            Button { step(1) } label: { Image(systemName: "chevron.right.circle.fill").font(.title) }
                .accessibilityLabel("Next hole")
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var yardageCard: some View {
        let y = model.yardages
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                yardage("Front", y.front, .callout)
                Spacer()
                yardage(model.hole.pinSetAt == nil ? "Middle" : "Pin", y.middle, .system(size: 56, weight: .bold, design: .rounded))
                Spacer()
                yardage("Back", y.back, .callout)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(y.middle) yards to the \(model.hole.pinSetAt == nil ? "middle" : "pin"). Front \(y.front), back \(y.back). \(model.location.isOnCourse ? "From your location." : "From the \(model.tee.label.lowercased()) tee.")")
            if let p = model.playsLike { playsLikeRow(p) }
            Text(model.location.isOnCourse ? "From your location" : "From the \(model.tee.label.lowercased()) tee (you're not on the course)")
                .font(.caption2).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// "Plays like 156" under the big number; tap for the breakdown ("+4 uphill", "+6 into the wind", aim hint).
    private func playsLikeRow(_ p: PlaysLike) -> some View {
        Button {
            withAnimation(.snappy) { showPlaysLike.toggle() }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text("Plays like \(p.yards)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Image(systemName: showPlaysLike ? "chevron.up" : "chevron.down").font(.caption2.weight(.bold))
                }
                .foregroundStyle(Color(red: 0.83, green: 0.66, blue: 0.29))
                if showPlaysLike {
                    let lines = p.breakdown + (p.aimHint.map { [$0] } ?? [])
                    Text(lines.isEmpty ? "No slope, wind or temperature change" : lines.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.primary).multilineTextAlignment(.center)
                    Text(playsLikeSources(p)).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Plays like \(p.yards) yards")
        .accessibilityValue((p.breakdown + (p.aimHint.map { [$0] } ?? [])).joined(separator: ", "))
        .accessibilityHint(showPlaysLike ? "Hides the breakdown" : "Shows what changes the distance")
    }

    /// What went into the number, so a missing part (no wind yet, off the LiDAR ground) is plain.
    private func playsLikeSources(_ p: PlaysLike) -> String {
        var have: [String] = []
        if p.elevation != nil { have.append("slope (LiDAR)") }
        if p.wind != nil { have.append("wind") }
        if p.temperature != nil { have.append("temperature") }
        return have.isEmpty ? "No slope or weather data yet" : "Counts " + ListFormatter.localizedString(byJoining: have)
    }

    private func yardage(_ label: String, _ value: Int, _ font: Font) -> some View {
        VStack(spacing: 0) {
            Text("\(value)").font(font).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func scoreStepper(_ hole: Hole) -> some View {
        let strokes = model.scores[hole.number]
        return VStack(spacing: 6) {
            strokeRow(hole, strokes)
            Divider()
            puttsRow(hole, strokes)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Optional putts: needs strokes first; – from 0 clears them.
    private func puttsRow(_ hole: Hole, _ strokes: Int?) -> some View {
        let putts = model.putts[hole.number]
        return HStack {
            Text("Putts").font(.subheadline).foregroundStyle(.secondary)
            Text("optional").font(.caption2).foregroundStyle(.tertiary)
            Spacer()
            Button { model.setPutts(hole: hole.number, putts: putts.flatMap { $0 == 0 ? nil : $0 - 1 }) } label: {
                Image(systemName: "minus.circle").font(.title2)
            }
            .disabled(putts == nil)
            .accessibilityLabel("Remove a putt")
            Text(putts.map(String.init) ?? "–").font(.title3.bold()).monospacedDigit().frame(minWidth: 28)
                .accessibilityLabel(putts.map { "\($0) putt\($0 == 1 ? "" : "s")" } ?? "Putts not recorded")
            Button { model.setPutts(hole: hole.number, putts: (putts ?? 1) + 1) } label: {
                Image(systemName: "plus.circle").font(.title2)
            }
            .disabled(strokes == nil || (putts ?? 0) >= (strokes ?? 0))
            .accessibilityLabel("Add a putt")
        }
        .opacity(strokes == nil ? 0.5 : 1)
    }

    private func strokeRow(_ hole: Hole, _ strokes: Int?) -> some View {
        HStack {
            Button { set(hole, (strokes ?? hole.par) - 1) } label: { Image(systemName: "minus.circle.fill").font(.largeTitle) }
                .disabled((strokes ?? hole.par) <= 1)
                .accessibilityLabel("Remove a stroke")
            Spacer()
            VStack(spacing: 0) {
                Text(strokes.map(String.init) ?? "–").font(.system(size: 40, weight: .bold, design: .rounded))
                Text(strokes == nil ? "Tap + or – to score" : "Strokes").font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(strokes == nil ? "No score yet for hole \(hole.number)" : "\(strokes!) stroke\(strokes! == 1 ? "" : "s") on hole \(hole.number)")
            Spacer()
            Button { set(hole, (strokes ?? hole.par - 1) + 1) } label: { Image(systemName: "plus.circle.fill").font(.largeTitle) }
                .accessibilityLabel("Add a stroke")
        }
    }

    private func set(_ hole: Hole, _ strokes: Int) {
        Task { await model.setScore(hole: hole.number, strokes: max(1, min(30, strokes))) }
    }

    private func step(_ d: Int) {
        model.currentHole = (model.currentHole - 1 + d + 18) % 18 + 1
    }
}

/// Satellite view of the hole, turned so the tee is at the bottom and the green at the top
/// (same idea as the website's rotated map).
struct HoleMapView: View {
    let hole: Hole
    let tee: TeeKind
    let me: Coordinate?
    /// The compass heading at the top of the map, kept current as the map turns (for the wind lines).
    @Binding var heading: Double
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        let t = hole.tee(tee).coordinate
        Map(position: $camera) {
            Annotation("Tee", coordinate: t.cl) {
                Circle().fill(.white).frame(width: 14, height: 14).overlay(Circle().stroke(.black, lineWidth: 2))
            }
            Annotation(hole.pinSetAt == nil ? "Green" : "Pin", coordinate: hole.green.cl) {
                Image(systemName: "flag.fill").foregroundStyle(.red).font(.title2)
            }
            MapPolyline(coordinates: [(me.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? t).cl, hole.green.cl])
                .stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            UserAnnotation()
        }
        .mapStyle(.imagery(elevation: .flat))
        .mapControls { MapUserLocationButton() }
        .onMapCameraChange(frequency: .continuous) { heading = $0.camera.heading }
        .onAppear { frame() }
        .onChange(of: hole.number) { frame() }
        .onChange(of: tee) { frame() }
    }

    private func frame() {
        let t = hole.tee(tee).coordinate
        let mid = Coordinate(lat: (t.lat + hole.green.lat) / 2, lng: (t.lng + hole.green.lng) / 2)
        let meters = Geo.yards(t, hole.green) / 1.09361
        heading = Geo.bearing(t, hole.green)
        withAnimation {
            camera = .camera(MapCamera(centerCoordinate: mid.cl, distance: max(400, meters * 4.2), heading: Geo.bearing(t, hole.green), pitch: 0))
        }
    }
}

extension Coordinate {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
}
