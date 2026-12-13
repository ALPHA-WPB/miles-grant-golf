import SwiftUI
import UIKit
import Network
import MapKit
import MGGKit

/// Offline hole map: the hole painted from the bundled course data (`course3d.json`) with the 3D view's ground
/// painter, plus roofs and tree crowns seen from above. Turned tee-to-green like the satellite map, with the same
/// tee, flag, dashed line, your location and (in PlayView) the wind lines on top. Needs no network.
///
/// Apple's satellite tiles may not be stored by the app beyond MapKit's own cache, and the website's Esri photo
/// tiles are streamed under Esri's terms, so neither is bundled; this drawing is the app's own data.
struct HoleDrawingView: View {
    let hole: Hole
    let tee: TeeKind
    let me: Coordinate?
    /// Compass heading at the top of the map (for the wind lines), set to the hole's bearing.
    @Binding var heading: Double
    @State private var picture: HoleDrawingPicture?

    var body: some View {
        let drawing = HoleDrawing(hole: hole, tee: tee)
        GeometryReader { geo in
            // The hole is fitted into the clear area between the header and the cards (the safe area PlayView
            // sets); the ground carries on underneath them, like the satellite map.
            // The reader's size is the clear area; the insets are the header and cards around it (PlayView's padding).
            let ins = geo.safeAreaInsets
            let fullWidth = geo.size.width + ins.leading + ins.trailing, fullHeight = geo.size.height + ins.top + ins.bottom
            // Also keep the green clear of the wind / map style row under the header.
            let row = min(50, geo.size.height * 0.15)
            let fit = drawing.placement(width: geo.size.width, height: geo.size.height - row)
            let place = (scale: fit.scale, originX: fit.originX + ins.leading, originY: fit.originY + ins.top + row)
            let screen = { (c: Coordinate) -> CGPoint in
                let p = drawing.pixel(c)
                return CGPoint(x: place.originX + p.x * place.scale, y: place.originY + p.y * place.scale)
            }
            let t = hole.tee(tee).coordinate
            let from = me.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? t
            ZStack(alignment: .topLeading) {
                Color(GroundPainter.base)
                if let picture, picture.key == drawing.cacheKey(hole: hole.number, tee: tee) {
                    Image(uiImage: picture.image)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: CGFloat(drawing.pixelWidth) * place.scale, height: CGFloat(drawing.pixelHeight) * place.scale)
                        // position (not offset) so the oversized picture doesn't make the stack grow.
                        .position(x: place.originX + CGFloat(drawing.pixelWidth) * place.scale / 2,
                                  y: place.originY + CGFloat(drawing.pixelHeight) * place.scale / 2)
                        .transition(.opacity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Path { p in
                    p.move(to: screen(from))
                    p.addLine(to: screen(hole.green))
                }
                .stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                Circle().fill(.white).frame(width: 14, height: 14).overlay(Circle().stroke(.black, lineWidth: 2))
                    .position(screen(t))
                    .accessibilityLabel("Tee")
                Image(systemName: "flag.fill").foregroundStyle(.white).font(.title2).shadow(color: .black.opacity(0.8), radius: 2)
                    .position(x: screen(hole.green).x + 8, y: screen(hole.green).y - 12)
                    .accessibilityLabel(hole.pinSetAt == nil ? "Green" : "Pin")
                if let me, drawing.contains(me) {
                    Circle().fill(.blue).frame(width: 16, height: 16)
                        .overlay(Circle().stroke(.white, lineWidth: 3))
                        .shadow(radius: 2)
                        .position(screen(me))
                        .accessibilityLabel("Your location")
                }
            }
            .frame(width: fullWidth, height: fullHeight)
            .position(x: fullWidth / 2 - ins.leading, y: fullHeight / 2 - ins.top)
        }
        .animation(.easeInOut(duration: 0.25), value: picture?.key)
        .task(id: drawing.cacheKey(hole: hole.number, tee: tee)) {
            heading = drawing.heading
            let hole = hole, tee = tee
            if let made = await HoleDrawingStore.picture(hole: hole, tee: tee), !Task.isCancelled { picture = made }
            // Have the next hole ready before the golfer walks there (painting takes a moment; then it's on disk).
            let next = Course.bundled().hole(hole.number % 18 + 1)
            if let next { _ = await HoleDrawingStore.picture(hole: next, tee: tee) }
        }
    }
}

private extension HoleDrawing {
    func cacheKey(hole: Int, tee: TeeKind) -> String { Self.cacheKey(hole: hole, tee: tee, dataTag: HoleDrawingStore.dataTag) }
}

struct HoleDrawingPicture: @unchecked Sendable {
    let key: String
    let image: UIImage
}

/// Paints hole drawings and keeps them: the last few in memory, all of them as JPEG files in Caches
/// (about 0.3-0.6 MB a hole; the system may clear Caches, and they're simply painted again).
enum HoleDrawingStore {
    static let dataTag: String = {
        guard let url = Bundle.main.url(forResource: "course3d", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return "none" }
        return HoleDrawing.dataTag(data)
    }()

    nonisolated(unsafe) private static let memory: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 3
        return c
    }()

    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("HoleDrawings", isDirectory: true)
    }

    /// The drawing for a hole and tee: from memory, from disk, or painted now (off the main thread).
    static func picture(hole: Hole, tee: TeeKind) async -> HoleDrawingPicture? {
        let key = HoleDrawing.cacheKey(hole: hole.number, tee: tee, dataTag: dataTag)
        if let img = memory.object(forKey: key as NSString) { return HoleDrawingPicture(key: key, image: img) }
        return await Task.detached(priority: .userInitiated) { () -> HoleDrawingPicture? in
            let file = directory.appendingPathComponent(key)
            if let data = try? Data(contentsOf: file), let img = UIImage(data: data)?.preparingForDisplay() {
                memory.setObject(img, forKey: key as NSString)
                return HoleDrawingPicture(key: key, image: img)
            }
            guard let img = paint(hole: hole, tee: tee) else { return nil }
            memory.setObject(img, forKey: key as NSString)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let jpg = img.jpegData(compressionQuality: 0.82) { try? jpg.write(to: file, options: .atomic) }
            return HoleDrawingPicture(key: key, image: img)
        }.value
    }

    /// Deletes drawings made from older course data or an older painting style.
    static func pruneStale() {
        let tag = dataTag
        Task.detached(priority: .background) {
            let fm = FileManager.default
            for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] where HoleDrawing.isStale(fileName: name, dataTag: tag) {
                do { try fm.removeItem(at: directory.appendingPathComponent(name)) } catch {
                    #if DEBUG
                    NSLog("MGGDrawing could not remove %@: %@", name, "\(error)")
                    #endif
                }
            }
        }
    }

    static func paint(hole: Hole, tee: TeeKind) -> UIImage? {
        guard let course = CourseShapes.shared else { return nil }
        #if DEBUG
        let started = Date()
        #endif
        let d = HoleDrawing(hole: hole, tee: tee)
        let box = d.boundsBox
        let all = course.features.filter { f in
            if let p = f.point { return box.contains(p) }
            return f.rings.contains { $0.contains(where: box.contains) }
        }
        let b = d.boundsMeters
        let painter = GroundPainter(frame: d.frame, minX: b.minX, minY: b.minY, maxX: b.maxX, maxY: b.maxY, scale: d.pixelsPerMeter)
        // Painter pixels -> local meters -> drawing pixels.
        let m = d.metersToPixels
        let toMeters = CGAffineTransform(a: 1 / d.pixelsPerMeter, b: 0, c: 0, d: -1 / d.pixelsPerMeter, tx: b.minX, ty: b.maxY)
        let toDrawing = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: m.tx, ty: m.ty)
        let img = painter.paint(features: all.filter { Course3D.groundKinds.contains($0.kind) || $0.kind == "building" },
                                trees: all.filter { $0.kind == "tree" },
                                outputSize: CGSize(width: d.pixelWidth, height: d.pixelHeight),
                                transform: toMeters.concatenating(toDrawing))
        #if DEBUG
        NSLog("MGGDrawing hole %d %@ painted %dx%d in %.2f s", hole.number, tee.rawValue, d.pixelWidth, d.pixelHeight,
              Date().timeIntervalSince(started))
        #endif
        return img
    }
}

/// Is the satellite map likely to load? Watches the network path (NWPathMonitor) and, when the path is up, asks
/// MapKit for a tiny satellite snapshot of the hole (so "one bar, no data" also counts as offline).
/// DEBUG: `-MGGForceOffline YES` pretends there's no network.
@Observable @MainActor
final class MapConnectivity {
    static let shared = MapConnectivity()

    private(set) var online = true
    private(set) var tiles: TileState = .unknown

    private let monitor = NWPathMonitor()
    private var probing = false
    private let forceOffline = UserDefaults.standard.bool(forKey: "MGGForceOffline")

    private init() {
        if forceOffline { online = false; tiles = .failed; return }
        monitor.pathUpdateHandler = { path in
            let up = path.status == .satisfied
            Task { @MainActor in MapConnectivity.shared.pathChanged(up) }
        }
        monitor.start(queue: DispatchQueue(label: "golf.milesgrant.path"))
    }

    private func pathChanged(_ up: Bool) {
        guard up != online else { return }
        online = up
        // Coming back: keep the drawing until a satellite check succeeds, so the map doesn't flash grey tiles.
        tiles = .failed
        lastCheck = nil
    }

    private var lastCheck: (hole: Int, at: Date, ok: Bool)?

    /// Checks satellite tiles for this hole if not checked lately (every 30 s after a failure, 5 min after success).
    func check(hole: Hole) async {
        guard online, !forceOffline, !probing else { return }
        if let last = lastCheck, last.hole == hole.number,
           Date().timeIntervalSince(last.at) < (last.ok ? 300 : 30) { return }
        probing = true
        defer { probing = false }
        let ok = await Self.snapshotLoads(center: hole.green)
        lastCheck = (hole.number, Date(), ok)
        if online { tiles = ok ? .ok : .failed }
    }

    /// A 64-point satellite snapshot around the green, giving up after 8 s.
    private static func snapshotLoads(center: Coordinate) async -> Bool {
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        options.region = MKCoordinateRegion(center: center.cl, latitudinalMeters: 300, longitudinalMeters: 300)
        options.size = CGSize(width: 64, height: 64)
        let snapshotter = MKMapSnapshotter(options: options)
        let once = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            // Both callbacks run on the main queue, so `once` is never touched from two threads.
            snapshotter.start(with: .main) { snapshot, error in
                if once.claim() { cont.resume(returning: snapshot != nil && error == nil) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                if once.claim() { snapshotter.cancel(); cont.resume(returning: false) }
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private var done = false
        func claim() -> Bool { if done { return false }; done = true; return true }
    }
}

/// Small capsule shown over the map while the drawing stands in for the satellite picture.
struct OfflineMapBadge: View {
    var body: some View {
        Label("Offline map", systemImage: "wifi.slash")
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .accessibilityLabel("Offline map: drawn from the course data because the satellite map can't load")
    }
}
