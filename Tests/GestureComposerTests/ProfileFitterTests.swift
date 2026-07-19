import XCTest
@testable import GestureComposer

final class ProfileFitterTests: XCTestCase {

    /// A synthetic mover with a personal span per feature; prompt recordings
    /// place their features where that person's style would put them.
    private struct Mover {
        let energySpan: ClosedRange<Float>      // calm...energetic
        let tiltSpan: ClosedRange<Float>        // low...high
        let smoothnessSpan: ClosedRange<Float>  // choppy...flowing
        let yawSpan: ClosedRange<Float>         // flowing...choppy
    }

    private static let bigMover = Mover(
        energySpan: 0.05...0.95, tiltSpan: -0.9...0.9, smoothnessSpan: 0.1...0.95, yawSpan: 0.2...5.0
    )
    /// Same style of prompts, but tiny motion amplitude throughout.
    private static let smallMover = Mover(
        energySpan: 0.02...0.30, tiltSpan: -0.25...0.25, smoothnessSpan: 0.35...0.75, yawSpan: 0.1...1.2
    )

    private func features(energy: Float, smoothness: Float, tilt: Float, yaw: Float,
                          jitter: Float, rng: inout SeededRandomNumberGenerator) -> MotionFeatureVector {
        func noisy(_ value: Float) -> Float {
            value + Float.random(in: -jitter...jitter, using: &rng)
        }
        return MotionFeatureVector(
            energy: clamp(noisy(energy), 0, 1),
            smoothness: clamp(noisy(smoothness), 0, 1),
            tilt: clamp(noisy(tilt), -1, 1),
            yawRate: max(0, noisy(yaw)),
            periodicity: nil,
            tempoEstimateBPM: nil,
            dominantAxis: 0,
            timestamp: 0
        )
    }

    private func recordings(for mover: Mover, seed: UInt64) -> [CalibrationPrompt: [MotionFeatureVector]] {
        var rng = SeededRandomNumberGenerator(seed: seed)
        let midEnergy = (mover.energySpan.lowerBound + mover.energySpan.upperBound) / 2
        let midSmooth = (mover.smoothnessSpan.lowerBound + mover.smoothnessSpan.upperBound) / 2
        let midYaw = (mover.yawSpan.lowerBound + mover.yawSpan.upperBound) / 2

        var result: [CalibrationPrompt: [MotionFeatureVector]] = [:]
        for prompt in CalibrationPrompt.allCases {
            let (energy, smooth, tilt, yaw): (Float, Float, Float, Float)
            switch prompt {
            case .calm: (energy, smooth, tilt, yaw) = (mover.energySpan.lowerBound, midSmooth, 0, mover.yawSpan.lowerBound)
            case .energetic: (energy, smooth, tilt, yaw) = (mover.energySpan.upperBound, midSmooth, 0, midYaw)
            case .reachHigh: (energy, smooth, tilt, yaw) = (midEnergy, midSmooth, mover.tiltSpan.upperBound, midYaw)
            case .reachLow: (energy, smooth, tilt, yaw) = (midEnergy, midSmooth, mover.tiltSpan.lowerBound, midYaw)
            case .choppy: (energy, smooth, tilt, yaw) = (midEnergy, mover.smoothnessSpan.lowerBound, 0, mover.yawSpan.upperBound)
            case .flowing: (energy, smooth, tilt, yaw) = (midEnergy, mover.smoothnessSpan.upperBound, 0, mover.yawSpan.lowerBound)
            }
            result[prompt] = (0..<240).map { _ in
                features(energy: energy, smoothness: smooth, tilt: tilt, yaw: yaw, jitter: 0.03, rng: &rng)
            }
        }
        return result
    }

    private func normalizedDensity(_ conditioning: ConditioningVector) -> Float {
        (conditioning.noteDensity - ConditioningRanges.noteDensity.lowerBound) /
            (ConditioningRanges.noteDensity.upperBound - ConditioningRanges.noteDensity.lowerBound)
    }

    private func normalizedRegister(_ conditioning: ConditioningVector) -> Float {
        (conditioning.registerCenter - ConditioningRanges.registerCenter.lowerBound) /
            (ConditioningRanges.registerCenter.upperBound - ConditioningRanges.registerCenter.lowerBound)
    }

    /// M4 acceptance: two very different movers each get (approximately) the
    /// full conditioning range at their own extremes.
    func testBigAndSmallMoversBothReachConditioningExtremes() throws {
        for (mover, seed) in [(Self.bigMover, UInt64(1)), (Self.smallMover, UInt64(2))] {
            let profile = try XCTUnwrap(ProfileFitter().fit(recordings(for: mover, seed: seed)))
            let mapper = PersonalizedGestureMapper(profile: profile)
            var rng = SeededRandomNumberGenerator(seed: 99)

            let calmOut = mapper.map(features(
                energy: mover.energySpan.lowerBound, smoothness: 0.5, tilt: 0,
                yaw: mover.yawSpan.lowerBound, jitter: 0, rng: &rng
            ))
            let energeticOut = mapper.map(features(
                energy: mover.energySpan.upperBound, smoothness: 0.5, tilt: 0,
                yaw: (mover.yawSpan.lowerBound + mover.yawSpan.upperBound) / 2, jitter: 0, rng: &rng
            ))
            XCTAssertLessThan(normalizedDensity(calmOut), 0.3,
                              "calm extreme should map near the bottom of the density range")
            XCTAssertGreaterThan(normalizedDensity(energeticOut), 0.65,
                                 "energetic extreme should map near the top of the density range")

            let lowOut = mapper.map(features(
                energy: 0.2, smoothness: 0.5, tilt: mover.tiltSpan.lowerBound, yaw: 0.5, jitter: 0, rng: &rng
            ))
            let highOut = mapper.map(features(
                energy: 0.2, smoothness: 0.5, tilt: mover.tiltSpan.upperBound, yaw: 0.5, jitter: 0, rng: &rng
            ))
            XCTAssertLessThan(normalizedRegister(lowOut), 0.35)
            XCTAssertGreaterThan(normalizedRegister(highOut), 0.65)
        }
    }

    /// The small mover's gentle maximum barely registers with the default
    /// mapping; personalization is what makes it read as "full energy".
    func testSmallMoverBeatsDefaultMappingAtOwnExtreme() throws {
        let mover = Self.smallMover
        let profile = try XCTUnwrap(ProfileFitter().fit(recordings(for: mover, seed: 2)))
        let mapper = PersonalizedGestureMapper(profile: profile)
        var rng = SeededRandomNumberGenerator(seed: 5)

        let extreme = features(energy: mover.energySpan.upperBound, smoothness: 0.5, tilt: 0,
                               yaw: 0.6, jitter: 0, rng: &rng)
        let personalized = normalizedDensity(mapper.map(extreme))
        let unpersonalized = normalizedDensity(GestureMapper().map(extreme))
        XCTAssertGreaterThan(personalized, unpersonalized + 0.2,
                             "personalization must amplify a small mover's extremes well beyond the default mapping")
    }

    /// Degenerate calibration: the user barely moved at all. The fit succeeds
    /// but the mapper must fall back toward defaults with no NaN/div-by-zero.
    func testDegenerateCalibrationFallsBackTowardDefaults() throws {
        var rng = SeededRandomNumberGenerator(seed: 3)
        var recordings: [CalibrationPrompt: [MotionFeatureVector]] = [:]
        for prompt in CalibrationPrompt.allCases {
            recordings[prompt] = (0..<240).map { _ in
                features(energy: 0.1, smoothness: 0.5, tilt: 0, yaw: 0.2, jitter: 0.002, rng: &rng)
            }
        }
        let profile = try XCTUnwrap(ProfileFitter().fit(recordings))
        let mapper = PersonalizedGestureMapper(profile: profile)

        let probe = features(energy: 0.7, smoothness: 0.3, tilt: 0.5, yaw: 2.0, jitter: 0, rng: &rng)
        let personalized = mapper.map(probe)
        let defaults = GestureMapper().map(probe)

        for value in [personalized.noteDensity, personalized.velocity, personalized.registerCenter,
                      personalized.articulation, personalized.tension] {
            XCTAssertTrue(value.isFinite, "degenerate profile produced a non-finite conditioning value")
        }
        XCTAssertEqual(personalized.noteDensity, defaults.noteDensity, accuracy: 0.01,
                       "all-degenerate ranges must yield the default mapping")
        XCTAssertEqual(personalized.registerCenter, defaults.registerCenter, accuracy: 0.01)
    }

    func testInsufficientSamplesReturnsNil() {
        var rng = SeededRandomNumberGenerator(seed: 4)
        var recordings: [CalibrationPrompt: [MotionFeatureVector]] = [:]
        for prompt in CalibrationPrompt.allCases {
            recordings[prompt] = (0..<5).map { _ in
                features(energy: 0.5, smoothness: 0.5, tilt: 0, yaw: 1, jitter: 0.05, rng: &rng)
            }
        }
        XCTAssertNil(ProfileFitter().fit(recordings))
    }

    func testRidgeSolverSolvesKnownSystem() throws {
        // 2x + y = 5, x + 3y = 10 → x = 1, y = 3
        let solution = try XCTUnwrap(ProfileFitter.solve([[2, 1], [1, 3]], [5, 10]))
        XCTAssertEqual(solution[0], 1.0, accuracy: 1e-9)
        XCTAssertEqual(solution[1], 3.0, accuracy: 1e-9)
    }
}
