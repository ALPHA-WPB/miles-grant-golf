import SwiftUI
import SceneKit
import MGGKit

/// Full-screen 3D hole, the iPhone version of the website's 3D view: opens with a fly-over, then a slider up the
/// left edge flies along the hole (tee at the bottom, flag at the top), FLY replays it, and the button pad turns,
/// tilts, raises and moves the camera. ANGLE cycles STD / LOW / GROUND / TOP, RESET goes back to the whole hole.
/// Your position and your shots are drawn in the scene. Tap (or press and hold) the ground to measure: distance from
/// you (or the tee) to that spot and on to the pin, with a View button that stands you there looking at the flag.
/// The camera can never go below the ground or turn upside down.
/// Heights are true scale (1 m LiDAR ground), never exaggerated.
@MainActor
@Observable
final class Hole3DController {
    enum Angle: Int, CaseIterable {
        case std, low, ground, top
        var label: String { ["STD", "LOW", "GROUND", "TOP"][rawValue] }
        /// Degrees from straight down, like the website's map pitch.
        var pitch: Double { [48, 66, 82, 2][rawValue] }
    }

    private(set) var scene: SCNScene?
    private(set) var failed = false
    private(set) var loadedHole: Int?
    /// Fly-along position, 0 at the tee to 1 at the flag (the slider).
    var progress: Double = 0
    private(set) var flying = false
    var angle: Angle = Angle(rawValue: UserDefaults.standard.integer(forKey: "mgg3dAngle")) ?? .std {
        didSet { UserDefaults.standard.set(angle.rawValue, forKey: "mgg3dAngle") }
    }
    /// Tap rangefinder result shown over the scene.
    var rangefinder: Rangefinder? {
        didSet { if rangefinder == nil { clearMeasureMarks() } }
    }

    struct Rangefinder: Equatable {
        var spot: Coordinate
        var fromYou: Int
        var toPin: Int
        var fromTee: Bool
        var playsLike: Int?
    }

    weak var view: SCNView?
    private var builder: HoleSceneBuilder?
    private var path: Flyover?
    private var flyTask: Task<Void, Never>?
    private var moveTask: Task<Void, Never>?
    let stats = FrameStats()

    /// The camera being drawn. Once a finger touches the view, SceneKit's camera control may swap in its own copy of
    /// the camera, so move whatever the view is looking through (moving the original then does nothing on screen).
    private var camera: SCNNode? {
        if let v = view, v.scene === scene, let pov = v.pointOfView, pov.camera != nil { return pov }
        return scene?.rootNode.childNode(withName: "camera", recursively: false)
    }

    // MARK: Loading

    func load(hole: Hole, tee: TeeKind, wind: Wind?, reduceMotion: Bool) async {
        flyTask?.cancel()
        scene = nil            // drop the last hole first, so two holes are never held at once
        rangefinder = nil
        failed = false
        progress = 0
        let built = await Task.detached(priority: .userInitiated) { () -> BuiltHole in
            guard let course = CourseShapes.shared else { return BuiltHole(scene: nil, builder: nil) }
            let b = HoleSceneBuilder(course: course, terrain: CourseShapes.terrain, hole: hole, tee: tee)
            return BuiltHole(scene: b.build(), builder: b)
        }.value
        if Task.isCancelled { return }
        builder = built.builder
        path = built.builder?.flyover()
        scene = built.scene
        failed = built.scene == nil
        loadedHole = hole.number
        guard let scene = built.scene else { return }
        let overlays = SCNNode(); overlays.name = "overlays"
        scene.rootNode.addChildNode(overlays)
        setWind(wind)
        let ground: @Sendable (Float, Float) -> Float = { [b = UncheckedBuilder(built.builder)] x, z in
            guard let b = b.value else { return -1000 }
            return Float(b.groundHeight(b.coordinate(scene: SCNVector3(x, 0, z))))
        }
        // The camera may roam the hole plus 250 m all round, up to a little above the highest whole-hole view.
        var bounds: FrameStats.Bounds?
        if let path {
            let m = 250.0
            bounds = FrameStats.Bounds(minX: Float(min(path.tee.x, path.green.x) - m), maxX: Float(max(path.tee.x, path.green.x) + m),
                                       minZ: Float(-max(path.tee.y, path.green.y) - m), maxZ: Float(-min(path.tee.y, path.green.y) + m),
                                       maxAbove: Float(max(400, path.length * 1.3)))
        }
        stats.setGround(ground, bounds: bounds)
        if reduceMotion { holeView() } else { fly() }
    }

    func setWind(_ wind: Wind?) {
        guard let scene, let builder else { return }
        scene.rootNode.childNode(withName: "wind", recursively: false)?.removeFromParentNode()
        guard let wind, wind.mph >= 1 else { return }
        scene.rootNode.addChildNode(builder.windNode(wind))
    }

    // MARK: Camera

    /// Puts the camera on the fly-along path at `t` (the slider).
    func place(at t: Double) {
        guard let cam = camera, let path else { return }
        glideTask?.cancel(); gliding = false
        progress = min(1, max(0, t))
        let pose = path.pose(at: progress)
        cam.removeAllActions()
        cam.position = HoleSceneBuilder.scenePoint(pose.position)
        cam.look(at: HoleSceneBuilder.scenePoint(pose.target))
    }

    /// Slider drag: stops a fly-over in progress and follows the finger.
    func scrub(to t: Double) {
        flyTask?.cancel(); flying = false
        place(at: t)
    }

    /// FLY: replays the fly-over from the tee to the flag.
    func fly() {
        flyTask?.cancel()
        guard let path else { return }
        flying = true
        stats.reset()
        let duration = path.duration
        flyTask = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled {
                let t = Date().timeIntervalSince(start) / duration
                self?.place(at: min(1, t))
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled else { return }
            // A short beat on the flag, then a quick move back up to the whole hole, ready to tap and measure.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.holeView(duration: 1.1)
            self?.flying = false
        }
    }

    /// A touch during the fly-over skips straight to the whole-hole view (like the website).
    func skipFly() {
        guard flying else { return }
        holeView(duration: 0.6)
    }

    /// TEE: back to the start of the fly-along (behind the tee, looking down the hole).
    func teeView() { flyTask?.cancel(); flying = false; place(at: 0) }

    /// RESET / ANGLE / after the fly-over: the whole hole, tee to green, from above at the chosen angle
    /// (GROUND = the fly-over start when picked with ANGLE or RESET). `duration` > 0 glides there.
    func holeView(duration: Double = 0) {
        flyTask?.cancel(); flying = false
        let view = angle == .ground && duration > 0 ? Angle.std : angle
        guard view != .ground else { place(at: 0); return }
        guard let cam = camera, let path else { return }
        // Frame from the back-most of the three tee boxes to the green, so blue, white and red all show.
        var start = path.tee
        if let b = builder {
            for kind in TeeKind.allCases where b.hole.tees[kind.rawValue] != nil {
                let m = b.meters(b.hole.tee(kind).coordinate)
                let t = SIMD2(m.x, m.y)
                if simd_length(path.green - t) > simd_length(path.green - start) { start = t }
            }
        }
        let length = max(1, simd_length(path.green - start))
        let dir = (path.green - start) / length
        // Aim a little past halfway: the hole bar and yardage badge cover more of the top than the swing button covers below.
        let mid = start + dir * length * 0.52
        let pitch = view.pitch * .pi / 180
        // A little wider than tee-to-green: the floating panels cover the top and bottom of the screen.
        let distance = max(180, length * 1.22)
        let midHeight = builder.map { b in b.groundHeight(b.coordinateFromLocal(x: mid.x, y: mid.y)) } ?? 0
        let back = SIMD2(-dir.x, -dir.y) * distance * sin(pitch)
        let eye = SIMD3(mid.x + back.x, mid.y + back.y, midHeight + distance * cos(pitch))
        // Looking straight down needs "up" pointed along the hole so the green stays at the top.
        let target = HoleSceneBuilder.scenePoint(SIMD3(mid.x + dir.x * 0.01, mid.y + dir.y * 0.01, midHeight))
        move(cam, to: HoleSceneBuilder.scenePoint(eye), duration: duration) {
            $0.look(at: target, up: SCNVector3(Float(dir.x), 0, Float(-dir.y)), localFront: SCNVector3(0, 0, -1))
        }
        progress = 0
    }

    /// Sets (or glides) the camera to a new position and aim.
    private func move(_ cam: SCNNode, to position: SCNVector3, duration: Double, aim: (SCNNode) -> Void) {
        cam.removeAllActions()
        glideTask?.cancel(); gliding = false
        let probe = SCNNode()
        probe.position = position
        aim(probe)
        guard duration > 0 else { cam.position = position; cam.orientation = probe.orientation; return }
        // Stepped on the main actor like the fly-over (an SCNTransaction animation started from a tap on the
        // SCNView never redrew: the view only renders on change, so the camera froze mid fly-over).
        let p0 = cam.simdPosition, q0 = cam.simdOrientation
        let p1 = probe.simdPosition, q1 = probe.simdOrientation
        glideTask?.cancel()
        gliding = true
        glideTask = Task { [weak self, weak cam] in
            defer { if !Task.isCancelled { self?.gliding = false } }
            let start = Date()
            while !Task.isCancelled, let cam {
                let t = min(1, Date().timeIntervalSince(start) / duration)
                let e = Float(t * t * (3 - 2 * t))          // ease in and out
                cam.simdPosition = simd_mix(p0, p1, SIMD3(repeating: e))
                cam.simdOrientation = simd_slerp(q0, q1, e)
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
    private var glideTask: Task<Void, Never>?
    /// True while the camera glides to a new view (taps then wait, so a measure isn't taken from a moving camera).
    private(set) var gliding = false

    /// VIEW on the rangefinder: stand at the measured spot at eye level (2 m, like the website) looking at the flag.
    func lookFrom(_ spot: Coordinate, green: Coordinate) {
        flyTask?.cancel(); flying = false
        guard let cam = camera, let b = builder else { return }
        let eye = b.point(spot, lift: 2)
        let flag = b.point(green, lift: 1.3)
        move(cam, to: eye, duration: 1.6) { $0.look(at: flag, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1)) }
    }

    func cycleAngle() {
        angle = Angle(rawValue: (angle.rawValue + 1) % Angle.allCases.count) ?? .std
        holeView()
    }

    /// Held buttons: forward/back (m/s), turn (deg/s), height (m/s), tilt (deg/s). Zero everything to stop.
    func hold(forward: Double = 0, turn: Double = 0, height: Double = 0, tilt: Double = 0) {
        moveTask?.cancel()
        guard forward != 0 || turn != 0 || height != 0 || tilt != 0 else { return }
        flyTask?.cancel(); flying = false
        moveTask = Task { [weak self] in
            var last = Date()
            while !Task.isCancelled {
                let now = Date(), dt = now.timeIntervalSince(last)
                last = now
                self?.step(forward: forward * dt, turn: turn * dt, height: height * dt, tilt: tilt * dt)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func step(forward: Double, turn: Double, height: Double, tilt: Double) {
        guard let cam = camera else { return }
        var front = cam.simdWorldFront
        front.y = 0
        if simd_length(front) > 0.001 { front = simd_normalize(front) }
        cam.simdPosition += front * Float(forward) + SIMD3(0, Float(height), 0)
        // Never below the ground.
        if let b = builder {
            let c = b.coordinate(scene: cam.position)
            let floor = Float(b.groundHeight(c) + 2)
            if cam.simdPosition.y < floor { cam.simdPosition.y = floor }
        }
        if turn != 0 {
            cam.simdOrientation = simd_quatf(angle: Float(-turn * .pi / 180), axis: SIMD3(0, 1, 0)) * cam.simdOrientation
        }
        if tilt != 0 {
            let right = cam.simdWorldRight
            let q = simd_quatf(angle: Float(tilt * .pi / 180), axis: right) * cam.simdOrientation
            // Keep it between straight down and level with the horizon.
            let f = q.act(SIMD3<Float>(0, 0, -1))
            if f.y <= 0.02 && f.y >= -0.999 { cam.simdOrientation = q }
        }
    }

    // MARK: Overlays: you, your shots, the rangefinder point

    func update(me: Coordinate?, shots: [PhoneShot], shotFrom: Coordinate?) {
        guard let scene, let b = builder,
              let overlays = scene.rootNode.childNode(withName: "overlays", recursively: false) else { return }
        overlays.childNodes.forEach { $0.removeFromParentNode() }
        for s in shots { overlays.addChildNode(line(from: s.from, to: s.to, builder: b, color: UIColor(MG.player))) }
        if let from = shotFrom, let me { overlays.addChildNode(line(from: from, to: me, builder: b, color: UIColor(MG.gold))) }
        if let me, Course.isOnCourse(me) {
            let p = b.point(me, lift: 1.2)
            let dot = SCNNode(geometry: SCNSphere(radius: 1.6))
            let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = UIColor(MG.player)
            m.readsFromDepthBuffer = false
            dot.geometry?.firstMaterial = m
            dot.renderingOrder = 90
            dot.position = p
            let ring = SCNNode(geometry: SCNTorus(ringRadius: 2.1, pipeRadius: 0.35))
            let w = SCNMaterial(); w.lightingModel = .constant; w.diffuse.contents = UIColor.white; w.readsFromDepthBuffer = false
            ring.geometry?.firstMaterial = w
            ring.renderingOrder = 91
            ring.position = p
            ring.constraints = [SCNBillboardConstraint()]
            ring.eulerAngles.x = .pi / 2
            overlays.addChildNode(dot)
            overlays.addChildNode(ring)
        }
    }

    /// A shot line laid along the ground, a little above it so it never sinks into a slope.
    private func line(from a: Coordinate, to c: Coordinate, builder b: HoleSceneBuilder, color: UIColor,
                      thickness: Float? = nil) -> SCNNode {
        let node = SCNNode()
        let steps = max(1, Int(Geo.yards(a, c) / 8))
        var prev = b.point(a, lift: 0.6)
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = color; m.readsFromDepthBuffer = false
        for i in 1...steps {
            let f = Double(i) / Double(steps)
            let p = b.point(Coordinate(lat: a.lat + (c.lat - a.lat) * f, lng: a.lng + (c.lng - a.lng) * f), lift: 0.6)
            let v = SIMD3<Float>(p.x - prev.x, p.y - prev.y, p.z - prev.z)
            let len = simd_length(v)
            if len > 0.01 {
                let seg = SCNNode(geometry: SCNCylinder(radius: 0.45, height: CGFloat(len)))
                seg.geometry?.firstMaterial = m
                seg.renderingOrder = 80
                if let thickness { seg.setValue(thickness, forKey: "mggThick") }
                seg.simdPosition = SIMD3((p.x + prev.x) / 2, (p.y + prev.y) / 2, (p.z + prev.z) / 2)
                seg.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: v / len)
                node.addChildNode(seg)
            }
            prev = p
        }
        return node
    }

    /// Tap (or press and hold) on the 3D ground: distance from you (or the tee when you're not on this hole) to that
    /// spot and on to the pin, like the website's rangefinder. Returns false when the touch wasn't on the ground.
    @discardableResult
    func measure(at point: CGPoint, me: Coordinate?, hole: Hole, tee: TeeKind,
                 playsLike: (Coordinate, Coordinate) -> Int?) -> Bool {
        guard let view, let b = builder else { return false }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        guard let hit = hits.first(where: { $0.node.name?.hasPrefix("ground") == true }) else { return false }
        let c = b.coordinate(scene: hit.worldCoordinates)
        let onHole = me.map { Course.isOnCourse($0) && Geo.yards($0, hole.green) < 700 } ?? false
        let from = onHole ? me! : hole.tee(tee).coordinate
        let toPin = Int(Geo.yards(c, hole.green).rounded())
        let plays = playsLike(c, hole.green).flatMap { abs($0 - toPin) >= 2 ? $0 : nil }
        rangefinder = Rangefinder(spot: c, fromYou: Int(Geo.yards(from, c).rounded()), toPin: toPin,
                                  fromTee: !onHole, playsLike: plays)
        drawMeasure(from: from, spot: c, green: hole.green, builder: b)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return true
    }

    /// Gold dot on the spot, a solid line from you (or the tee) and a thinner one on to the pin.
    private func drawMeasure(from: Coordinate, spot: Coordinate, green: Coordinate, builder b: HoleSceneBuilder) {
        clearMeasureMarks()
        guard let scene else { return }
        let node = SCNNode(); node.name = "measure"
        node.addChildNode(line(from: from, to: spot, builder: b, color: UIColor(MG.gold), thickness: 1))
        node.addChildNode(line(from: spot, to: green, builder: b, color: UIColor(MG.gold).withAlphaComponent(0.7), thickness: 0.65))
        let dot = SCNNode(geometry: SCNSphere(radius: 1.4))
        dot.setValue(Float(1), forKey: "mggThick")
        dot.name = "dot"
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = UIColor(MG.gold); m.readsFromDepthBuffer = false
        dot.geometry?.firstMaterial = m
        dot.renderingOrder = 95
        dot.position = b.point(spot, lift: 1)
        node.addChildNode(dot)
        scene.rootNode.addChildNode(node)
    }

    private func clearMeasureMarks() {
        scene?.rootNode.childNode(withName: "measure", recursively: false)?.removeFromParentNode()
    }
}

/// Lets the render thread read the ground height of the loaded hole.
private struct UncheckedBuilder: @unchecked Sendable {
    let value: HoleSceneBuilder?
    init(_ value: HoleSceneBuilder?) { self.value = value }
}

private struct BuiltHole: @unchecked Sendable {
    let scene: SCNScene?
    let builder: HoleSceneBuilder?
}

extension HoleSceneBuilder {
    func coordinateFromLocal(x: Double, y: Double) -> Coordinate { coordinate(scene: SCNVector3(Float(x), 0, Float(-y))) }
}

/// The SceneKit view itself, edge to edge. One finger drags to look around, two fingers pinch and pan
/// (SceneKit's camera control, kept above the ground by FrameStats); a tap or press and hold measures.
struct Hole3DSceneView: UIViewRepresentable {
    let controller: Hole3DController
    var onLongPress: (CGPoint) -> Void
    var onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.backgroundColor = UIColor(red: 0.62, green: 0.79, blue: 0.92, alpha: 1)
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
        // Calmer touch (owner, 2026-12-12: "too sensitive"): no flinging after the finger lifts.
        v.defaultCameraController.inertiaEnabled = false
        // SceneKit's double tap snaps the camera back to where it started; two quick taps to measure would jump the view.
        for g in v.gestureRecognizers ?? [] where (g as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 { g.isEnabled = false }
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        v.delegate = controller.stats
        v.rendersContinuously = false
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.45
        v.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        v.addGestureRecognizer(tap)
        controller.view = v
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        context.coordinator.parent = self
        if v.scene !== controller.scene {
            v.scene = controller.scene
            v.pointOfView = controller.scene?.rootNode.childNode(withName: "camera", recursively: false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: Hole3DSceneView
        init(parent: Hole3DSceneView) { self.parent = parent }
        @MainActor @objc func pressed(_ g: UILongPressGestureRecognizer) {
            if g.state == .began { parent.onLongPress(g.location(in: g.view)) }
        }
        @MainActor @objc func tapped(_ g: UITapGestureRecognizer) { parent.onTap(g.location(in: g.view)) }
    }
}

/// The 3D controls, as the owner asked (2026-12-12): up the left edge ANGLE, then the fly-along slider (tee at the
/// bottom, flag at the top), then FLY. No button pad: drag to look around, pinch to zoom, tap the ground to measure.
/// `accessory` (the swing button) sits alone at the bottom right.
struct Hole3DControls<Accessory: View>: View {
    let controller: Hole3DController
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(spacing: 8) {
                square { controller.cycleAngle() } content: {
                    MGLabel(text: "Angle", color: MG.mist, size: 8)
                    Text(controller.angle.label).font(.system(size: controller.angle.label.count > 4 ? 9 : 13, weight: .heavy))
                        .foregroundStyle(MG.goldSoft)
                }
                .accessibilityLabel("Camera angle \(controller.angle.label). Tap to change")
                slider
                square { controller.fly() } content: {
                    Image(systemName: "play.fill").font(.system(size: 18, weight: .bold))
                    MGLabel(text: "Fly", color: MG.cream, size: 9)
                }
                .accessibilityLabel("Replay the fly-over")
            }
            Spacer(minLength: 0)
            accessory()
        }
    }

    private var slider: some View {
        GeometryReader { geo in
            let h = geo.size.height - 56
            ZStack(alignment: .top) {
                Image(systemName: "flag.fill").foregroundStyle(MG.red).font(.system(size: 14)).padding(.top, 8)
                Capsule().fill(MG.mist.opacity(0.35)).frame(width: 4, height: h - 20).padding(.top, 28)
                Circle().fill(MG.gold).frame(width: 30, height: 30)
                    .offset(y: 22 + (1 - controller.progress) * (h - 30))
                VStack { Spacer(); MGLabel(text: "Tee", color: MG.cream, size: 9).padding(.bottom, 8) }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let t = 1 - (g.location.y - 30) / max(1, h - 30)
                controller.scrub(to: t)
            })
        }
        .frame(width: 52, height: 180)
        .mgPanel(radius: 14)
        .accessibilityElement()
        .accessibilityLabel("Fly along the hole")
        .accessibilityValue("\(Int(controller.progress * 100)) percent")
        .accessibilityAdjustableAction { d in
            controller.scrub(to: controller.progress + (d == .increment ? 0.1 : -0.1))
        }
    }

    private func square<C: View>(_ action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            VStack(spacing: 2) { content() }
                .foregroundStyle(MG.cream)
                .frame(width: 50, height: 46)
                .mgPanel(radius: 12)
        }
        .buttonStyle(.plain)
    }

}

/// Calls `change(true)` while pressed and `change(false)` on release.
struct HeldButton<Label: View>: View {
    let change: (Bool) -> Void
    @ViewBuilder let label: () -> Label
    @State private var down = false

    var body: some View {
        label()
            .opacity(down ? 0.7 : 1)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; change(true) } }
                .onEnded { _ in down = false; change(false) })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { change(true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { change(false) } }
    }
}
