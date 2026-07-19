import Foundation

/// Hand-tuned default linear mapping from motion features to conditioning.
/// Used directly when no UserProfile exists, and as the 20% safety-rail
/// blend inside PersonalizedGestureMapper when one does (M4).
struct GestureMapper: GestureMapping {
    private let referenceMaxYawRate: Float = 6.0 // rad/s, clamp reference for tension

    func map(_ features: MotionFeatureVector) -> ConditioningVector {
        let energy = clamp(features.energy, 0, 1)
        let smoothness = clamp(features.smoothness, 0, 1)
        let tilt = clamp(features.tilt, -1, 1)
        let yawMagnitude = clamp(abs(features.yawRate) / referenceMaxYawRate, 0, 1)

        return ConditioningRanges.denormalize([
            energy,             // noteDensity
            energy,             // velocity
            (tilt + 1) / 2,     // registerCenter
            smoothness,         // articulation
            yawMagnitude,       // tension
        ])
    }
}
