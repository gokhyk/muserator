import Foundation

/// A single 100 Hz motion sample after low-pass filtering.
struct MotionSample {
    var accelerationX: Double
    var accelerationY: Double
    var accelerationZ: Double
    var pitch: Double      // attitude pitch, radians
    var yawRate: Double    // rotationRate.z, rad/s
    var timestamp: TimeInterval
}

/// Pure, side-effect-free feature computation over a window of motion
/// samples. Kept separate from the CoreMotion-driven extractor so it can be
/// exercised with synthetic sine/impulse signals in unit tests.
enum MotionFeatureComputer {
    static let sampleRate: Double = 100
    static let recentWindowSeconds: Double = 0.1

    /// `window` is the full ~1s ring-buffer contents, oldest-first.
    static func computeFeatures(window: [MotionSample]) -> MotionFeatureVector? {
        guard let latest = window.last else { return nil }

        let recentCount = max(2, Int(recentWindowSeconds * sampleRate))
        let recent = Array(window.suffix(recentCount))

        let energy = computeEnergy(recent)
        let smoothness = computeSmoothness(recent)
        let tilt = computeTilt(latest.pitch)
        let yawRate = Float(latest.yawRate)
        let dominantAxis = computeDominantAxis(recent)
        let (periodicity, tempo) = computePeriodicity(window)

        return MotionFeatureVector(
            energy: energy,
            smoothness: smoothness,
            tilt: tilt,
            yawRate: yawRate,
            periodicity: periodicity,
            tempoEstimateBPM: tempo,
            dominantAxis: dominantAxis,
            timestamp: latest.timestamp
        )
    }

    // MARK: - energy

    private static let referenceMaxAcceleration = 2.0 // g, clamp reference

    private static func magnitude(_ s: MotionSample) -> Double {
        (s.accelerationX * s.accelerationX
            + s.accelerationY * s.accelerationY
            + s.accelerationZ * s.accelerationZ).squareRoot()
    }

    private static func computeEnergy(_ samples: [MotionSample]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumSquares = samples.reduce(0.0) { $0 + pow(magnitude($1), 2) }
        let rms = (sumSquares / Double(samples.count)).squareRoot()
        return Float(clamp(rms / referenceMaxAcceleration, 0, 1))
    }

    // MARK: - smoothness (inverse normalized jerk)

    private static let referenceMaxJerk = 40.0 // g/s, clamp reference

    private static func computeSmoothness(_ samples: [MotionSample]) -> Float {
        guard samples.count >= 2 else { return 1 }
        var jerkSum = 0.0
        var count = 0
        for i in 1..<samples.count {
            let dt = samples[i].timestamp - samples[i - 1].timestamp
            guard dt > 0 else { continue }
            let dMag = magnitude(samples[i]) - magnitude(samples[i - 1])
            jerkSum += abs(dMag / dt)
            count += 1
        }
        guard count > 0 else { return 1 }
        let meanJerk = jerkSum / Double(count)
        let normalizedJerk = clamp(meanJerk / referenceMaxJerk, 0, 1)
        return Float(1.0 - normalizedJerk)
    }

    // MARK: - tilt

    private static func computeTilt(_ pitch: Double) -> Float {
        Float(clamp(pitch / (.pi / 2), -1, 1))
    }

    // MARK: - dominant axis

    private static func computeDominantAxis(_ samples: [MotionSample]) -> Int {
        guard !samples.isEmpty else { return 0 }
        let xs = samples.map { $0.accelerationX }
        let ys = samples.map { $0.accelerationY }
        let zs = samples.map { $0.accelerationZ }
        let variances = [variance(xs), variance(ys), variance(zs)]
        var bestIndex = 0
        for i in 1..<variances.count where variances[i] > variances[bestIndex] {
            bestIndex = i
        }
        return bestIndex
    }

    private static func variance(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count)
    }

    // MARK: - periodicity (autocorrelation of the short-time energy envelope)

    private static let envelopeFrameCount = 10
    private static let periodicityThreshold = 0.6

    private static func computePeriodicity(_ window: [MotionSample]) -> (Float?, Double?) {
        guard window.count >= envelopeFrameCount * 2 else { return (nil, nil) }

        let frameSize = window.count / envelopeFrameCount
        var envelope: [Double] = []
        envelope.reserveCapacity(envelopeFrameCount)
        for i in 0..<envelopeFrameCount {
            let start = i * frameSize
            let end = min(start + frameSize, window.count)
            guard start < end else { continue }
            let frame = window[start..<end]
            let sumSquares = frame.reduce(0.0) { $0 + pow(magnitude($1), 2) }
            envelope.append((sumSquares / Double(frame.count)).squareRoot())
        }
        guard envelope.count >= 4 else { return (nil, nil) }

        let frameDuration = Double(frameSize) / sampleRate
        let mean = envelope.reduce(0, +) / Double(envelope.count)
        let centered = envelope.map { $0 - mean }
        let energy0 = centered.reduce(0) { $0 + $1 * $1 }
        guard energy0 > 0 else { return (nil, nil) }

        var bestLag = 0
        var bestScore = -Double.infinity
        for lag in 1..<centered.count {
            var sum = 0.0
            for i in 0..<(centered.count - lag) {
                sum += centered[i] * centered[i + lag]
            }
            let score = sum / energy0
            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }

        guard bestLag > 0, bestScore >= periodicityThreshold else { return (nil, nil) }
        let periodSeconds = Double(bestLag) * frameDuration
        guard periodSeconds > 0 else { return (nil, nil) }
        let bpm = 60.0 / periodSeconds
        return (Float(clamp(bestScore, 0, 1)), bpm)
    }
}

func clamp<T: Comparable>(_ value: T, _ lo: T, _ hi: T) -> T {
    min(max(value, lo), hi)
}
