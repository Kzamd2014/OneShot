import SwiftUI

struct SightCaptureView: View {
    @StateObject var viewModel: SightCaptureViewModel
    @ObservedObject var session: SightSessionViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            CameraPreviewView(cameraService: viewModel.cameraService)
                .ignoresSafeArea()

            // Aiming reticle at frame center — the ROI StarCentroidRefiner searches
            // is centered here, so keep the target star as close to this mark as
            // the guidance readout allows before capturing.
            Image(systemName: "plus")
                .font(.system(size: 32, weight: .thin))
                .foregroundStyle(.yellow)

            VStack {
                Spacer()
                VStack(spacing: 8) {
                    Text(viewModel.targetStar.name)
                        .font(.title2.bold())
                        .foregroundStyle(.white)

                    Text(aimingGuidanceText)
                        .font(.callout)
                        .foregroundStyle(.white)

                    Text(String(
                        format: "alt %.1f°  az %.1f°",
                        viewModel.currentAltitudeDeg, viewModel.currentAzimuthDeg
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }

                    Button {
                        Task {
                            if let sight = await viewModel.capture() {
                                session.addSight(sight)
                                dismiss()
                            }
                        }
                    } label: {
                        if viewModel.isCapturing {
                            ProgressView().tint(.black)
                        } else {
                            Text("Capture sight")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isCapturing)
                }
                .padding()
                .background(.black.opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding()
            }
        }
        .onAppear { viewModel.startSensors() }
        .onDisappear { viewModel.stopSensors() }
    }

    private var aimingGuidanceText: String {
        let altDelta = viewModel.altitudeDeltaDeg
        let azDelta = viewModel.azimuthDeltaDeg
        let altInstruction = altDelta > 0.5 ? "tilt up \(Int(altDelta))°"
            : altDelta < -0.5 ? "tilt down \(Int(-altDelta))°" : nil
        let azInstruction = azDelta > 0.5 ? "turn right \(Int(azDelta))°"
            : azDelta < -0.5 ? "turn left \(Int(-azDelta))°" : nil

        let instructions = [altInstruction, azInstruction].compactMap { $0 }
        return instructions.isEmpty ? "On target — hold still and capture" : instructions.joined(separator: ", ")
    }
}
