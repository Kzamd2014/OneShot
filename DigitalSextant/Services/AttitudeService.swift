import CoreMotion
import Foundation

/// A single attitude reading: altitude (elevation above the horizon) and azimuth
/// (true compass bearing) of the device's rear-camera boresight, plus the raw
/// rotation matrix (needed by `StarCentroidRefiner` for its roll correction).
struct AttitudeReading {
    let altitudeDeg: Double
    let azimuthDeg: Double
    let rotationMatrix: CMRotationMatrix
    let timestamp: TimeInterval
}

enum AttitudeServiceError: Error {
    case deviceMotionUnavailable
}

/// Wraps CoreMotion to produce altitude/azimuth of the phone's rear-camera boresight.
///
/// Uses the `.xTrueNorthZVertical` reference frame (North-West-Up): X = true north,
/// Z = up (opposite gravity), Y = west. The rear camera looks out through the back of
/// the device, i.e. along the *negative* device-frame Z axis, so the boresight in
/// device-body coordinates is approximately (0, 0, -1); rotating that by the attitude
/// matrix gives its direction in the NWU frame.
///
/// IMPORTANT: this sign/axis convention must be empirically verified on a real device
/// before trusting any star sight — hold the phone screen-up and pointed straight at
/// the sky (expect altitude ~90 degrees), then level and facing known true north
/// (expect altitude ~0, azimuth ~0). A flipped sign here produces plausible-but-wrong
/// output with no obvious symptom, so this check should be the very first manual test
/// run against this class on hardware.
final class AttitudeService {
    private let motionManager = CMMotionManager()

    var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    func start(updateInterval: TimeInterval = 1.0 / 30.0, handler: @escaping (AttitudeReading) -> Void) throws {
        guard motionManager.isDeviceMotionAvailable else {
            throw AttitudeServiceError.deviceMotionUnavailable
        }
        motionManager.deviceMotionUpdateInterval = updateInterval
        motionManager.startDeviceMotionUpdates(using: .xTrueNorthZVertical, to: .main) { motion, _ in
            guard let motion = motion else { return }
            handler(Self.reading(from: motion))
        }
    }

    func stop() {
        motionManager.stopDeviceMotionUpdates()
    }

    /// Synchronous "latest sample" read, used by `CameraCaptureService` to pair a
    /// photo capture with an attitude reading. MVP pragmatically uses whatever the
    /// most recent update-handler callback produced rather than rigorously matching
    /// CoreMotion's own sample timestamp to the photo's capture timestamp — the
    /// capture flow should prompt the user to hold still, and this is a reasonable
    /// simplification to revisit post-MVP.
    static func reading(from motion: CMDeviceMotion) -> AttitudeReading {
        let r = motion.attitude.rotationMatrix
        // Device boresight (rear camera) in body frame: (0, 0, -1). R maps device-frame
        // vectors into the NWU reference frame (worldVector = R * deviceVector), so
        // boresight_NWU = R * (0,0,-1) = -(third COLUMN of R) = (-m13, -m23, -m33).
        let n = -r.m13
        let w = -r.m23
        let u = -r.m33

        let altitude = asin(max(-1.0, min(1.0, u)))
        let azimuth = atan2(-w, n) // east component is -w since west = -east

        return AttitudeReading(
            altitudeDeg: altitude * 180.0 / .pi,
            azimuthDeg: SphericalGeometry.normalizeDeg0to360(azimuth * 180.0 / .pi),
            rotationMatrix: r,
            timestamp: motion.timestamp
        )
    }
}
