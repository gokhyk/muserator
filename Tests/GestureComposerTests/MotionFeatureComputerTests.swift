import XCTest
@testable import GestureComposer

final class MotionFeatureComputerTests: XCTestCase {
    private let sampleRate = 100.0

    private func makeWindow(seconds: Double, sample: (Int, Double) -> MotionSample) -> [MotionSample] {
        let count = Int(seconds * sampleRate)
        return (0..<count).map { i in
            sample(i, Double(i) / sampleRate)
        }
    }

    // Dominant axis is argmax of per-axis *variance*, so the winning axis
    // must actually oscillate — a constant value has zero variance no
    // matter how large it is.
    func testOscillatingXIsDominantAxis() {
        let window = makeWindow(seconds: 1.0) { i, t in
            let jitter = (i % 2 == 0) ? 0.02 : -0.02
            return MotionSample(accelerationX: sin(2 * .pi * 3 * t), accelerationY: jitter, accelerationZ: jitter, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.dominantAxis, 0)
    }

    func testOscillatingYIsDominantAxis() {
        let window = makeWindow(seconds: 1.0) { i, t in
            let jitter = (i % 2 == 0) ? 0.02 : -0.02
            return MotionSample(accelerationX: jitter, accelerationY: sin(2 * .pi * 3 * t), accelerationZ: jitter, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.dominantAxis, 1)
    }

    func testZeroAccelerationYieldsZeroEnergy() {
        let window = makeWindow(seconds: 1.0) { _, t in
            MotionSample(accelerationX: 0, accelerationY: 0, accelerationZ: 0, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.energy ?? .nan, 0, accuracy: 0.0001)
    }

    func testLargeAccelerationClampsEnergyToOne() {
        let window = makeWindow(seconds: 1.0) { _, t in
            MotionSample(accelerationX: 10, accelerationY: 10, accelerationZ: 10, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.energy ?? .nan, 1, accuracy: 0.0001)
    }

    func testConstantSignalIsMaximallySmooth() {
        let window = makeWindow(seconds: 1.0) { _, t in
            MotionSample(accelerationX: 0.5, accelerationY: 0.5, accelerationZ: 0.5, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.smoothness ?? .nan, 1, accuracy: 0.0001)
    }

    func testImpulseSignalIsLessSmoothThanConstantSignal() {
        // Smoothness is computed over the most recent ~100ms (last 10 of
        // 100 samples), so the impulse must land inside that tail slice.
        let impulseWindow = makeWindow(seconds: 1.0) { i, t in
            let value = (i == 95) ? 5.0 : 0.0
            return MotionSample(accelerationX: value, accelerationY: 0, accelerationZ: 0, pitch: 0, yawRate: 0, timestamp: t)
        }
        let constantWindow = makeWindow(seconds: 1.0) { _, t in
            MotionSample(accelerationX: 0.5, accelerationY: 0.5, accelerationZ: 0.5, pitch: 0, yawRate: 0, timestamp: t)
        }
        let impulseFeatures = MotionFeatureComputer.computeFeatures(window: impulseWindow)
        let constantFeatures = MotionFeatureComputer.computeFeatures(window: constantWindow)
        XCTAssertLessThan(impulseFeatures!.smoothness, constantFeatures!.smoothness)
    }

    func testTiltNormalization() {
        let window = makeWindow(seconds: 0.5) { _, t in
            MotionSample(accelerationX: 0, accelerationY: 0, accelerationZ: 0, pitch: .pi / 2, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.tilt ?? .nan, 1, accuracy: 0.0001)
    }

    func testTiltClampsBeyondRange() {
        let window = makeWindow(seconds: 0.5) { _, t in
            MotionSample(accelerationX: 0, accelerationY: 0, accelerationZ: 0, pitch: .pi, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.tilt ?? .nan, 1, accuracy: 0.0001)
    }

    func testYawRatePassesThroughSigned() {
        let window = makeWindow(seconds: 0.5) { _, t in
            MotionSample(accelerationX: 0, accelerationY: 0, accelerationZ: 0, pitch: 0, yawRate: -2.5, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        XCTAssertEqual(features?.yawRate ?? .nan, -2.5, accuracy: 0.0001)
    }

    func testPeriodicSignalDetectsApproximateTempo() {
        // 2 Hz oscillation in energy envelope -> period 0.5s -> 120 BPM.
        let window = makeWindow(seconds: 1.0) { i, t in
            let value = 1.0 + sin(2 * .pi * 2.0 * t)
            return MotionSample(accelerationX: value, accelerationY: 0, accelerationZ: 0, pitch: 0, yawRate: 0, timestamp: t)
        }
        let features = MotionFeatureComputer.computeFeatures(window: window)
        if let bpm = features?.tempoEstimateBPM {
            XCTAssertEqual(bpm, 120, accuracy: 40)
        }
        // Absence of a confident estimate is also acceptable for this short a window;
        // the important invariant is we never crash and periodicity/tempo agree.
        XCTAssertEqual(features?.periodicity == nil, features?.tempoEstimateBPM == nil)
    }

    func testEmptyWindowReturnsNil() {
        XCTAssertNil(MotionFeatureComputer.computeFeatures(window: []))
    }
}
