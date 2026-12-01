import SwiftUI
import SceneKit
import MGGKit

/// 3D view of one hole, built natively from the website's course data (`course3d.json`, a copy of
/// `public/course3d/course.json`). Ground heights are true scale. Drag to orbit, pinch to zoom.
/// When the wind is known, white streaks drift across the hole the way it blows, faster in stronger wind.
struct Course3DView: View {
    let hole: Hole
    let tee: TeeKind
    var wind: Wind?
    @State private var scene: SCNScene?
    @State private var failed = false
    @State private var flying = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(red: 0.55, green: 0.72, blue: 0.86)
            if let scene {
                SceneView(scene: scene, pointOfView: scene.rootNode.childNode(withName: "camera", recursively: false),
                          options: [.allowsCameraControl, .autoenablesDefaultLighting])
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
            scene = nil
            let hole = hole, tee = tee
            let built = await Task.detached(priority: .userInitiated) { () -> SceneBox in
                guard let course = CourseShapes.shared else { return SceneBox(scene: nil) }
                return SceneBox(scene: HoleSceneBuilder(course: course, hole: hole, tee: tee).build())
            }.value.scene
            if Task.isCancelled { return }
            if let built { attachWind(to: built) }
            scene = built
            failed = built == nil
            #if DEBUG
            // Test hook so unattended runs can watch the flight without tapping:
            // `simctl launch <device> golf.milesgrant.app -MGGAutoFly YES`
            if let built, UserDefaults.standard.bool(forKey: "MGGAutoFly") { fly(in: built) }
            #endif
        }
        .onChange(of: wind) { _, _ in if let scene { attachWind(to: scene) } }
    }

    /// Flies the camera from behind the tee down to just short of the green, then leaves it there to look around.
    /// With Reduce Motion on, it jumps straight to the end view.
    private func fly(in scene: SCNScene) {
        guard let cam = scene.rootNode.childNode(withName: "camera", recursively: false),
              let course = CourseShapes.shared else { return }
        let path = HoleSceneBuilder(course: course, hole: hole, tee: tee).flyover()
        cam.removeAction(forKey: "fly")
        if reduceMotion { Self.place(cam, on: path, at: 1); return }
        flying = true
        let duration = path.duration
        // Uses the node SceneKit hands back (not a captured one) so nothing crosses actors.
        let action = SCNAction.customAction(duration: duration) { node, elapsed in
            Self.place(node, on: path, at: Double(elapsed) / duration)
        }
        cam.runAction(action, forKey: "fly") {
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
        scene.rootNode.addChildNode(HoleSceneBuilder(course: course, hole: hole, tee: tee).windNode(wind))
    }
}

/// Hands a finished scene from the background builder to the main actor; nothing touches it in between.
private struct SceneBox: @unchecked Sendable { let scene: SCNScene? }

/// The parsed course data, loaded once.
enum CourseShapes {
    static let shared: Course3D? = {
        guard let url = Bundle.main.url(forResource: "course3d", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? Course3D.decode(data)
    }()
}

/// Builds the SceneKit scene for one hole. Axes: x east, y up, z south (so -z is north).
struct HoleSceneBuilder {
    let course: Course3D
    let hole: Hole
    let tee: TeeKind

    private var teeSpot: Coordinate { hole.tee(tee).coordinate }
    private var frame: LocalFrame {
        LocalFrame(origin: Coordinate(lat: (teeSpot.lat + hole.green.lat) / 2, lng: (teeSpot.lng + hole.green.lng) / 2))
    }

    private func ground(_ c: Coordinate) -> Double { course.terrain?.meters(at: c) ?? 0 }

    private func point(_ c: Coordinate, lift: Double = 0) -> SCNVector3 {
        let m = frame.meters(c)
        return SCNVector3(Float(m.x), Float(ground(c) + lift), Float(-m.y))
    }

    func build() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor(red: 0.55, green: 0.72, blue: 0.86, alpha: 1)
        let features = course.features(for: hole, tee: tee)
        let box = LocalFrame.box(around: [teeSpot, hole.green], marginMeters: 90)

        scene.rootNode.addChildNode(terrainNode(box))
        for (i, kind) in Course3D.surfaceKinds.enumerated() {
            // Each layer sits a few centimeters above the one below so they never flicker.
            let lift = 0.25 + Double(i) * 0.04
            for f in features where f.kind == kind {
                for ring in f.rings { if let n = surfaceNode(ring, kind: kind, lift: lift) { scene.rootNode.addChildNode(n) } }
            }
        }
        for f in features where f.kind == "building" {
            for ring in f.rings { if let n = buildingNode(ring, height: f.height ?? 6) { scene.rootNode.addChildNode(n) } }
        }
        scene.rootNode.addChildNode(treesNode(features.filter { $0.kind == "tree" }))
        scene.rootNode.addChildNode(flagNode())
        scene.rootNode.addChildNode(teeMarker())
        addLights(scene)
        scene.rootNode.addChildNode(cameraNode())
        return scene
    }

    // MARK: Ground

    private func terrainNode(_ box: LocalFrame.Box) -> SCNNode {
        // About 3 m between samples, matching the website's height grid.
        let sw = frame.meters(Coordinate(lat: box.south, lng: box.west))
        let ne = frame.meters(Coordinate(lat: box.north, lng: box.east))
        let step = 3.0
        let nx = max(2, Int(((ne.x - sw.x) / step).rounded()) + 1), ny = max(2, Int(((ne.y - sw.y) / step).rounded()) + 1)
        var heights = [Double](repeating: 0, count: nx * ny)
        var verts: [SCNVector3] = []
        verts.reserveCapacity(nx * ny)
        for j in 0..<ny {
            for i in 0..<nx {
                let x = sw.x + Double(i) * (ne.x - sw.x) / Double(nx - 1)
                let y = sw.y + Double(j) * (ne.y - sw.y) / Double(ny - 1)
                let h = ground(frame.coordinate(x: x, y: y))
                heights[j * nx + i] = h
                verts.append(SCNVector3(Float(x), Float(h), Float(-y)))
            }
        }
        var normals: [SCNVector3] = []
        normals.reserveCapacity(verts.count)
        let dx = (ne.x - sw.x) / Double(nx - 1), dy = (ne.y - sw.y) / Double(ny - 1)
        for j in 0..<ny {
            for i in 0..<nx {
                let hl = heights[j * nx + max(0, i - 1)], hr = heights[j * nx + min(nx - 1, i + 1)]
                let hd = heights[max(0, j - 1) * nx + i], hu = heights[min(ny - 1, j + 1) * nx + i]
                // Gradient in (east, north); scene z is south.
                let gx = (hr - hl) / (2 * dx), gy = (hu - hd) / (2 * dy)
                let n = simd_normalize(SIMD3<Float>(Float(-gx), 1, Float(gy)))
                normals.append(SCNVector3(n.x, n.y, n.z))
            }
        }
        var idx: [Int32] = []
        idx.reserveCapacity((nx - 1) * (ny - 1) * 6)
        for j in 0..<(ny - 1) {
            for i in 0..<(nx - 1) {
                let a = Int32(j * nx + i), b = a + 1, c = a + Int32(nx), d = c + 1
                // Counter-clockwise seen from above (y up, z south).
                idx += [a, b, d, a, d, c]
            }
        }
        let geo = geometry(verts, normals: normals, indices: idx)
        geo.firstMaterial = material(UIColor(red: 0.27, green: 0.45, blue: 0.20, alpha: 1))
        return SCNNode(geometry: geo)
    }

    // MARK: Surfaces

    private static let colors: [String: UIColor] = [
        "fairway": UIColor(red: 0.36, green: 0.63, blue: 0.25, alpha: 1),
        "fringe": UIColor(red: 0.38, green: 0.68, blue: 0.28, alpha: 1),
        "collar": UIColor(red: 0.40, green: 0.70, blue: 0.30, alpha: 1),
        "green": UIColor(red: 0.42, green: 0.76, blue: 0.33, alpha: 1),
        "tee": UIColor(red: 0.40, green: 0.70, blue: 0.30, alpha: 1),
        "bunker": UIColor(red: 0.89, green: 0.83, blue: 0.66, alpha: 1),
        "water": UIColor(red: 0.20, green: 0.42, blue: 0.58, alpha: 1),
        "pool": UIColor(red: 0.30, green: 0.68, blue: 0.84, alpha: 1),
        "cartpath": UIColor(red: 0.72, green: 0.70, blue: 0.66, alpha: 1),
    ]

    private func surfaceNode(_ ring: [Coordinate], kind: String, lift: Double) -> SCNNode? {
        let flat = ring.map { frame.meters($0) }
        let tris = Triangulator.triangulate(flat)
        guard !tris.isEmpty else { return nil }
        let verts = ring.map { point($0, lift: lift) }
        let normals = Array(repeating: SCNVector3(0, 1, 0), count: verts.count)
        // Triangulator winds counter-clockwise in (east, north), which is also counter-clockwise seen from above here.
        let geo = geometry(verts, normals: normals, indices: tris.map { Int32($0) })
        let m = material(Self.colors[kind] ?? .gray)
        if kind == "water" || kind == "pool" { m.roughness.contents = 0.15; m.metalness.contents = 0.1 }
        geo.firstMaterial = m
        return SCNNode(geometry: geo)
    }

    // MARK: Buildings and trees

    private func buildingNode(_ ring: [Coordinate], height: Double) -> SCNNode? {
        let base = ring.map(ground).min() ?? 0
        let path = UIBezierPath()
        for (i, c) in ring.enumerated() {
            let m = frame.meters(c)
            let p = CGPoint(x: m.x, y: m.y)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: CGFloat(height))
        let walls = material(UIColor(red: 0.93, green: 0.90, blue: 0.84, alpha: 1))
        let roof = material(UIColor(red: 0.60, green: 0.57, blue: 0.55, alpha: 1))
        shape.materials = [roof, roof, walls]   // front, back, sides
        let node = SCNNode(geometry: shape)
        // SCNShape extrudes along z; turn it so the extrusion points up and the path's y becomes north (-z).
        node.eulerAngles.x = -.pi / 2
        node.position.y = Float(base + height / 2)
        return node
    }

    private func treesNode(_ trees: [Course3D.Feature]) -> SCNNode {
        let parent = SCNNode()
        let trunkMat = material(UIColor(red: 0.42, green: 0.33, blue: 0.24, alpha: 1))
        let palmMat = material(UIColor(red: 0.30, green: 0.50, blue: 0.22, alpha: 1))
        let leafMat = material(UIColor(red: 0.18, green: 0.38, blue: 0.16, alpha: 1))
        for t in trees.prefix(600) {
            guard let p = t.point else { continue }
            let h = max(2, t.height ?? 6), r = max(0.8, t.radius ?? 2)
            let palm = t.treeType == "palm"
            let base = point(p)
            let trunkH = palm ? h * 0.85 : h * 0.4
            let trunk = SCNNode(geometry: SCNCylinder(radius: palm ? 0.18 : 0.25, height: trunkH))
            trunk.geometry?.firstMaterial = trunkMat
            trunk.position = SCNVector3(base.x, base.y + Float(trunkH / 2), base.z)
            parent.addChildNode(trunk)
            let crownR = palm ? min(r, 2.5) : r
            let crown = SCNNode(geometry: SCNSphere(radius: crownR))
            crown.geometry?.firstMaterial = palm ? palmMat : leafMat
            crown.scale = SCNVector3(1, palm ? 0.45 : min(1.2, Float((h - trunkH) / (2 * crownR))), 1)
            crown.position = SCNVector3(base.x, base.y + Float(palm ? trunkH : h - (h - trunkH) / 2), base.z)
            parent.addChildNode(crown)
        }
        return parent.flattenedClone()
    }

    // MARK: Wind

    /// Thin white streaks a few meters off the ground, drifting downwind across the hole and fading in and out.
    func windNode(_ wind: Wind, count: Int = 45) -> SCNNode {
        let parent = SCNNode()
        parent.name = "wind"
        let box = LocalFrame.box(around: [teeSpot, hole.green], marginMeters: 60)
        let sw = frame.meters(Coordinate(lat: box.south, lng: box.west))
        let ne = frame.meters(Coordinate(lat: box.north, lng: box.east))
        let g = wind.groundVector
        let dir = SIMD3<Float>(Float(g.east), 0, Float(-g.north))   // scene z is south
        let length = CGFloat(5 + min(wind.mph, 30) * 0.5)
        let streak = SCNBox(width: 0.15, height: 0.15, length: length, chamferRadius: 0.07)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.transparency = 0.75
        streak.firstMaterial = m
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
            let node = SCNNode(geometry: streak)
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

    // MARK: Flag, tee, camera, light

    private func flagNode() -> SCNNode {
        let base = point(hole.green, lift: 0.3)
        let node = SCNNode()
        let pole = SCNNode(geometry: SCNCylinder(radius: 0.04, height: 2.3))
        pole.geometry?.firstMaterial = material(.white)
        pole.position = SCNVector3(base.x, base.y + 1.15, base.z)
        let flag = SCNNode(geometry: SCNPlane(width: 0.75, height: 0.5))
        let red = material(UIColor(red: 0.85, green: 0.12, blue: 0.12, alpha: 1))
        red.isDoubleSided = true
        flag.geometry?.firstMaterial = red
        flag.position = SCNVector3(base.x + 0.38, base.y + 2.0, base.z)
        node.addChildNode(pole)
        node.addChildNode(flag)
        return node
    }

    private func teeMarker() -> SCNNode {
        let base = point(teeSpot, lift: 0.5)
        let ball = SCNNode(geometry: SCNSphere(radius: 0.3))
        ball.geometry?.firstMaterial = material(.white)
        ball.position = base
        return ball
    }

    /// The fly-down-the-hole path in this scene's local meters.
    func flyover() -> Flyover {
        let t = frame.meters(teeSpot), g = frame.meters(hole.green)
        let frame = frame, terrain = course.terrain
        return Flyover(tee: SIMD2(t.x, t.y), green: SIMD2(g.x, g.y)) { p in
            terrain?.meters(at: frame.coordinate(x: p.x, y: p.y)) ?? 0
        }
    }

    /// Converts a local (east, north, up) point to scene coordinates (x east, y up, z south).
    static func scenePoint(_ p: SIMD3<Double>) -> SCNVector3 { SCNVector3(Float(p.x), Float(p.z), Float(-p.y)) }

    private func cameraNode() -> SCNNode {
        // Behind and above the tee, looking down the hole at the green (like a TV flyover start).
        let t = frame.meters(teeSpot), g = frame.meters(hole.green)
        let len = max(1, hypot(g.x - t.x, g.y - t.y))
        let ux = (g.x - t.x) / len, uy = (g.y - t.y) / len
        let back = max(40, len * 0.25), up = max(25, len * 0.18)
        let teeGround = ground(teeSpot)
        let cam = SCNCamera()
        cam.zFar = 3000
        cam.zNear = 0.5
        cam.fieldOfView = 55
        let node = SCNNode()
        node.name = "camera"
        node.camera = cam
        node.position = SCNVector3(Float(t.x - ux * back), Float(teeGround + up), Float(-(t.y - uy * back)))
        node.look(at: point(hole.green))
        return node
    }

    private func addLights(_ scene: SCNScene) {
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 900
        sun.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        scene.rootNode.addChildNode(sun)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 450
        scene.rootNode.addChildNode(fill)
    }

    // MARK: Helpers

    private func geometry(_ verts: [SCNVector3], normals: [SCNVector3], indices: [Int32]) -> SCNGeometry {
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: normals)], elements: [element])
    }

    private func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.roughness.contents = 0.9
        return m
    }
}
