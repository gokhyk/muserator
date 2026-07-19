import Foundation

/// Per-user mapping (M4): normalizes features with the profile's calibrated
/// ranges, applies the ridge-regression weights, then blends 80/20 with the
/// hand-tuned default mapping as a safety rail against degenerate fits.
///
/// Degenerate handling: a feature whose calibrated range is too narrow (the
/// user barely moved on that axis) is normalized to a neutral 0.5 instead of
/// dividing by ~zero, and the personalized share of the blend shrinks with
/// the fraction of unusable features — with no usable features the output is
/// exactly the default mapping.
struct PersonalizedGestureMapper: GestureMapping {
    static let personalizedBlend: Float = 0.8

    let profile: UserProfile
    private let defaultMapper = GestureMapper()

    func map(_ features: MotionFeatureVector) -> ConditioningVector {
        let defaultConditioning = defaultMapper.map(features)

        let mappedFeatures = MappedFeature.allCases
        let expectedColumns = mappedFeatures.count + 1
        let outputCount = 5
        guard profile.mappingWeights.count == outputCount,
              profile.mappingWeights.allSatisfy({ $0.count == expectedColumns })
        else {
            return defaultConditioning
        }

        var inputs: [Float] = []
        var usableCount = 0
        for feature in mappedFeatures {
            guard let range = profile.featureRanges[feature.rawValue] else {
                inputs.append(0.5)
                continue
            }
            let width = range.upperBound - range.lowerBound
            guard width >= feature.minimumUsableWidth else {
                inputs.append(0.5)
                continue
            }
            inputs.append(clamp((feature.value(from: features) - range.lowerBound) / width, 0, 1))
            usableCount += 1
        }
        inputs.append(1) // bias

        var normalizedOutputs = [Float](repeating: 0, count: outputCount)
        for output in 0..<outputCount {
            var sum: Float = 0
            for column in 0..<expectedColumns {
                sum += profile.mappingWeights[output][column] * inputs[column]
            }
            guard sum.isFinite else { return defaultConditioning }
            normalizedOutputs[output] = clamp(sum, 0, 1)
        }
        let personalized = ConditioningRanges.denormalize(normalizedOutputs)

        let blend = Self.personalizedBlend * Float(usableCount) / Float(mappedFeatures.count)
        func mix(_ personal: Float, _ fallback: Float) -> Float {
            fallback + blend * (personal - fallback)
        }
        return ConditioningVector(
            noteDensity: mix(personalized.noteDensity, defaultConditioning.noteDensity),
            velocity: mix(personalized.velocity, defaultConditioning.velocity),
            registerCenter: mix(personalized.registerCenter, defaultConditioning.registerCenter),
            articulation: mix(personalized.articulation, defaultConditioning.articulation),
            tension: mix(personalized.tension, defaultConditioning.tension)
        )
    }
}
