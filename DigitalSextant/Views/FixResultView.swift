import SwiftUI

struct FixResultView: View {
    @ObservedObject var session: SightSessionViewModel
    @StateObject private var viewModel = FixResultViewModel()

    var body: some View {
        List {
            if viewModel.isComputing {
                ProgressView("Computing fix…")
            } else if let errorMessage = viewModel.errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            } else if let fix = viewModel.fix {
                Section("Celestial fix") {
                    LabeledContent("Latitude", value: formattedCoordinate(fix.solvedLatitudeDeg, positiveSuffix: "N", negativeSuffix: "S"))
                    LabeledContent("Longitude", value: formattedCoordinate(fix.solvedLongitudeDeg, positiveSuffix: "E", negativeSuffix: "W"))
                    LabeledContent("Sights used", value: "\(fix.sightsUsed)")
                    LabeledContent("Fit quality (RMS)", value: String(format: "%.1f nm", fix.rmsResidualNm))
                }

                if let distance = fix.distanceFromGpsNm,
                   let gpsLat = fix.gpsComparisonLatitudeDeg, let gpsLon = fix.gpsComparisonLongitudeDeg {
                    Section("GPS ground truth (for comparison only)") {
                        LabeledContent("Latitude", value: formattedCoordinate(gpsLat, positiveSuffix: "N", negativeSuffix: "S"))
                        LabeledContent("Longitude", value: formattedCoordinate(gpsLon, positiveSuffix: "E", negativeSuffix: "W"))
                        LabeledContent("Distance from celestial fix", value: String(format: "%.1f nm", distance))
                    }
                }

                Section("Per-sight residuals") {
                    ForEach(fix.perSightResiduals) { residual in
                        HStack {
                            Text(residual.starName)
                            Spacer()
                            Text(String(format: "%.1f nm", residual.residualNm))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Text("Celestial navigation by hand typically resolves to within a few nautical miles under good conditions; a phone's sensors are noisier, so expect this fix to land tens of nautical miles from your true position rather than GPS-grade accuracy. That gap is the whole point of the comparison above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Fix result")
        .task {
            await viewModel.computeFix(from: session.sights)
        }
    }

    private func formattedCoordinate(_ value: Double, positiveSuffix: String, negativeSuffix: String) -> String {
        String(format: "%.4f° %@", abs(value), value >= 0 ? positiveSuffix : negativeSuffix)
    }
}
