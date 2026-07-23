import Foundation

/// A fixed star from the bundled navigational star catalog.
///
/// RA/Dec are J2000.0 epoch coordinates. Precession since J2000 (a few tenths of a
/// degree by the mid-2020s) is deliberately not corrected for in this MVP — see
/// `EphemerisService` for why that's an acceptable simplification here.
struct Star: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let bayer: String
    let raJ2000Hours: Double
    let decJ2000Deg: Double
    let magnitude: Double
}
