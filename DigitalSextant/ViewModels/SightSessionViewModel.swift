import Foundation

/// Holds the current in-memory sighting session. Deliberately not persisted across
/// app launches — an explicit MVP scope cut ("no trip logging"). A background/kill
/// mid-session loses progress; acceptable for a teaching app, but worth a cheap
/// autosave if this becomes annoying in practice.
@MainActor
final class SightSessionViewModel: ObservableObject {
    @Published private(set) var sights: [Sight] = []

    var canComputeFix: Bool {
        sights.count >= SightReductionSolver.minimumSights
    }

    func addSight(_ sight: Sight) {
        sights.append(sight)
    }

    func removeSight(_ sight: Sight) {
        sights.removeAll { $0.id == sight.id }
    }

    func clear() {
        sights.removeAll()
    }

    /// Azimuth spread of the current sights, in degrees — a cheap proxy for fix
    /// geometry quality (near-parallel circles from clustered stars make for an
    /// ill-conditioned, noise-amplifying fix, the same idea as GPS DOP).
    var azimuthSpreadDeg: Double {
        guard sights.count >= 2 else { return 0 }
        let azimuths = sights.map { $0.refinedAzimuthDeg }.sorted()
        var maxGap = 0.0
        for i in 0..<azimuths.count {
            let next = azimuths[(i + 1) % azimuths.count]
            let gap = (i + 1 < azimuths.count) ? next - azimuths[i] : (360 - azimuths[i] + next)
            maxGap = max(maxGap, gap)
        }
        return 360 - maxGap // the spread is "everything except the largest empty gap"
    }
}
