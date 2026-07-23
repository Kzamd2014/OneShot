import CoreLocation
import Foundation

/// CoreLocation's role in this app is intentionally narrow: a rough fix to filter/sort
/// the star picker by current visibility, and one fresh high-accuracy reading at the
/// end purely as ground truth for comparison against the computed celestial fix.
/// It is never fed into `SightReductionSolver`.
/// NOTE: assumes `requestRoughLocation()` and `requestGroundTruthLocation()` are never
/// in flight at the same time (true in this app: the star picker and fix-result
/// screens aren't shown concurrently) — a real concurrent-request scheduler is more
/// than this MVP needs.
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var roughLocationContinuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var groundTruthContinuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    override init() {
        super.init()
        manager.delegate = self
    }

    func requestAuthorizationIfNeeded() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Coarse, fast location for the star-picker's "what's up right now" filter.
    func requestRoughLocation() async -> CLLocationCoordinate2D? {
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return await withCheckedContinuation { continuation in
            roughLocationContinuation = continuation
            manager.requestLocation()
        }
    }

    /// One high-accuracy fix, used solely as ground truth to compare against the
    /// computed celestial fix on the results screen.
    func requestGroundTruthLocation() async -> CLLocationCoordinate2D? {
        manager.desiredAccuracy = kCLLocationAccuracyBest
        return await withCheckedContinuation { continuation in
            groundTruthContinuation = continuation
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        roughLocationContinuation?.resume(returning: coordinate)
        roughLocationContinuation = nil
        groundTruthContinuation?.resume(returning: coordinate)
        groundTruthContinuation = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        roughLocationContinuation?.resume(returning: nil)
        roughLocationContinuation = nil
        groundTruthContinuation?.resume(returning: nil)
        groundTruthContinuation = nil
    }
}
