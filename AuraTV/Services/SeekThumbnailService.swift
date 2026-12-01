import Foundation
import CoreGraphics

// MARK: - Smooth Scrub Acceleration (Pure & Deterministic)

struct ScrubAccelerator: Sendable {
    static let minimumStepSeconds: Double = 1.0
    static let baseTapStepSeconds: Double = 10.0

    /// Computes instantaneous scrub velocity (seconds of media per real-time second)
    /// while holding Left/Right or repeating move commands across any duration.
    static func holdVelocitySecondsPerSecond(holdElapsed: TimeInterval, totalDuration: Double) -> Double {
        let clampedElapsed = max(0, holdElapsed)
        let safeDuration = max(totalDuration, 60.0)
        let maxTopSpeed = min(max(120.0, safeDuration / 10.0), 360.0)

        if clampedElapsed < 0.45 {
            return 15.0
        } else if clampedElapsed < 1.35 {
            let t = (clampedElapsed - 0.45) / 0.90
            return 15.0 + t * (45.0 - 15.0)
        } else if clampedElapsed < 2.60 {
            let t = (clampedElapsed - 1.35) / 1.25
            return 45.0 + t * (120.0 - 45.0)
        } else {
            let t = min(1.0, (clampedElapsed - 2.60) / 1.40)
            return 120.0 + t * (maxTopSpeed - 120.0)
        }
    }

    /// Computes target seek delta in seconds for a touch-surface horizontal pan gesture.
    static func panSeekDeltaSeconds(
        translationDeltaX: CGFloat,
        velocityX: CGFloat,
        surfaceWidth: CGFloat,
        totalDuration: Double
    ) -> Double {
        guard totalDuration.isFinite, totalDuration > 0, surfaceWidth > 0 else { return 0 }
        let normalizedDelta = Double(translationDeltaX / surfaceWidth)
        let speedMultiplier: Double
        let absVel = abs(velocityX)
        if absVel > 1600 {
            speedMultiplier = 1.65
        } else if absVel > 800 {
            speedMultiplier = 1.25
        } else {
            speedMultiplier = 0.75
        }
        // Full trackpad swipe spans a meaningful window scaling smoothly with total duration
        let spanSeconds = min(totalDuration, max(120.0, totalDuration * 0.35))
        return normalizedDelta * spanSeconds * speedMultiplier
    }
}
