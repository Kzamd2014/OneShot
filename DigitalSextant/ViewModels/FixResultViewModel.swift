import Foundation

@MainActor
final class FixResultViewModel: ObservableObject {
    @Published private(set) var fix: PositionFix?
    @Published private(set) var isComputing = false
    @Published var errorMessage: String?

    private let locationService: LocationService

    init(locationService: LocationService = LocationService()) {
        self.locationService = locationService
    }

    func computeFix(from sights: [Sight]) async {
        isComputing = true
        defer { isComputing = false }
        errorMessage = nil

        let reducedSights: [ReducedSight] = sights.compactMap { sight in
            guard let star = StarCatalogRepository.shared.star(withId: sight.starId) else { return nil }
            let gp = EphemerisService.geographicPosition(of: star, at: sight.captureDate)
            // refinedAltitudeDeg already includes refraction correction (see Sight.swift).
            let zenithDistance = 90.0 - sight.bestAltitudeDeg
            return ReducedSight(sightId: sight.id, starName: star.name, geographicPosition: gp, zenithDistanceDeg: zenithDistance)
        }

        do {
            var result = try SightReductionSolver.solve(reducedSights: reducedSights)

            locationService.requestAuthorizationIfNeeded()
            if let gpsCoordinate = await locationService.requestGroundTruthLocation() {
                result.gpsComparisonLatitudeDeg = gpsCoordinate.latitude
                result.gpsComparisonLongitudeDeg = gpsCoordinate.longitude
            }

            fix = result
        } catch SightReductionError.insufficientSights(let have, let need) {
            errorMessage = "Need at least \(need) sights to compute a fix (have \(have))."
        } catch SightReductionError.poorGeometry {
            errorMessage = "Those stars are too close together in the sky for a reliable fix — pick stars spread further apart in azimuth and try again."
        } catch {
            errorMessage = "Couldn't compute a fix: \(error.localizedDescription)"
        }
    }
}
