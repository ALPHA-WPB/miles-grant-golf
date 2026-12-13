import MapKit
import UIKit
import MGGKit

/// Apple's satellite picture of an area, as the base layer of the 3D ground (owner, 2026-12-13: like the website,
/// where "the river is the photo there as everywhere else"). The course's own traced surfaces are painted over it;
/// around the course you see the real river, streets and yards instead of plain grass.
struct AerialPhoto: @unchecked Sendable {
    let image: UIImage
    /// Where the picture's corners lie.
    let northWest: Coordinate, southEast: Coordinate

    /// A snapshot covering `box`, at most `maxPixels` on its long side; nil when offline or after 10 s.
    @MainActor static func fetch(_ box: LocalFrame.Box, maxPixels: Double) async -> AerialPhoto? {
        let center = CLLocationCoordinate2D(latitude: (box.north + box.south) / 2, longitude: (box.west + box.east) / 2)
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        options.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: box.north - box.south,
                                                                                   longitudeDelta: box.east - box.west))
        let widthM = (box.east - box.west) * LocalFrame.metersPerDegree * cos(center.latitude * .pi / 180)
        let heightM = (box.north - box.south) * LocalFrame.metersPerDegree
        let k = maxPixels / max(widthM, heightM)
        options.scale = 2
        options.size = CGSize(width: (widthM * k / 2).rounded(), height: (heightM * k / 2).rounded())
        options.showsBuildings = false
        options.pointOfInterestFilter = .excludingAll
        let snapshotter = MKMapSnapshotter(options: options)
        let once = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<AerialPhoto?, Never>) in
            snapshotter.start(with: .main) { snapshot, _ in
                guard once.claim() else { return }
                guard let s = snapshot else { cont.resume(returning: nil); return }
                // Two known corners give the picture's linear map (Mercator is linear enough over 2 km).
                let a = CLLocationCoordinate2D(latitude: box.north, longitude: box.west)
                let b = CLLocationCoordinate2D(latitude: box.south, longitude: box.east)
                let pa = s.point(for: a), pb = s.point(for: b)
                guard abs(pb.x - pa.x) > 1, abs(pb.y - pa.y) > 1 else { cont.resume(returning: nil); return }
                let lngPerPt = (b.longitude - a.longitude) / Double(pb.x - pa.x)
                let latPerPt = (b.latitude - a.latitude) / Double(pb.y - pa.y)
                let size = s.image.size
                let nw = Coordinate(lat: a.latitude - Double(pa.y) * latPerPt, lng: a.longitude - Double(pa.x) * lngPerPt)
                let se = Coordinate(lat: a.latitude + Double(size.height - pa.y) * latPerPt,
                                    lng: a.longitude + Double(size.width - pa.x) * lngPerPt)
                cont.resume(returning: AerialPhoto(image: s.image, northWest: nw, southEast: se))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                if once.claim() { snapshotter.cancel(); cont.resume(returning: nil) }
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private var done = false
        func claim() -> Bool { if done { return false }; done = true; return true }
    }
}
