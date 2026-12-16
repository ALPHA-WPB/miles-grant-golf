import SwiftUI
import SceneKit
import MGGKit

/// 3D view of one hole, built natively from the website's course data (`course3d.json`, a copy of
/// `public/course3d/course.json`) on the 1 m LiDAR ground (`terrain.mggt`, from the website's terrain tiles).
/// Heights are true scale, never exaggerated. Drag to orbit, pinch to zoom.
/// When the wind is known, white streaks drift across the hole the way it blows, faster in stronger wind.
/// Each hole's scene (ground picture, meshes) is built when the hole opens and dropped when it changes.
struct Course3DView: View {
    let hole: Hole
    let tee: TeeKind
    var wind: Wind?
    @State private var scene: SCNScene?
    @State private var failed = false
    @State private var flying = false
    @State private var stats = FrameStats()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @Environment(AppModel.self) private var model
    #endif

    var body: some View {
        ZStack {
            Color(red: 0.62, green: 0.79, blue: 0.92)
            if let scene {
                SceneView(scene: scene, pointOfView: scene.rootNode.childNode(withName: "camera", recursively: false),
                          options: [.allowsCameraControl], preferredFramesPerSecond: 60,
                          antialiasingMode: .multisampling4X, delegate: stats)
                    .accessibilityLabel("3D view of hole \(hole.number)")
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button { fly(in: scene) } label: {
                            Label(flying ? "Flying…" : "Fly the hole", systemImage: "airplane")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.83, green: 0.66, blue: 0.29))
                        .disabled(flying)
                        .accessibilityHint("Moves the camera from the tee down to the green")
                        .padding(12)
                    }
                }
            } else if failed {
                ContentUnavailableView("3D view unavailable", systemImage: "cube.transparent",
                                       description: Text("The course shapes could not be loaded."))
            } else {
                ProgressView("Building hole \(hole.number)…")
            }
        }
        .task(id: "\(hole.number)-\(tee.rawValue)-\(hole.green.lat)") {
            // Drop the last hole's scene first, so two holes are never held at once.
            scene = nil
            flying = false
            let hole = hole, tee = tee
            let started = Date()
            let built = await Task.detached(priority: .userInitiated) { () -> SceneBox in
                guard let course = CourseShapes.shared else { return SceneBox(scene: nil) }
                return SceneBox(scene: HoleSceneBuilder(course: course, terrain: CourseShapes.terrain, hole: hole, tee: tee).build())
            }.value.scene
            if Task.isCancelled { return }
            if let built { attachWind(to: built) }
            scene = built
            failed = built == nil
            #if DEBUG
            NSLog("MGG3D hole %d built in %.1f s: %@, memory %.0f MB", hole.number, Date().timeIntervalSince(started),
                  built?.rootNode.value(forKey: "mggStats") as? String ?? "-", FrameStats.footprintMB())
            // Test hooks so unattended runs can check the view without tapping:
            // `simctl launch <device> golf.milesgrant.app -show3D YES -MGG3DHole 7 -MGGAutoFly YES`
            // `-MGG3DWalk YES` steps through all 18 holes (memory is logged per hole; it must not keep growing).
            if let built, UserDefaults.standard.bool(forKey: "MGGAutoFly") { fly(in: built) }
            if UserDefaults.standard.bool(forKey: "MGG3DWalk") {
                try? await Task.sleep(for: .seconds(UserDefaults.standard.bool(forKey: "MGGAutoFly") ? 14 : 5))
                if !Task.isCancelled { model.currentHole = hole.number % 18 + 1 }
            }
            #endif
        }
        #if DEBUG
        .onAppear {
            let n = UserDefaults.standard.integer(forKey: "MGG3DHole")
            if (1...18).contains(n), model.currentHole != n { model.currentHole = n }
        }
        #endif
        .onChange(of: wind) { _, _ in if let scene { attachWind(to: scene) } }
    }

    /// Flies the camera from behind the tee down to just short of the green, then leaves it there to look around.
    /// With Reduce Motion on, it jumps straight to the end view.
    private func fly(in scene: SCNScene) {
        guard let cam = scene.rootNode.childNode(withName: "camera", recursively: false),
              let course = CourseShapes.shared else { return }
        let path = HoleSceneBuilder(course: course, terrain: CourseShapes.terrain, hole: hole, tee: tee).flyover()
        cam.removeAction(forKey: "fly")
        if reduceMotion { Self.place(cam, on: path, at: 1); return }
        flying = true
        stats.reset()
        let duration = path.duration
        // Uses the node SceneKit hands back (not a captured one) so nothing crosses actors.
        let action = SCNAction.customAction(duration: duration) { node, elapsed in
            Self.place(node, on: path, at: Double(elapsed) / duration)
        }
        cam.runAction(action, forKey: "fly") { [stats] in
            #if DEBUG
            NSLog("MGG3D flyover: %@", stats.summary())
            #endif
            DispatchQueue.main.async { flying = false }
        }
    }

    nonisolated private static func place(_ cam: SCNNode, on path: Flyover, at t: Double) {
        let pose = path.pose(at: t)
        cam.position = HoleSceneBuilder.scenePoint(pose.position)
        cam.look(at: HoleSceneBuilder.scenePoint(pose.target))
    }

    /// Swaps the wind streaks for the current wind (cheap; the rest of the scene stays).
    private func attachWind(to scene: SCNScene) {
        scene.rootNode.childNode(withName: "wind", recursively: false)?.removeFromParentNode()
        guard let wind, wind.mph >= 1, let course = CourseShapes.shared else { return }
        scene.rootNode.addChildNode(HoleSceneBuilder(course: course, terrain: CourseShapes.terrain, hole: hole, tee: tee).windNode(wind))
    }
}

/// Hands a finished scene from the background builder to the main actor; nothing touches it in between.
private struct SceneBox: @unchecked Sendable { let scene: SCNScene? }

/// Counts rendered frames (for the flyover's smoothness check in debug logs) and reports app memory.
final class FrameStats: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var last: TimeInterval = 0
    private var frames = 0
    private var slow = 0
    private var worst: TimeInterval = 0
    private var start: TimeInterval = 0

    func reset() { lock.lock(); frames = 0; slow = 0; worst = 0; last = 0; start = 0; lock.unlock() }

    /// Ground height (scene y) under a scene x/z point, for the camera guard. Nil = no guard.
    private var ground: (@Sendable (Float, Float) -> Float)?
    /// Where the camera may be: scene x/z box around this hole, and the highest it may go above the ground.
    struct Bounds: Sendable { var minX, maxX, minZ, maxZ, maxAbove: Float }
    private var bounds: Bounds?
    /// Slope mode (owner, list 4): the camera stays within `radius` of the green's middle (scene x, z), between
    /// `minAbove` and `maxAbove` over it, so a pinch can't send you across the course.
    struct Focus: Sendable { var x, z, radius, ground, minAbove, maxAbove: Float }
    private var focus: Focus?
    func setFocus(_ f: Focus?) { lock.lock(); focus = f; lock.unlock() }
    /// True while a scripted glide moves the camera between two good views: the guard leaves it alone meanwhile.
    private var guardPaused = false
    func pauseGuard(_ on: Bool) { lock.lock(); guardPaused = on; lock.unlock() }
    func setGround(_ g: (@Sendable (Float, Float) -> Float)?, bounds: Bounds? = nil) {
        lock.lock(); ground = g; self.bounds = bounds; lock.unlock()
    }

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        keepCameraUpright(renderer)
        Self.scaleLabels(renderer)
        Self.scaleMeasure(renderer)
        Self.scaleTees(renderer)
        Self.fitFog(renderer)
        Self.scaleMe(renderer)
        Self.scaleFlag(renderer)
        lock.lock(); defer { lock.unlock() }
        if last > 0 {
            let dt = time - last
            worst = max(worst, dt)
            PerfMonitor.shared.frame(dt)
            if dt > 1.5 / 60 { slow += 1 }
        } else { start = time }
        last = time
        frames += 1
    }

    func summary() -> String {
        lock.lock(); defer { lock.unlock() }
        let secs = max(0.001, last - start)
        return String(format: "%d frames in %.1f s (%.0f fps), %d slower than 40 fps, worst %.0f ms",
                      frames, secs, Double(frames) / secs, slow, worst * 1000)
    }

    /// Whatever the fingers do, the camera stays over this hole, at least 2 m above the ground, never rolls upside down and never
    /// tips up past a little above the horizon (from under the ground you'd only see the buildings' insides).
    private func keepCameraUpright(_ renderer: any SCNSceneRenderer) {
        lock.lock(); let ground = self.ground, bounds = self.bounds, focus = self.focus, paused = guardPaused; lock.unlock()
        guard !paused, let ground, let cam = renderer.pointOfView else { return }
        var p = cam.simdWorldPosition
        let q = p
        if let f = focus {
            var d = SIMD2(p.x - f.x, p.z - f.z)
            if simd_length(d) > f.radius { d = simd_normalize(d) * f.radius; p.x = f.x + d.x; p.z = f.z + d.y }
            p.y = min(max(p.y, f.ground + f.minAbove), f.ground + f.maxAbove)
        }
        // Stay over this hole: a quick swipe or pinch can't send the camera off to other holes or kilometers away.
        if let b = bounds {
            p.x = min(max(p.x, b.minX), b.maxX)
            p.z = min(max(p.z, b.minZ), b.maxZ)
        }
        let g = ground(p.x, p.z)
        p.y = max(p.y, g + 2)
        if let b = bounds { p.y = min(p.y, g + b.maxAbove) }
        // Only when it actually crosses a limit: rewriting it every frame from the render thread fought the
        // finger's own moves on the main thread (owner's P1, stutter while panning).
        let f = cam.simdWorldFront, u = cam.simdWorldUp
        // Never lose the hole (change list 10): where the middle of the screen meets the ground stays over this hole,
        // so a pan or pinch can't leave you looking at empty ground far away.
        if let b = bounds, f.y < -0.05 {
            let t = (p.y - g) / -f.y
            let look = SIMD2(p.x + f.x * t, p.z + f.z * t)
            // The look point keeps closer than the camera may: within 90 m of the tee-to-green box (bounds add 250).
            let inset: Float = 160
            let inside = SIMD2(min(max(look.x, b.minX + inset), b.maxX - inset), min(max(look.y, b.minZ + inset), b.maxZ - inset))
            p.x += inside.x - look.x; p.z += inside.y - look.y
        }
        if simd_distance(p, q) > 0.01 { cam.simdWorldPosition = p }
        // High up, always look down at the ground a little (no sky-only view); near the ground you may look level.
        let maxUp: Float = p.y - g > 25 ? -0.12 : 0.35
        guard u.y < -0.05 || f.y > maxUp || f.y < -0.9995 else { return }
        var nf = f
        nf.y = min(max(nf.y, -0.985), maxUp)
        if simd_length(SIMD2(nf.x, nf.z)) < 0.001 { nf.x = -u.x; nf.z = -u.z }
        cam.simdLook(at: p + simd_normalize(nf), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    /// Keeps the yardage labels about the same size on screen wherever the camera is, so "150" is as easy to read
    /// from the tee as from the fairway, and the flag's label never fills the view up close.
    static func scaleLabels(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let labels = renderer.scene?.rootNode.childNode(withName: "labels", recursively: false)
        else { return }
        let eye = cam.presentation.simdWorldPosition
        for node in labels.childNodes {
            guard let angle = node.value(forKey: "mggAngle") as? Float, let width = node.value(forKey: "mggWidth") as? Float else { continue }
            let d = simd_distance(eye, node.simdWorldPosition)
            let s = max(0.4, angle * d / width)
            node.simdScale = SIMD3(repeating: s)
            // Ring numbers: gone when zoomed right out, and when the camera is low (the fly-through, ground angle),
            // where they would stack on top of each other down the fairway.
            if node.value(forKey: "mggArc") != nil { node.isHidden = d > 650 || eye.y - node.simdWorldPosition.y < 18 }
        }
    }

    /// Flag far away vs up close, like the website: while the real 2.3 m flagstick would be under 22 points tall on
    /// screen, a marker stands on the pin instead, 36 points wide from far away and shrinking toward the real flag's
    /// size as you get close (owner, list 4); closer, only the real flag (waving downwind).
    static func scaleFlag(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let camera = cam.camera,
              let marker = renderer.scene?.rootNode.childNode(withName: "flagMarker", recursively: true) else { return }
        let d = simd_distance(cam.presentation.simdWorldPosition, marker.simdWorldPosition)
        // The viewport is in pixels (read on the render thread, so not the view's bounds); every iPhone is 3x.
        let viewH = Float(max(1, renderer.currentViewport.height)) / 3
        let ptsPerMeter = viewH / 2 / tan(Float(camera.fieldOfView) * .pi / 360) / max(1, d)
        let poleOnScreen = 2.3 * ptsPerMeter
        marker.isHidden = poleOnScreen >= 22
        let near = min(1, max(0, (poleOnScreen - 6) / 16))
        if !marker.isHidden { marker.simdScale = SIMD3(repeating: 36 * (1 - 0.45 * near) / ptsPerMeter) }
    }

    /// Keeps the tap-to-measure dot and lines readable from high above (where 1 m lines vanish) without turning
    /// into a road when you stand at the spot (VIEW): everything scales with the camera's distance from the dot.
    static func scaleMeasure(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let measure = renderer.scene?.rootNode.childNode(withName: "measure", recursively: false),
              let dot = measure.childNode(withName: "dot", recursively: false)
        else { return }
        let k = min(6, max(0.12, simd_distance(cam.presentation.simdWorldPosition, dot.simdWorldPosition) / 120))
        measure.enumerateHierarchy { node, _ in
            guard let base = node.value(forKey: "mggThick") as? Float else { return }
            let s = base * k
            node.simdScale = node.geometry is SCNSphere ? SIMD3(repeating: s) : SIMD3(s, 1, s)
        }
    }

    /// Your position marker: readable from above, small when you stand near it (View from here, ground level).
    static func scaleMe(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let overlays = renderer.scene?.rootNode.childNode(withName: "overlays", recursively: false)
        else { return }
        let eye = cam.presentation.simdWorldPosition
        for n in overlays.childNodes where n.value(forKey: "mggMe") != nil {
            n.simdScale = SIMD3(repeating: min(3, max(0.15, simd_distance(eye, n.simdWorldPosition) / 150)))
        }
    }

    /// Haze starts further out the higher the camera is, so the whole-hole view from above stays clear while the
    /// low fly-over still fades the far houses into the distance.
    static func fitFog(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let scene = renderer.scene else { return }
        let start = CGFloat(max(650, cam.presentation.simdWorldPosition.y * 1.8 + 450))
        if abs(scene.fogStartDistance - start) > 5 { scene.fogStartDistance = start; scene.fogEndDistance = start + 1200 }
    }

    /// Tee balls: true size (15 cm) up close, about 0.45 % of the distance further away (so a pair still shows from
    /// the whole-hole view), never bigger than the cap set for the hole (pairs never overlap).
    static func scaleTees(_ renderer: any SCNSceneRenderer) {
        guard let cam = renderer.pointOfView, let balls = renderer.scene?.rootNode.childNode(withName: "teeballs", recursively: false),
              let cap = balls.value(forKey: "mggCap") as? Float else { return }
        let eye = cam.presentation.simdWorldPosition
        for b in balls.childNodes {
            let r = min(cap, max(0.15, simd_distance(eye, b.simdWorldPosition) * 0.003))
            b.simdScale = SIMD3(repeating: r / 0.15)
            if let y = b.value(forKey: "mggY") as? Float { b.simdPosition.y = y + r }   // sits on the grass at any size
        }
    }

    /// The app's physical memory footprint in MB (what iOS counts against its memory limit).
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}

/// The parsed course data and ground heights, loaded once (about 4 MB for the 1 m ground grid).
enum CourseShapes {
    static let shared: Course3D? = {
        guard let url = Bundle.main.url(forResource: "course3d", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Course3D.decode(data)
    }()

    /// The 1 m LiDAR ground when bundled, otherwise course.json's 3 m grid.
    static let terrain: TerrainGrid? = {
        if let url = Bundle.main.url(forResource: "terrain", withExtension: "mggt"),
           let data = try? Data(contentsOf: url), let fine = TerrainGrid.decodeFine(data) { return fine }
        return shared?.terrain
    }()
}

/// Builds the SceneKit scene for one hole. Axes: x east, y up, z south (so -z is north).
///
/// The ground is two draped meshes: the hole itself (tee to green plus 130 m around, 1-1.5 m mesh, ground picture
/// about 0.35 m a pixel) and a coarser ring 450 m beyond it (5 m mesh, 1.5 m a pixel) so the neighbouring holes and
/// houses show on the flyover, fading into haze. Trees and houses are one vertex-coloured mesh each.
struct HoleSceneBuilder {
    let course: Course3D
    let terrain: TerrainGrid?
    let hole: Hole
    let tee: TeeKind

    static let nearMargin = 130.0
    static let farMargin = 450.0
    static let farStep = 5.0
    /// Real sun shadows over the hole (owner's list A2). Turn off if a phone runs short of memory.
    static let realShadows = true

    var teeSpot: Coordinate { hole.tee(tee).coordinate }
    var frame: LocalFrame {
        LocalFrame(origin: Coordinate(lat: (teeSpot.lat + hole.green.lat) / 2, lng: (teeSpot.lng + hole.green.lng) / 2))
    }

    func ground(_ c: Coordinate) -> Double { terrain?.meters(at: c) ?? 0 }
    func ground(x: Double, y: Double) -> Double { ground(frame.coordinate(x: x, y: y)) }

    func point(_ c: Coordinate, lift: Double = 0) -> SCNVector3 {
        let m = frame.meters(c)
        return SCNVector3(Float(m.x), Float(ground(c) + lift), Float(-m.y))
    }

    /// Scene point (x east, y up, z south) back to latitude/longitude.
    func coordinate(scene p: SCNVector3) -> Coordinate { frame.coordinate(x: Double(p.x), y: Double(-p.z)) }

    /// Local meters (x east, y north) of a coordinate in this hole's frame.
    func meters(_ c: Coordinate) -> (x: Double, y: Double) { let m = frame.meters(c); return (m.x, m.y) }

    /// Ground height in meters at a coordinate (true scale).
    func groundHeight(_ c: Coordinate) -> Double { ground(c) }

    /// Local-meter rectangle (x east, y north).
    struct Rect { var minX, minY, maxX, maxY: Double
        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
        func contains(_ x: Double, _ y: Double) -> Bool { x >= minX && x <= maxX && y >= minY && y <= maxY }
        func inset(_ d: Double) -> Rect { Rect(minX: minX + d, minY: minY + d, maxX: maxX - d, maxY: maxY - d) }
    }

    /// The hole's own area, snapped to the coarse ring's grid so the two meshes meet on grid lines.
    private var nearRect: Rect {
        let t = frame.meters(teeSpot), g = frame.meters(hole.green), m = Self.nearMargin, s = Self.farStep
        return Rect(minX: ((min(t.x, g.x) - m) / s).rounded(.down) * s, minY: ((min(t.y, g.y) - m) / s).rounded(.down) * s,
                    maxX: ((max(t.x, g.x) + m) / s).rounded(.up) * s, maxY: ((max(t.y, g.y) + m) / s).rounded(.up) * s)
    }
    private var farRect: Rect { nearRect.inset(-Self.farMargin) }

    private func box(_ r: Rect) -> LocalFrame.Box {
        let sw = frame.coordinate(x: r.minX, y: r.minY), ne = frame.coordinate(x: r.maxX, y: r.maxY)
        return LocalFrame.Box(south: sw.lat, north: ne.lat, west: sw.lng, east: ne.lng)
    }

    /// The real satellite pictures under the hole's ground: a wide one for the surroundings and a sharp one over
    /// the hole. Nil when offline (the ground is then painted plain, as before).
    func aerialPhotos() async -> (near: AerialPhoto?, far: AerialPhoto?) {
        async let far = AerialPhoto.fetch(box(farRect), maxPixels: 2048)
        async let near = AerialPhoto.fetch(box(nearRect), maxPixels: 2048)
        return await (near, far)
    }

    func build(aerial: (near: AerialPhoto?, far: AerialPhoto?) = (nil, nil)) -> SCNScene {
        let scene = SCNScene()
        // A sky dome with clouds that turns with the camera (the old flat gradient stayed fixed on screen).
        scene.background.contents = SkyDome.faces
        scene.fogColor = UIColor(red: 0.84, green: 0.90, blue: 0.93, alpha: 1)
        scene.fogStartDistance = 650
        scene.fogEndDistance = 1800
        scene.fogDensityExponent = 1.3

        let near = nearRect, far = farRect
        let frame = frame
        let corner = { (x: Double, y: Double) in frame.coordinate(x: x, y: y) }
        let farBox = LocalFrame.Box(south: corner(0, far.minY).lat, north: corner(0, far.maxY).lat,
                                    west: corner(far.minX, 0).lng, east: corner(far.maxX, 0).lng)
        let all = course.features.filter { f in
            if let p = f.point { return farBox.contains(p) }
            return f.rings.contains { $0.contains(where: farBox.contains) }
        }
        let trees = all.filter { $0.kind == "tree" }
        let flat = all.filter { Course3D.groundKinds.contains($0.kind) }
        let tg = Geo.yards(teeSpot, hole.green)
        let arcs = [100.0, 150, 200, 250].filter { $0 < tg - 15 }.map { (center: hole.green, meters: $0 * 0.9144) }

        // Ground pictures for the hole, in strips along its long side so each stays within 2048 px: up to 6 px a meter
        // (17 cm), at most 4 strips (owner, 2026-12-13: "higher resolution"). One 2048 px picture gave about 30 cm.
        let tiles = Self.groundTiles(near, step: max(1.0, (near.width * near.height / 220_000).squareRoot()))
        let farScale = min(1.0, 1024 / max(far.width, far.height))
        let farPaint = GroundPainter(frame: frame, minX: far.minX, minY: far.minY, maxX: far.maxX, maxY: far.maxY, scale: farScale)
        let farImage = farPaint.paint(features: flat, trees: trees, arcs: [], line: (teeSpot, hole.green), aerial: aerial.far)

        // Mesh at the measured ground's own spacing over the hole (1 m), coarser only on very long holes
        // (stays near 220k points).
        let nearStep = max(1.0, (near.width * near.height / 220_000).squareRoot())
        var tris = 0
        var nearPixels = 0
        for t in tiles.rects {
            let paint = GroundPainter(frame: frame, minX: t.minX, minY: t.minY, maxX: t.maxX, maxY: t.maxY, scale: tiles.scale)
            // Over the hole the sun casts real shadows (addLights), so the painted tree shadows are only used farther out.
            let image = paint.paint(features: flat, trees: Self.realShadows ? [] : trees, arcs: arcs, line: (teeSpot, hole.green),
                                    aerial: aerial.near ?? aerial.far)
            nearPixels += paint.pixelWidth * paint.pixelHeight
            let tile = terrainNode(t, step: nearStep, image: image, cutout: nil, drop: 0)
            if let m = tile.node.geometry?.firstMaterial {
                GroundDetail.apply(to: m, width: t.width, height: t.height,
                                   originX: t.minX - near.minX, originY: near.maxY - t.maxY)
            }
            tris += tile.tris
            scene.rootNode.addChildNode(tile.node)
        }
        let farGround = terrainNode(far, step: Self.farStep, image: farImage, cutout: near, drop: 0.04)
        // Same detail and water sheen as the hole (the river is mostly out here).
        if let m = farGround.node.geometry?.firstMaterial {
            GroundDetail.apply(to: m, width: far.width, height: far.height,
                               originX: far.minX - near.minX, originY: near.maxY - far.maxY)
        }
        tris += farGround.tris
        scene.rootNode.addChildNode(farGround.node)
        scene.rootNode.addChildNode(horizonNode(below: far))

        // Lakes with reflections and ripples, and the measured hedges (the 18th's showpiece; every hole gets them).
        let lakes = waterNode(all.filter { $0.kind == "water" }, rect: far)
        tris += lakes.tris
        scene.rootNode.addChildNode(lakes.node)
        let hedges = hedgesNode(all.filter { $0.kind == "hedge" }, rect: far)
        tris += hedges.tris
        scene.rootNode.addChildNode(hedges.node)
        let bridges = bridgesNode(all.filter { $0.kind == "bridge" }, rect: far)
        tris += bridges.tris
        scene.rootNode.addChildNode(bridges.node)
        let houses = housesNode(all.filter { $0.kind == "building" })
        tris += houses.tris
        scene.rootNode.addChildNode(houses.node)
        let forest = treesNode(trees, near: near.inset(-40))
        tris += forest.tris
        scene.rootNode.addChildNode(forest.node)
        scene.rootNode.addChildNode(flagNode())
        let pads = teePadsNode(all.filter { $0.kind == "tee" })
        tris += pads.tris
        scene.rootNode.addChildNode(pads.node)
        scene.rootNode.addChildNode(teeBalls())
        let labels = SCNNode()
        labels.name = "labels"
        // No big yardage sign over the green (owner's P3, 2026-12-13: too distracting); the To Pin card has it.
        for arc in arcs { labels.addChildNode(arcLabel(meters: arc.meters)) }
        scene.rootNode.addChildNode(labels)
        // Labels, tee balls, flag cloth and the water never cast shadows.
        for n in [labels, lakes.node, scene.rootNode.childNode(withName: "teeballs", recursively: false)].compactMap({ $0 }) {
            n.enumerateHierarchy { c, _ in c.castsShadow = false }
        }
        addLights(scene)
        scene.rootNode.addChildNode(cameraNode())
        scene.rootNode.setValue(String(format: "%d triangles, %d trees, ground %d tiles %.1f px/m (%.1f Mpx) + %dx%d px, mesh %.2f m",
                                       tris, trees.count, tiles.rects.count, tiles.scale, Double(nearPixels) / 1e6,
                                       farPaint.pixelWidth, farPaint.pixelHeight, nearStep), forKey: "mggStats")
        return scene
    }

    // MARK: Ground

    /// Splits the hole's rectangle into 1-4 strips across its long side, each at most 2048 px at the returned scale
    /// (px per meter, up to 6). Strip edges fall on the mesh grid so neighbouring strips share their edge points.
    static func groundTiles(_ r: Rect, step: Double) -> (rects: [Rect], scale: Double) {
        let long = max(r.width, r.height), short = min(r.width, r.height)
        // Texture memory: at most 8 Mpx in all (about 43 MB with mipmaps; one 2048 px picture was 4 Mpx, 22 MB).
        var scale = min(6.0, 2048 / short, (8_000_000 / max(1, long * short)).squareRoot())
        var n = Int((long * scale / 2048).rounded(.up))
        if n > 4 { n = 4; scale = 4 * 2048 / long }
        n = max(1, n)
        let alongX = r.width >= r.height
        let cells = Int((long / step).rounded())
        var cuts = [0.0]
        for k in 1..<n { cuts.append(Double(Int((Double(cells) * Double(k) / Double(n)).rounded())) * long / Double(cells)) }
        cuts.append(long)
        var out = [Rect]()
        for k in 0..<n {
            let a = cuts[k], b = cuts[k + 1]
            out.append(alongX ? Rect(minX: r.minX + a, minY: r.minY, maxX: r.minX + b, maxY: r.maxY)
                              : Rect(minX: r.minX, minY: r.minY + a, maxX: r.maxX, maxY: r.minY + b))
        }
        return (out, scale)
    }

    /// A height-field mesh over `rect`, `step` meters apart, draped with `image`. Cells inside `cutout` are left out
    /// (the finer hole mesh covers them); `drop` lowers it a few centimeters so the seam never flickers.
    private func terrainNode(_ rect: Rect, step: Double, image: UIImage, cutout: Rect?, drop: Double) -> (node: SCNNode, tris: Int) {
        let nx = max(2, Int((rect.width / step).rounded()) + 1), ny = max(2, Int((rect.height / step).rounded()) + 1)
        let dx = rect.width / Double(nx - 1), dy = rect.height / Double(ny - 1)
        var heights = [Float](repeating: 0, count: nx * ny)
        var verts = [SIMD3<Float>](), uvs = [SIMD2<Float>](), normals = [SIMD3<Float>]()
        verts.reserveCapacity(nx * ny); uvs.reserveCapacity(nx * ny); normals.reserveCapacity(nx * ny)
        for j in 0..<ny {
            let y = rect.minY + Double(j) * dy
            for i in 0..<nx {
                let x = rect.minX + Double(i) * dx
                let h = Float(ground(x: x, y: y) - drop)
                heights[j * nx + i] = h
                verts.append(SIMD3(Float(x), h, Float(-y)))
                // Picture row 0 is the north edge.
                uvs.append(SIMD2(Float(Double(i) / Double(nx - 1)), Float(1 - Double(j) / Double(ny - 1))))
            }
        }
        for j in 0..<ny {
            for i in 0..<nx {
                // At the edge, sample the ground just outside, so neighbouring strips light the same across the seam.
                let x = rect.minX + Double(i) * dx, y = rect.minY + Double(j) * dy
                let hl = i > 0 ? heights[j * nx + i - 1] : Float(ground(x: x - dx, y: y) - drop)
                let hr = i < nx - 1 ? heights[j * nx + i + 1] : Float(ground(x: x + dx, y: y) - drop)
                let hd = j > 0 ? heights[(j - 1) * nx + i] : Float(ground(x: x, y: y - dy) - drop)
                let hu = j < ny - 1 ? heights[(j + 1) * nx + i] : Float(ground(x: x, y: y + dy) - drop)
                let wx = Float(2 * dx), wy = Float(2 * dy)
                // Gradient in (east, north); scene z is south.
                normals.append(simd_normalize(SIMD3(-(hr - hl) / wx, 1, (hu - hd) / wy)))
            }
        }
        var idx = [UInt32]()
        idx.reserveCapacity((nx - 1) * (ny - 1) * 6)
        for j in 0..<(ny - 1) {
            for i in 0..<(nx - 1) {
                if let c = cutout {
                    let cx = rect.minX + (Double(i) + 0.5) * dx, cy = rect.minY + (Double(j) + 0.5) * dy
                    if c.contains(cx, cy) { continue }
                }
                let a = UInt32(j * nx + i), b = a + 1, c = a + UInt32(nx), d = c + 1
                // Counter-clockwise seen from above (y up, z south).
                idx += [a, b, d, a, d, c]
            }
        }
        func source<T>(_ arr: [T], _ semantic: SCNGeometrySource.Semantic, _ comps: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: arr.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: arr.count,
                              usesFloatComponents: true, componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0,
                              dataStride: MemoryLayout<T>.stride)
        }
        let element = SCNGeometryElement(data: idx.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                         primitiveCount: idx.count / 3, bytesPerIndex: 4)
        let geo = SCNGeometry(sources: [source(verts, .vertex, 3), source(normals, .normal, 3), source(uvs, .texcoord, 2)],
                              elements: [element])
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear
        // Sharp ground toward the horizon at eye height (tee view, fly-through): 16x anisotropic filtering costs no
        // memory and little GPU time on A15-class phones.
        m.diffuse.maxAnisotropy = 16
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        geo.firstMaterial = m
        let node = SCNNode(geometry: geo)
        node.name = "ground"
        return (node, idx.count / 3)
    }

    /// Flat ground out to the horizon beyond the coarse ring, lost in the haze. It sits just under the lowest ground
    /// along the ring's outer edge, so it never covers low ground (lakes and their banks are 2-4 m below the course).
    private func horizonNode(below rect: Rect) -> SCNNode {
        var low = 0.0
        for k in 0...100 {
            let f = Double(k) / 100
            let x = rect.minX + rect.width * f, y = rect.minY + rect.height * f
            low = min(low, ground(x: x, y: rect.minY), ground(x: x, y: rect.maxY), ground(x: rect.minX, y: y), ground(x: rect.maxX, y: y))
        }
        let plane = SCNPlane(width: 9000, height: 9000)
        let m = SCNMaterial()
        // Unlit, so it never catches stray streaks from the sun's shadow map far from the hole.
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.33, green: 0.52, blue: 0.28, alpha: 1)
        plane.firstMaterial = m
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.position.y = Float(low - 0.3)
        // Drawn first and never in front of anything: the hole and the ring always cover it, however low they are.
        m.writesToDepthBuffer = false
        node.renderingOrder = -10
        return node
    }

    // MARK: Houses and trees

    private func vertexColorMaterial(doubleSided: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = doubleSided
        return m
    }

    private func housesNode(_ buildings: [Course3D.Feature]) -> (node: SCNNode, tris: Int) {
        var mesh = ColorMesh()
        // Roof colours are measured off the aerial photo, so they already hold the Florida sun. Lit again here by the
        // scene's sun and sky (about 1.5x on a roof facing up) they came out washed pale (clay tile read as pale pink,
        // dark shingle as light grey; course audit 2026-12-14). Taking the sun back out matches the photo.
        let unlit = SIMD4<Float>(0.7, 0.7, 0.7, 1)
        for b in buildings {
            let wall = HouseShapes.walls[(b.colorIndex ?? 0) % HouseShapes.walls.count]
            let roof = HouseShapes.color(hex: b.roofColor) * unlit
            if let g = b.roofGrid {
                // Measured roof shape, standing on its measured ground level (or the lowest ground under it).
                let base = b.ground ?? (b.rings.first?.map(ground).min() ?? 0)
                HouseShapes.lidarHouse(&mesh, feature: b, grid: g, frame: frame, base: base, wall: wall, roof: roof)
                continue
            }
            for ring in b.rings {
                let base = ring.map(ground).min() ?? 0
                let pts = ring.map { c -> SIMD2<Float> in let m = frame.meters(c); return SIMD2(Float(m.x), Float(m.y)) }
                HouseShapes.house(&mesh, ring: pts, base: Float(base), height: Float(max(2.5, b.height ?? 6)),
                                  wall: wall, roof: roof)
            }
        }
        let node = SCNNode(geometry: mesh.geometry(material: vertexColorMaterial()))
        return (node, mesh.triangleCount)
    }

    /// The website's trees (TreeKit): full detail within 70 m of the line from tee to green, a lighter version over
    /// the rest of the hole's area, and a simple crown farther out.
    private func treesNode(_ trees: [Course3D.Feature], near: Rect) -> (node: SCNNode, tris: Int) {
        var kit = TreeKit.Builder()
        let t = frame.meters(teeSpot), g = frame.meters(hole.green)
        let a = SIMD2(t.x, t.y), b = SIMD2(g.x, g.y), ab = b - a, len2 = max(1, simd_length_squared(ab))
        for f in trees {
            guard let p = f.point else { continue }
            let m = frame.meters(p)
            let q = SIMD2(m.x, m.y)
            let along = min(1, max(0, simd_dot(q - a, ab) / len2))
            let offLine = simd_distance(q, a + ab * along)
            let lod = !near.contains(m.x, m.y) ? 2 : offLine < 70 ? 0 : 1
            let d = TreeForms.drawn(lng: p.lng, lat: p.lat, height: f.height, radius: f.radius, palm: f.treeType == "palm")
            let base = SIMD3<Float>(Float(m.x), Float(ground(p)), Float(-m.y))
            if d.palm != nil { kit.palm(at: base, lng: p.lng, lat: p.lat, drawn: d, lod: lod) }
            else { kit.broadleaf(at: base, lng: p.lng, lat: p.lat, drawn: d, lod: lod) }
        }
        return kit.node()
    }

    // MARK: Wind

    /// Thin white streaks a few meters off the ground, drifting downwind across the hole and fading in and out.
    /// Turns the flag to fly downwind (owner's P4); a calm day leaves it as it was.
    static func setFlagWind(_ scene: SCNScene, wind: Wind?) {
        guard let holder = scene.rootNode.childNode(withName: "flagCloth", recursively: true) else { return }
        guard let wind, wind.mph >= 1 else { return }
        // The cloth runs along the holder's +x; downwind compass bearing b points scene (sin b, 0, -cos b).
        let b = Float((wind.fromDegrees + 180) * .pi / 180)
        holder.simdOrientation = simd_quatf(angle: .pi / 2 - b, axis: SIMD3(0, 1, 0))
    }

    func windNode(_ wind: Wind, count: Int = 45) -> SCNNode {
        let parent = SCNNode()
        parent.name = "wind"
        let box = LocalFrame.box(around: [teeSpot, hole.green], marginMeters: 60)
        let sw = frame.meters(Coordinate(lat: box.south, lng: box.west))
        let ne = frame.meters(Coordinate(lat: box.north, lng: box.east))
        let g = wind.groundVector
        let dir = SIMD3<Float>(Float(g.east), 0, Float(-g.north))   // scene z is south
        let length = CGFloat(5 + min(wind.mph, 30) * 0.5)
        // Each streak is a soft wisp, not a solid bar: two thin crossed strips (one flat, one upright, so it shows
        // from above and from the side) whose white fades out toward both ends. As 10 cm boxes they read as hard
        // white lines ruled across the tee boxes and greens in the top view.
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = Self.windWisp
        m.isDoubleSided = true
        m.blendMode = .alpha
        m.transparency = 0.45
        m.writesToDepthBuffer = false
        // Streaks close to the camera (tee view, fly-through at eye height) showed as thick white bars across the
        // picture. They fade out within 25 m of the camera and are faint up to 40 m, so they read as wind in the
        // distance, never as a glitch in front of you.
        m.shaderModifiers = [.fragment: """
        float d = length(_surface.position);
        float f = clamp((d - 25.0) / 15.0, 0.0, 1.0);
        _output.color *= f;
        """]
        let flat = SCNPlane(width: 0.14, height: length)
        flat.firstMaterial = m
        let streak = SCNNode()
        let lying = SCNNode(geometry: flat)
        lying.eulerAngles.x = -.pi / 2                   // the strip's length along z, lying flat
        let standing = SCNNode(geometry: flat)
        standing.simdOrientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        streak.addChildNode(lying)
        streak.addChildNode(standing)
        let travelTime = 4.0
        let distance = Float(wind.streakSpeed * travelTime)
        let move = SCNVector3(dir.x * distance, 0, dir.z * distance)
        let back = SCNVector3(-move.x, 0, -move.z)
        let yaw = atan2(dir.x, dir.z)   // turns the box's long (z) side to point downwind
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<count {
            // Start upwind of a random spot so the streaks cover the hole as they travel.
            let x = Double.random(in: sw.x...ne.x, using: &rng) - Double(move.x) / 2
            let y = Double.random(in: sw.y...ne.y, using: &rng) + Double(move.z) / 2
            let c = frame.coordinate(x: x, y: y)
            let node = streak.clone()
            node.enumerateHierarchy { n, _ in n.castsShadow = false }
            node.position = SCNVector3(Float(x), Float(ground(c) + Double.random(in: 3...10, using: &rng)), Float(-y))
            node.eulerAngles.y = yaw
            node.opacity = 0
            let fade = SCNAction.sequence([.fadeOpacity(to: 1, duration: 0.6), .wait(duration: travelTime - 1.2),
                                           .fadeOpacity(to: 0, duration: 0.6)])
            let loop = SCNAction.sequence([.group([.move(by: move, duration: travelTime), fade]), .move(by: back, duration: 0)])
            node.runAction(.sequence([.wait(duration: Double.random(in: 0...travelTime, using: &rng)), .repeatForever(loop)]))
            parent.addChildNode(node)
        }
        return parent
    }

    /// A wind streak's colour along its length: white in the middle, clear at both ends.
    static let windWisp: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 64), format: format).image { r in
            for j in 0..<64 {
                let t = (Double(j) + 0.5) / 64
                UIColor(white: 1, alpha: CGFloat(pow(sin(.pi * t), 1.6))).setFill()
                r.fill(CGRect(x: 0, y: j, width: 4, height: 1))
            }
        }
    }()

    // MARK: Flag, tee, yardages, camera, light

    private func flagNode() -> SCNNode {
        let base = point(hole.green, lift: 0.05)
        let node = SCNNode()
        // The real 2.3 m stick, a little thicker than life, with a black outline so it stands out against the
        // grass and sky (owner, list 4): a slightly larger black stick drawn inside-out round it.
        let pole = SCNNode(geometry: SCNCylinder(radius: 0.05, height: 2.3))
        pole.geometry?.firstMaterial = material(.white)
        pole.position = SCNVector3(base.x, base.y + 1.15, base.z)
        let outline = SCNNode(geometry: SCNCylinder(radius: 0.075, height: 2.36))
        let ink = SCNMaterial()
        ink.diffuse.contents = UIColor.black
        ink.lightingModel = .constant
        ink.cullMode = .front
        outline.geometry?.firstMaterial = ink
        outline.castsShadow = false
        pole.addChildNode(outline)
        let flag = SCNNode(geometry: SCNPlane(width: 0.9, height: 0.6))
        // Owner, 2026-12-13: a white flag on a white flagstick; list 4: a black edge round the cloth.
        let cloth = material(UIColor(white: 0.97, alpha: 1))
        cloth.diffuse.contents = Self.outlinedCloth
        cloth.isDoubleSided = true
        flag.geometry?.firstMaterial = cloth
        flag.position = SCNVector3(0.46, 0, 0)
        // The cloth hangs from a holder on the pole that turns it downwind (setFlagWind).
        let holder = SCNNode()
        holder.name = "flagCloth"
        holder.position = SCNVector3(base.x, base.y + 2.0, base.z)
        holder.addChildNode(flag)
        // The cloth ripples a little, more toward its free end.
        flag.geometry?.firstMaterial?.shaderModifiers = [.geometry: """
        float free = clamp(_geometry.position.x / 0.9 + 0.5, 0.0, 1.0);
        float t = scn_frame.time;
        _geometry.position.z += free * (0.07 * sin(t * 5.0 - _geometry.position.x * 9.0) + 0.03 * sin(t * 8.3 - _geometry.position.y * 7.0));
        """]
        (flag.geometry as? SCNPlane)?.widthSegmentCount = 12
        (flag.geometry as? SCNPlane)?.heightSegmentCount = 4
        // The cup at its real size (4.25 in across): dark inside, a white liner at the lip just under the turf.
        let hole = SCNNode(geometry: SCNCylinder(radius: 0.054, height: 0.004))
        hole.geometry?.firstMaterial = material(UIColor(white: 0.05, alpha: 1))
        hole.position = SCNVector3(base.x, base.y - 0.03, base.z)
        let liner = SCNNode(geometry: SCNTube(innerRadius: 0.054, outerRadius: 0.060, height: 0.012))
        liner.geometry?.firstMaterial = material(UIColor(white: 0.96, alpha: 1))
        liner.position = SCNVector3(base.x, base.y - 0.035, base.z)
        node.addChildNode(pole)
        node.addChildNode(holder)
        node.addChildNode(hole)
        node.addChildNode(liner)
        node.addChildNode(flagMarker(at: base))
        return node
    }

    /// White cloth with a black edge, for the real flag.
    nonisolated(unsafe) static let outlinedCloth: UIImage = {
        let size = CGSize(width: 96, height: 64)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.black.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size)).fill()
            UIColor(white: 0.97, alpha: 1).setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size).insetBy(dx: 5, dy: 5)).fill()
        }
    }()

    /// The big flag marker seen from far away (owner's P4, as on the website): a white flag with the hole number on a
    /// white pole, the same size on screen wherever the camera is. `scaleFlag` swaps it for the real flagstick once
    /// that is big enough to see.
    private func flagMarker(at base: SCNVector3) -> SCNNode {
        let size = CGSize(width: 120, height: 176)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            // A black outline round the pole and the cloth (owner, list 4), so it reads against grass and sky.
            let poleR = CGRect(x: 6, y: 6, width: 12, height: 164), cloth = CGRect(x: 18, y: 6, width: 94, height: 62)
            let shape = UIBezierPath(roundedRect: poleR, cornerRadius: 6)
            shape.append(UIBezierPath(rect: cloth))
            c.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: UIColor.black.withAlphaComponent(0.5).cgColor)
            UIColor.black.setStroke()
            shape.lineWidth = 7
            shape.stroke()
            c.setShadow(offset: .zero, blur: 0)
            UIColor.white.setFill()
            shape.fill()
            let text = "\(hole.number)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 46, weight: .black),
                                                        .foregroundColor: UIColor(red: 0.04, green: 0.10, blue: 0.06, alpha: 1)]
            let t = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: cloth.midX - t.width / 2, y: cloth.midY - t.height / 2), withAttributes: attrs)
        }
        let plane = SCNPlane(width: 1, height: size.height / size.width)
        let m = SCNMaterial()
        m.diffuse.contents = image
        m.lightingModel = .constant
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        plane.firstMaterial = m
        let node = SCNNode(geometry: plane)
        node.name = "flagMarker"
        node.renderingOrder = 50
        node.castsShadow = false
        // Pole foot on the cup: the plane's bottom-left corner sits on the pin.
        node.pivot = SCNMatrix4MakeTranslation(-0.4, -Float(plane.height) / 2 + 0.05, 0)
        node.position = base
        // Faces the camera on every axis, so it still reads as a flag from straight above.
        node.constraints = [SCNBillboardConstraint()]
        return node
    }

    /// A round-number yardage from the green, near the right-hand end of its arc, so the labels fan out instead of
    /// stacking up when you look down the hole from the tee.
    private func arcLabel(meters: Double) -> SCNNode {
        let t = frame.meters(teeSpot), g = frame.meters(hole.green)
        let len = max(1, hypot(t.x - g.x, t.y - g.y))
        let back = SIMD2((t.x - g.x) / len, (t.y - g.y) / len)
        let right = SIMD2(-back.y, back.x)          // right-hand side, facing the green from the tee
        let delta = 0.75 * min(0.5, 32 / meters)    // the painted arc runs about 32 m each side of the line
        let p = SIMD2(g.x, g.y) + meters * (cos(delta) * back + sin(delta) * right)
        // Small and subtle (owner, 2026-12-13); hidden from far above (scaleLabels).
        let node = billboard(text: "\(Int((meters / 0.9144).rounded()))", sub: nil, width: 1.6, angle: 0.03)
        node.opacity = 0.7
        node.setValue(true, forKey: "mggArc")
        node.position = SCNVector3(Float(p.x), Float(ground(x: p.x, y: p.y) + 2), Float(-p.y))
        return node
    }

    /// A yardage label that turns to face the camera and is drawn over trees. `angle` is how wide it should look
    /// (radians of the view) once it is far enough away to be scaled up; `width` is its real size up close.
    private func billboard(text: String, sub: String?, width: CGFloat, angle: Float) -> SCNNode {
        let font = UIFont.systemFont(ofSize: 64, weight: .heavy)
        let subFont = UIFont.systemFont(ofSize: 30, weight: .semibold)
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let w = max(textSize.width, sub.map { ($0 as NSString).size(withAttributes: [.font: subFont]).width } ?? 0) + 48
        let h: CGFloat = sub == nil ? 96 : 136
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { _ in
            let box = UIBezierPath(roundedRect: CGRect(x: 2, y: 2, width: w - 4, height: h - 4), cornerRadius: 22)
            UIColor(red: 0.03, green: 0.10, blue: 0.06, alpha: 0.85).setFill()
            box.fill()
            UIColor(red: 0.98, green: 0.75, blue: 0.14, alpha: 1).setStroke()
            box.lineWidth = 4
            box.stroke()
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            (text as NSString).draw(in: CGRect(x: 0, y: 10, width: w, height: 80),
                                    withAttributes: [.font: font, .foregroundColor: UIColor.white, .paragraphStyle: para])
            if let sub {
                (sub as NSString).draw(in: CGRect(x: 0, y: 86, width: w, height: 40),
                                       withAttributes: [.font: subFont, .foregroundColor: UIColor(white: 0.85, alpha: 1),
                                                        .paragraphStyle: para])
            }
        }
        let plane = SCNPlane(width: width, height: width * h / w)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        plane.firstMaterial = m
        let node = SCNNode(geometry: plane)
        node.renderingOrder = 100
        node.constraints = [SCNBillboardConstraint()]
        node.setValue(angle, forKey: "mggAngle")
        node.setValue(Float(width), forKey: "mggWidth")
        return node
    }

    /// Website tee colours: blue (champ), white with a dark ring (mens), red (womens).
    static func teeColor(_ kind: TeeKind) -> (fill: UIColor, ring: UIColor) {
        switch kind {
        case .champ: (UIColor(red: 0.231, green: 0.510, blue: 0.965, alpha: 1), .white)                        // #3b82f6
        case .mens: (UIColor(red: 0.973, green: 0.973, blue: 0.965, alpha: 1), UIColor(red: 0.2, green: 0.255, blue: 0.333, alpha: 1)) // #f8f8f6 / #334155
        case .womens: (UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1), .white)                       // #ef4444
        }
    }

    /// How far a tee box's mown top stands above the measured ground (the LiDAR already has the real pad's height;
    /// this only gives it a clean cut edge instead of a painted, blurred one).
    static let teeLift = 0.08

    /// The tee boxes (traced from the satellite photos, ios/tools/tee_boxes.json) as thin raised pads: a top that
    /// follows the ground 8 cm up, mown in stripes along the box, and a short darker face round the edge, so each
    /// box reads as a flat, sharp-edged pad from any height. A few hundred triangles a hole.
    private func teePadsNode(_ tees: [Course3D.Feature]) -> (node: SCNNode, tris: Int) {
        let node = SCNNode()
        node.name = "teepads"
        var tris = 0
        let lift = Self.teeLift
        func normal(_ x: Double, _ y: Double) -> SIMD3<Float> {
            let e = 0.6
            let dx = ground(x: x + e, y: y) - ground(x: x - e, y: y), dy = ground(x: x, y: y + e) - ground(x: x, y: y - e)
            return simd_normalize(SIMD3(Float(-dx / (2 * e)), 1, Float(dy / (2 * e))))
        }
        func source<T>(_ arr: [T], _ semantic: SCNGeometrySource.Semantic, _ comps: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: arr.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: arr.count,
                              usesFloatComponents: true, componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0,
                              dataStride: MemoryLayout<T>.stride)
        }
        let top = SCNMaterial()
        top.lightingModel = .lambert
        top.diffuse.contents = Self.teeStripes
        top.diffuse.wrapS = .repeat
        top.diffuse.wrapT = .repeat
        top.diffuse.mipFilter = .linear
        GroundDetail.apply(to: top, width: 5, height: 5)
        let face = SCNMaterial()
        face.lightingModel = .lambert
        face.diffuse.contents = UIColor(red: 0.30, green: 0.50, blue: 0.22, alpha: 1)
        for f in tees {
            for ring in f.rings {
                var pts = ring.map { c -> SIMD2<Double> in let m = frame.meters(c); return SIMD2(m.x, m.y) }
                if pts.count > 2, simd_distance(pts[0], pts[pts.count - 1]) < 0.01 { pts.removeLast() }
                guard pts.count >= 3 else { continue }
                // Long straight sides get points every 0.75 m so the top follows the ground along them.
                var edge: [SIMD2<Double>] = []
                for i in pts.indices {
                    let a = pts[i], b = pts[(i + 1) % pts.count]
                    let n = max(1, Int((simd_distance(a, b) / 0.75).rounded(.up)))
                    for k in 0..<n { edge.append(a + (b - a) * Double(k) / Double(n)) }
                }
                let c = edge.reduce(SIMD2<Double>(), +) / Double(edge.count)
                // The box's long axis, for the mowing stripes.
                var sxx = 0.0, syy = 0.0, sxy = 0.0
                for p in edge { let d = p - c; sxx += d.x * d.x; syy += d.y * d.y; sxy += d.x * d.y }
                let ang = 0.5 * atan2(2 * sxy, sxx - syy)
                let ax = SIMD2(cos(ang), sin(ang))
                // Top: the outline and copies of it shrunk toward the middle (every box is convex), joined in strips.
                let levels = 8, n = edge.count
                var verts = [SIMD3<Float>](), norms = [SIMD3<Float>](), uvs = [SIMD2<Float>]()
                for l in 0...levels {
                    let k = 1 - Double(l) / Double(levels)
                    for p0 in (l == levels ? [c] : edge) {
                        let p = c + (p0 - c) * k
                        verts.append(SIMD3(Float(p.x), Float(ground(x: p.x, y: p.y) + lift), Float(-p.y)))
                        norms.append(normal(p.x, p.y))
                        // Stripes 2.5 m wide across the box's length.
                        uvs.append(SIMD2(Float(simd_dot(p - c, ax) / 5), Float(simd_dot(p - c, SIMD2(-ax.y, ax.x)) / 5)))
                    }
                }
                var idx = [UInt32]()
                for l in 0..<levels {
                    let o = UInt32(l * n), q = UInt32((l + 1) * n)
                    for i in 0..<n {
                        let j = (i + 1) % n
                        if l == levels - 1 {
                            idx += [o + UInt32(i), o + UInt32(j), q]
                        } else {
                            idx += [o + UInt32(i), o + UInt32(j), q + UInt32(j), o + UInt32(i), q + UInt32(j), q + UInt32(i)]
                        }
                    }
                }
                // Winding: counter-clockwise seen from above when the outline runs counter-clockwise in (east, north).
                var area = 0.0
                for i in 0..<n { let a = edge[i], b = edge[(i + 1) % n]; area += a.x * b.y - b.x * a.y }
                if area < 0 { for t in stride(from: 0, to: idx.count, by: 3) { idx.swapAt(t + 1, t + 2) } }
                // Edge face: from the top's rim down and 20 cm out to just under the ground.
                let base = UInt32(verts.count)
                var fidx = [UInt32]()
                for i in 0..<n {
                    let a = edge[(i + n - 1) % n], b = edge[(i + 1) % n], p = edge[i]
                    var out = SIMD2(b.y - a.y, -(b.x - a.x))
                    out = simd_normalize(out) * (area < 0 ? -1 : 1)
                    let lo = p + out * 0.2
                    verts.append(SIMD3(Float(p.x), Float(ground(x: p.x, y: p.y) + lift), Float(-p.y)))
                    verts.append(SIMD3(Float(lo.x), Float(ground(x: lo.x, y: lo.y) - 0.03), Float(-lo.y)))
                    let fn = simd_normalize(SIMD3(Float(out.x), 1.2, Float(-out.y)))
                    norms += [fn, fn]
                    uvs += [SIMD2(0, 0), SIMD2(0, 1)]
                    let j = UInt32((i + 1) % n), ii = UInt32(i)
                    let t0 = base + 2 * ii, b0 = t0 + 1, t1 = base + 2 * j, b1 = t1 + 1
                    fidx += area < 0 ? [t0, t1, b1, t0, b1, b0] : [t0, b0, b1, t0, b1, t1]
                }
                let geo = SCNGeometry(sources: [source(verts, .vertex, 3), source(norms, .normal, 3), source(uvs, .texcoord, 2)],
                                      elements: [SCNGeometryElement(data: idx.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                                                    primitiveCount: idx.count / 3, bytesPerIndex: 4),
                                                 SCNGeometryElement(data: fidx.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                                                    primitiveCount: fidx.count / 3, bytesPerIndex: 4)])
                geo.materials = [top, face]
                let pad = SCNNode(geometry: geo)
                pad.castsShadow = false
                node.addChildNode(pad)
                tris += (idx.count + fidx.count) / 3
            }
        }
        return (node, tris)
    }

    /// Tee-box turf: two greens in 2.5 m mowing stripes (one tile is 5 m), in the painted tee colour.
    static let teeStripes: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 8), format: format).image { r in
            UIColor(red: 0.53, green: 0.83, blue: 0.38, alpha: 1).setFill()
            r.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
            UIColor(red: 0.47, green: 0.77, blue: 0.34, alpha: 1).setFill()
            r.fill(CGRect(x: 32, y: 0, width: 32, height: 8))
        }
    }()

    /// Every tee box as a pair of balls in its colour (blue champ, white mens, red womens), 10 ft apart (1.52 m each
    /// side of the tee's GPS point) across the line to the hole, like real tee markers. True size up close; they grow
    /// a little with distance (FrameStats.scaleTees) so they stay visible from above, capped so pairs never touch.
    private func teeBalls() -> SCNNode {
        let node = SCNNode()
        node.name = "teeballs"
        let kinds = TeeKind.allCases.filter { hole.tees[$0.rawValue] != nil }
        var closest = 10.0
        for i in kinds.indices { for j in kinds.indices where j > i {
            closest = min(closest, Geo.yards(hole.tee(kinds[i]).coordinate, hole.tee(kinds[j]).coordinate) * 0.9144)
        } }
        // Tiny, like real tee markers: never more than 0.5 m across, so a pair always reads as two balls.
        node.setValue(Float(min(0.5, closest / 3)), forKey: "mggCap")
        let g = frame.meters(hole.green)
        // Where a GPS tee point sits too near its box's edge, the pair is drawn at the nearby spot the tee-box tracing
        // gives ("teemark", ios/tools/draw_tee_boxes.py); yardages still come from the GPS point.
        let moved = Dictionary(course.features.filter { $0.kind == "teemark" && $0.hole == hole.number }
            .compactMap { f in f.tee.flatMap { t in f.point.map { (t, $0) } } }, uniquingKeysWith: { a, _ in a })
        for kind in kinds {
            let spot = moved[kind.rawValue] ?? hole.tee(kind).coordinate
            let t = frame.meters(spot)
            let len = max(1, hypot(g.x - t.x, g.y - t.y))
            let side = SIMD2(-(g.y - t.y) / len, (g.x - t.x) / len) * 1.52
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = Self.teeColor(kind).fill
            for s in [-1.0, 1.0] {
                let c = frame.coordinate(x: t.x + side.x * s, y: t.y + side.y * s)
                let ball = SCNNode(geometry: SCNSphere(radius: 0.15))
                ball.geometry?.firstMaterial = m
                ball.position = point(c, lift: 0.15 + Self.teeLift)   // standing on the raised tee pad
                ball.setValue(ball.position.y - 0.15, forKey: "mggY")
                node.addChildNode(ball)
            }
        }
        return node
    }

    /// The fly-down-the-hole path in this scene's local meters.
    func flyover() -> Flyover {
        let t = frame.meters(teeSpot), g = frame.meters(hole.green)
        let frame = frame, terrain = terrain
        return Flyover(tee: SIMD2(t.x, t.y), green: SIMD2(g.x, g.y)) { p in
            terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0
        }
    }

    /// Converts a local (east, north, up) point to scene coordinates (x east, y up, z south).
    static func scenePoint(_ p: SIMD3<Double>) -> SCNVector3 { SCNVector3(Float(p.x), Float(p.z), Float(-p.y)) }

    private func cameraNode() -> SCNNode {
        // The flyover's first pose: behind and above the tee, looking down the hole (like a TV flyover start).
        let pose = flyover().pose(at: 0)
        let cam = SCNCamera()
        cam.zFar = 6000
        cam.zNear = 0.5
        cam.fieldOfView = 55
        let node = SCNNode()
        node.name = "camera"
        node.camera = cam
        node.position = Self.scenePoint(pose.position)
        node.look(at: Self.scenePoint(pose.target))
        return node
    }

    private func addLights(_ scene: SCNScene) {
        // The real sun at the course right now (owner, 2026-12-13): its direction sets where the shadows fall. Low
        // sun is a little warmer. At night or near sunrise and sunset, a mid-morning sun from the south-east.
        let s = SunPosition.light(lat: hole.green.lat, lng: hole.green.lng, date: .now)
        let az = s.azimuth * .pi / 180, el = s.elevation * .pi / 180
        let toSun = SIMD3<Float>(Float(sin(az) * cos(el)), Float(sin(el)), Float(-cos(az) * cos(el)))   // x east, z south
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1000
        let warm = Float(max(0, min(1, (35 - s.elevation) / 20)))
        sun.light?.color = UIColor(red: 1, green: CGFloat(0.97 - 0.06 * warm), blue: CGFloat(0.9 - 0.14 * warm), alpha: 1)
        sun.simdPosition = toSun * 100
        sun.simdLook(at: .zero)
        if Self.realShadows {
            // Soft real shadows from trees and buildings: three 1024 px cascades (about 12 MB), sharp near the camera.
            sun.light?.castsShadow = true
            sun.light?.shadowMode = .forward
            sun.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
            sun.light?.shadowCascadeCount = 3
            sun.light?.shadowCascadeSplittingFactor = 0.25
            sun.light?.maximumShadowDistance = 800
            sun.light?.automaticallyAdjustsShadowProjection = true
            sun.light?.shadowSampleCount = 4
            sun.light?.shadowRadius = 2.5
            sun.light?.shadowColor = UIColor(white: 0, alpha: 0.42)
        }
        scene.rootNode.addChildNode(sun)
        let sky = SCNNode()
        sky.light = SCNLight()
        sky.light?.type = .ambient
        sky.light?.intensity = 520
        sky.light?.color = UIColor(red: 0.88, green: 0.93, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(sky)
    }

    // MARK: Helpers

    private func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = color
        return m
    }
}
