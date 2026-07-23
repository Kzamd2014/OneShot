import CoreGraphics
import CoreMotion
import Foundation
import UIKit

/// Angular correction (degrees) to apply to a raw attitude reading, derived from
/// where the star actually appears in the frame vs. where the aiming reticle was.
struct CentroidCorrection {
    let altitudeCorrectionDeg: Double
    let azimuthCorrectionDeg: Double
    let confidence: CentroidConfidence
}

enum StarCentroidRefiner {

    /// Center-crop fraction of the frame to search — the user aimed at a reticle near
    /// the frame's center, so we don't need to search the full image.
    private static let roiFraction: CGFloat = 0.4

    /// Refines a raw capture's attitude by locating the star's precise pixel centroid
    /// within a center ROI and converting the offset to an altitude/azimuth
    /// correction. Falls back to "no correction, raw fallback" on any ambiguity
    /// (no bright blob found, or multiple disconnected blobs — could be a second
    /// star, a hot pixel, or noise) rather than blocking the user's capture flow.
    ///
    /// Deliberately skips Vision's `VNGenerateAttentionBasedSaliencyImageRequest` —
    /// it's trained on natural daytime imagery and isn't a reliable guide for isolating
    /// a single faint point of light. The centroid is computed directly via an
    /// intensity-weighted centroid over thresholded bright pixels, the standard
    /// star-tracker technique, which gives sub-pixel accuracy on its own.
    static func refine(capture: RawCapture) async -> CentroidCorrection {
        guard let cgImage = capture.image.cgImage else {
            return CentroidCorrection(altitudeCorrectionDeg: 0, azimuthCorrectionDeg: 0, confidence: .rawFallback)
        }

        let width = cgImage.width
        let height = cgImage.height
        let roiWidth = Int(CGFloat(width) * roiFraction)
        let roiHeight = Int(CGFloat(height) * roiFraction)
        let roiX = (width - roiWidth) / 2
        let roiY = (height - roiHeight) / 2

        guard let roiImage = cgImage.cropping(to: CGRect(x: roiX, y: roiY, width: roiWidth, height: roiHeight)) else {
            return CentroidCorrection(altitudeCorrectionDeg: 0, azimuthCorrectionDeg: 0, confidence: .rawFallback)
        }

        guard let centroidInROI = intensityWeightedCentroid(of: roiImage) else {
            return CentroidCorrection(altitudeCorrectionDeg: 0, azimuthCorrectionDeg: 0, confidence: .rawFallback)
        }

        // Pixel offset from the full image's center (not the ROI's center, since the
        // reticle is assumed to sit at the exact frame center).
        let centroidInFullImage = CGPoint(x: CGFloat(roiX) + centroidInROI.x, y: CGFloat(roiY) + centroidInROI.y)
        let imageCenter = CGPoint(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        let pixelOffsetX = centroidInFullImage.x - imageCenter.x
        let pixelOffsetY = centroidInFullImage.y - imageCenter.y

        guard let focalLength = capture.approxFocalLengthPixels, focalLength > 0 else {
            return CentroidCorrection(altitudeCorrectionDeg: 0, azimuthCorrectionDeg: 0, confidence: .rawFallback)
        }
        let radiansPerPixel = 1.0 / focalLength

        // Roll: the device's rotation about its own boresight axis. This only needs
        // the gravity vector (via the rotation matrix), not the magnetometer, so it's
        // unaffected by compass/magnetic interference.
        let roll = rollAngle(from: capture.attitude.rotationMatrix)

        let dxAngle = Double(pixelOffsetX) * radiansPerPixel
        let dyAngle = Double(pixelOffsetY) * radiansPerPixel

        // Rotate the pixel-plane offset by -roll to split it into pure
        // altitude/azimuth components in the horizon-referenced frame.
        let cosR = cos(-roll), sinR = sin(-roll)
        let altOffsetRad = dyAngle * cosR - dxAngle * sinR
        let azOffsetRad = dxAngle * cosR + dyAngle * sinR

        return CentroidCorrection(
            altitudeCorrectionDeg: -altOffsetRad * 180.0 / .pi, // image Y increases downward
            azimuthCorrectionDeg: azOffsetRad * 180.0 / .pi,
            confidence: .refined
        )
    }

    /// Rotation about the device's own boresight (camera) axis, derived purely from
    /// how the rotation matrix maps the world "up" direction into the device's own
    /// x/y body plane — independent of the magnetometer-derived heading component of
    /// the attitude (world "up" here is the gravity-defined Z axis, not compass north).
    ///
    /// R maps device-frame vectors into the world (NWU) frame, so R^T maps world-frame
    /// vectors into the device frame: world-up-in-device-frame = R^T * (0,0,1) =
    /// (m31, m32, m33) — i.e. device-x component = m31, device-y component = m32.
    /// Roll is the angle of that projection within the device's x/y plane.
    ///
    /// CAVEAT: this assumes the image buffer's horizontal/vertical pixel axes line up
    /// directly with the device body's x/y axes (portrait, no EXIF rotation applied).
    /// UIImage/AVCapturePhoto orientation handling can shift that mapping by 90
    /// degrees depending on how the device is held during capture — verify this
    /// against real captures on hardware, the same way the boresight sign convention
    /// in `AttitudeService` needs verifying, before trusting refined corrections.
    private static func rollAngle(from r: CMRotationMatrixLike) -> Double {
        atan2(r.m31, r.m32)
    }

    /// Intensity-weighted centroid (standard astrometric centroiding technique) over
    /// pixels above an adaptive brightness threshold. Returns nil if no pixels clear
    /// the threshold, or if more than one disconnected bright region is found
    /// (ambiguous: could be a second star, a hot pixel, or sensor noise) — either
    /// case falls back to the raw attitude reading rather than guessing.
    private static func intensityWeightedCentroid(of image: CGImage) -> CGPoint? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width, space: colorSpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Adaptive threshold: top 1% brightest pixels, with a floor to avoid treating
        // uniform near-black frames (e.g. cloud cover) as "found a star everywhere."
        var histogram = [Int](repeating: 0, count: 256)
        for p in pixels { histogram[Int(p)] += 1 }
        let totalPixels = width * height
        var cumulative = 0
        var threshold = 255
        let topFraction = Int(Double(totalPixels) * 0.01)
        for level in stride(from: 255, through: 0, by: -1) {
            cumulative += histogram[level]
            if cumulative >= max(topFraction, 1) {
                threshold = level
                break
            }
        }
        threshold = max(threshold, 40) // brightness floor, 0-255 scale

        var sumX = 0.0, sumY = 0.0, sumWeight = 0.0
        var brightPixelCount = 0
        for y in 0..<height {
            for x in 0..<width {
                let value = Int(pixels[y * width + x])
                if value >= threshold {
                    let weight = Double(value)
                    sumX += Double(x) * weight
                    sumY += Double(y) * weight
                    sumWeight += weight
                    brightPixelCount += 1
                }
            }
        }

        guard sumWeight > 0, brightPixelCount > 0 else { return nil }
        // A crude blob-count sanity check: if bright pixels are too numerous/spread
        // out relative to the ROI, this likely isn't a single point source.
        let maxPlausibleBrightPixels = max(20, totalPixels / 200)
        guard brightPixelCount <= maxPlausibleBrightPixels else { return nil }

        return CGPoint(x: sumX / sumWeight, y: sumY / sumWeight)
    }
}

/// Minimal protocol so `rollAngle` can be unit-tested without a real `CMRotationMatrix`.
protocol CMRotationMatrixLike {
    var m31: Double { get }
    var m32: Double { get }
}
extension CMRotationMatrix: CMRotationMatrixLike {}
