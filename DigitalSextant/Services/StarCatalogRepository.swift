import Foundation

enum StarCatalogError: Error {
    case resourceNotFound
}

/// Loads the bundled `StarCatalog.json` once at launch. The catalog data is the
/// traditional ~57-58 navigational stars (Nautical Almanac / Pub. 249 list),
/// transcribed from memory during this app's initial build — treat the RA/Dec/
/// magnitude values as approximate (good to roughly the nearest arcminute) and
/// verify against an authoritative source (current Nautical Almanac, the Astronomical
/// Almanac, or a standard catalog like the Yale Bright Star Catalogue) before relying
/// on them for anything beyond this teaching app's own demonstration purposes.
final class StarCatalogRepository {
    static let shared = StarCatalogRepository()

    private(set) var stars: [Star] = []

    private init() {
        do {
            stars = try Self.loadCatalog()
        } catch {
            assertionFailure("Failed to load StarCatalog.json: \(error)")
            stars = []
        }
    }

    private static func loadCatalog() throws -> [Star] {
        guard let url = Bundle.main.url(forResource: "StarCatalog", withExtension: "json") else {
            throw StarCatalogError.resourceNotFound
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([Star].self, from: data)
    }

    func star(withId id: String) -> Star? {
        stars.first { $0.id == id }
    }
}
