import CoreLocation
import Foundation

struct VisibleStar: Identifiable {
    var id: String { star.id }
    let star: Star
    let predictedAltitudeDeg: Double
    let predictedAzimuthDeg: Double
}

/// Drives the star picker: shows which navigational stars are currently above the
/// horizon for a rough location, so the user has a convenient shortlist to choose
/// from rather than scanning the whole 58-star catalog. This predicted alt/az is a
/// convenience for the picker UI only — it is never fed into the position solve,
/// which relies solely on what `AttitudeService`/`StarCentroidRefiner` actually
/// measure at the moment of each real sight.
@MainActor
final class StarPickerViewModel: ObservableObject {
    @Published private(set) var visibleStars: [VisibleStar] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let locationService: LocationService

    init(locationService: LocationService = LocationService()) {
        self.locationService = locationService
    }

    func loadVisibleStars() async {
        isLoading = true
        defer { isLoading = false }

        locationService.requestAuthorizationIfNeeded()
        guard let coordinate = await locationService.requestRoughLocation() else {
            errorMessage = "Couldn't get a rough location to determine which stars are up right now."
            visibleStars = []
            return
        }

        let now = Date()
        let candidates = StarCatalogRepository.shared.stars.compactMap { star -> VisibleStar? in
            let prediction = EphemerisService.predictedAltitudeAzimuth(
                of: star, observerLatDeg: coordinate.latitude, observerLonDeg: coordinate.longitude, at: now
            )
            guard prediction.altitudeDeg > 5 else { return nil } // small margin above the true horizon
            return VisibleStar(star: star, predictedAltitudeDeg: prediction.altitudeDeg, predictedAzimuthDeg: prediction.azimuthDeg)
        }

        visibleStars = candidates.sorted { $0.star.magnitude < $1.star.magnitude }
    }
}
