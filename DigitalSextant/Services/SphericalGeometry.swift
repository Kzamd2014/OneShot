import Foundation

/// Pure spherical-trigonometry helpers shared by `SightReductionSolver` and
/// `PositionFix`. Uses a spherical-Earth approximation (mean radius), not the WGS84
/// ellipsoid — roughly 0.3% distance error, small compared to the sensor noise this
/// app expects on real hardware.
enum SphericalGeometry {
    static let earthRadiusKm = 6371.0
    static let kmPerNauticalMile = 1.852

    static func degToRad(_ d: Double) -> Double { d * .pi / 180.0 }
    static func radToDeg(_ r: Double) -> Double { r * 180.0 / .pi }

    /// Great-circle angular separation (in degrees) between two lat/lon points, via the
    /// spherical law of cosines. Clamps the cosine argument to [-1, 1] to guard against
    /// floating-point overshoot for antipodal/coincident points.
    static func greatCircleDistanceDeg(lat1Deg: Double, lon1Deg: Double, lat2Deg: Double, lon2Deg: Double) -> Double {
        let lat1 = degToRad(lat1Deg), lat2 = degToRad(lat2Deg)
        let dLon = degToRad(lon2Deg - lon1Deg)
        let cosD = sin(lat1) * sin(lat2) + cos(lat1) * cos(lat2) * cos(dLon)
        return radToDeg(acos(max(-1.0, min(1.0, cosD))))
    }

    static func greatCircleDistanceNm(lat1Deg: Double, lon1Deg: Double, lat2Deg: Double, lon2Deg: Double) -> Double {
        let distDeg = greatCircleDistanceDeg(lat1Deg: lat1Deg, lon1Deg: lon1Deg, lat2Deg: lat2Deg, lon2Deg: lon2Deg)
        return distDeg * (earthRadiusKm * .pi / 180.0) / kmPerNauticalMile
    }

    /// Unit vector (ECEF-like, Earth-centered) for a lat/lon point on the unit sphere.
    static func unitVector(latDeg: Double, lonDeg: Double) -> (x: Double, y: Double, z: Double) {
        let lat = degToRad(latDeg), lon = degToRad(lonDeg)
        return (cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
    }

    /// Lat/lon (degrees) recovered from a unit vector produced by `unitVector`.
    static func latLon(fromUnitVector v: (x: Double, y: Double, z: Double)) -> (latDeg: Double, lonDeg: Double) {
        let lat = asin(max(-1.0, min(1.0, v.z)))
        let lon = atan2(v.y, v.x)
        return (radToDeg(lat), radToDeg(lon))
    }

    static func normalizeDeg0to360(_ d: Double) -> Double {
        var x = d.truncatingRemainder(dividingBy: 360.0)
        if x < 0 { x += 360.0 }
        return x
    }

    static func normalizeDegMinus180to180(_ d: Double) -> Double {
        var x = normalizeDeg0to360(d)
        if x > 180.0 { x -= 360.0 }
        return x
    }
}
