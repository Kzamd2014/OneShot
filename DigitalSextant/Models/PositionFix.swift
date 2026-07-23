import Foundation

/// Residual (in nautical miles) between one sight's observed zenith distance and the
/// zenith distance implied by the solved position — a per-sight quality indicator.
struct SightResidual: Identifiable, Equatable {
    var id: UUID { sightId }
    let sightId: UUID
    let starName: String
    let residualNm: Double
}

/// The result of running `SightReductionSolver` on a session's sights.
struct PositionFix: Equatable {
    let solvedLatitudeDeg: Double
    let solvedLongitudeDeg: Double
    let sightsUsed: Int
    let perSightResiduals: [SightResidual]
    let rmsResidualNm: Double
    let computedAt: Date

    /// Filled in by `FixResultViewModel` after a fresh CoreLocation reading, purely
    /// for ground-truth comparison. Never fed back into the solver.
    var gpsComparisonLatitudeDeg: Double?
    var gpsComparisonLongitudeDeg: Double?

    /// Great-circle distance (nautical miles) between the solved fix and the GPS
    /// ground truth, if available.
    var distanceFromGpsNm: Double? {
        guard let gpsLat = gpsComparisonLatitudeDeg, let gpsLon = gpsComparisonLongitudeDeg else {
            return nil
        }
        return SphericalGeometry.greatCircleDistanceNm(
            lat1Deg: solvedLatitudeDeg, lon1Deg: solvedLongitudeDeg,
            lat2Deg: gpsLat, lon2Deg: gpsLon
        )
    }
}
