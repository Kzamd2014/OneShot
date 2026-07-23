import Foundation

enum SightReductionError: Error, Equatable {
    case insufficientSights(have: Int, need: Int)
    /// The chosen stars' circles of position are too close to parallel/coincident to
    /// intersect reliably (stars too close together in the sky) — ask the user to pick
    /// more spread-out stars rather than silently returning a garbage fix.
    case poorGeometry
}

/// One star sight reduced to a "circle of position": the observer lies somewhere on a
/// circle of the given angular radius (zenith distance, in degrees) centered at the
/// star's geographic position at the instant of the sight.
struct ReducedSight {
    let sightId: UUID
    let starName: String
    let geographicPosition: (latDeg: Double, lonDeg: Double)
    let zenithDistanceDeg: Double
}

/// Solves for observer (lat, lon) from 3+ star sights, using a full circle-of-position
/// multilateration — deliberately *not* the classical dead-reckoning "assumed
/// position + intercept" method, since that would require seeding the calculation
/// with a guessed position. Only altitude (via zenith distance) is used; azimuth
/// (compass bearing) is intentionally excluded from this solve. Compass/magnetometer
/// readings are noisy in practice, and confining their influence to aiming UX and
/// Vision-refinement roll correction (see `AttitudeService`/`StarCentroidRefiner`)
/// keeps that noise out of the actual position math. Do not "fix" this by adding
/// azimuth back in.
enum SightReductionSolver {

    static let minimumSights = 3

    static func solve(reducedSights: [ReducedSight]) throws -> PositionFix {
        guard reducedSights.count >= minimumSights else {
            throw SightReductionError.insufficientSights(have: reducedSights.count, need: minimumSights)
        }

        let seed = try initialSeed(from: reducedSights)
        let refined = try gaussNewtonRefine(seed: seed, sights: reducedSights)

        let residuals = reducedSights.map { sight -> SightResidual in
            let predictedDistDeg = SphericalGeometry.greatCircleDistanceDeg(
                lat1Deg: refined.latDeg, lon1Deg: refined.lonDeg,
                lat2Deg: sight.geographicPosition.latDeg, lon2Deg: sight.geographicPosition.lonDeg
            )
            let residualDeg = predictedDistDeg - sight.zenithDistanceDeg
            let residualNm = residualDeg * 60.0 // 1 arcminute of great-circle arc ~= 1 nm
            return SightResidual(sightId: sight.sightId, starName: sight.starName, residualNm: residualNm)
        }
        let rms = sqrt(residuals.map { $0.residualNm * $0.residualNm }.reduce(0, +) / Double(residuals.count))

        return PositionFix(
            solvedLatitudeDeg: refined.latDeg,
            solvedLongitudeDeg: refined.lonDeg,
            sightsUsed: reducedSights.count,
            perSightResiduals: residuals,
            rmsResidualNm: rms,
            computedAt: Date()
        )
    }

    /// Closed-form seed from the first two sights' circles (two circles on a sphere
    /// intersect at up to two points), disambiguated using the third sight — whichever
    /// candidate's distance to the third star's GP is closer to that sight's zenith
    /// distance wins.
    private static func initialSeed(from sights: [ReducedSight]) throws -> (latDeg: Double, lonDeg: Double) {
        let s1 = sights[0], s2 = sights[1]
        let v1 = SphericalGeometry.unitVector(latDeg: s1.geographicPosition.latDeg, lonDeg: s1.geographicPosition.lonDeg)
        let v2 = SphericalGeometry.unitVector(latDeg: s2.geographicPosition.latDeg, lonDeg: s2.geographicPosition.lonDeg)
        let d1 = SphericalGeometry.degToRad(s1.zenithDistanceDeg)
        let d2 = SphericalGeometry.degToRad(s2.zenithDistanceDeg)

        let c = v1.x * v2.x + v1.y * v2.y + v1.z * v2.z // v1 . v2
        let denom = 1 - c * c
        guard denom > 1e-6 else {
            // The two chosen stars are (nearly) coincident in the sky.
            throw SightReductionError.poorGeometry
        }

        let a = (cos(d1) - c * cos(d2)) / denom
        let b = (cos(d2) - c * cos(d1)) / denom
        let cross = (
            x: v1.y * v2.z - v1.z * v2.y,
            y: v1.z * v2.x - v1.x * v2.z,
            z: v1.x * v2.y - v1.y * v2.x
        )
        let crossMagSq = cross.x * cross.x + cross.y * cross.y + cross.z * cross.z
        let hSq = 1 - a * a - b * b - 2 * a * b * c
        guard crossMagSq > 1e-9, hSq >= -1e-6 else {
            throw SightReductionError.poorGeometry
        }
        let h = sqrt(max(0, hSq) / crossMagSq)

        func candidate(sign: Double) -> (x: Double, y: Double, z: Double) {
            (
                a * v1.x + b * v2.x + sign * h * cross.x,
                a * v1.y + b * v2.y + sign * h * cross.y,
                a * v1.z + b * v2.z + sign * h * cross.z
            )
        }
        let candidatePlus = candidate(sign: 1)
        let candidateMinus = candidate(sign: -1)

        guard sights.count >= 3 else {
            // Should not happen given `minimumSights == 3`, but fall back to the
            // "plus" candidate rather than crash if this is ever called with 2.
            let (lat, lon) = SphericalGeometry.latLon(fromUnitVector: candidatePlus)
            return (lat, lon)
        }

        let s3 = sights[2]
        func distanceErrorToThirdSight(_ v: (x: Double, y: Double, z: Double)) -> Double {
            let (lat, lon) = SphericalGeometry.latLon(fromUnitVector: v)
            let dist = SphericalGeometry.greatCircleDistanceDeg(
                lat1Deg: lat, lon1Deg: lon,
                lat2Deg: s3.geographicPosition.latDeg, lon2Deg: s3.geographicPosition.lonDeg
            )
            return abs(dist - s3.zenithDistanceDeg)
        }

        let chosen = distanceErrorToThirdSight(candidatePlus) <= distanceErrorToThirdSight(candidateMinus)
            ? candidatePlus : candidateMinus
        return SphericalGeometry.latLon(fromUnitVector: chosen)
    }

    /// Refines the seed by minimizing sum of squared residuals (great-circle distance
    /// to each star's GP, vs. that sight's zenith distance) across *all* sights, via
    /// Gauss-Newton with a numerical (finite-difference) Jacobian. A numerical Jacobian
    /// is deliberately used instead of hand-derived spherical-trig partial derivatives:
    /// much less error-prone to implement correctly, and trivially cheap at this scale
    /// (2 unknowns, a handful of sights, a few iterations).
    private static func gaussNewtonRefine(
        seed: (latDeg: Double, lonDeg: Double), sights: [ReducedSight]
    ) throws -> (latDeg: Double, lonDeg: Double) {
        var lat = seed.latDeg
        var lon = seed.lonDeg
        let epsilon = 1e-5 // degrees, for finite differences
        let maxIterations = 20

        func residuals(_ lat: Double, _ lon: Double) -> [Double] {
            sights.map { sight in
                SphericalGeometry.greatCircleDistanceDeg(
                    lat1Deg: lat, lon1Deg: lon,
                    lat2Deg: sight.geographicPosition.latDeg, lon2Deg: sight.geographicPosition.lonDeg
                ) - sight.zenithDistanceDeg
            }
        }

        for _ in 0..<maxIterations {
            let r0 = residuals(lat, lon)
            let rLatPlus = residuals(lat + epsilon, lon)
            let rLonPlus = residuals(lat, lon + epsilon)

            // Jacobian columns: d(residual)/d(lat), d(residual)/d(lon).
            let jLat = zip(rLatPlus, r0).map { ($0 - $1) / epsilon }
            let jLon = zip(rLonPlus, r0).map { ($0 - $1) / epsilon }

            // Normal equations for the 2x2 system J^T J delta = -J^T r0.
            var jtj00 = 0.0, jtj01 = 0.0, jtj11 = 0.0
            var jtr0 = 0.0, jtr1 = 0.0
            for i in 0..<r0.count {
                jtj00 += jLat[i] * jLat[i]
                jtj01 += jLat[i] * jLon[i]
                jtj11 += jLon[i] * jLon[i]
                jtr0 += jLat[i] * r0[i]
                jtr1 += jLon[i] * r0[i]
            }

            let det = jtj00 * jtj11 - jtj01 * jtj01
            guard abs(det) > 1e-12 else {
                throw SightReductionError.poorGeometry
            }

            let deltaLat = (-jtr0 * jtj11 + jtr1 * jtj01) / det
            let deltaLon = (-jtj00 * jtr1 + jtj01 * jtr0) / det

            lat += deltaLat
            lon += deltaLon

            if abs(deltaLat) < 1e-8 && abs(deltaLon) < 1e-8 {
                break
            }
        }

        return (lat, SphericalGeometry.normalizeDegMinus180to180(lon))
    }
}
