import AVFoundation
import SwiftUI

/// Thin UIViewRepresentable wrapper so SwiftUI can host an AVCaptureVideoPreviewLayer.
struct CameraPreviewView: UIViewRepresentable {
    let cameraService: CameraCaptureService

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        let layer = cameraService.previewLayer
        view.layer.addSublayer(layer)
        view.previewLayer = layer
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.previewLayer?.frame = uiView.bounds
    }

    final class PreviewContainerView: UIView {
        var previewLayer: AVCaptureVideoPreviewLayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            previewLayer?.frame = bounds
        }
    }
}
