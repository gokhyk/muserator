import XCTest
@testable import GestureComposer

final class BeatClockTests: XCTestCase {
    func testBeatAndHostTimeRoundTrip() {
        let start = mach_absolute_time()
        let clock = BeatClock(tempoBPM: 120, startHostTime: start)

        for beat in [0.0, 0.5, 1.0, 4.25, 16.0] {
            let hostTime = clock.hostTime(forBeat: beat)
            let roundTripped = clock.beat(forHostTime: hostTime)
            XCTAssertEqual(roundTripped, beat, accuracy: 0.001)
        }
    }

    func testHostTimeAdvancesWithBeat() {
        let clock = BeatClock(tempoBPM: 100, startHostTime: mach_absolute_time())
        let t0 = clock.hostTime(forBeat: 0)
        let t1 = clock.hostTime(forBeat: 1)
        XCTAssertGreaterThan(t1, t0)
    }

    func testBeatBeforeStartClampsToZero() {
        let start = mach_absolute_time()
        let clock = BeatClock(tempoBPM: 100, startHostTime: start + 1_000_000_000)
        XCTAssertEqual(clock.beat(forHostTime: start), 0)
    }

    func testFasterTempoShortensBeatDuration() {
        let start = mach_absolute_time()
        let slow = BeatClock(tempoBPM: 60, startHostTime: start)
        let fast = BeatClock(tempoBPM: 120, startHostTime: start)
        XCTAssertLessThan(fast.hostTime(forBeat: 1), slow.hostTime(forBeat: 1))
    }
}
