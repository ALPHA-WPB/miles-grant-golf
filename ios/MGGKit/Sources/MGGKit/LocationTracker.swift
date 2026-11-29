import Foundation
import CoreLocation
import Observation

/// GPS for both apps. Publishes the latest fix as a `Coordinate` plus its accuracy.
@MainActor
@Observable
public final class LocationTracker: NSObject, CLLocationManagerDelegate {
    public private(set) var coordinate: Coordinate?
    public private(set) var accuracyMeters: Double?
    public private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 1
        authorization = manager.authorizationStatus
    }

    public var isOnCourse: Bool { coordinate.map(Course.isOnCourse) ?? false }

    public func start() {
        #if !os(macOS)
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        #endif
        manager.startUpdatingLocation()
    }

    public func stop() { manager.stopUpdatingLocation() }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        let c = Coordinate(lat: loc.coordinate.latitude, lng: loc.coordinate.longitude)
        let acc = loc.horizontalAccuracy
        Task { @MainActor in
            self.coordinate = c
            self.accuracyMeters = acc
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if status != .notDetermined && status != .denied && status != .restricted { self.manager.startUpdatingLocation() }
        }
    }
}
