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

    /// Keeps GPS running while the app is in the background (iPhone, during a round, so the Lock Screen
    /// Live Activity's yardage follows you). Needs `UIBackgroundModes` = `location` in the app's Info.plist.
    public func keepRunningInBackground(_ on: Bool) {
        #if os(iOS)
        guard manager.allowsBackgroundLocationUpdates != on else { return }
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
        manager.pausesLocationUpdatesAutomatically = !on
        #endif
    }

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
