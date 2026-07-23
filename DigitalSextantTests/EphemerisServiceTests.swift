import XCTest
@testable import DigitalSextant

final class EphemerisServiceTests: XCTestCase {

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: comps)!
    }

    /// Self-consistent check: JD 2451545.0 == 2000-01-01T12:00:00Z exactly, by definition.
    func testJulianDateAtJ2000Epoch() {
        let epoch = utcDate(2000, 1, 1, 12, 0, 0)
        XCTAssertEqual(EphemerisService.julianDate(from: epoch), 2451545.0, accuracy: 1e-6)
    }

    /// Self-consistent check: at the J2000.0 instant, GMST falls directly out of the
    /// formula's own constant term (280.46061837 degrees), so this is really a check
    /// that the formula was transcribed without a sign/typo error in that constant.
    func testGreenwichMeanSiderealTimeAtJ2000Epoch() {
        let epoch = utcDate(2000, 1, 1, 12, 0, 0)
        XCTAssertEqual(EphemerisService.greenwichMeanSiderealTimeDegrees(at: epoch), 280.46061837, accuracy: 1e-6)
    }

    /// Self-consistency check on the formula's rate-of-change coefficient: GMST
    /// advances by ~360.9856 degrees per UTC solar day (a sidereal day is a few
    /// minutes shorter than a solar day). This isn't an independent oracle, but it
    /// does catch gross transcription errors in that coefficient (e.g. a misplaced
    /// decimal or a sign flip), independent of the epoch-constant check above.
    func testGreenwichMeanSiderealTimeAdvancesBySiderealRateOverOneDay() {
        let day1 = utcDate(2026, 3, 15, 0, 0, 0)
        let day2 = utcDate(2026, 3, 16, 0, 0, 0)
        let gmst1 = EphemerisService.greenwichMeanSiderealTimeDegrees(at: day1)
        let gmst2 = EphemerisService.greenwichMeanSiderealTimeDegrees(at: day2)
        let delta = SphericalGeometry.normalizeDeg0to360(gmst2 - gmst1)
        XCTAssertEqual(delta, 0.9856, accuracy: 0.01)
    }

    /// No-oracle sanity check: Polaris sits within about a degree of the north
    /// celestial pole, so its predicted altitude from any observer in the northern
    /// hemisphere approximately equals that observer's latitude, at any time.
    func testPolarisAltitudeApproximatesObserverLatitude() {
        guard let polaris = testCatalog.first(where: { $0.id == "polaris" }) else {
            return XCTFail("Polaris missing from test catalog")
        }
        let testLatitudes = [10.0, 37.0, 51.5]
        for lat in testLatitudes {
            let prediction = EphemerisService.predictedAltitudeAzimuth(
                of: polaris, observerLatDeg: lat, observerLonDeg: -20.0, at: utcDate(2026, 7, 22, 3, 0, 0)
            )
            XCTAssertEqual(prediction.altitudeDeg, lat, accuracy: 1.0, "Polaris altitude should approximate latitude \(lat)")
        }
    }

    // MARK: - TODO before relying on this in production

    /// TODO(dev, before trusting real sights): this suite intentionally omits a
    /// cross-check of GHA/GMST against an independent oracle for arbitrary dates,
    /// because no such oracle was available in the environment this test file was
    /// authored in. Before trusting real star sights, compute 2-3 independent
    /// reference values (e.g. via `astropy.time.Time(...).sidereal_time('mean',
    /// 'greenwich')`, or the USNO sidereal time calculator) for specific UTC
    /// datetimes and add a test asserting `greenwichMeanSiderealTimeDegrees(at:)`
    /// matches within ~0.01 degrees.
    func testGreenwichMeanSiderealTimeAgainstIndependentOracle() throws {
        throw XCTSkip("Fill in a real independent-oracle reference value before enabling — see TODO above.")
    }

    private var testCatalog: [Star] {
        StarCatalogRepository.shared.stars
    }
}
