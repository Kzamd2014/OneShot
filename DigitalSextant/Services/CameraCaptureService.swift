import AVFoundation
import CoreMedia
import Foundation
import UIKit

enum CameraCaptureError: Error {
    case noRearWideAngleCamera
    case cannotAddInput
    case cannotAddOutput
    case captureFailed(Error)
}

/// A single raw capture: the photo plus whatever attitude reading was current at the
/// moment `capturePhoto` was invoked (see `AttitudeService` doc comment re: timestamp
/// matching being a deliberate MVP simplification).
struct RawCapture {
    let image: UIImage
    let attitude: AttitudeReading
    let capturedAt: Date
    /// Camera intrinsics (focal length in pixels), when available, for
    /// `StarCentroidRefiner`'s pixel-to-angle conversion.
    let approxFocalLengthPixels: Double?
    let imagePixelWidth: Int
    let imagePixelHeight: Int
}

/// AVFoundation wrapper for a single-star-sighting capture: rear wide-angle lens,
/// manually locked focus (autofocus will very likely fail to lock onto a single dim
/// point of light against a dark field), no digital zoom.
///
/// The single biggest technical risk in this whole app lives here: handheld
/// astrophotography forces a tradeoff between exposure time (star-trail blur from
/// hand shake) and ISO noise, and computational noise-reduction pipelines in modern
/// phone cameras may suppress a single bright point source as "noise." This should be
/// prototyped and validated on real hardware before investing further in the rest of
/// the app.
final class CameraCaptureService: NSObject {
    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?
    private var attitudeProvider: (() -> AttitudeReading?)?
    private var pendingCaptureContinuation: CheckedContinuation<RawCapture, Error>?

    var previewLayer: AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }

    func configure(attitudeProvider: @escaping () -> AttitudeReading?) throws {
        self.attitudeProvider = attitudeProvider

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CameraCaptureError.noRearWideAngleCamera
        }
        self.device = device

        session.beginConfiguration()
        session.sessionPreset = .photo

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraCaptureError.cannotAddInput }
        session.addInput(input)

        guard session.canAddOutput(photoOutput) else { throw CameraCaptureError.cannotAddOutput }
        session.addOutput(photoOutput)
        if photoOutput.isCameraCalibrationDataDeliverySupported {
            photoOutput.isCameraCalibrationDataDeliveryEnabled = true
        }

        session.commitConfiguration()

        try lockFocusToInfinity(device: device)
    }

    private func lockFocusToInfinity(device: AVCaptureDevice) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if device.isLockingFocusWithCustomLensPositionSupported {
            // 1.0 == focused at infinity for AVFoundation's normalized lens position.
            device.setFocusModeLocked(lensPosition: 1.0, completionHandler: nil)
        }
        if device.isExposureModeSupported(.custom) {
            // A starting point for a dark-sky, point-source exposure; expect this to
            // need on-device tuning (see the risk note in this file's header comment).
            let duration = CMTimeMake(value: 1, timescale: 4) // 1/4 second
            device.setExposureModeCustom(duration: duration, iso: min(device.activeFormat.maxISO, 3200), completionHandler: nil)
        }
    }

    func startSession() {
        guard !session.isRunning else { return }
        session.startRunning()
    }

    func stopSession() {
        guard session.isRunning else { return }
        session.stopRunning()
    }

    /// Captures a photo and pairs it with the attitude reading current at invocation
    /// time. Callers should prompt the user to hold still for the duration of capture.
    func capturePhoto() async throws -> RawCapture {
        try await withCheckedThrowingContinuation { continuation in
            self.pendingCaptureContinuation = continuation
            let settings = AVCapturePhotoSettings()
            if photoOutput.isCameraCalibrationDataDeliverySupported {
                settings.isCameraCalibrationDataDeliveryEnabled = true
            }
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension CameraCaptureService: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard let continuation = pendingCaptureContinuation else { return }
        pendingCaptureContinuation = nil

        if let error = error {
            continuation.resume(throwing: CameraCaptureError.captureFailed(error))
            return
        }
        guard
            let attitude = attitudeProvider?(),
            let data = photo.fileDataRepresentation(),
            let image = UIImage(data: data)
        else {
            continuation.resume(throwing: CameraCaptureError.captureFailed(
                NSError(domain: "CameraCaptureService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing attitude or image data"])
            ))
            return
        }

        let focalLengthPixels: Double? = {
            guard let intrinsics = photo.cameraCalibrationData?.intrinsicMatrix else { return nil }
            return Double(intrinsics.columns.0.x) // fx
        }()

        let capture = RawCapture(
            image: image,
            attitude: attitude,
            capturedAt: Date(),
            approxFocalLengthPixels: focalLengthPixels,
            imagePixelWidth: Int(image.size.width * image.scale),
            imagePixelHeight: Int(image.size.height * image.scale)
        )
        continuation.resume(returning: capture)
    }
}
