import Foundation

/// Fires actions at precise mach host times, regardless of the order they
/// were scheduled in. A min-heap keyed by host time feeds one dedicated
/// user-interactive thread: it sleeps until the earliest deadline (condition
/// wait, interruptible when an earlier event arrives), switches to
/// mach_wait_until for the final few milliseconds for precision, then fires.
///
/// This replaces the old FIFO dispatch-queue approach, which blocked on each
/// event in *enqueue* order — correct only while events never overlap. Model
/// generated notes overlap freely (a long note's off outlives later ons), so
/// ordering must come from the host times themselves.
final class HostTimeScheduler: HostTimeScheduling {
    private struct Entry {
        let hostTime: UInt64
        let sequence: UInt64      // FIFO tiebreaker for equal host times
        let action: () -> Void
    }

    /// Below this remaining time we stop condition-waiting and spin into
    /// mach_wait_until; late-arriving earlier events can be delayed at most
    /// this much (events always arrive with generation lookahead, so never).
    private static let preciseWindowSeconds = 0.004

    private let condition = NSCondition()
    private var heap: [Entry] = []
    private var nextSequence: UInt64 = 0
    private var running = true
    private let secondsPerTick: Double

    init() {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        secondsPerTick = Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000.0

        let thread = Thread { [weak self] in self?.run() }
        thread.name = "com.gesturecomposer.audio.hosttimescheduler"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    deinit {
        condition.lock()
        running = false
        condition.signal()
        condition.unlock()
    }

    func schedule(atHostTime hostTime: UInt64, action: @escaping () -> Void) {
        condition.lock()
        push(Entry(hostTime: hostTime, sequence: nextSequence, action: action))
        nextSequence += 1
        condition.signal()
        condition.unlock()
    }

    func cancelAll() {
        condition.lock()
        heap.removeAll()
        condition.signal()
        condition.unlock()
    }

    // MARK: - Scheduler thread

    private func run() {
        condition.lock()
        while running {
            guard let earliest = heap.first else {
                condition.wait()
                continue
            }

            let now = mach_absolute_time()
            if earliest.hostTime > now {
                let remaining = Double(earliest.hostTime - now) * secondsPerTick
                if remaining > Self.preciseWindowSeconds {
                    // Interruptible sleep; re-evaluates if an earlier event
                    // arrives or cancelAll/deinit signals.
                    condition.wait(until: Date(timeIntervalSinceNow: remaining - Self.preciseWindowSeconds + 0.001))
                    continue
                }
                condition.unlock()
                mach_wait_until(earliest.hostTime)
                condition.lock()
            }

            // Fire everything due, outside the lock.
            var due: [Entry] = []
            let fireTime = mach_absolute_time()
            while let first = heap.first, first.hostTime <= fireTime {
                due.append(pop())
            }
            condition.unlock()
            for entry in due {
                entry.action()
            }
            condition.lock()
        }
        condition.unlock()
    }

    // MARK: - Min-heap (hostTime, then sequence)

    private func precedes(_ a: Entry, _ b: Entry) -> Bool {
        a.hostTime != b.hostTime ? a.hostTime < b.hostTime : a.sequence < b.sequence
    }

    private func push(_ entry: Entry) {
        heap.append(entry)
        var child = heap.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard precedes(heap[child], heap[parent]) else { break }
            heap.swapAt(child, parent)
            child = parent
        }
    }

    private func pop() -> Entry {
        let top = heap[0]
        heap[0] = heap[heap.count - 1]
        heap.removeLast()
        var parent = 0
        while true {
            let left = 2 * parent + 1
            let right = left + 1
            var smallest = parent
            if left < heap.count && precedes(heap[left], heap[smallest]) { smallest = left }
            if right < heap.count && precedes(heap[right], heap[smallest]) { smallest = right }
            if smallest == parent { break }
            heap.swapAt(parent, smallest)
            parent = smallest
        }
        return top
    }
}
