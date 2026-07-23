import Foundation

/// Computes where a fixed star is, astronomically, at a given UTC instant: its
/// Greenwich Hour Angle and geographic (sub-stellar) position, plus the predicted
/// altitude/azimuth from a given observer position (used by the star picker, not by
/// the solver).
///
/// Deliberately scoped to fixed stars only (no Sun/Moon/planets) — that sidesteps a
/// full solar-system ephemeris model (VSOP87 etc.) and semi-diameter/parallax
/// corrections entirely. Fixed-star RA/Dec also don't need continuous updating: they
/// only drift via precession (~50.3"/year), which is *not* corrected here. From J2000
/// to the mid-2020s that's roughly 0.3-0.4 degrees of drift depending on declination —
/// small, but not zero, and worth revisiting once on-device sensor noise (which likely
/// dominates the error budget) is characterized.
enum EphemerisService {

    /// Julian Date for a given UTC instant. JD 2451545.0 == 2000-01-01T12:00:00Z exactly.
    static func julianDate(from date: Date) -> Double {
        // Standard Gregorian-calendar-to-JD conversion, valid for any modern date.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let comps = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date
        )
        let year = Double(comps.year!)
        let month = Double(comps.month!)
        let day = Double(comps.day!)
        let dayFraction = (Double(comps.hour!) + Double(comps.minute!) / 60.0
            + (Double(comps.second!) + Double(comps.nanosecond!) / 1e9) / 3600.0) / 24.0

        var y = year
        var m = month
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(y / 100.0)
        let b = 2 - a + floor(a / 4.0)
        let jd0 = floor(365.25 * (y + 4716.0)) + floor(30.6001 * (m + 1.0)) + day + b - 1524.5
        return jd0 + dayFraction
    }

    /// Greenwich Mean Sidereal Time, in degrees [0, 360), via the standard Meeus
    /// formula (Astronomical Algorithms, ch. 12). This directly gives the GHA of the
    /// First Point of Aries, so no assumed observer longitude is needed anywhere
    /// upstream of this — important, since this app deliberately avoids seeding any
    /// calculation with a guessed position.
    static func greenwichMeanSiderealTimeDegrees(at date: Date) -> Double {
        let jd = julianDate(from: date)
        let t = (jd - 2451545.0) / 36525.0
        let gmst = 280.46061837
            + 360.98564736629 * (jd - 2451545.0)
            + 0.000387933 * t * t
            - (t * t * t) / 38710000.0
        return SphericalGeometry.normalizeDeg0to360(gmst)
    }

    /// Greenwich Hour Angle of a star (degrees, [0, 360)) at a given UTC instant.
    static func greenwichHourAngleDegrees(of star: Star, at date: Date) -> Double {
        let gmst = greenwichMeanSiderealTimeDegrees(at: date)
        let raDeg = star.raJ2000Hours * 15.0
        return SphericalGeometry.normalizeDeg0to360(gmst - raDeg)
    }

    /// The star's geographic position (sub-stellar point) at a given UTC instant:
    /// the point on Earth directly beneath the star. `SightReductionSolver` treats
    /// each sight as "observer lies on a circle of this radius, centered here."
    static func geographicPosition(of star: Star, at date: Date) -> (latDeg: Double, lonDeg: Double) {
        let gha = greenwichHourAngleDegrees(of: star, at: date)
        // GHA is measured westward from Greenwich; longitude is east-positive.
        let lon = SphericalGeometry.normalizeDegMinus180to180(-gha)
        return (star.decJ2000Deg, lon)
    }

    /// Predicted altitude/azimuth of a star from a given observer position at a given
    /// instant. Used only by the star picker (to show what's currently above the
    /// horizon) — never fed into the position solver.
    static func predictedAltitudeAzimuth(
        of star: Star, observerLatDeg: Double, observerLonDeg: Double, at date: Date
    ) -> (altitudeDeg: Double, azimuthDeg: Double) {
        let gha = greenwichHourAngleDegrees(of: star, at: date)
        let lha = SphericalGeometry.degToRad(SphericalGeometry.normalizeDeg0to360(gha + observerLonDeg))
        let lat = SphericalGeometry.degToRad(observerLatDeg)
        let dec = SphericalGeometry.degToRad(star.decJ2000Deg)

        let sinAlt = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(lha)
        let alt = asin(max(-1.0, min(1.0, sinAlt)))

        // atan2 form (avoids dividing by cos(alt), which is zero at the zenith).
        let az = atan2(-sin(lha) * cos(dec), cos(lat) * sin(dec) - sin(lat) * cos(dec) * cos(lha))
        return (
            SphericalGeometry.radToDeg(alt),
            SphericalGeometry.normalizeDeg0to360(SphericalGeometry.radToDeg(az))
        )
    }

    /// Atmospheric refraction correction (Bennett's formula, 1982) for an *apparent*
    /// altitude, in degrees. Returns the corrected (true) altitude. No dip-of-horizon
    /// or semi-diameter correction is applied — dip corrects for sighting a visible
    /// sea horizon, but our altitude reference is CoreMotion's gravity-defined local
    /// level (the true astronomical horizon); semi-diameter doesn't apply to fixed
    /// stars (point sources), only to the Sun/Moon, which this app excludes.
    static func applyRefractionCorrection(apparentAltitudeDeg: Double) -> Double {
        let h = apparentAltitudeDeg
        let rArcmin = 1.0 / tan(SphericalGeometry.degToRad(h + 7.31 / (h + 4.4)))
        return h - rArcmin / 60.0
    }
}
