import SwiftUI
import SceneKit
import MGGKit

/// Full-screen 3D hole, the iPhone version of the website's 3D view: opens with a fly-over, then a slider up the
/// left edge flies along the hole (tee at the bottom, flag at the top), FLY replays it, and the button pad turns,
/// tilts, raises and moves the camera. ANGLE cycles STD / LOW / GROUND / TOP, RESET goes back to the whole hole.
/// Your position, your shots and a press-and-hold rangefinder are drawn in the scene.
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
    /// Press-and-hold rangefinder result shown over the scene.
    var rangefinder: Rangefinder?

    struct Rangefinder: Equatable {
        var point: CGPoint
        var fromYou: Int
        var toPin: Int
        var fromTee: Bool
    }

    weak var view: SCNView?
    private var builder: HoleSceneBuilder?
    private var path: Flyover?
    private var flyTask: Task<Void, Never>?
    private var moveTask: Task<Void, Never>?
    let stats = FrameStats()

    private var camera: SCNNode? { scene?.rootNode.childNode(withName: "camera", recursively: false) }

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
        if reduceMotion { place(at: 1) } else { fly() }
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
            self?.flying = false
        }
    }

    /// TEE: back to the start of the fly-along (behind the tee, looking down the hole).
    func teeView() { flyTask?.cancel(); flying = false; place(at: 0) }

    /// RESET / ANGLE: the whole hole, tee to green, at the chosen angle (GROUND = the fly-over start).
    func holeView() {
        flyTask?.cancel(); flying = false
        guard angle != .ground else { place(at: 0); return }
        guard let cam = camera, let path else { return }
        let mid = (path.tee + path.green) / 2
        let dir = (path.green - path.tee) / path.length
        let pitch = angle.pitch * .pi / 180
        let distance = max(180, path.length * 1.05)
        let midHeight = builder.map { b in b.groundHeight(b.coordinateFromLocal(x: mid.x, y: mid.y)) } ?? 0
        let back = SIMD2(-dir.x, -dir.y) * distance * sin(pitch)
        let eye = SIMD3(mid.x + back.x, mid.y + back.y, midHeight + distance * cos(pitch))
        cam.removeAllActions()
        cam.position = HoleSceneBuilder.scenePoint(eye)
        // Looking straight down needs "up" pointed along the hole so the green stays at the top.
        let target = HoleSceneBuilder.scenePoint(SIMD3(mid.x + dir.x * 0.01, mid.y + dir.y * 0.01, midHeight))
        cam.look(at: target, up: SCNVector3(Float(dir.x), 0, Float(-dir.y)), localFront: SCNVector3(0, 0, -1))
        progress = 0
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
    private func line(from a: Coordinate, to c: Coordinate, builder b: HoleSceneBuilder, color: UIColor) -> SCNNode {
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
                seg.simdPosition = SIMD3((p.x + prev.x) / 2, (p.y + prev.y) / 2, (p.z + prev.z) / 2)
                seg.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: v / len)
                node.addChildNode(seg)
            }
            prev = p
        }
        return node
    }

    /// Press-and-hold on the 3D ground: distance from you (or the tee when you're not on this hole) and on to the pin.
    func measure(at point: CGPoint, me: Coordinate?, hole: Hole, tee: TeeKind) {
        guard let view, let b = builder else { return }
        let hits = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        guard let hit = hits.first(where: { $0.node.name?.hasPrefix("ground") == true }) ?? hits.first else { rangefinder = nil; return }
        let c = b.coordinate(scene: hit.worldCoordinates)
        let onHole = me.map { Course.isOnCourse($0) && Geo.yards($0, hole.green) < 700 } ?? false
        let from = onHole ? me! : hole.tee(tee).coordinate
        rangefinder = Rangefinder(point: point, fromYou: Int(Geo.yards(from, c).rounded()),
                                  toPin: Int(Geo.yards(c, hole.green).rounded()), fromTee: !onHole)
    }
}

private struct BuiltHole: @unchecked Sendable {
    let scene: SCNScene?
    let builder: HoleSceneBuilder?
}

extension HoleSceneBuilder {
    func coordinateFromLocal(x: Double, y: Double) -> Coordinate { coordinate(scene: SCNVector3(Float(x), 0, Float(-y))) }
}

/// The SceneKit view itself, edge to edge. One finger drags to look around, two fingers pinch and pan
/// (SceneKit's camera control); press and hold measures.
struct Hole3DSceneView: UIViewRepresentable {
    let controller: Hole3DController
    var onLongPress: (CGPoint) -> Void
    var onTap: () -> Void

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.backgroundColor = UIColor(red: 0.62, green: 0.79, blue: 0.92, alpha: 1)
        v.allowsCameraControl = true
        v.defaultCameraController.interactionMode = .orbitTurntable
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
        @MainActor @objc func tapped(_ g: UITapGestureRecognizer) { parent.onTap() }
    }
}

/// The website's 3D controls: fly-along slider with TEE and FLY on the left edge, and the button pad
/// (ANGLE, tilt, RESET, raise/lower, look up/down; turn and forward/back) along the bottom left.
/// `accessory` (the swing button) sits above the pad on the right, so slider + pad + swing button fit
/// across even the narrowest iPhone instead of pushing the whole Play screen wider than the phone.
struct Hole3DControls<Accessory: View>: View {
    let controller: Hole3DController
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(spacing: 8) {
                slider
                square { controller.fly() } content: {
                    Image(systemName: "play.fill").font(.system(size: 18, weight: .bold))
                    MGLabel(text: "Fly", color: MG.cream, size: 9)
                }
                .accessibilityLabel("Replay the fly-over")
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 10) {
                accessory()
                pad
            }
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

    private var pad: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                square { controller.cycleAngle() } content: {
                    MGLabel(text: "Angle", color: MG.mist, size: 8)
                    Text(controller.angle.label).font(.system(size: controller.angle.label.count > 4 ? 9 : 13, weight: .heavy))
                        .foregroundStyle(MG.goldSoft)
                }
                .accessibilityLabel("Camera angle \(controller.angle.label). Tap to change")
                held(Image(systemName: "arrowtriangle.up.fill"), label: "Move forward") { controller.hold(forward: $0 ? 40 : 0) }
                square { controller.holeView() } content: {
                    Image(systemName: "arrowtriangle.up.fill").font(.system(size: 10)).foregroundStyle(MG.red)
                    MGLabel(text: "Reset", color: MG.cream, size: 8)
                }
                .accessibilityLabel("Reset to the tee-to-green view")
                held(Image(systemName: "arrow.up.to.line"), label: "Raise the camera") { controller.hold(height: $0 ? 20 : 0) }
                held(Image(systemName: "eye").overlay(alignment: .top) { Image(systemName: "chevron.up").font(.system(size: 9)).offset(y: -9) },
                     label: "Tilt the view up") { controller.hold(tilt: $0 ? 30 : 0) }
            }
            HStack(spacing: 6) {
                held(Image(systemName: "arrowtriangle.left.fill"), label: "Turn left") { controller.hold(turn: $0 ? -45 : 0) }
                held(Image(systemName: "arrowtriangle.down.fill"), label: "Move back") { controller.hold(forward: $0 ? -40 : 0) }
                held(Image(systemName: "arrowtriangle.right.fill"), label: "Turn right") { controller.hold(turn: $0 ? 45 : 0) }
                held(Image(systemName: "arrow.down.to.line"), label: "Lower the camera") { controller.hold(height: $0 ? -20 : 0) }
                held(Image(systemName: "eye").overlay(alignment: .bottom) { Image(systemName: "chevron.down").font(.system(size: 9)).offset(y: 9) },
                     label: "Tilt the view down") { controller.hold(tilt: $0 ? -30 : 0) }
            }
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

    /// A button that keeps moving the camera while it's held down.
    private func held(_ icon: some View, label: String, _ change: @escaping (Bool) -> Void) -> some View {
        HeldButton(change: change) {
            icon.font(.system(size: 16, weight: .bold)).foregroundStyle(MG.cream)
                .frame(width: 50, height: 46)
                .mgPanel(radius: 12)
        }
        .accessibilityLabel(label)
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
