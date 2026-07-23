import SwiftUI

struct SightSessionView: View {
    @ObservedObject var session: SightSessionViewModel

    var body: some View {
        List {
            if session.sights.isEmpty {
                Text("No sights yet — go back and capture at least 3 stars, spread across different compass bearings.")
                    .foregroundStyle(.secondary)
            }

            ForEach(session.sights) { sight in
                VStack(alignment: .leading) {
                    Text(StarCatalogRepository.shared.star(withId: sight.starId)?.name ?? sight.starId)
                        .font(.headline)
                    Text(String(
                        format: "alt %.2f°  az %.2f°  %@",
                        sight.refinedAltitudeDeg, sight.refinedAzimuthDeg,
                        sight.centroidConfidence == .refined ? "(refined)" : "(raw fallback)"
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .onDelete { indices in
                for index in indices {
                    session.removeSight(session.sights[index])
                }
            }

            if session.sights.count >= 2 {
                Text(String(format: "Azimuth spread: %.0f°", session.azimuthSpreadDeg))
                    .font(.caption)
                    .foregroundStyle(session.azimuthSpreadDeg < 60 ? .orange : .secondary)
            }

            if session.canComputeFix {
                NavigationLink("Compute position fix") {
                    FixResultView(session: session)
                }
                .font(.headline)
            } else {
                Text("Need \(SightReductionSolver.minimumSights - session.sights.count) more sight(s) to compute a fix.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Session")
        .toolbar {
            if !session.sights.isEmpty {
                EditButton()
            }
        }
    }
}
