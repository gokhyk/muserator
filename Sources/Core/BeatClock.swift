import Foundation

/// Converts between musical beats and mach host-time ticks at a fixed tempo.
/// All note scheduling flows through this so the audio thread only ever
/// consumes precomputed host times — never wall-clock math on the fly.
final class BeatClock {
    let tempoBPM: Double
    let startHostTime: UInt64

    private let ticksPerSecond: Double

    init(tempoBPM: Double, startHostTime: UInt64) {
        self.tempoBPM = tempoBPM
        self.startHostTime = startHostTime

        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        self.ticksPerSecond = 1_000_000_000.0 * Double(timebase.denom) / Double(timebase.numer)
    }

    func hostTime(forBeat beat: Double) -> UInt64 {
        let seconds = beat * secondsPerBeat
        let deltaTicks = seconds * ticksPerSecond
        return startHostTime &+ UInt64(max(0, deltaTicks))
    }

    func beat(forHostTime hostTime: UInt64) -> Double {
        guard hostTime >= startHostTime else { return 0 }
        let elapsedTicks = hostTime - startHostTime
        let seconds = Double(elapsedTicks) / ticksPerSecond
        return seconds / secondsPerBeat
    }

    func currentBeat() -> Double {
        beat(forHostTime: mach_absolute_time())
    }

    /// Converts an absolute mach host-time tick count to seconds-since-boot,
    /// independent of `startHostTime`. Used by the debug latency overlay.
    func secondsSinceBoot(forHostTime hostTime: UInt64) -> Double {
        Double(hostTime) / ticksPerSecond
    }

    private var secondsPerBeat: Double { 60.0 / tempoBPM }
}
