import SwiftUI

struct StarPickerView: View {
    @StateObject private var viewModel = StarPickerViewModel()
    @ObservedObject var session: SightSessionViewModel

    var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }

            Section {
                NavigationLink {
                    SightSessionView(session: session)
                } label: {
                    HStack {
                        Text("Current session")
                        Spacer()
                        Text("\(session.sights.count) sight\(session.sights.count == 1 ? "" : "s")")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Stars above your horizon now") {
                ForEach(viewModel.visibleStars) { visible in
                    NavigationLink {
                        SightCaptureView(
                            viewModel: SightCaptureViewModel(
                                targetStar: visible.star,
                                predictedAltitudeDeg: visible.predictedAltitudeDeg,
                                predictedAzimuthDeg: visible.predictedAzimuthDeg
                            ),
                            session: session
                        )
                    } label: {
                        VStack(alignment: .leading) {
                            Text(visible.star.name).font(.headline)
                            Text(String(
                                format: "mag %.1f · alt %.0f° · az %.0f°",
                                visible.star.magnitude, visible.predictedAltitudeDeg, visible.predictedAzimuthDeg
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Digital Sextant")
        .overlay {
            if viewModel.isLoading {
                ProgressView("Finding visible stars…")
            }
        }
        .task {
            await viewModel.loadVisibleStars()
        }
        .refreshable {
            await viewModel.loadVisibleStars()
        }
    }
}
