import Foundation
import UIKit

enum SightCaptureViewModelError: Error {
    case setupFailed(Error)
    case captureFailed(Error)
}

/// Drives the single-star sight-capture flow: live attitude readout + aiming
/// guidance toward the chosen target star, then a capture that pairs a photo with
/// the device's attitude and runs it through `StarCentroidRefiner`.
@MainActor
final class SightCaptureViewModel: ObservableObject {
    let targetStar: Star
    let predictedAltitudeDeg: Double
    let predictedAzimuthDeg: Double

    @Published private(set) var currentAltitudeDeg: Double = 0
    @Published private(set) var currentAzimuthDeg: Double = 0
    @Published private(set) var isCapturing = false
    @Published var errorMessage: String?
    @Published private(set) var lastCapturedSight: Sight?

    let cameraService = CameraCaptureService()
    private let attitudeService = AttitudeService()
    private var latestAttitudeReading: AttitudeReading?

    init(targetStar: Star, predictedAltitudeDeg: Double, predictedAzimuthDeg: Double) {
        self.targetStar = targetStar
        self.predictedAltitudeDeg = predictedAltitudeDeg
        self.predictedAzimuthDeg = predictedAzimuthDeg
    }

    /// Signed aiming deltas (degrees) the UI can render as "turn left 8°, tilt up 3°"
    /// style guidance. Positive altitude delta means "tilt up"; positive azimuth
    /// delta means "turn right" (clockwise, toward increasing compass bearing).
    var altitudeDeltaDeg: Double { predictedAltitudeDeg - currentAltitudeDeg }
    var azimuthDeltaDeg: Double {
        var delta = predictedAzimuthDeg - currentAzimuthDeg
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    func startSensors() {
        do {
            try attitudeService.start { [weak self] reading in
                self?.latestAttitudeReading = reading
                self?.currentAltitudeDeg = reading.altitudeDeg
                self?.currentAzimuthDeg = reading.azimuthDeg
            }
            try cameraService.configure { [weak self] in self?.latestAttitudeReading }
            cameraService.startSession()
        } catch {
            errorMessage = "Couldn't start camera/motion sensors: \(error.localizedDescription)"
        }
    }

    func stopSensors() {
        attitudeService.stop()
        cameraService.stopSession()
    }

    func capture() async -> Sight? {
        isCapturing = true
        defer { isCapturing = false }

        do {
            let rawCapture = try await cameraService.capturePhoto()
            let correction = await StarCentroidRefiner.refine(capture: rawCapture)

            let refinedAltitude = EphemerisService.applyRefractionCorrection(
                apparentAltitudeDeg: rawCapture.attitude.altitudeDeg + correction.altitudeCorrectionDeg
            )
            let refinedAzimuth = SphericalGeometry.normalizeDeg0to360(
                rawCapture.attitude.azimuthDeg + correction.azimuthCorrectionDeg
            )

            let photoURL = try Self.savePhotoToSandbox(rawCapture.image)

            let sight = Sight(
                starId: targetStar.id,
                captureDate: rawCapture.capturedAt,
                rawAltitudeDeg: rawCapture.attitude.altitudeDeg,
                rawAzimuthDeg: rawCapture.attitude.azimuthDeg,
                refinedAltitudeDeg: refinedAltitude,
                refinedAzimuthDeg: refinedAzimuth,
                centroidConfidence: correction.confidence,
                photoFileURL: photoURL
            )
            lastCapturedSight = sight
            return sight
        } catch {
            errorMessage = "Capture failed: \(error.localizedDescription)"
            return nil
        }
    }

    private static func savePhotoToSandbox(_ image: UIImage) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sights", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(UUID().uuidString).jpg")
        guard let data = image.jpegData(compressionQuality: 0.9) else {
            throw SightCaptureViewModelError.captureFailed(
                NSError(domain: "SightCaptureViewModel", code: -1, userInfo: [NSLocalizedDescriptionKey: "Couldn't encode JPEG"])
            )
        }
        try data.write(to: url)
        return url
    }
}
