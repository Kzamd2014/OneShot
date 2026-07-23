import Foundation

/// Confidence level of the Vision-based centroid refinement for a captured sight.
enum CentroidConfidence: String, Codable, Equatable {
    /// A single bright blob was found and used to refine the raw attitude reading.
    case refined
    /// No usable bright blob was found (or the result was ambiguous); the sight falls
    /// back to the raw CoreMotion attitude reading, unrefined.
    case rawFallback
}

/// One observation of a star: a photo paired with the device's attitude and the
/// precise UTC instant of capture. `SightReductionSolver` consumes the *corrected*
/// altitude of a set of sights (see its doc comment for why azimuth isn't used there).
struct Sight: Codable, Identifiable, Equatable {
    let id: UUID
    let starId: String
    let captureDate: Date

    /// Raw device-attitude reading from `AttitudeService` at capture time.
    let rawAltitudeDeg: Double
    let rawAzimuthDeg: Double

    /// Vision-refined reading, if centroid detection succeeded (falls back to the raw
    /// values, via `centroidConfidence == .rawFallback`, rather than blocking capture).
    /// `refinedAltitudeDeg` already has atmospheric refraction correction applied
    /// (see `EphemerisService.applyRefractionCorrection`) — it is true altitude, ready
    /// to feed directly into `SightReductionSolver`'s zenith-distance calculation.
    /// Don't apply refraction correction to it again downstream.
    let refinedAltitudeDeg: Double
    let refinedAzimuthDeg: Double
    let centroidConfidence: CentroidConfidence

    /// Sandbox-relative path to the captured photo (not written to the Photos library).
    let photoFileURL: URL

    init(
        id: UUID = UUID(),
        starId: String,
        captureDate: Date,
        rawAltitudeDeg: Double,
        rawAzimuthDeg: Double,
        refinedAltitudeDeg: Double,
        refinedAzimuthDeg: Double,
        centroidConfidence: CentroidConfidence,
        photoFileURL: URL
    ) {
        self.id = id
        self.starId = starId
        self.captureDate = captureDate
        self.rawAltitudeDeg = rawAltitudeDeg
        self.rawAzimuthDeg = rawAzimuthDeg
        self.refinedAltitudeDeg = refinedAltitudeDeg
        self.refinedAzimuthDeg = refinedAzimuthDeg
        self.centroidConfidence = centroidConfidence
        self.photoFileURL = photoFileURL
    }

    /// The altitude actually used downstream by the solver: refined when available,
    /// raw attitude otherwise.
    var bestAltitudeDeg: Double {
        refinedAltitudeDeg
    }
}
