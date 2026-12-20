import SwiftUI
import SceneKit
import UIKit
import MGGKit
import os

/// Map (opened from the main page's Map button): 2D hole drawing, satellite (a real aerial photo) or low-detail 3D.
/// The Digital Crown starts zoomed in at the golfer and moves along the hole's centerline toward the pin; tapping picks
/// a target too. It shows yards from the golfer to the target and from the target to the pin. All three show the
/// golfer as a pulsing blue dot with a white ring, and this hole's shots as numbered dots joined by a line (A10).
/// Not freely pannable, so vertical page swipes still work. Big Back button at the bottom.
struct MapPage: View {
    @Environment(WatchModel.self) private var model
    @State private var crown = 0.0
    @State private var tapTarget: Coordinate?
    @FocusState private var focused: Bool

    var body: some View {
        let geo = model.holeGeometry
        let pin = model.hole.green
        let golfer = model.here.flatMap { Course.isOnCourse($0) ? $0 : nil }
        let shots = model.shots.map(\.location)
        // Every style fills the whole screen, edge to edge (owner, 2026-12-16: Satellite and 3D were a small window).
        // Only small floating pieces sit on top: the distances at the top, Back and the style switch at the bottom,
        // all inside the screen's curved corners.
        ZStack {
            if let geo {
                let cam = WatchMapCamera(geometry: geo, golfer: golfer, pin: pin)
                let view = cam.view(crown: crown, golfer: golfer)
                let target = tapTarget ?? (crown > 0.02 ? cam.target(crown: crown) : nil)
                let d = target.map { WatchMapCamera.distances(golfer: golfer ?? geo.spine.first, target: $0, pin: pin) }
                mapBody(geo: geo, center: view.center, span: view.spanYards, heading: view.heading,
                        golfer: golfer, pin: pin, target: target, shots: shots)
                    .ignoresSafeArea()
                if let d {
                    VStack {
                        HStack(spacing: 6) {
                            if let t = d.toTarget { FitText("→\(WatchDistance(yards: Double(t)).short)", size: 18, weight: .bold, color: .white) }
                            FitText("⚑\(WatchDistance(yards: Double(d.toPin)).short)", size: 18, weight: .bold, color: WatchTheme.gold)
                        }
                        .glassCapsule()
                        .padding(.top, 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(d.toTarget.map { "\(WatchDistance(yards: Double($0)).spoken) to target, " } ?? "")\(DistanceText.bare(d.toPin)) from target to pin")
                        Spacer()
                    }
                    .scenePadding(.horizontal)
                }
            } else {
                Text("No map for this hole").font(.body.weight(.semibold)).foregroundStyle(.white).glassPanel()
            }
            VStack {
                Spacer()
                HStack(spacing: 8) {
                    MapFloatingButton(title: "Back", systemImage: "chevron.backward") { model.page = .main }
                    MapFloatingButton(title: model.mapStyle.next.label, systemImage: model.mapStyle.next.systemImage) {
                        model.mapStyle = model.mapStyle.next
                        model.touch()
                    }
                    .accessibilityLabel("Show \(model.mapStyle.next.label)")
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
            .scenePadding(.horizontal)
            .padding(.horizontal, 6)
            .padding(.bottom, WatchTheme.bottomGap)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .focusable()
        .focused($focused)
        .digitalCrownRotation($crown, from: 0, through: 1, by: 0.01, sensitivity: .low, isContinuous: false,
                              isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, _ in tapTarget = nil; model.touch() }
        .onChange(of: model.currentHole) { _, _ in crown = 0; tapTarget = nil }
        .onAppear {
            focused = model.page == .map
            #if DEBUG
            crown = UserDefaults.standard.double(forKey: "watchMapCrown")   // screenshots
            #endif
        }
        .onChange(of: model.page) { _, p in focused = p == .map }
        .pageToolbar(model.mapStyle.label)
    }

    @ViewBuilder
    private func mapBody(geo: HoleGeometry, center: Coordinate, span: Double, heading: Double, golfer: Coordinate?,
                         pin: Coordinate, target: Coordinate?, shots: [Coordinate]) -> some View {
        switch model.mapStyle {
        case .threeD:
            Hole3DMap(hole: model.hole.number, crown: crown, golfer: golfer, shots: shots)
        case .satellite, .drawing:
            GeometryReader { box in
                let proj = MapProjection(center: center, spanYards: span, heading: heading, size: box.size)
                ZStack {
                    if model.mapStyle == .satellite {
                        HolePhotoCanvas(hole: model.hole.number, proj: proj)
                        #if DEBUG
                        if UserDefaults.standard.bool(forKey: "watchPhotoCheck") {   // photo vs. course shapes
                            Canvas { ctx, _ in
                                for r in geo.fairway { ctx.stroke(proj.path(r), with: .color(.yellow), lineWidth: 1) }
                                for r in geo.bunkers { ctx.stroke(proj.path(r), with: .color(.orange), lineWidth: 1) }
                                ctx.stroke(proj.path(geo.green), with: .color(.cyan), lineWidth: 1.5)
                            }
                        }
                        #endif
                    } else {
                        HoleMapCanvas(geo: geo, proj: proj)
                    }
                    MapMarkers(proj: proj, golfer: golfer, pin: pin, target: target, shots: shots)
                }
                .contentShape(Rectangle())
                .onTapGesture { p in
                    tapTarget = proj.coordinate(at: p)
                    model.voice.noteInteraction()
                }
            }
        }
    }
}

/// A small floating button over a full-screen map: icon + word on dark glass, at least 44 pt tall.
struct MapFloatingButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Image(systemName: systemImage).foregroundStyle(WatchTheme.gold)
                    Text(title).fixedSize()
                }
                Text(title).lineLimit(1).minimumScaleFactor(0.6)
            }
            .font(.system(.footnote, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
            .modifier(GlassShape(shape: Capsule()))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

extension WatchMapStyle {
    /// The style the switch button goes to next.
    var next: WatchMapStyle {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    var systemImage: String {
        switch self {
        case .drawing: "map"
        case .satellite: "photo"
        case .threeD: "cube"
        }
    }
}

/// Lat/lng <-> screen for a map turned so the hole runs up the screen.
struct MapProjection {
    let center: Coordinate
    let spanYards: Double
    let heading: Double
    let size: CGSize
    private let frame: LocalFrame
    let scale: Double   // points per meter

    init(center: Coordinate, spanYards: Double, heading: Double, size: CGSize) {
        self.center = center; self.spanYards = spanYards; self.heading = heading; self.size = size
        frame = LocalFrame(origin: center)
        scale = Double(min(size.width, size.height)) / (spanYards / 1.09361)
    }

    func point(_ c: Coordinate) -> CGPoint {
        let m = frame.meters(c)
        let h = heading * .pi / 180
        let rx = m.x * cos(h) - m.y * sin(h), ry = m.x * sin(h) + m.y * cos(h)
        return CGPoint(x: size.width / 2 + rx * scale, y: size.height * 0.62 - ry * scale)
    }

    func coordinate(at p: CGPoint) -> Coordinate {
        let rx = (Double(p.x) - Double(size.width) / 2) / scale
        let ry = (Double(size.height) * 0.62 - Double(p.y)) / scale
        let h = heading * .pi / 180
        let x = rx * cos(h) + ry * sin(h), y = -rx * sin(h) + ry * cos(h)
        return frame.coordinate(x: x, y: y)
    }

    func path(_ ring: Ring) -> Path {
        var p = Path()
        for (i, c) in ring.points.enumerated() { i == 0 ? p.move(to: point(c)) : p.addLine(to: point(c)) }
        p.closeSubpath()
        return p
    }
}

/// The hole drawn from course.json shapes (fairway, green, bunkers, water, tees). Works with no signal.
struct HoleMapCanvas: View {
    let geo: HoleGeometry
    let proj: MapProjection

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WatchTheme.rough))
            if let o = geo.outline { ctx.fill(proj.path(o), with: .color(WatchTheme.rough.opacity(0.9))) }
            for r in geo.fairway { ctx.fill(proj.path(r), with: .color(WatchTheme.fairway)) }
            for r in geo.tees { ctx.fill(proj.path(r), with: .color(WatchTheme.tee)) }
            for r in geo.water { ctx.fill(proj.path(r), with: .color(WatchTheme.water)) }
            for r in geo.bunkers { ctx.fill(proj.path(r), with: .color(WatchTheme.bunker)) }
            if let f = geo.fringe { ctx.fill(proj.path(f), with: .color(WatchTheme.fairway.opacity(0.9))) }
            ctx.fill(proj.path(geo.green), with: .color(WatchTheme.greenSurface))
        }
        .accessibilityLabel("Map of hole \(geo.hole)")
    }
}

/// The Satellite map: this hole's aerial photo (USDA NAIP, public domain, bundled so it works with no signal), placed
/// on the ground and turned with the map, so the Crown, taps and markers work just as on the drawing.
struct HolePhotoCanvas: View {
    let hole: Int
    let proj: MapProjection
    private static let photos = HolePhoto.bundled()

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WatchTheme.rough))
            guard let photo = Self.photos[hole] else { return }
            // Where three of the photo's corners land on screen gives the whole placement.
            let o = proj.point(photo.coordinate(x: 0, y: 0))
            let xEnd = proj.point(photo.coordinate(x: Double(photo.width), y: 0))
            let yEnd = proj.point(photo.coordinate(x: 0, y: Double(photo.height)))
            let w = CGFloat(photo.width), h = CGFloat(photo.height)
            let t = CGAffineTransform(a: (xEnd.x - o.x) / w, b: (xEnd.y - o.y) / w,
                                      c: (yEnd.x - o.x) / h, d: (yEnd.y - o.y) / h, tx: o.x, ty: o.y)
            var c = ctx
            c.concatenate(t)
            c.draw(c.resolve(Image("HolePhoto\(hole)")), in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        .accessibilityLabel("Aerial photo of hole \(hole)")
    }
}

/// Markers over the drawing and the photo: shots (numbered dots joined by a line), golfer → target → pin, the pin,
/// and the golfer's pulsing blue dot.
struct MapMarkers: View {
    let proj: MapProjection
    let golfer: Coordinate?
    let pin: Coordinate
    let target: Coordinate?
    let shots: [Coordinate]

    var body: some View {
        ZStack {
            Canvas { ctx, _ in
                let pinP = proj.point(pin)
                // This hole's shots, joined in order, then on to the golfer.
                let pts = shots.map(proj.point)
                if pts.count + (golfer == nil ? 0 : 1) >= 2 {
                    var line = Path()
                    line.move(to: pts.first ?? proj.point(golfer!))
                    for q in pts.dropFirst() { line.addLine(to: q) }
                    if let g = golfer, !pts.isEmpty { line.addLine(to: proj.point(g)) }
                    ctx.stroke(line, with: .color(.black.opacity(0.6)), lineWidth: 3.5)
                    ctx.stroke(line, with: .color(.white), lineWidth: 1.8)
                }
                if let target {
                    let t = proj.point(target)
                    var line = Path()
                    if let g = golfer { line.move(to: proj.point(g)); line.addLine(to: t) } else { line.move(to: t) }
                    line.addLine(to: pinP)
                    ctx.stroke(line, with: .color(WatchTheme.gold), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    ctx.stroke(Path(ellipseIn: CGRect(x: t.x - 7, y: t.y - 7, width: 14, height: 14)), with: .color(WatchTheme.gold), lineWidth: 2)
                }
                for (i, q) in pts.enumerated() {
                    let r: CGFloat = 7
                    let rect = CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)
                    ctx.fill(Path(ellipseIn: rect), with: .color(.white))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(.black), lineWidth: 1)
                    ctx.draw(Text("\(i + 1)").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(.black),
                             at: q)
                }
                var flag = Path()
                flag.move(to: pinP); flag.addLine(to: CGPoint(x: pinP.x, y: pinP.y - 14))
                ctx.stroke(flag, with: .color(.white), lineWidth: 1.5)
                var cloth = Path()
                cloth.move(to: CGPoint(x: pinP.x, y: pinP.y - 14)); cloth.addLine(to: CGPoint(x: pinP.x + 8, y: pinP.y - 11))
                cloth.addLine(to: CGPoint(x: pinP.x, y: pinP.y - 8)); cloth.closeSubpath()
                ctx.fill(cloth, with: .color(WatchTheme.warn))
            }
            if let g = golfer {
                HereDot().position(proj.point(g))
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shots.isEmpty ? "Your position" : "Your position and \(shots.count) shots")
    }
}

/// "You are here": a blue dot with a white ring and a slow pulse round it.
struct HereDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().fill(WatchTheme.here.opacity(pulse ? 0 : 0.5))
                .frame(width: 30, height: 30)
                .scaleEffect(pulse ? 1.0 : 0.4)
            Circle().fill(WatchTheme.here)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                .shadow(color: .black.opacity(0.5), radius: 1)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true } }
    }
}

// MARK: Low-detail 3D

/// The current hole as a low-poly ground mesh (4 m LiDAR grid, true scale), painted by surface. Loaded for the hole on
/// screen and released when leaving. Falls back to 2D when the app's memory goes past the cap.
struct Hole3DMap: View {
    @Environment(WatchModel.self) private var model
    let hole: Int
    let crown: Double
    let golfer: Coordinate?
    let shots: [Coordinate]
    @State private var scene: HoleScene?
    @State private var tooBig = false

    var body: some View {
        Group {
            if let scene, !tooBig {
                SceneView(scene: scene.scene, pointOfView: scene.camera, options: [])
                    .onChange(of: crown) { _, c in scene.moveCamera(crown: c, golfer: golfer) }
                    .onChange(of: golfer) { _, g in scene.setMarkers(golfer: g, shots: shots) }
                    .onChange(of: shots) { _, s in scene.setMarkers(golfer: golfer, shots: s) }
            } else if tooBig {
                VStack { Image(systemName: "exclamationmark.triangle"); Text("3D needs more memory: showing 2D") }
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center).glassPanel()
                    .onAppear { model.mapStyle = .drawing }
            } else {
                ProgressView()
            }
        }
        .task(id: hole) { load() }
        .onDisappear { scene = nil }
    }

    private func load() {
        scene = nil
        guard MemoryProbe.hasRoom else { tooBig = true; return }
        guard let t = model.terrain[hole]?.hole, let g = model.geometry[hole],
              let mesh = LowPolyHole(terrain: t, geometry: g) else { tooBig = true; return }
        let s = HoleScene(mesh: mesh, terrain: t, geometry: g, pin: model.hole.green)
        s.moveCamera(crown: crown, golfer: golfer)
        s.setMarkers(golfer: golfer, shots: shots)
        scene = s
        if !MemoryProbe.hasRoom { scene = nil; tooBig = true }
    }
}

/// Memory headroom of the app, for the 3D map's hard cap.
enum MemoryProbe {
    /// The 3D map only loads (and stays loaded) while at least this much memory is left before the system limit.
    /// Measured on the 40 mm simulator across all 18 holes: see ios/STATUS.json.
    static let reserveMB = 45.0

    /// Megabytes the app can still allocate before watchOS steps in.
    static func availableMB() -> Double {
        Double(os_proc_available_memory()) / 1_048_576
    }

    /// The app's memory footprint (what watchOS counts against its limit), in megabytes.
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    static var hasRoom: Bool {
        let mb = availableMB()
        // 0 means the system did not report a limit (simulator): allow.
        return mb == 0 || mb > reserveMB
    }
}

/// SceneKit scene for one hole.
@MainActor
final class HoleScene {
    let scene = SCNScene()
    let camera = SCNNode()
    private let mesh: LowPolyHole
    private let terrain: TerrainGrid
    private let geometry: HoleGeometry
    private let pin: Coordinate
    private let markers = SCNNode()

    init(mesh: LowPolyHole, terrain: TerrainGrid, geometry: HoleGeometry, pin: Coordinate) {
        self.mesh = mesh; self.terrain = terrain; self.geometry = geometry; self.pin = pin
        scene.background.contents = UIColor(red: 0.45, green: 0.66, blue: 0.86, alpha: 1)
        let positions = stride(from: 0, to: mesh.positions.count, by: 3).map {
            SCNVector3(mesh.positions[$0], mesh.positions[$0 + 1], mesh.positions[$0 + 2])
        }
        let colors: [SIMD4<Float>] = mesh.surfaces.map { s in
            switch s {
            case .rough: SIMD4(0.16, 0.36, 0.17, 1)
            case .fairway: SIMD4(0.28, 0.60, 0.27, 1)
            case .green: SIMD4(0.40, 0.78, 0.38, 1)
            case .tee: SIMD4(0.33, 0.66, 0.32, 1)
            case .bunker: SIMD4(0.88, 0.80, 0.58, 1)
            case .water: SIMD4(0.16, 0.42, 0.70, 1)
            }
        }
        let vSource = SCNGeometrySource(vertices: positions)
        let cData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let cSource = SCNGeometrySource(data: cData, semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
                                        componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0,
                                        dataStride: MemoryLayout<SIMD4<Float>>.stride)
        let element = SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)
        let geo = SCNGeometry(sources: [vSource, cSource], elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = UIColor.white
        mat.isDoubleSided = false
        geo.materials = [mat]
        scene.rootNode.addChildNode(SCNNode(geometry: geo))

        let flag = SCNNode(geometry: SCNCylinder(radius: 0.12, height: 2.4))
        flag.geometry?.firstMaterial?.diffuse.contents = UIColor.white
        let p = mesh.local(pin, terrain: terrain)
        flag.position = SCNVector3(p.x, p.y + 1.2, p.z)
        scene.rootNode.addChildNode(flag)

        let light = SCNNode(); light.light = SCNLight(); light.light?.type = .directional
        light.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(light)
        let ambient = SCNNode(); ambient.light = SCNLight(); ambient.light?.type = .ambient
        ambient.light?.intensity = 450
        scene.rootNode.addChildNode(ambient)

        scene.rootNode.addChildNode(markers)
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 55
        camera.camera?.zFar = 1200
        scene.rootNode.addChildNode(camera)
    }

    /// The golfer (pulsing blue ball with a white ring) and this hole's shots (numbered white balls on posts, joined by a
    /// line just above the ground).
    func setMarkers(golfer: Coordinate?, shots: [Coordinate]) {
        markers.childNodes.forEach { $0.removeFromParentNode() }
        func at(_ c: Coordinate, lift: Float) -> SCNVector3 {
            let p = mesh.local(c, terrain: terrain)
            return SCNVector3(p.x, p.y + lift, p.z)
        }
        let lift: Float = 2.5
        let pts = shots.map { at($0, lift: lift) } + (golfer.map { [at($0, lift: lift)] } ?? [])
        if pts.count >= 2 {
            let src = SCNGeometrySource(vertices: pts)
            let idx: [Int32] = (0..<Int32(pts.count - 1)).flatMap { [$0, $0 + 1] }
            let line = SCNGeometry(sources: [src], elements: [SCNGeometryElement(indices: idx, primitiveType: .line)])
            line.firstMaterial?.diffuse.contents = UIColor.white
            line.firstMaterial?.lightingModel = .constant
            markers.addChildNode(SCNNode(geometry: line))
        }
        for (i, c) in shots.enumerated() {
            let p = at(c, lift: lift)
            let ball = SCNNode(geometry: SCNSphere(radius: 1.6))
            ball.geometry?.firstMaterial?.diffuse.contents = UIColor.white
            ball.geometry?.firstMaterial?.lightingModel = .constant
            ball.position = p
            markers.addChildNode(ball)
            let text = SCNText(string: "\(i + 1)", extrusionDepth: 0)
            text.font = UIFont.systemFont(ofSize: 3, weight: .heavy)
            text.flatness = 0.3
            text.firstMaterial?.diffuse.contents = UIColor.black
            text.firstMaterial?.lightingModel = .constant
            let label = SCNNode(geometry: text)
            let (mn, mx) = label.boundingBox
            label.pivot = SCNMatrix4MakeTranslation((mx.x + mn.x) / 2, (mx.y + mn.y) / 2, 0)
            let holder = SCNNode()
            holder.position = p
            holder.constraints = [SCNBillboardConstraint()]
            label.position = SCNVector3(0, 0, 1.7)
            holder.addChildNode(label)
            markers.addChildNode(holder)
        }
        if let g = golfer {
            let p = at(g, lift: lift)
            let ring = SCNNode(geometry: SCNSphere(radius: 2.4))
            ring.geometry?.firstMaterial?.diffuse.contents = UIColor.white
            ring.geometry?.firstMaterial?.lightingModel = .constant
            ring.position = p
            let dot = SCNNode(geometry: SCNSphere(radius: 1.8))
            dot.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.16, green: 0.52, blue: 1.0, alpha: 1)
            dot.geometry?.firstMaterial?.lightingModel = .constant
            dot.position = SCNVector3(0, 0, 0)
            // The white ball shows as a ring round the blue one from above-behind.
            ring.addChildNode(dot)
            dot.position = SCNVector3(0, 0.9, 0)
            let halo = SCNNode(geometry: SCNSphere(radius: 2.4))
            halo.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.16, green: 0.52, blue: 1.0, alpha: 0.35)
            halo.geometry?.firstMaterial?.lightingModel = .constant
            halo.geometry?.firstMaterial?.transparency = 0.5
            halo.position = p
            halo.runAction(.repeatForever(.sequence([
                .group([.scale(to: 2.6, duration: 1.4), .fadeOut(duration: 1.4)]),
                .group([.scale(to: 1, duration: 0), .fadeIn(duration: 0)]),
            ])))
            markers.addChildNode(halo)
            markers.addChildNode(ring)
        }
    }

    /// Behind and above the spot along the centerline, looking toward the pin.
    func moveCamera(crown: Double, golfer: Coordinate?) {
        let cam = WatchMapCamera(geometry: geometry, golfer: golfer, pin: pin)
        let target = cam.target(crown: max(0.15, crown))
        let from = crown < 0.02 ? (golfer ?? geometry.spine.first ?? pin) : cam.target(crown: max(0, crown - 0.15))
        let a = mesh.local(from, terrain: terrain), b = mesh.local(target, terrain: terrain)
        let dx = b.x - a.x, dz = b.z - a.z
        let len = max(1, (dx * dx + dz * dz).squareRoot())
        camera.position = SCNVector3(a.x - dx / len * 30, a.y + 28, a.z - dz / len * 30)
        camera.look(at: SCNVector3(b.x, b.y, b.z))
    }
}
