import XCTest
@testable import DigitalSextant

final class SightReductionSolverTests: XCTestCase {

    /// Synthetic star GPs, deliberately spread across azimuth from the true observer
    /// position so the fix geometry is well-conditioned. These are NOT real star
    /// positions — hardcoded purely to exercise the solver in isolation from
    /// `EphemerisService`.
    private let trueObserver = (latDeg: 37.0, lonDeg: -122.0) // roughly San Francisco
    private let syntheticGPs: [(name: String, latDeg: Double, lonDeg: Double)] = [
        ("StarA", 20.0, -100.0),
        ("StarB", 10.0, -160.0),
        ("StarC", 50.0, -40.0),
        ("StarD", -5.0, -110.0),
    ]

    private func noiselessReducedSights(count: Int = 3) -> [ReducedSight] {
        syntheticGPs.prefix(count).map { gp in
            let zenithDistance = SphericalGeometry.greatCircleDistanceDeg(
                lat1Deg: trueObserver.latDeg, lon1Deg: trueObserver.lonDeg,
                lat2Deg: gp.latDeg, lon2Deg: gp.lonDeg
            )
            return ReducedSight(
                sightId: UUID(), starName: gp.name,
                geographicPosition: (gp.latDeg, gp.lonDeg), zenithDistanceDeg: zenithDistance
            )
        }
    }

    func testNoiselessThreeStarFixRecoversTruePosition() throws {
        let fix = try SightReductionSolver.solve(reducedSights: noiselessReducedSights(count: 3))
        XCTAssertEqual(fix.solvedLatitudeDeg, trueObserver.latDeg, accuracy: 0.001)
        XCTAssertEqual(fix.solvedLongitudeDeg, trueObserver.lonDeg, accuracy: 0.001)
        XCTAssertEqual(fix.rmsResidualNm, 0, accuracy: 0.01)
    }

    func testNoiselessFourStarFixRecoversTruePosition() throws {
        let fix = try SightReductionSolver.solve(reducedSights: noiselessReducedSights(count: 4))
        XCTAssertEqual(fix.solvedLatitudeDeg, trueObserver.latDeg, accuracy: 0.001)
        XCTAssertEqual(fix.solvedLongitudeDeg, trueObserver.lonDeg, accuracy: 0.001)
    }

    /// Small randomized noise on zenith distances (simulating sensor error) should
    /// still recover a position within a bounded tolerance. Documents the expected
    /// order of magnitude rather than asserting a hard bound tuned to one lucky seed.
    func testNoisyFixStaysWithinBoundedTolerance() throws {
        var maxErrorNm = 0.0
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<20 {
            let noisySights = noiselessReducedSights(count: 4).map { sight -> ReducedSight in
                let noiseDeg = Double.random(in: -2.0...2.0, using: &rng) / 60.0 // +/- 2 arcmin
                return ReducedSight(
                    sightId: sight.sightId, starName: sight.starName,
                    geographicPosition: sight.geographicPosition,
                    zenithDistanceDeg: sight.zenithDistanceDeg + noiseDeg
                )
            }
            let fix = try SightReductionSolver.solve(reducedSights: noisySights)
            let errorNm = SphericalGeometry.greatCircleDistanceNm(
                lat1Deg: fix.solvedLatitudeDeg, lon1Deg: fix.solvedLongitudeDeg,
                lat2Deg: trueObserver.latDeg, lon2Deg: trueObserver.lonDeg
            )
            maxErrorNm = max(maxErrorNm, errorNm)
        }
        // +/-2 arcmin of zenith-distance noise should stay within roughly 10 nm for
        // this well-spread 4-star geometry; log the actual worst case for tuning.
        XCTAssertLessThan(maxErrorNm, 10.0, "Worst-case recovered-position error across 20 noisy trials: \(maxErrorNm) nm")
    }

    func testFewerThanThreeSightsThrowsInsufficientSights() {
        XCTAssertThrowsError(try SightReductionSolver.solve(reducedSights: noiselessReducedSights(count: 2))) { error in
            XCTAssertEqual(error as? SightReductionError, .insufficientSights(have: 2, need: 3))
        }
    }

    /// Two nearly-coincident stars produce near-parallel circles of position, which
    /// should be detected as poor geometry rather than silently returning garbage.
    func testClusteredStarsThrowPoorGeometry() {
        let clusteredSights: [ReducedSight] = [
            ReducedSight(sightId: UUID(), starName: "StarA", geographicPosition: (20.0, -100.0), zenithDistanceDeg: 30.0),
            ReducedSight(sightId: UUID(), starName: "StarA-clone", geographicPosition: (20.0001, -100.0001), zenithDistanceDeg: 30.0),
            ReducedSight(sightId: UUID(), starName: "StarC", geographicPosition: (50.0, -40.0), zenithDistanceDeg: 40.0),
        ]
        XCTAssertThrowsError(try SightReductionSolver.solve(reducedSights: clusteredSights)) { error in
            XCTAssertEqual(error as? SightReductionError, .poorGeometry)
        }
    }
}
