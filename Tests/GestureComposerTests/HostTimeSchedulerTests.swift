import XCTest
@testable import GestureComposer

final class HostTimeSchedulerTests: XCTestCase {
    private var secondsPerTick: Double = 0
    private var ticksPerSecond: Double = 0

    override func setUp() {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        secondsPerTick = Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000.0
        ticksPerSecond = 1.0 / secondsPerTick
    }

    private func hostTime(secondsFromNow seconds: Double) -> UInt64 {
        mach_absolute_time() &+ UInt64(seconds * ticksPerSecond)
    }

    /// The regression that motivated this class: a far-future event scheduled
    /// FIRST must not delay events scheduled after it with earlier deadlines
    /// (a long note's off outlives many later ons).
    func testEarlierEventsFireBeforeLaterScheduledFarFutureEvent() {
        let scheduler = HostTimeScheduler()
        let expectation = expectation(description: "all near events fired")
        expectation.expectedFulfillmentCount = 3

        let order = OrderRecorder()
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 10.0)) {
            order.append("far")
        }
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.05)) {
            order.append("near1"); expectation.fulfill()
        }
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.10)) {
            order.append("near2"); expectation.fulfill()
        }
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.15)) {
            order.append("near3"); expectation.fulfill()
        }

        wait(for: [expectation], timeout: 2.0)
        XCTAssertEqual(order.values, ["near1", "near2", "near3"],
                       "near events must fire in time order, not behind the far-future one")
        scheduler.cancelAll()
    }

    func testFiresInHostTimeOrderNotEnqueueOrder() {
        let scheduler = HostTimeScheduler()
        let expectation = expectation(description: "all fired")
        expectation.expectedFulfillmentCount = 3

        let order = OrderRecorder()
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.15)) { order.append("c"); expectation.fulfill() }
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.05)) { order.append("a"); expectation.fulfill() }
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.10)) { order.append("b"); expectation.fulfill() }

        wait(for: [expectation], timeout: 2.0)
        XCTAssertEqual(order.values, ["a", "b", "c"])
    }

    func testPastHostTimeFiresImmediately() {
        let scheduler = HostTimeScheduler()
        let expectation = expectation(description: "fired")
        scheduler.schedule(atHostTime: mach_absolute_time()) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)
    }

    func testCancelAllDropsPendingEvents() {
        let scheduler = HostTimeScheduler()
        let fired = OrderRecorder()
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.1)) { fired.append("dropped") }
        scheduler.cancelAll()

        let expectation = expectation(description: "later event still fires")
        scheduler.schedule(atHostTime: hostTime(secondsFromNow: 0.15)) {
            fired.append("kept"); expectation.fulfill()
        }
        wait(for: [expectation], timeout: 2.0)
        XCTAssertEqual(fired.values, ["kept"], "cancelAll must drop pending events but keep the scheduler usable")
    }

    func testTimingAccuracyWithinAFewMilliseconds() {
        let scheduler = HostTimeScheduler()
        let expectation = expectation(description: "fired")
        let target = hostTime(secondsFromNow: 0.1)
        var firedAt: UInt64 = 0
        scheduler.schedule(atHostTime: target) {
            firedAt = mach_absolute_time()
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 2.0)
        XCTAssertGreaterThanOrEqual(firedAt, target, "must never fire early")
        let lateSeconds = Double(firedAt - target) * secondsPerTick
        XCTAssertLessThan(lateSeconds, 0.005, "fired \(lateSeconds * 1000) ms late")
    }
}

/// Thread-safe append-only list for asserting firing order.
private final class OrderRecorder {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
