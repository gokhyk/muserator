import Foundation

/// Hand-tuned default linear mapping from motion features to conditioning.
/// No per-user profile yet — that arrives in M4.
struct GestureMapper: GestureMapping {
    private let noteDensityRange: ClosedRange<Float> = 0.5...8
    private let velocityRange: ClosedRange<Float> = 40...115
    private let registerRange: ClosedRange<Float> = 48...84
    private let articulationRange: ClosedRange<Float> = 0.2...1.0
    private let referenceMaxYawRate: Float = 6.0 // rad/s, clamp reference for tension

    func map(_ features: MotionFeatureVector) -> ConditioningVector {
        let energy = clamp(features.energy, 0, 1)
        let smoothness = clamp(features.smoothness, 0, 1)
        let tilt = clamp(features.tilt, -1, 1)
        let yawMagnitude = clamp(abs(features.yawRate) / referenceMaxYawRate, 0, 1)

        return ConditioningVector(
            noteDensity: lerp(energy, to: noteDensityRange),
            velocity: lerp(energy, to: velocityRange),
            registerCenter: lerp((tilt + 1) / 2, to: registerRange),
            articulation: lerp(smoothness, to: articulationRange),
            tension: yawMagnitude
        )
    }

    private func lerp(_ t: Float, to range: ClosedRange<Float>) -> Float {
        range.lowerBound + t * (range.upperBound - range.lowerBound)
    }
}
