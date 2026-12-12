import SwiftUI
import SceneKit
import UIKit
import MGGKit

/// Map, one swipe from the main page: 2D hole drawing, 2D satellite or low-detail 3D.
/// The Digital Crown starts zoomed in at the golfer and moves along the hole's centerline toward the pin; tapping picks
/// a target too. It shows yards from the golfer to the target and from the target to the pin. Not freely pannable, so
/// vertical page swipes still work.
struct MapPage: View {
    @Environment(WatchModel.self) private var model
    @State private var crown = 0.0
    @State private var tapTarget: Coordinate?
    @State private var hole = 0
    @FocusState private var focused: Bool

    var body: some View {
        let geo = model.holeGeometry
        let pin = model.hole.green
        let golfer = model.here.flatMap { Course.isOnCourse($0) ? $0 : nil }
        Group {
            if let geo {
                let cam = WatchMapCamera(geometry: geo, golfer: golfer, pin: pin)
                let view = cam.view(crown: crown, golfer: golfer)
                let target = tapTarget ?? (crown > 0.02 ? cam.target(crown: crown) : nil)
                let d = target.map { WatchMapCamera.distances(golfer: golfer ?? geo.spine.first, target: $0, pin: pin) }
                ZStack(alignment: .top) {
                    mapBody(geo: geo, center: view.center, span: view.spanYards, heading: view.heading,
                            golfer: golfer, pin: pin, target: target)
                    if let d {
                        HStack(spacing: 6) {
                            if let t = d.toTarget { FitText("→\(t)", size: 18, weight: .bold, color: .white) }
                            FitText("⚑\(d.toPin)", size: 18, weight: .bold, color: WatchTheme.gold)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(.black.opacity(0.55), in: Capsule())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(d.toTarget.map { "\($0) yards to target, " } ?? "")\(d.toPin) from target to pin")
                    }
                }
            } else {
                Text("No map for this hole").foregroundStyle(WatchTheme.dim)
            }
        }
        .focusable()
        .focused($focused)
        .digitalCrownRotation($crown, from: 0, through: 1, by: 0.01, sensitivity: .low, isContinuous: false,
                              isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, _ in tapTarget = nil }
        .onChange(of: model.currentHole) { _, _ in crown = 0; tapTarget = nil }
        .onAppear { focused = model.page == .map }
        .onChange(of: model.page) { _, p in focused = p == .map }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    let all = WatchMapStyle.allCases
                    model.mapStyle = all[(all.firstIndex(of: model.mapStyle)! + 1) % all.count]
                } label: {
                    Text(model.mapStyle.label).font(.system(.footnote, design: .rounded).weight(.bold))
                        .foregroundStyle(WatchTheme.gold).lineLimit(1)
                }
                .accessibilityLabel("Map style \(model.mapStyle.label). Tap to change.")
            }
            if model.lightning.tier != .none {
                ToolbarItem(placement: .topBarTrailing) { LightningButton() }
            }
        }
        .containerBackground(WatchTheme.background.gradient, for: .tabView)
    }

    @ViewBuilder
    private func mapBody(geo: HoleGeometry, center: Coordinate, span: Double, heading: Double, golfer: Coordinate?,
                         pin: Coordinate, target: Coordinate?) -> some View {
        switch model.mapStyle {
        case .threeD:
            Hole3DMap(hole: model.hole.number, crown: crown, golfer: golfer)
        case .drawing, .satellite:
            GeometryReader { box in
                let proj = MapProjection(center: center, spanYards: span, heading: heading, size: box.size)
                HoleMapCanvas(geo: geo, proj: proj, golfer: golfer, pin: pin, target: target,
                              satellite: model.mapStyle == .satellite ? SatelliteTiles.shared.image(hole: geo.hole) : nil)
                    .contentShape(Rectangle())
                    .onTapGesture { p in
                        tapTarget = proj.coordinate(at: p)
                        model.voice.noteInteraction()
                    }
            }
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
    private let scale: Double   // points per meter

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

/// The hole drawn from course.json shapes (fairway, green, bunkers, water, tees), optionally over a satellite photo.
struct HoleMapCanvas: View {
    let geo: HoleGeometry
    let proj: MapProjection
    let golfer: Coordinate?
    let pin: Coordinate
    let target: Coordinate?
    let satellite: SatelliteTiles.Tile?

    var body: some View {
        Canvas { ctx, size in
            if let sat = satellite, let img = ctx.resolveSymbol(id: 0) {
                // Photo corners: north-west and south-east; the projection turns it with the hole.
                let nw = proj.point(Coordinate(lat: sat.north, lng: sat.west))
                let ne = proj.point(Coordinate(lat: sat.north, lng: sat.east))
                let sw = proj.point(Coordinate(lat: sat.south, lng: sat.west))
                let w = hypot(ne.x - nw.x, ne.y - nw.y), h = hypot(sw.x - nw.x, sw.y - nw.y)
                var c = ctx
                c.translateBy(x: nw.x, y: nw.y)
                c.rotate(by: .radians(atan2(ne.y - nw.y, ne.x - nw.x)))
                c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            } else {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WatchTheme.rough))
                if let o = geo.outline { ctx.fill(proj.path(o), with: .color(WatchTheme.rough.opacity(0.9))) }
                for r in geo.fairway { ctx.fill(proj.path(r), with: .color(WatchTheme.fairway)) }
                for r in geo.tees { ctx.fill(proj.path(r), with: .color(WatchTheme.tee)) }
                for r in geo.water { ctx.fill(proj.path(r), with: .color(WatchTheme.water)) }
                for r in geo.bunkers { ctx.fill(proj.path(r), with: .color(WatchTheme.bunker)) }
                if let f = geo.fringe { ctx.fill(proj.path(f), with: .color(WatchTheme.fairway.opacity(0.9))) }
                ctx.fill(proj.path(geo.green), with: .color(WatchTheme.greenSurface))
            }
            // Golfer -> target -> pin.
            let pinP = proj.point(pin)
            if let target {
                let t = proj.point(target)
                var line = Path()
                if let g = golfer { line.move(to: proj.point(g)); line.addLine(to: t) } else { line.move(to: t) }
                line.addLine(to: pinP)
                ctx.stroke(line, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                ctx.stroke(Path(ellipseIn: CGRect(x: t.x - 7, y: t.y - 7, width: 14, height: 14)), with: .color(.white), lineWidth: 2)
            }
            var flag = Path()
            flag.move(to: pinP); flag.addLine(to: CGPoint(x: pinP.x, y: pinP.y - 14))
            ctx.stroke(flag, with: .color(.white), lineWidth: 1.5)
            var cloth = Path()
            cloth.move(to: CGPoint(x: pinP.x, y: pinP.y - 14)); cloth.addLine(to: CGPoint(x: pinP.x + 8, y: pinP.y - 11))
            cloth.addLine(to: CGPoint(x: pinP.x, y: pinP.y - 8)); cloth.closeSubpath()
            ctx.fill(cloth, with: .color(WatchTheme.warn))
            if let g = golfer {
                let q = proj.point(g)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10)), with: .color(WatchTheme.front))
                ctx.stroke(Path(ellipseIn: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10)), with: .color(.white), lineWidth: 1.5)
            }
        } symbols: {
            if let sat = satellite { Image(uiImage: sat.image).resizable().tag(0) }
        }
        .accessibilityLabel("Map of hole \(geo.hole)")
    }
}

/// Small satellite photos per hole, bundled in the Watch app (`Satellite/hole-N.jpg` + `hole-N.json` bounds, made by
/// `ios/tools/make_watch_satellite.py`). One hole in memory at a time.
@MainActor
final class SatelliteTiles {
    static let shared = SatelliteTiles()
    struct Tile { let image: UIImage; let west, south, east, north: Double }
    private var cached: (Int, Tile)?

    func image(hole n: Int) -> Tile? {
        if let c = cached, c.0 == n { return c.1 }
        func url(_ ext: String) -> URL? {
            Bundle.main.url(forResource: "hole-\(n)", withExtension: ext)
                ?? Bundle.main.url(forResource: "hole-\(n)", withExtension: ext, subdirectory: "Satellite")
        }
        guard let jpg = url("jpg"), let meta = url("json"),
              let img = UIImage(contentsOfFile: jpg.path),
              let d = try? Data(contentsOf: meta),
              let b = try? JSONDecoder().decode([String: Double].self, from: d),
              let w = b["west"], let s = b["south"], let e = b["east"], let nn = b["north"] else { return nil }
        let t = Tile(image: img, west: w, south: s, east: e, north: nn)
        cached = (n, t)
        return t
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
    @State private var scene: HoleScene?
    @State private var tooBig = false

    var body: some View {
        Group {
            if let scene, !tooBig {
                SceneView(scene: scene.scene, pointOfView: scene.camera, options: [])
                    .onChange(of: crown) { _, c in scene.moveCamera(crown: c, golfer: golfer) }
            } else if tooBig {
                VStack { Image(systemName: "exclamationmark.triangle"); Text("3D needs more memory: showing 2D") }
                    .font(.footnote).foregroundStyle(WatchTheme.dim).multilineTextAlignment(.center)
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
        guard MemoryProbe.footprintMB() < MemoryProbe.capMB else { tooBig = true; return }
        guard let t = model.terrain[hole]?.hole, let g = model.geometry[hole],
              let mesh = LowPolyHole(terrain: t, geometry: g) else { tooBig = true; return }
        let s = HoleScene(mesh: mesh, terrain: t, geometry: g, pin: model.hole.green)
        s.moveCamera(crown: crown, golfer: golfer)
        scene = s
        if MemoryProbe.footprintMB() > MemoryProbe.capMB { scene = nil; tooBig = true }
    }
}

/// Memory use of the app, for the 3D map's hard cap.
enum MemoryProbe {
    /// The 3D map only loads while the whole app stays under this (the smallest supported watches allow a little
    /// more before the system steps in). Measured on the 40 mm simulator: see ios/STATUS.json.
    static let capMB = 110.0

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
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

        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 55
        camera.camera?.zFar = 1200
        scene.rootNode.addChildNode(camera)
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
