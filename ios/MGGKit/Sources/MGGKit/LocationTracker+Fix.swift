import Foundation
import CoreLocation

public extension LocationTracker {
    /// Where the golfer is for a one-off answer (Siri "How far to the green"), which may run with the app
    /// just launched in the background: the live fix if there is one, else GPS for up to `timeout`, else the
    /// system's last fix if it is under two minutes old. Nil means measure from the tee.
    func spotForIntent(timeout: Duration = .seconds(3)) async -> Coordinate? {
        if let coordinate { return coordinate }
        start()
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
            if let coordinate { return coordinate }
        }
        if let last = CLLocationManager().location, last.horizontalAccuracy >= 0,
           -last.timestamp.timeIntervalSinceNow < 120 {
            return Coordinate(lat: last.coordinate.latitude, lng: last.coordinate.longitude)
        }
        return nil
    }
}
