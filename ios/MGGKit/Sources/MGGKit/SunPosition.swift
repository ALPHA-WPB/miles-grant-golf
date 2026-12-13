import Foundation

/// Where the sun is in the sky at a place and time (NOAA's low-precision formulas, about 0.5 degrees), for the 3D
/// course's light and shadows.
public enum SunPosition {
    /// Degrees: azimuth clockwise from true north, elevation above the horizon.
    public static func at(lat: Double, lng: Double, date: Date) -> (azimuth: Double, elevation: Double) {
        let rad = Double.pi / 180
        let jd = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let n = jd - 2_451_545.0
        let L = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let g = ((357.528 + 0.9856003 * n).truncatingRemainder(dividingBy: 360)) * rad
        let lambda = (L + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let eps = (23.439 - 0.0000004 * n) * rad
        let ra = atan2(cos(eps) * sin(lambda), cos(lambda))
        let dec = asin(sin(eps) * sin(lambda))
        let gmst = (18.697374558 + 24.06570982441908 * n).truncatingRemainder(dividingBy: 24)
        let lst = (gmst * 15 + lng) * rad
        let ha = lst - ra
        let phi = lat * rad
        let el = asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(ha))
        let az = atan2(-sin(ha), tan(dec) * cos(phi) - sin(phi) * cos(ha))
        var azDeg = az / rad
        if azDeg < 0 { azDeg += 360 }
        return (azDeg, el / rad)
    }

    /// The light for the 3D course: the real sun while it is well up; otherwise (dawn, dusk, night) a pleasant
    /// mid-morning sun from the south-east, so the course never goes dark or gets endless shadows.
    public static func light(lat: Double, lng: Double, date: Date) -> (azimuth: Double, elevation: Double) {
        let s = at(lat: lat, lng: lng, date: date)
        if s.elevation < 8 { return (140, 45) }
        return (s.azimuth, max(18, s.elevation))
    }
}
