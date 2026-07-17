import Foundation

/// Single-axis one-pole low-pass filter, ~8 Hz cutoff at 100 Hz sample rate.
struct OnePoleLowPassFilter {
    private let alpha: Double
    private var y: Double = 0
    private var initialized = false

    /// - Parameters:
    ///   - cutoffHz: filter -3dB cutoff frequency.
    ///   - sampleRateHz: input sample rate.
    init(cutoffHz: Double = 8, sampleRateHz: Double = 100) {
        let dt = 1.0 / sampleRateHz
        let rc = 1.0 / (2.0 * .pi * cutoffHz)
        self.alpha = dt / (rc + dt)
    }

    mutating func filter(_ x: Double) -> Double {
        if !initialized {
            y = x
            initialized = true
        } else {
            y += alpha * (x - y)
        }
        return y
    }
}
