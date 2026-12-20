import SwiftUI
import MapKit
import MGGKit

/// The website's satellite hole map, edge to edge: turned so the tee is at the bottom and the green at the top,
/// faint yardage arcs from the pin (100/150/200/250, labelled along the line to the tee), the guide line,
/// your position, your shots, a press-and-hold rangefinder, rain radar, and an automatic zoom onto the green
/// inside 100 yds.
struct SatelliteHoleMap: UIViewRepresentable {
    let hole: Hole
    let tee: TeeKind
    let me: Coordinate?
    let shots: [PhoneShot]
    let shotFrom: Coordinate?
    let radar: RadarFrame?
    /// Space taken by the floating panels, so the hole is framed in what's left.
    let padding: UIEdgeInsets
    /// Bump to re-frame the hole (the recenter button).
    let recenter: Int
    var onTap: () -> Void = {}
    /// Press and hold: true while the finger is down (the Play screen hides its panels).
    var onHold: (Bool) -> Void = { _ in }

    private var onHole: Bool { me.map { Course.isOnCourse($0) && Geo.yards($0, hole.green) < 700 } ?? false }
    private var approach: Bool { onHole && (me.map { Geo.yards($0, hole.green) <= 100 } ?? false) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        map.showsUserLocation = true
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll
        map.isPitchEnabled = false
        map.delegate = context.coordinator
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.35
        press.allowableMovement = 14
        press.delegate = context.coordinator
        map.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.require(toFail: press)
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.parent = self
        // Keep the Apple Maps logo and Legal link above the score dock instead of hidden under it.
        let legalBottom = max(0, padding.bottom - 40)
        if map.layoutMargins.bottom != legalBottom { map.layoutMargins.bottom = legalBottom }
        let frameKey = "\(hole.number)-\(tee.rawValue)-\(recenter)-\(approach)-\(Int(padding.top))-\(Int(padding.bottom))"
        if c.frameKey != frameKey {
            let animated = c.frameKey != nil
            c.frameKey = frameKey
            if c.holeKey != "\(hole.number)" { c.holeKey = "\(hole.number)"; c.rangefinder = nil }
            frame(map, animated: animated)
        }
        c.redraw(map)
    }

    /// Tee at the bottom, green at the top; inside 100 yds, just you and the green.
    private func frame(_ map: MKMapView, animated: Bool) {
        // The first update comes before the map has a size; framing then would shift the centre by
        // (panel space / 0) and park the camera out over the ocean. Wait for layout instead.
        guard map.bounds.height > 50 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak map] in
                if let map { frame(map, animated: false) }
            }
            return
        }
        let t = hole.tee(tee).coordinate
        let from = approach ? me! : t
        let heading = Geo.bearing(t, hole.green)
        let mid = CLLocationCoordinate2D(latitude: (from.lat + hole.green.lat) / 2, longitude: (from.lng + hole.green.lng) / 2)
        let lengthMeters = Geo.yards(from, hole.green) / 1.09361
        // Never less than a third of the map: when the panels (with the dock up) cover more than its height, this was
        // 1 pt and the camera flew out to 15 km.
        let visibleHeight = max(map.bounds.height / 3, map.bounds.height - padding.top - padding.bottom)
        let scale = max(map.bounds.height, 1) / visibleHeight
        let distance = max(approach ? 160 : 380, lengthMeters * 2.3 * scale)
        // Shift the centre so the hole sits in the space between the top and bottom panels.
        let shiftMeters = (padding.bottom - padding.top) / 2 / max(1, map.bounds.height) * lengthMeters * 1.4 * scale
        let back = (heading + 180) * .pi / 180
        let center = CLLocationCoordinate2D(latitude: mid.latitude + shiftMeters * cos(back) / 111_320,
                                            longitude: mid.longitude + shiftMeters * sin(back) / (111_320 * cos(mid.latitude * .pi / 180)))
        // Keep fingers on this hole: the view can't slide off to other holes or zoom far out (owner, 2026-12-12).
        let spots = TeeKind.allCases.map { hole.tee($0).coordinate } + [hole.green] + (me.map { Course.isOnCourse($0) ? [$0] : [] } ?? [])
        let pts = spots.map { MKMapPoint($0.cl) } + [MKMapPoint(center)]   // the framed view itself must fit
        let perMeter = MKMapPointsPerMeterAtLatitude(hole.green.lat)
        // The camera centre may only wander 100 m past the tees, green and you, so the hole always stays on screen.
        let pad = 100 * perMeter
        let box = MKMapRect(x: pts.map(\.x).min()! - pad, y: pts.map(\.y).min()! - pad,
                            width: pts.map(\.x).max()! - pts.map(\.x).min()! + 2 * pad,
                            height: pts.map(\.y).max()! - pts.map(\.y).min()! + 2 * pad)
        map.setCameraBoundary(MKMapView.CameraBoundary(mapRect: box), animated: false)
        map.setCameraZoomRange(MKMapView.CameraZoomRange(minCenterCoordinateDistance: 60,
                                                         maxCenterCoordinateDistance: max(900, distance * 1.6)), animated: false)
        let cam = MKMapCamera(lookingAtCenter: center, fromDistance: distance, pitch: 0, heading: heading)
        map.setCamera(cam, animated: animated)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: SatelliteHoleMap
        var frameKey: String?
        var holeKey: String?
        var drawnKey: String?
        var radarKey: String?
        var rangefinder: CLLocationCoordinate2D?

        init(parent: SatelliteHoleMap) { self.parent = parent }

        /// Press and hold hides the panels until the finger lifts (owner, 2026-12-12), so you see only the map.
        @MainActor @objc func pressed(_ g: UILongPressGestureRecognizer) {
            switch g.state {
            case .began: parent.onHold(true)
            case .ended, .cancelled, .failed: parent.onHold(false)
            default: break
            }
        }

        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// A tap measures to that spot (distance from you or the tee, and on to the pin); a second tap clears it.
        @MainActor @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView else { return }
            if rangefinder != nil { rangefinder = nil; drawnKey = nil; redraw(map); return }
            rangefinder = map.convert(g.location(in: map), toCoordinateFrom: map)
            OpeningSound.play("shot", volume: 0.55)
            drawnKey = nil
            redraw(map)
        }

        @MainActor func redraw(_ map: MKMapView) {
            let p = parent
            let meKey = p.me.map { "\(Int($0.lat * 1e5)),\(Int($0.lng * 1e5))" } ?? "-"
            let key = "\(p.hole.number)-\(p.tee.rawValue)-\(p.hole.green.lat)-\(p.shots.count)-\(p.shotFrom != nil)-\(meKey)-\(rangefinder?.latitude ?? 0)"
            if key != drawnKey {
                drawnKey = key
                map.removeOverlays(map.overlays.filter { !($0 is MKTileOverlay) })
                map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })
                draw(map)
            }
            let rk = p.radar?.path ?? "-"
            if rk != radarKey {
                radarKey = rk
                map.removeOverlays(map.overlays.filter { $0 is MKTileOverlay })
                if let r = p.radar {
                    let o = MKTileOverlay(urlTemplate: r.template)
                    o.canReplaceMapContent = false
                    o.maximumZ = 12          // RainViewer's sharpest level; MapKit scales it up
                    map.addOverlay(o, level: .aboveLabels)
                }
            }
        }

        @MainActor private func draw(_ map: MKMapView) {
            let p = parent
            let hole = p.hole
            let t = hole.tee(p.tee).coordinate
            let start = p.onHole ? p.me! : t
            // Guide line from you (or the tee) to the pin.
            let guide = MKPolyline(coordinates: [start.cl, hole.green.cl], count: 2)
            guide.title = "guide"
            map.addOverlay(guide)
            // Yardage arcs from the pin, about 35 degrees each side of the line back to the tee.
            let back = Geo.bearing(hole.green, t)
            let teeYards = Geo.yards(t, hole.green)
            for yds in [100.0, 150, 200, 250] where yds < teeYards - 15 {
                let pts = stride(from: -35.0, through: 35.0, by: 5).map { off in
                    Self.offset(hole.green, yards: yds, bearing: back + off).cl
                }
                let arc = MKPolyline(coordinates: pts, count: pts.count)
                arc.title = "arc"
                map.addOverlay(arc)
                let label = MKPointAnnotation()
                label.coordinate = Self.offset(hole.green, yards: yds, bearing: back).cl
                label.title = "\(Int(yds))"
                label.subtitle = "arc"
                map.addAnnotation(label)
            }
            // Shots.
            for s in p.shots {
                let l = MKPolyline(coordinates: [s.from.cl, s.to.cl], count: 2)
                l.title = "shot"
                map.addOverlay(l)
                let a = MKPointAnnotation(); a.coordinate = Self.mid(s.from, s.to); a.title = DistanceText.bareShort(s.yards); a.subtitle = "shot"
                map.addAnnotation(a)
            }
            if let from = p.shotFrom, let me = p.me {
                let l = MKPolyline(coordinates: [from.cl, me.cl], count: 2)
                l.title = "live"
                map.addOverlay(l)
            }
            // Tee and pin.
            // All three tee boxes, in the website's colours (blue, white, red).
            for kind in TeeKind.allCases where hole.tees[kind.rawValue] != nil {
                let teeMark = MKPointAnnotation(); teeMark.coordinate = hole.tee(kind).coordinate.cl
                teeMark.title = "\(kind.label) tee"; teeMark.subtitle = "tee-\(kind.rawValue)"
                map.addAnnotation(teeMark)
            }
            let pin = MKPointAnnotation(); pin.coordinate = hole.green.cl; pin.title = hole.pinSetAt == nil ? "Green" : "Pin"; pin.subtitle = "pin"
            map.addAnnotation(pin)
            // Rangefinder: from you (or the tee) to the point, then on to the pin.
            if let r = rangefinder {
                let pt = Coordinate(lat: r.latitude, lng: r.longitude)
                let a = MKPolyline(coordinates: [start.cl, r], count: 2); a.title = "range"
                let b = MKPolyline(coordinates: [r, hole.green.cl], count: 2); b.title = "range"
                map.addOverlays([a, b])
                let mark = MKPointAnnotation()
                mark.coordinate = r
                mark.title = "\(DistanceText.bareShort(Int(Geo.yards(start, pt).rounded()))) · \(DistanceText.bareShort(Int(Geo.yards(pt, hole.green).rounded()))) to pin"
                mark.subtitle = "range"
                map.addAnnotation(mark)
            }
        }

        static func offset(_ c: Coordinate, yards: Double, bearing: Double) -> Coordinate {
            let m = yards / 1.09361, b = bearing * .pi / 180
            return Coordinate(lat: c.lat + m * cos(b) / 111_320, lng: c.lng + m * sin(b) / (111_320 * cos(c.lat * .pi / 180)))
        }

        static func mid(_ a: Coordinate, _ b: Coordinate) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: (a.lat + b.lat) / 2, longitude: (a.lng + b.lng) / 2)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                let r = MKTileOverlayRenderer(tileOverlay: tiles)
                r.alpha = 0.6
                return r
            }
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            switch line.title {
            case "arc":
                r.strokeColor = UIColor.white.withAlphaComponent(0.3); r.lineWidth = 1
            case "shot":
                r.strokeColor = UIColor(MG.player); r.lineWidth = 3
            case "live":
                r.strokeColor = UIColor(MG.gold); r.lineWidth = 3; r.lineDashPattern = [6, 5]
            case "range":
                r.strokeColor = UIColor(MG.gold); r.lineWidth = 2.5; r.lineDashPattern = [4, 4]
            default:
                r.strokeColor = UIColor.white.withAlphaComponent(0.8); r.lineWidth = 2; r.lineDashPattern = [6, 4]
            }
            return r
        }

        /// Zoomed right out: more than about 600 m of map across the screen.
        static func zoomedOut(_ map: MKMapView) -> Bool {
            let r = map.region
            return r.span.longitudeDelta * 111_320 * cos(r.center.latitude * .pi / 180) > 600
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let hide = Self.zoomedOut(mapView)
            for a in mapView.annotations where (a.subtitle ?? nil) == "arc" { mapView.view(for: a)?.isHidden = hide }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation), let kind = annotation.subtitle ?? nil else { return nil }
            let v = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
            v.canShowCallout = false
            let host: UIView
            switch kind {
            case "pin":
                host = UIHostingController(rootView: Image(systemName: "flag.fill").font(.system(size: 24)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.8), radius: 2)).view
                v.centerOffset = CGPoint(x: 8, y: -12)
            case let k where k.hasPrefix("tee-"):
                let colors = HoleSceneBuilder.teeColor(TeeKind(rawValue: String(k.dropFirst(4))) ?? .mens)
                // A pair of small tee balls across the line (the map is turned so the hole runs up the screen),
                // small enough that neighbouring tee boxes never overlap.
                host = UIHostingController(rootView: HStack(spacing: 7) {
                    ForEach(0..<2, id: \.self) { _ in
                        Circle().fill(Color(colors.fill)).frame(width: 7, height: 7)
                            .overlay(Circle().stroke(Color(colors.ring).opacity(0.8), lineWidth: 1))
                    }
                }
                .shadow(color: .black.opacity(0.7), radius: 1.5, y: 0.5)).view
            case "arc":
                // Owner, 2026-12-13: the 100/150/200 numbers very small and subtle, gone when zoomed right out.
                let text = (annotation.title ?? nil) ?? ""
                host = UIHostingController(rootView: Text(text).font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6)).shadow(color: .black.opacity(0.6), radius: 1)).view
                v.isHidden = Self.zoomedOut(mapView)
            case "range":
                // The moving distance label: small (the distance to the pin is shown at the top too).
                let text = (annotation.title ?? nil) ?? ""
                host = UIHostingController(rootView: Text(text).font(.system(size: 10, weight: .bold))
                    .foregroundStyle(MG.gold).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Color.black.opacity(0.55), in: Capsule())).view
            default:
                let text = (annotation.title ?? nil) ?? ""
                let color: Color = kind == "shot" ? MG.player : MG.cream
                host = UIHostingController(rootView: Text(text).font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(color).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.black.opacity(0.6), in: Capsule())).view
            }
            host.backgroundColor = .clear
            host.sizeToFit()
            host.frame = CGRect(origin: .zero, size: host.intrinsicContentSize)
            v.addSubview(host)
            v.frame = host.frame
            return v
        }
    }
}
