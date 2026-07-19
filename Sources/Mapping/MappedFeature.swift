import Foundation

/// The motion features the mapping layer consumes, in fixed order — the same
/// order used by UserProfile.featureRanges keys and mappingWeights columns.
/// yawRate is mapped by magnitude (spin direction carries no meaning here).
enum MappedFeature: String, CaseIterable {
    case energy
    case smoothness
    case tilt
    case yawRate

    func value(from features: MotionFeatureVector) -> Float {
        switch self {
        case .energy: return features.energy
        case .smoothness: return features.smoothness
        case .tilt: return features.tilt
        case .yawRate: return abs(features.yawRate)
        }
    }

    /// The hand-tuned M1 input range; also the fallback when a profile has
    /// no (or a degenerate) range for this feature.
    var defaultRange: ClosedRange<Float> {
        switch self {
        case .energy: return 0...1
        case .smoothness: return 0...1
        case .tilt: return -1...1
        case .yawRate: return 0...6
        }
    }

    /// Below this width a calibrated range is degenerate (the user barely
    /// moved along this axis) and must not be used for normalization.
    var minimumUsableWidth: Float {
        (defaultRange.upperBound - defaultRange.lowerBound) * 0.1
    }
}

/// Output ranges of the conditioning vector, shared by the default and
/// personalized mappers so both speak the same normalized [0, 1] space.
enum ConditioningRanges {
    static let noteDensity: ClosedRange<Float> = 0.5...8
    static let velocity: ClosedRange<Float> = 40...115
    static let registerCenter: ClosedRange<Float> = 48...84
    static let articulation: ClosedRange<Float> = 0.2...1.0
    static let tension: ClosedRange<Float> = 0...1

    /// Builds a ConditioningVector from five normalized [0, 1] components in
    /// the canonical order: density, velocity, register, articulation, tension.
    static func denormalize(_ normalized: [Float]) -> ConditioningVector {
        func lerp(_ t: Float, _ range: ClosedRange<Float>) -> Float {
            range.lowerBound + clamp(t, 0, 1) * (range.upperBound - range.lowerBound)
        }
        return ConditioningVector(
            noteDensity: lerp(normalized[0], noteDensity),
            velocity: lerp(normalized[1], velocity),
            registerCenter: lerp(normalized[2], registerCenter),
            articulation: lerp(normalized[3], articulation),
            tension: lerp(normalized[4], tension)
        )
    }
}
