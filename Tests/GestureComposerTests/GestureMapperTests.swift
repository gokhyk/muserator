import XCTest
@testable import GestureComposer

final class GestureMapperTests: XCTestCase {
    private let mapper = GestureMapper()

    private func features(energy: Float = 0, smoothness: Float = 0, tilt: Float = 0, yawRate: Float = 0) -> MotionFeatureVector {
        MotionFeatureVector(energy: energy, smoothness: smoothness, tilt: tilt, yawRate: yawRate,
                             periodicity: nil, tempoEstimateBPM: nil, dominantAxis: 0, timestamp: 0)
    }

    func testMinEnergyMapsToRangeFloors() {
        let conditioning = mapper.map(features(energy: 0))
        XCTAssertEqual(conditioning.noteDensity, 0.5, accuracy: 0.001)
        XCTAssertEqual(conditioning.velocity, 40, accuracy: 0.001)
    }

    func testMaxEnergyMapsToRangeCeilings() {
        let conditioning = mapper.map(features(energy: 1))
        XCTAssertEqual(conditioning.noteDensity, 8, accuracy: 0.001)
        XCTAssertEqual(conditioning.velocity, 115, accuracy: 0.001)
    }

    func testTiltExtremesMapToRegisterRange() {
        let low = mapper.map(features(tilt: -1))
        let high = mapper.map(features(tilt: 1))
        XCTAssertEqual(low.registerCenter, 48, accuracy: 0.001)
        XCTAssertEqual(high.registerCenter, 84, accuracy: 0.001)
    }

    func testSmoothnessMapsToArticulationRange() {
        let staccato = mapper.map(features(smoothness: 0))
        let legato = mapper.map(features(smoothness: 1))
        XCTAssertEqual(staccato.articulation, 0.2, accuracy: 0.001)
        XCTAssertEqual(legato.articulation, 1.0, accuracy: 0.001)
    }

    func testYawRateMagnitudeMapsToTension() {
        let still = mapper.map(features(yawRate: 0))
        let spinning = mapper.map(features(yawRate: 6))
        XCTAssertEqual(still.tension, 0, accuracy: 0.001)
        XCTAssertEqual(spinning.tension, 1, accuracy: 0.001)
    }

    func testNegativeYawRateProducesSameTensionAsPositive() {
        let negative = mapper.map(features(yawRate: -3))
        let positive = mapper.map(features(yawRate: 3))
        XCTAssertEqual(negative.tension, positive.tension, accuracy: 0.001)
    }
}
