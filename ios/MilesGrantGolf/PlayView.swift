import SwiftUI
import MapKit
import MGGKit

// The old Play screen was replaced by PlayScreen.swift (website layout, full-screen 3D).

extension Coordinate {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
}
