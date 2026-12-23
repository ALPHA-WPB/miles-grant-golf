import SwiftUI
import SceneKit
import MGGKit

/// When a hole's automatic fly-through plays (owner, change list 9): at most once every 7 days for each hole, for each
/// signed-in user or guest, kept on the phone; and never, once "Don't show again" is ticked (Me > Settings turns it
/// back on). The FLY button plays it any time.
enum FlyPolicy {
    static let week: TimeInterval = 7 * 24 * 3600
    static func user(_ u: User?) -> String { u?.id ?? "guest" }
    private static var d: UserDefaults { .standard }
    static func isOn(user: String) -> Bool { d.object(forKey: "autoFlyOn.\(user)") as? Bool ?? true }
    static func setOn(_ on: Bool, user: String) { d.set(on, forKey: "autoFlyOn.\(user)") }
    /// The automatic fly-through is due on this hole.
    static func due(hole: Int, user: String, now: Date = Date()) -> Bool {
        guard isOn(user: user) else { return false }
        let last = d.double(forKey: "autoFlyLast.\(user).\(hole)")
        return last == 0 || now.timeIntervalSince1970 - last >= week
    }
    static func markPlayed(hole: Int, user: String, now: Date = Date()) {
        d.set(now.timeIntervalSince1970, forKey: "autoFlyLast.\(user).\(hole)")
    }
}

/// Full-screen 3D hole, the iPhone version of the website's 3D view: opens with a fly-over down the fairway, then
/// glides up to the whole hole. Our own touch controls (not SceneKit's): from above, one finger slides the ground,
/// pinch zooms toward your fingers, two fingers twist to turn and drag up or down to tilt; at ground level one finger
/// looks around. Press and hold hides everything but the map. Tap the ground to measure; "View from here" stands you
/// on that spot looking at the flag, and turning the phone looks around from there.
/// The camera can never go below the ground or turn upside down. Heights are true scale (1 m LiDAR), never exaggerated.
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
    private(set) var flying = false { didSet { refreshLive() } }
    /// True while standing at a measured spot ("View from here").
    private(set) var viewing = false { didSet { refreshLive() } }
    /// Fingers on the scene right now.
    private var touching = 0 { didSet { refreshLive(); lastTouch = Date() } }
    /// When a finger last went down or came up on the scene (slope mode's 10 s auto-off counts from it).
    private(set) var lastTouch = Date.distantPast

    /// The view draws only when something changes; camera moves made from code need it drawing every frame while
    /// they run (fly-over, glides, View from here, touch), then it goes quiet again to save battery.
    private func refreshLive() {
        let live = flying || gliding || viewing || touching > 0
        idleTask?.cancel()
        if live { view?.rendersContinuously = true; return }
        // Keep drawing a moment longer so the last camera move reaches the screen.
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled else { return }
            self.view?.rendersContinuously = false
        }
    }
    private var idleTask: Task<Void, Never>?
    var angle: Angle = Angle(rawValue: UserDefaults.standard.integer(forKey: "mgg3dAngle")) ?? .std {
        didSet { UserDefaults.standard.set(angle.rawValue, forKey: "mgg3dAngle") }
    }
    /// Tap rangefinder result shown over the scene.
    var rangefinder: Rangefinder? {
        didSet { if rangefinder == nil { clearMeasureMarks(); if viewing { endView() } } }
    }
    /// Screen space the floating panels cover, measured from the screen's edges (top: the hole bar; bottom: the
    /// full-width cards), so the whole-hole view fits between them.
    /// Left and right: the button columns down each side (owner's P2: the hole fits between them).
    var cover = UIEdgeInsets(top: 70, left: 66, bottom: 150, right: 66)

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
    private var flight: HoleFlight?
    private var flyTask: Task<Void, Never>?
    let stats = FrameStats()

    private var camera: SCNNode? {
        if let v = view, v.scene === scene, let pov = v.pointOfView, pov.camera != nil { return pov }
        return scene?.rootNode.childNode(withName: "camera", recursively: false)
    }

    // MARK: Loading

    /// The automatic fly-through will play when this hole finishes loading (Play shows no buttons meanwhile).
    /// "Tap to stop flyby" while it loads clears it, and the hole opens on its whole-hole view.
    private(set) var autoFlyPending = false
    private var autoFlyPlannedFor: Int?
    /// Decides once per hole opened whether its automatic fly-through plays (FlyPolicy), and starts its weekly clock.
    func planAutoFly(hole: Int, user: String, reduceMotion: Bool) {
        guard autoFlyPlannedFor != hole else { return }
        autoFlyPlannedFor = hole
        autoFlyPending = !reduceMotion && FlyPolicy.due(hole: hole, user: user)
        if autoFlyPending { FlyPolicy.markPlayed(hole: hole, user: user) }
    }

    func load(hole: Hole, tee: TeeKind, wind: Wind?, reduceMotion: Bool) async {
        flyTask?.cancel()
        endView(goBack: false)
        scene = nil            // drop the last hole first, so two holes are never held at once
        rangefinder = nil
        failed = false
        let built = await Task.detached(priority: .userInitiated) { () -> BuiltHole in
            guard let course = CourseShapes.shared else { return BuiltHole(scene: nil, builder: nil, flight: nil) }
            let b = HoleSceneBuilder(course: course, terrain: CourseShapes.terrain, hole: hole, tee: tee)
            let t0 = Date()
            // Plan the flight while the satellite pictures download.
            async let pictures = b.aerialPhotos()
            let flight = b.flight()
            let photos = await pictures
            let t1 = Date()
            let built = BuiltHole(scene: b.build(aerial: photos), builder: b, flight: flight)
            #if DEBUG
            NSLog("MGGLOAD hole %d: photos %.1f s (%@), scene %.1f s", hole.number, t1.timeIntervalSince(t0),
                  photos.near == nil ? "none" : "ok", Date().timeIntervalSince(t1))
            #endif
            return built
        }.value
        if Task.isCancelled { return }
        builder = built.builder
        path = built.builder?.flyover()
        flight = built.flight
        scene = built.scene
        failed = built.scene == nil
        let doFly = autoFlyPending && !reduceMotion
        autoFlyPending = false
        autoFlyPlannedFor = nil
        loadedHole = hole.number
        guard let scene = built.scene else { return }
        let overlays = SCNNode(); overlays.name = "overlays"
        scene.rootNode.addChildNode(overlays)
        setWind(wind)
        let ground: @Sendable (Float, Float) -> Float = { [b = UncheckedBuilder(built.builder)] x, z in
            guard let b = b.value else { return -1000 }
            return Float(b.groundHeight(b.coordinate(scene: SCNVector3(x, 0, z))))
        }
        // The camera may roam the hole plus 250 m all round, and zoom out a little past the whole hole seen from
        // straight above (any further and the edge of the drawn ground shows).
        var bounds: FrameStats.Bounds?
        if let path {
            let m = 250.0
            let topHeight = fittedPose(pitch: 2).map { Double($0.position.y) - b0(built.builder, $0.position) } ?? path.length * 1.3
            bounds = FrameStats.Bounds(minX: Float(min(path.tee.x, path.green.x) - m), maxX: Float(max(path.tee.x, path.green.x) + m),
                                       minZ: Float(-max(path.tee.y, path.green.y) - m), maxZ: Float(-min(path.tee.y, path.green.y) + m),
                                       maxAbove: Float(max(300, topHeight * 1.8)))
        }
        stats.setGround(ground, bounds: bounds)
        if let start = flight?.pose(at: 0), let cam = camera { cam.simdPosition = start.position; cam.simdOrientation = start.orientation }
        #if DEBUG
        // Simulator checks only: `-MGGLookTees 70` looks straight down on the tees from 70 m, north up.
        let look = UserDefaults.standard.double(forKey: "MGGLookTees")
        if look > 0, let b = builder, let cam = camera {
            let tees = TeeKind.allCases.filter { b.hole.tees[$0.rawValue] != nil }.map { SIMD3<Float>(b.point(b.hole.tee($0).coordinate)) }
            if !tees.isEmpty {
                // `-MGGLookDX 12 -MGGLookDY -5` moves the spot looked at that many meters east and north of the tees' middle.
                let d = UserDefaults.standard
                let c = tees.reduce(SIMD3<Float>(), +) / Float(tees.count)
                    + SIMD3(Float(d.double(forKey: "MGGLookDX")), 0, -Float(d.double(forKey: "MGGLookDY")))
                cam.simdPosition = c + SIMD3(0, Float(look), 0)
                cam.simdLook(at: c, up: SIMD3(0, 0, -1), localFront: SIMD3(0, 0, -1))
                stats.pauseGuard(true)
                debugLook = (cam.simdPosition, cam.simdOrientation)
                return
            }
        }
        #endif
        if doFly { autoFlyAt = Date(); fly() } else { holeView() }
    }

    private func b0(_ b: HoleSceneBuilder?, _ p: SIMD3<Float>) -> Double {
        guard let b else { return 0 }
        return b.groundHeight(b.coordinate(scene: SCNVector3(p.x, 0, p.z)))
    }

    func setWind(_ wind: Wind?) {
        guard let scene, let builder else { return }
        scene.rootNode.childNode(withName: "wind", recursively: false)?.removeFromParentNode()
        TreeKit.setWind(scene, mph: wind?.mph ?? 0)   // the leaves sway with the live wind
        HoleSceneBuilder.setFlagWind(scene, wind: wind)
        guard let wind, wind.mph >= 1 else { return }
        scene.rootNode.addChildNode(builder.windNode(wind))
    }

    // MARK: Fly-over

    #if DEBUG
    /// `-MGGLookTees`: the camera is held here (other code re-fits the view as the screen settles).
    var debugLook: (SIMD3<Float>, simd_quatf)?
    #endif

    /// When the automatic fly-through on opening a hole started (Play shows "Tap to stop flyby" for its first second).
    private(set) var autoFlyAt: Date?
    /// This green's slope map, painted on during the fly-through's circle (owner, 2026-12-14). Set by Play.
    var greenSlope: SlopeMap?

    /// Fades the slope colours onto the green for the circle, and off again after (or when the flight stops).
    private func showFlightSlope(_ on: Bool) {
        guard let scene else { return }
        if let old = scene.rootNode.childNode(withName: "flySlope", recursively: false) {
            old.name = nil
            old.runAction(.sequence([.fadeOut(duration: 0.4), .removeFromParentNode()]))
        }
        guard on, let map = greenSlope, let b = builder, slopeCenter == nil,
              Geo.yards(map.center, b.hole.green) < 60 else { return }
        let node = SlopeMesh.node(map, builder: b)
        node.name = "flySlope"
        node.opacity = 0
        scene.rootNode.addChildNode(node)
        node.runAction(.fadeIn(duration: 0.6))
    }

    /// FLY: plays the fly-over from behind the tees to the flag, round the green, back to the tee in reverse, then a
    /// glide up to the whole hole. While it plays the button reads STOP (skipFly).
    func fly() {
        flyTask?.cancel()
        endView(goBack: false)
        guard let flight else { return }
        flying = true
        stats.reset()
        flyTask = Task { [weak self] in
            self?.stats.reset()
            // Each phase runs on its own clock that advances at most 1/20 s per step, so a slow first frame (the
            // ground pictures uploading) pauses the flight instead of skipping most of it.
            @MainActor func play(_ seconds: Double, _ pose: (Double) -> (position: SIMD3<Float>, orientation: simd_quatf)) async {
                var t = 0.0, last = Date()
                while !Task.isCancelled {
                    let now = Date()
                    t += min(0.05, now.timeIntervalSince(last)) / seconds
                    last = now
                    if let cam = self?.camera {
                        let p = pose(min(1, t))
                        cam.removeAllActions()
                        cam.simdPosition = p.position
                        cam.simdOrientation = p.orientation
                    }
                    if t >= 1 { return }
                    try? await Task.sleep(for: .milliseconds(8))
                }
            }
            await play(flight.duration) { flight.pose(at: $0) }
            guard !Task.isCancelled else { return }
            // Round the green so all of it shows, then the flight in reverse back to the tee (owner, list 4).
            // The slope colours show on the green while it circles (owner, 2026-12-14).
            if !flight.orbit.isEmpty {
                self?.showFlightSlope(true)
                await play(HoleFlight.orbitDuration) { flight.orbitPose(at: $0) }
                self?.showFlightSlope(false)
            }
            guard !Task.isCancelled else { return }
            await play(flight.duration * 0.75) { flight.pose(at: 1 - $0) }
            #if DEBUG
            NSLog("MGGFPS %@", self?.stats.summary() ?? "-")
            #endif
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.flying = false
            self?.holeView(duration: 1.6, overhead: true)
        }
    }

    /// A touch during the fly-over skips straight to the whole-hole view (like the website).
    func skipFly() {
        guard flying else { autoFlyPending = false; return }
        showFlightSlope(false)
        holeView(duration: 0.6, overhead: true)
    }

    /// The fly-over's first frame: behind the tees, at eye height, looking down the hole.
    private func teeView(duration: Double = 0) {
        guard let cam = camera, let p = flight?.pose(at: 0) else { return }
        move(cam, to: p.position, orientation: p.orientation, duration: duration)
    }

    // MARK: The whole hole

    /// ANGLE / after the fly-over: the whole hole, every tee box through the green, from above at the chosen angle,
    /// fitted to the screen between the hole bar and the swing button. GROUND = behind the tees at eye height.
    /// `overhead`: after a fly-through, straight down on the whole hole (owner's P2), whatever ANGLE was last.
    func holeView(duration: Double = 0, overhead: Bool = false) {
        flyTask?.cancel(); flying = false
        guard let cam = camera else { return }
        #if DEBUG
        if let l = debugLook { cam.simdPosition = l.0; cam.simdOrientation = l.1; return }
        #endif
        if overhead { angle = .top }
        let view = angle == .ground && duration > 0 ? Angle.std : angle
        if view == .ground { teeView(duration: duration); return }
        guard let pose = fittedPose(pitch: view.pitch) else { return }
        move(cam, to: pose.position, orientation: pose.orientation, duration: duration)
    }

    /// Reset view (change list 10): back to the hole's normal view at the current angle, whatever the fingers did.
    func resetView() {
        glideTask?.cancel(); gliding = false
        AppModel.shared.usageEvent("reset_view", hole: AppModel.shared.currentHole)
        endView(goBack: false)
        holeView(duration: 0.6)
    }

    func cycleAngle() {
        angle = Angle(rawValue: (angle.rawValue + 1) % Angle.allCases.count) ?? .std
        AppModel.shared.usageEvent("angle", hole: AppModel.shared.currentHole)
        endView(goBack: false)
        holeView(duration: 0.5)
    }

    /// Every hole's traced shapes (outline, tees, green), read once.
    private static let geometry = HoleGeometry.bundled()

    /// The whole-hole view (owner's P2): the hole runs bottom to top, the back tee at the bottom of the open screen and
    /// the back of the green at the top, and the hole's whole traced outline fits in the part of the screen the bar,
    /// the side buttons and the cards leave open, as close as it can.
    private func fittedPose(pitch: Double) -> (position: SIMD3<Float>, orientation: simd_quatf)? {
        guard let b = builder, let cam = camera?.camera else { return nil }
        typealias V3 = SIMD3<Double>
        let local = { (c: Coordinate) -> V3 in let m = b.meters(c); return V3(m.x, m.y, b.groundHeight(c)) }
        let g = local(b.hole.greenBack)
        let G = SIMD2(g.x, g.y)
        let tees = TeeKind.allCases.filter { b.hole.tees[$0.rawValue] != nil }.map { local(b.hole.tee($0).coordinate) }
        var start = SIMD2(tees.first?.x ?? 0, tees.first?.y ?? 0)
        for t in tees where simd_distance(SIMD2(t.x, t.y), G) > simd_distance(start, G) { start = SIMD2(t.x, t.y) }
        let len = max(1, simd_distance(G, start))
        let dir = (G - start) / len, side = SIMD2(dir.y, -dir.x)
        let at = { (p: SIMD2<Double>) -> V3 in V3(p.x, p.y, b.groundHeight(b.coordinateFromLocal(x: p.x, y: p.y))) }
        var pts = tees + [g, local(b.hole.green), at(start - dir * 4)]
        let shapes = Self.geometry[b.hole.number]
        if let outline = shapes?.outline?.points, outline.count >= 3 {
            pts += outline.map(local)
        } else {
            pts += [at(G + side * 18), at(G - side * 18)]
            for r in shapes?.fairway ?? [] { pts += r.points.map(local) }
        }
        let size = view?.bounds.size ?? .zero
        let W = Double(size.width > 10 ? size.width : 393), H = Double(size.height > 10 ? size.height : 852)
        // The panels are measured on the screen; the 3D view may not fill it (the tab bar sits below it).
        let screenH = Double(UIScreen.main.bounds.height)
        let frame = view.map { $0.convert($0.bounds, to: nil) } ?? CGRect(x: 0, y: 0, width: W, height: H)
        // Plus room for the flag marker (44 pt tall) standing on the pin at the top.
        let topCover = max(0, Double(cover.top) - Double(frame.minY)) + 46
        let bottomCover = max(0, Double(frame.maxY) - (screenH - Double(cover.bottom)))
        let yTop = 1 - 2 * topCover / H, yBottom = -1 + 2 * bottomCover / H
        let xMax = 1 - 2 * Double(max(cover.left, cover.right, 12)) / W
        let tanV = tan(Double(cam.fieldOfView) * .pi / 360), aspect = W / H
        let p = pitch * .pi / 180
        let f = V3(dir.x * sin(p), dir.y * sin(p), -cos(p))
        let r = V3(side.x, side.y, 0)
        let u = simd_cross(r, f)
        func fits(_ eye: V3) -> Bool {
            for q in pts {
                let v = q - eye, z = simd_dot(v, f)
                guard z > 1 else { return false }
                let x = simd_dot(v, r) / z / (tanV * aspect), y = simd_dot(v, u) / z / tanV
                if abs(x) > xMax || y > yTop || y < yBottom { return false }
            }
            return true
        }
        // Aim at the middle of the open part of the screen (between the hole bar and the dock), not the screen's
        // centre: with the dock up, the open part can sit wholly above the middle and nothing would ever fit.
        let yc = (yTop + yBottom) / 2
        let eyeFor = { (A: V3, d: Double) -> V3 in A - f * d - u * (yc * tanV * d) }
        var best: (d: Double, eye: V3)?
        for a in stride(from: 0.15, through: 0.85, by: 0.025) {
            let A = at(start + (G - start) * a)
            var lo = 30.0, hi = 5000.0
            guard fits(eyeFor(A, hi)) else { continue }
            for _ in 0..<26 { let mid = (lo + hi) / 2; if fits(eyeFor(A, mid)) { hi = mid } else { lo = mid } }
            if best == nil || hi < best!.d { best = (hi, eyeFor(A, hi)) }
        }
        guard let best else { return nil }
        #if DEBUG
        NSLog("MGGFIT hole %d pitch %.0f: %d pts, len %.0f m, dist %.0f m, W %.0f H %.0f, open %.0f..%.0f, y %.2f..%.2f x %.2f",
              b.hole.number, pitch, pts.count, len, best.d, W, H, topCover, H - bottomCover, yBottom, yTop, xMax)
        #endif
        let sc = { (v: V3) -> SIMD3<Float> in SIMD3(Float(v.x), Float(v.z), Float(-v.y)) }
        let basis = simd_float3x3(columns: (sc(r), sc(u), -sc(f)))
        return (sc(best.eye), simd_quatf(basis))
    }

    // MARK: Camera moves

    /// Sets (or glides) the camera to a new position and orientation.
    private func move(_ cam: SCNNode, to position: SIMD3<Float>, orientation: simd_quatf, duration: Double) {
        cam.removeAllActions()
        glideTask?.cancel(); gliding = false
        guard duration > 0 else { cam.simdPosition = position; cam.simdOrientation = orientation; return }
        // Stepped on the main actor (an SCNTransaction animation started from a tap on the on-demand SCNView froze).
        let p0 = cam.simdPosition, q0 = cam.simdOrientation
        gliding = true
        // The glide runs between two good views; the render thread's camera guard stays out of its way meanwhile,
        // or the two fight every frame and the picture jumps back and forth.
        stats.pauseGuard(true)
        glideTask = Task { [weak self, weak cam] in
            defer { self?.stats.pauseGuard(false); if !Task.isCancelled { self?.gliding = false } }
            let start = Date()
            while !Task.isCancelled, let cam {
                let t = min(1, Date().timeIntervalSince(start) / duration)
                let e = Float(t * t * (3 - 2 * t))
                cam.simdPosition = simd_mix(p0, position, SIMD3(repeating: e))
                cam.simdOrientation = simd_slerp(q0, orientation, e)
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }
    private var glideTask: Task<Void, Never>?
    /// True while the camera glides to a new view (taps then wait, so a measure isn't taken from a moving camera).
    private(set) var gliding = false { didSet { refreshLive() } }

    // MARK: View from here

    private var viewTask: Task<Void, Never>?
    /// The view's direction: looking at the flag; one-finger drags look around from there.
    private var viewBase = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    private var lastMove = Date()

    /// "View from here": stand at the measured spot 2 m up looking at the flag. Drag a finger to look around (the
    /// owner had the phone-turning look-around taken out: list 4 item 4). Goes back to the whole hole 5 s after the
    /// last touch.
    func lookFrom(_ spot: Coordinate, green: Coordinate) {
        flyTask?.cancel(); flying = false
        guard let cam = camera, let b = builder else { return }
        let eye = SIMD3<Float>(b.point(spot, lift: 2))
        let flag = SIMD3<Float>(b.point(green, lift: 1.3))
        let d = flag - eye
        let yaw = atan2(d.x, -d.z), dip = atan2(-d.y, max(1, simd_length(SIMD2(d.x, d.z))))
        viewBase = HoleFlight.orientation(yaw: yaw, dip: dip)
        move(cam, to: eye, orientation: viewBase, duration: 1.4)
        if !viewing { AppModel.shared.usageEvent("view_from_here", hole: AppModel.shared.currentHole) }
        viewing = true
        lastMove = Date().addingTimeInterval(1.4)
        viewTask?.cancel()
        viewTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.viewing else { return }
                if !self.gliding, self.touching == 0, Date().timeIntervalSince(max(self.lastMove, self.lastTouch)) > 5 { self.endView(); return }
            }
        }
    }

    /// Leaves "View from here" (Close view, a new measure, or 5 s without a touch): back to the whole hole.
    func endView(goBack: Bool = true) {
        viewTask?.cancel()
        guard viewing else { return }
        viewing = false
        if goBack { holeView(duration: 1.0) }
    }

    // MARK: Touch

    private var anchor: SIMD3<Float>?
    private var planeY: Float = 0

    /// Low over the grass (GROUND, View from here): one finger looks around instead of sliding the ground.
    private var lowCamera: Bool {
        guard let cam = camera, let b = builder else { return false }
        if viewing { return true }
        return cam.simdPosition.y - Float(b.groundHeight(b.coordinate(scene: cam.position))) < 14
    }

    /// Any touch: stops the fly-over (to the whole hole) or a glide in progress. False when the touch should do nothing more.
    private func touchStarted() -> Bool {
        if flying { skipFly(); return false }
        if gliding { glideTask?.cancel(); gliding = false }
        lastMove = Date()
        return true
    }

    /// Ground height under a screen point, from the LiDAR grid (owner's P1: a hit test against the whole scene, run
    /// at the start of every drag and pinch, stalled the phone each time). Three steps along the ray settle it.
    private func groundY(at pt: CGPoint) -> Float {
        guard let cam = camera, let b = builder else { return 0 }
        var y = Float(b.groundHeight(b.coordinate(scene: cam.position)))
        for _ in 0..<3 {
            guard let p = rayPoint(pt, planeY: y) else { break }
            y = Float(b.groundHeight(b.coordinate(scene: SCNVector3(p.x, p.y, p.z))))
        }
        return y
    }

    /// Where the ray through a screen point meets the level plane at `planeY`.
    private func planePoint(_ pt: CGPoint) -> SIMD3<Float>? { rayPoint(pt, planeY: planeY) }

    private func rayPoint(_ pt: CGPoint, planeY: Float) -> SIMD3<Float>? {
        // The ray from the camera itself, not SCNView.unprojectPoint: that waits for the renderer to finish its frame,
        // so every finger move blocked on the GPU and panning ran at the render's pace, unevenly (owner's P1).
        guard let v = view, let cam = camera, let c = cam.camera, v.bounds.width > 0, v.bounds.height > 0 else { return nil }
        let w = Float(v.bounds.width), h = Float(v.bounds.height)
        let tanHalf = tan(Float(c.fieldOfView) * .pi / 360)
        let (tx, ty) = c.projectionDirection == .horizontal ? (tanHalf, tanHalf * h / w) : (tanHalf * w / h, tanHalf)
        let local = SIMD3<Float>((2 * Float(pt.x) / w - 1) * tx, (1 - 2 * Float(pt.y) / h) * ty, -1)
        let a = cam.simdWorldPosition
        let d = cam.simdWorldOrientation.act(local)
        guard d.y < -1e-4 else { return nil }                   // at or above the horizon
        let t = (planeY - a.y) / d.y
        guard t > 0 else { return nil }
        let p = a + d * t
        guard let cam = camera, simd_distance(p, cam.simdPosition) < 4000 else { return nil }
        return p
    }

    #if DEBUG
    @ObservationIgnored private var panWorst = 0.0
    @ObservationIgnored private var panEvents = 0
    @ObservationIgnored private var panBegan = 0.0
    #endif

    func pan(_ g: UIPanGestureRecognizer) {
        #if DEBUG
        let h0 = Date()
        defer {
            let h = Date().timeIntervalSince(h0); panEvents += 1
            if g.state == .changed { panWorst = max(panWorst, h) }
            if g.state == .began { panBegan = h }
            if g.state == .ended || g.state == .cancelled {
                NSLog("MGGPAN %d events, began %.1f ms, worst move %.1f ms, end %.1f ms, %@", panEvents, panBegan * 1000,
                      panWorst * 1000, h * 1000, stats.summary())
            }
        }
        if g.state == .began { stats.reset(); panWorst = 0; panEvents = 0 }
        #endif
        guard let v = g.view, let cam = camera else { return }
        let loc = g.location(in: v)
        switch g.state {
        case .began:
            touching += 1
            guard touchStarted() else { g.state = .cancelled; return }
            planeY = groundY(at: loc)
            anchor = planePoint(loc)
        case .changed:
            lastMove = Date()
            if slopeOrbit != nil {
                let t = g.translation(in: v)
                g.setTranslation(.zero, in: v)
                orbitSlope(dyaw: Float(t.x) * 0.006, dpitch: Float(t.y) * 0.004)
            } else if lowCamera {
                let t = g.translation(in: v)
                g.setTranslation(.zero, in: v)
                look(dx: Float(t.x), dy: Float(t.y))
            } else if let a = anchor, let now = planePoint(loc) {
                var d = a - now
                d.y = 0
                cam.simdPosition += d
            }
        case .ended:
            // A natural glide after letting go, in the finger's direction, easing to a stop.
            if !lowCamera, slopeOrbit == nil, let now = planePoint(loc) {
                let vel = g.velocity(in: v)
                if let ahead = planePoint(CGPoint(x: loc.x + vel.x * 0.01, y: loc.y + vel.y * 0.01)) {
                    var w = (now - ahead) * 100   // meters a second
                    w.y = 0
                    coast(w)
                }
            }
            anchor = nil; touching = max(0, touching - 1)
        default: anchor = nil; touching = max(0, touching - 1)
        }
    }

    /// Keeps sliding the camera at `velocity` (m/s), slowing smoothly to a stop in about a second.
    private func coast(_ velocity: SIMD3<Float>) {
        var v = velocity
        let speed = simd_length(v)
        guard speed > 1.5, let cam = camera else { return }
        if speed > 400 { v *= 400 / speed }
        glideTask?.cancel()
        gliding = true
        glideTask = Task { [weak self, weak cam] in
            defer { if !Task.isCancelled { self?.gliding = false } }
            var last = Date()
            while !Task.isCancelled, let cam {
                try? await Task.sleep(for: .milliseconds(8))
                let now = Date(), dt = Float(now.timeIntervalSince(last)); last = now
                cam.simdPosition += v * dt
                v *= exp(-dt / 0.32)
                if simd_length(v) < 0.8 { break }
            }
        }
    }

    /// Ground level: turn and tilt on the spot.
    private func look(dx: Float, dy: Float) {
        guard let cam = camera else { return }
        let yaw = simd_quatf(angle: dx * 0.004, axis: SIMD3(0, 1, 0))
        var q = yaw * cam.simdOrientation
        let tilt = simd_quatf(angle: dy * 0.003, axis: SIMD3(1, 0, 0))
        let t = q * tilt
        let f = t.act(SIMD3<Float>(0, 0, -1))
        if f.y < 0.6 && f.y > -0.95 { q = t }
        cam.simdOrientation = q
        if viewing {
            viewBase = simd_quatf(angle: dx * 0.004, axis: SIMD3(0, 1, 0)) * viewBase * tilt
        }
    }

    func pinch(_ g: UIPinchGestureRecognizer) {
        guard let v = g.view, let cam = camera else { return }
        let loc = g.location(in: v)
        switch g.state {
        case .began:
            touching += 1
            guard touchStarted() else { g.state = .cancelled; return }
            planeY = groundY(at: loc)
        case .changed:
            lastMove = Date()
            let s = Float(max(0.5, min(2, g.scale)))
            g.scale = 1
            guard abs(s - 1) > 0.0005 else { return }
            if slopeOrbit != nil { orbitSlope(zoom: s); return }
            if viewing || lowCamera && angle == .ground {
                // At ground level a pinch walks forward or back.
                var f = cam.simdWorldFront; f.y = 0
                if simd_length(f) > 0.01 { cam.simdPosition += simd_normalize(f) * (s - 1) * 60 }
                return
            }
            guard let p = planePoint(loc) else { return }
            var next = p + (cam.simdPosition - p) / s
            // Not closer than 15 m to what you're zooming at; FrameStats keeps it over the hole and below the cap.
            if s > 1, simd_distance(next, p) < 15 { next = p + simd_normalize(cam.simdPosition - p) * 15 }
            cam.simdPosition = next
        default: touching = max(0, touching - 1)
        }
    }

    func rotate(_ g: UIRotationGestureRecognizer) {
        guard let v = g.view, let cam = camera else { return }
        switch g.state {
        case .began:
            touching += 1
            guard touchStarted() else { g.state = .cancelled; return }
            planeY = groundY(at: g.location(in: v))
        case .changed:
            lastMove = Date()
            let r = Float(g.rotation)
            g.rotation = 0
            if slopeOrbit != nil { orbitSlope(dyaw: -r); return }
            let q = simd_quatf(angle: r, axis: SIMD3(0, 1, 0))
            let pivot = lowCamera ? cam.simdPosition : (planePoint(g.location(in: v)) ?? cam.simdPosition)
            cam.simdPosition = pivot + q.act(cam.simdPosition - pivot)
            cam.simdOrientation = q * cam.simdOrientation
            if viewing { viewBase = q * viewBase }
        default: touching = max(0, touching - 1)
        }
    }

    /// Two fingers up or down: tilt between looking straight down and a low view toward the horizon.
    func tilt(_ g: UIPanGestureRecognizer) {
        guard let v = g.view, let cam = camera else { return }
        switch g.state {
        case .began:
            touching += 1
            guard touchStarted() else { g.state = .cancelled; return }
            planeY = groundY(at: CGPoint(x: v.bounds.midX, y: v.bounds.midY))
        case .changed:
            lastMove = Date()
            let t = g.translation(in: v)
            g.setTranslation(.zero, in: v)
            guard abs(t.y) > abs(t.x) * 0.8 else { return }
            if slopeOrbit != nil { orbitSlope(dpitch: Float(t.y) * 0.004); return }
            let a = Float(-t.y) * 0.005
            let right = cam.simdWorldRight
            let q = simd_quatf(angle: a, axis: right)
            let nq = q * cam.simdOrientation
            let f = nq.act(SIMD3<Float>(0, 0, -1))
            guard f.y < -0.12, f.y > -0.9995 else { return }
            let pivot = lowCamera ? cam.simdPosition : (planePoint(CGPoint(x: v.bounds.midX, y: v.bounds.midY)) ?? cam.simdPosition)
            cam.simdPosition = pivot + q.act(cam.simdPosition - pivot)
            cam.simdOrientation = nq
        default: touching = max(0, touching - 1)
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
            dot.setValue(true, forKey: "mggMe")
            ring.setValue(true, forKey: "mggMe")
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
        measure(spot: b.coordinate(scene: hit.worldCoordinates), me: me, hole: hole, tee: tee, playsLike: playsLike)
        OpeningSound.play("shot", volume: 0.55)   // sound, not a buzz (owner: haptics only on swing, cup and pin)
        return true
    }

    /// Measures to a spot on the ground (a tap, or the tour's demo). Returns where the spot is on screen.
    @discardableResult
    func measure(spot c: Coordinate, me: Coordinate?, hole: Hole, tee: TeeKind,
                 playsLike: (Coordinate, Coordinate) -> Int?) -> CGPoint? {
        guard let b = builder else { return nil }
        let onHole = me.map { Course.isOnCourse($0) && Geo.yards($0, hole.green) < 700 } ?? false
        let from = onHole ? me! : hole.tee(tee).coordinate
        let toPin = Int(Geo.yards(c, hole.green).rounded())
        let plays = playsLike(c, hole.green).flatMap { abs($0 - toPin) >= 2 ? $0 : nil }
        rangefinder = Rangefinder(spot: c, fromYou: Int(Geo.yards(from, c).rounded()), toPin: toPin,
                                  fromTee: !onHole, playsLike: plays)
        drawMeasure(from: from, spot: c, green: hole.green, builder: b)
        guard let view else { return nil }
        let p = view.projectPoint(b.point(c, lift: 1))
        return p.z > 0 && p.z < 1 ? CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) : nil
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

    // MARK: Green slope on the 3D green (owner's P8; all 18 holes from change list 12)

    /// The green that has its slope painted on right now (nil: none).
    private(set) var slopeCenter: Coordinate?
    /// Slope mode's camera (owner, 2026-12-14): drags orbit the green's middle, pinch zooms, and it always looks at the
    /// green, no closer than 12 m and no farther than where it started (about 100 ft out), so it can't wander off.
    private var slopeOrbit: (center: SIMD3<Float>, maxDist: Float)?
    private var focusTask: Task<Void, Never>?

    /// Paints the slope colours and downhill arrows onto the green itself, draped on the true-scale ground, and
    /// glides to a view of the green the first time. nil takes it off.
    func showSlope(_ map: SlopeMap?) {
        guard let scene else { return }
        if map?.center == slopeCenter, scene.rootNode.childNode(withName: "slope", recursively: false) != nil || map == nil { return }
        scene.rootNode.childNode(withName: "slope", recursively: false)?.removeFromParentNode()
        slopeCenter = map?.center
        focusTask?.cancel()
        // No guard while the camera glides in: the render thread pulled it back inside every frame while the glide
        // pushed it out again, so the screen flickered in and out (owner's videos, 2026-12-14).
        stats.setFocus(nil)
        guard let map, let b = builder else { slopeOrbit = nil; return }
        let g = SIMD3<Float>(b.point(map.center))
        let reach = Float(max(55, map.radius * 4.5))
        let maxDist = reach * 1.15
        slopeOrbit = (g, maxDist)
        // Built once per green, then faded in (never re-added while the camera settles).
        let node = SlopeMesh.node(map, builder: b)
        node.opacity = 0
        scene.rootNode.addChildNode(node)
        node.runAction(.fadeIn(duration: 0.5))
        // Held round the green once the camera is there (list 4): never off across the course.
        focusTask = Task { [weak self] in
            while let self, self.gliding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            guard let self, !Task.isCancelled, self.slopeOrbit != nil else { return }
            self.stats.setFocus(FrameStats.Focus(x: g.x, z: g.z, radius: maxDist + 2, ground: g.y, minAbove: 3, maxAbove: maxDist + 2))
        }
        #if DEBUG
        let xs = map.cells.map(\.x), ys = map.cells.map(\.y)
        NSLog("MGGSLOPE cells %d radius %.1f x %.1f..%.1f y %.1f..%.1f max %.1f%%", map.cells.count, map.radius,
              xs.min() ?? 0, xs.max() ?? 0, ys.min() ?? 0, ys.max() ?? 0, map.maxPercent)
        #endif
        viewGreen(map.center, radius: map.radius)
    }

    /// Looks at the green from the fairway side, high enough to see all of it.
    private func viewGreen(_ c: Coordinate, radius: Double) {
        if flying { showFlightSlope(false) }
        flyTask?.cancel(); flying = false
        guard let cam = camera, let b = builder else { return }
        let g = SIMD3<Float>(b.point(c))
        var back = SIMD3<Float>(b.point(hole0Tee ?? c)) - g
        back.y = 0
        back = simd_length(back) > 1 ? simd_normalize(back) : SIMD3(0, 0, 1)
        let dist = Float(max(55, radius * 4.5))
        let eye = g + back * dist * 0.55 + SIMD3(0, dist, 0)
        let d = g - eye
        let yaw = atan2(d.x, -d.z), dip = atan2(-d.y, max(1, simd_length(SIMD2(d.x, d.z))))
        move(cam, to: eye, orientation: HoleFlight.orientation(yaw: yaw, dip: dip), duration: 1.1)
    }

    /// Slope mode: turn round the green (`dyaw`), tip up or down (`dpitch`), zoom (`zoom` > 1 is closer). The camera
    /// always looks at the green's middle.
    private func orbitSlope(dyaw: Float = 0, dpitch: Float = 0, zoom: Float = 1) {
        guard let o = slopeOrbit, let cam = camera else { return }
        let off = cam.simdPosition - o.center
        var dist = max(0.001, simd_length(off))
        var yaw = atan2(off.x, off.z)
        var pitch = asin(max(-1, min(1, off.y / dist)))
        yaw -= dyaw
        pitch = min(max(pitch + dpitch, 0.22), 1.45)       // about 13 to 83 degrees above the green
        dist = min(max(dist / zoom, 12), o.maxDist)
        cam.simdPosition = o.center + SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
        cam.simdLook(at: o.center, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }
    private var hole0Tee: Coordinate? { builder?.teeSpot }
}

/// The slope drawn on the 3D green: a smooth vertex-coloured mesh on a half-metre lattice over the green and its fringe, and a
/// white chevron every 4 m pointing downhill. Draped 12 cm above the LiDAR ground: heights are never exaggerated.
enum SlopeMesh {
    @MainActor
    static func node(_ map: SlopeMap, builder b: HoleSceneBuilder) -> SCNNode {
        let node = SCNNode(); node.name = "slope"
        let mLat = 111_320.0, mLng = 111_320.0 * cos(map.center.lat * .pi / 180)
        func coord(_ x: Double, _ y: Double) -> Coordinate {
            Coordinate(lat: map.center.lat + y / mLat, lng: map.center.lng + x / mLng)
        }
        // Cells sit on a 1 m lattice. Each lattice corner gets a smoothed slope (Gaussian over the cells within 2 m),
        // and the mesh is drawn on a half-metre lattice that blends between them, so the colours flow instead of
        // showing 1 m squares (owner, list 4). The outer edge fades out rather than ending in a staircase.
        guard let x0 = map.cells.map(\.x).min(), let y0 = map.cells.map(\.y).min() else { return node }
        struct Key: Hashable { var i, j: Int }
        var cells: [Key: Double] = [:]
        for c in map.cells { cells[Key(i: Int((c.x - x0).rounded()), j: Int((c.y - y0).rounded()))] = c.percent }
        var cornerValue: [Key: (pct: Double, cover: Double)] = [:]
        func corner(_ k: Key) -> (pct: Double, cover: Double) {
            if let v = cornerValue[k] { return v }
            var s = 0.0, w = 0.0
            for di in -2...1 { for dj in -2...1 {
                guard let p = cells[Key(i: k.i + di, j: k.j + dj)] else { continue }
                let dx = Double(di) + 0.5, dy = Double(dj) + 0.5
                let kw = exp(-(dx * dx + dy * dy) / (2 * 1.1 * 1.1))
                s += p * kw; w += kw
            } }
            var cover = 0.0
            for di in -1...0 { for dj in -1...0 where cells[Key(i: k.i + di, j: k.j + dj)] != nil { cover += 0.25 } }
            let v = (pct: w > 0 ? s / w : 0, cover: cover)
            cornerValue[k] = v
            return v
        }
        // Drawn on a quarter-metre lattice (owner, 2026-12-14: no square blocks), blending the 1 m corners with a smooth
        // curve so no lattice lines show. The detail itself stays the LiDAR's: slope over 4 m, smoothed over about 1 m.
        let sub = 4
        let outline = Path { p in p.addLines(map.outline); p.closeSubpath() }
        var index: [Key: Int32] = [:]   // on the fine lattice
        var verts: [SCNVector3] = [], colors: [SIMD4<Float>] = [], tris: [Int32] = []
        func vertex(_ h: Key) -> Int32 {
            if let n = index[h] { return n }
            // Fine-lattice (h.i, h.j) lies between whole corners; blend their values.
            let i0 = Int((Double(h.i) / Double(sub)).rounded(.down)), j0 = Int((Double(h.j) / Double(sub)).rounded(.down))
            var fx = Double(h.i - sub * i0) / Double(sub), fy = Double(h.j - sub * j0) / Double(sub)
            fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
            let a = corner(Key(i: i0, j: j0)), b2 = corner(Key(i: i0 + 1, j: j0))
            let c2 = corner(Key(i: i0, j: j0 + 1)), d2 = corner(Key(i: i0 + 1, j: j0 + 1))
            func mix(_ p: Double, _ q: Double, _ r: Double, _ t: Double) -> Double {
                (p * (1 - fx) + q * fx) * (1 - fy) + (r * (1 - fx) + t * fx) * fy
            }
            let pct = mix(a.pct, b2.pct, c2.pct, d2.pct), cover = mix(a.cover, b2.cover, c2.cover, d2.cover)
            let x = x0 + Double(h.i) / Double(sub) - 0.5, y = y0 + Double(h.j) / Double(sub) - 0.5
            verts.append(b.point(coord(x, y), lift: 0.12))
            var col = rgba(pct)
            // Soft edge that follows the green's real outline (not the 1 m cells' staircase): full inside, fading
            // to nothing 2.5 m out into the fringe.
            let pt = CGPoint(x: x, y: y)
            let out = outline.contains(pt) ? 0 : SlopeMap.distance(pt, to: map.outline)
            var edge = min(1, max(0, 1 - out / 2.5)) * min(1, cover / 0.5)
            edge = edge * edge * (3 - 2 * edge)
            col.w = Float(edge)
            colors.append(col)
            let id = Int32(verts.count - 1)
            index[h] = id
            return id
        }
        for k in cells.keys {
            for si in 0..<sub { for sj in 0..<sub {
                let hi = sub * k.i + si, hj = sub * k.j + sj
                let a = vertex(Key(i: hi, j: hj)), c1 = vertex(Key(i: hi + 1, j: hj))
                let d = vertex(Key(i: hi + 1, j: hj + 1)), e = vertex(Key(i: hi, j: hj + 1))
                // Scene z is south, so these wind counter-clockwise seen from above.
                tris += [a, d, c1, a, e, d]
            } }
        }
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(data: colorData, semantic: .color, vectorCount: colors.count, usesFloatComponents: true,
                                            componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let heat = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), colorSource], elements: [SCNGeometryElement(indices: tris, primitiveType: .triangles)])
        let hm = overlayMaterial()
        hm.transparency = 0.62
        heat.firstMaterial = hm
        let heatNode = SCNNode(geometry: heat)
        heatNode.renderingOrder = 40
        node.addChildNode(heatNode)
        // Downhill chevrons, longer where it's steeper (same lengths as the card's arrows, in metres).
        var av: [SCNVector3] = [], at: [Int32] = []
        for c in map.arrows where c.percent >= 0.5 {
            let len = min(1.6, 0.8 + c.percent * 0.2)   // smaller, still every 4 m (owner, 2026-12-14)
            let dx = cos(c.down), dy = sin(c.down), px = -dy, py = dx
            let tip = (c.x + dx * len * 0.6, c.y + dy * len * 0.6)
            let back = (c.x - dx * len * 0.4, c.y - dy * len * 0.4)
            let notch = (c.x - dx * len * 0.15, c.y - dy * len * 0.15)
            let w = len * 0.22
            let n = Int32(av.count)
            for p in [tip, (back.0 + px * w, back.1 + py * w), notch, (back.0 - px * w, back.1 - py * w)] {
                av.append(b.point(coord(p.0, p.1), lift: 0.18))
            }
            at += [n, n + 1, n + 2, n, n + 2, n + 3]
        }
        if !av.isEmpty {
            let arrows = SCNGeometry(sources: [SCNGeometrySource(vertices: av)], elements: [SCNGeometryElement(indices: at, primitiveType: .triangles)])
            let m = overlayMaterial()
            m.diffuse.contents = UIColor.white
            arrows.firstMaterial = m
            let an = SCNNode(geometry: arrows)
            an.renderingOrder = 41
            node.addChildNode(an)
        }
        return node
    }

    @MainActor
    private static func overlayMaterial() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.blendMode = .alpha
        return m
    }

    private static func rgba(_ pct: Double) -> SIMD4<Float> {
        let c = SlopeMap.rgb(pct)
        return SIMD4(Float(c.r), Float(c.g), Float(c.b), 1)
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
    let flight: HoleFlight?
}

extension HoleSceneBuilder {
    func coordinateFromLocal(x: Double, y: Double) -> Coordinate { coordinate(scene: SCNVector3(Float(x), 0, Float(-y))) }
}

/// The SceneKit view itself, edge to edge, with our own touch controls (see Hole3DController). A tap measures;
/// press and hold hides every panel until the finger lifts.
struct Hole3DSceneView: UIViewRepresentable {
    let controller: Hole3DController
    var onHold: (Bool) -> Void
    var onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.backgroundColor = UIColor(red: 0.62, green: 0.79, blue: 0.92, alpha: 1)
        v.allowsCameraControl = false
        // 120 fps on ProMotion phones (CADisableMinimumFrameDurationOnPhone in Info.plist), 60 elsewhere; see fitQuality.
        v.delegate = controller.stats
        v.rendersContinuously = false
        // Step quality down a notch when the phone gets hot, and back up when it cools (owner's list A5).
        Self.fitQuality(v)
        context.coordinator.thermal = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak v] _ in
            MainActor.assumeIsolated { if let v { Self.fitQuality(v) } }
        }
        let c = context.coordinator
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        let tilt = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.tilt(_:)))
        tilt.minimumNumberOfTouches = 2
        tilt.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        let rotate = UIRotationGestureRecognizer(target: c, action: #selector(Coordinator.rotate(_:)))
        let hold = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.hold(_:)))
        hold.minimumPressDuration = 0.35
        hold.allowableMovement = 14
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tapped(_:)))
        for g in [pan, tilt, pinch, rotate, hold, tap] as [UIGestureRecognizer] { g.delegate = c; v.addGestureRecognizer(g) }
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

    /// 4x multisampling at the screen's full rate (120 fps on ProMotion); 2x at 60 fps when the phone is hot
    /// (.serious); no multisampling at 30 fps at .critical.
    @MainActor static func fitQuality(_ v: SCNView) {
        switch ProcessInfo.processInfo.thermalState {
        case .critical:
            v.antialiasingMode = .none
            v.preferredFramesPerSecond = 30
        case .serious:
            v.antialiasingMode = .multisampling2X
            v.preferredFramesPerSecond = 60
        default:
            v.antialiasingMode = .multisampling4X
            v.preferredFramesPerSecond = UIScreen.main.maximumFramesPerSecond
        }
    }

    static func dismantleUIView(_ v: SCNView, coordinator: Coordinator) {
        if let t = coordinator.thermal { NotificationCenter.default.removeObserver(t) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: Hole3DSceneView
        var thermal: (any NSObjectProtocol)?
        init(parent: Hole3DSceneView) { self.parent = parent }
        @MainActor @objc func pan(_ g: UIPanGestureRecognizer) { parent.controller.pan(g) }
        @MainActor @objc func tilt(_ g: UIPanGestureRecognizer) { parent.controller.tilt(g) }
        @MainActor @objc func pinch(_ g: UIPinchGestureRecognizer) { parent.controller.pinch(g) }
        @MainActor @objc func rotate(_ g: UIRotationGestureRecognizer) { parent.controller.rotate(g) }
        @MainActor @objc func hold(_ g: UILongPressGestureRecognizer) {
            switch g.state {
            case .began: parent.onHold(true)
            case .ended, .cancelled, .failed: parent.onHold(false)
            default: break
            }
        }
        @MainActor @objc func tapped(_ g: UITapGestureRecognizer) { parent.onTap(g.location(in: g.view)) }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// The 3D controls up the left edge (owner, 2026-12-12): ANGLE, then a small FLY (replay) button.
/// `accessory` (the swing button) sits alone at the bottom right.
struct Hole3DControls<Accessory: View>: View {
    let controller: Hole3DController
    /// While the hole loads: shown dimmed and not tappable.
    var dimmed = false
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
                .tourTarget("angle")
                square {
                    if controller.flying { controller.skipFly() }
                    else { AppModel.shared.usageEvent("fly_replay", hole: AppModel.shared.currentHole); controller.fly() }
                } content: {
                    Image(systemName: controller.flying ? "stop.fill" : "play.fill").font(.system(size: 14, weight: .bold))
                    MGLabel(text: controller.flying ? "Stop" : "Fly", color: MG.cream, size: 8)
                }
                .accessibilityLabel(controller.flying ? "Stop the fly-over" : "Replay the fly-over")
                .tourTarget("fly")
                square { controller.resetView() } content: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 14, weight: .bold))
                    MGLabel(text: "Reset", color: MG.cream, size: 8)
                }
                .accessibilityLabel("Reset view")
                .tourTarget("reset")
            }
            .opacity(dimmed ? 0.35 : 1)
            .allowsHitTesting(!dimmed)
            Spacer(minLength: 0)
            accessory()
        }
    }

    private func square<C: View>(_ action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            VStack(spacing: 2) { content() }
                .foregroundStyle(MG.cream)
                .frame(width: 50, height: 46)
                .mgPanel(radius: 12)
        }
        .tapSound(.click)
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
