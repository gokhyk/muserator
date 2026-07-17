import Foundation

/// Scale-constrained melody walker. Step size and direction-change
/// probability come from energy; leap probability from tension; octave
/// center follows registerCenter; gate length follows articulation.
///
/// Deterministic: given the same seed and the same sequence of
/// (until, conditioning) calls, produces the exact same NoteEvent stream —
/// this is what CLAUDE.md's "deterministic replay" requires.
final class RuleBasedGenerator: NoteGenerator {
    private var key: MusicalKey = .cMajor
    private var rng: SeededRandomNumberGenerator = SeededRandomNumberGenerator(seed: 0)

    private var cursorBeat: Double = 0
    private var currentPitchIndex: Int = 0

    private let pitchRange = 36...96 // covers registerCenter [48,84] with headroom for leaps

    func reset(key: MusicalKey, seed: UInt64?) {
        self.key = key
        self.rng = SeededRandomNumberGenerator(seed: seed ?? 0)
        self.cursorBeat = 0
        self.currentPitchIndex = 0
    }

    func nextEvents(until beat: Double, conditioning: ConditioningVector) -> [NoteEvent] {
        guard cursorBeat < beat else { return [] }

        let scalePitches = key.pitches(in: pitchRange)
        guard !scalePitches.isEmpty else { return [] }

        let noteDensity = max(conditioning.noteDensity, 0.001)
        let interval = 1.0 / Double(noteDensity)

        var events: [NoteEvent] = []
        while cursorBeat < beat {
            let pitch = walk(scalePitches: scalePitches, conditioning: conditioning)
            let duration = interval * Double(clamp(conditioning.articulation, 0.2, 1.0))
            let velocity = UInt8(clamp(conditioning.velocity, 1, 127).rounded())

            events.append(NoteEvent(
                pitch: UInt8(clamping: pitch),
                velocity: velocity,
                startBeat: cursorBeat,
                durationBeats: duration
            ))

            cursorBeat += interval
        }
        return events
    }

    private func walk(scalePitches: [Int], conditioning: ConditioningVector) -> Int {
        if currentPitchIndex >= scalePitches.count || currentPitchIndex < 0 {
            currentPitchIndex = nearestIndex(scalePitches: scalePitches, target: Int(conditioning.registerCenter))
        }

        let energy = clamp(conditioning.energyProxy, 0, 1)
        let tension = clamp(conditioning.tension, 0, 1)

        let leapProbability = Double(tension) * 0.5
        let stepSize: Int
        if Double.random(in: 0..<1, using: &rng) < leapProbability {
            stepSize = Int.random(in: 2...4, using: &rng)
        } else {
            stepSize = 1
        }

        let directionChangeProbability = 0.3 + Double(energy) * 0.4
        let direction: Int
        if Double.random(in: 0..<1, using: &rng) < directionChangeProbability {
            direction = Bool.random(using: &rng) ? 1 : -1
        } else {
            direction = lastDirection
        }
        lastDirection = direction

        var nextIndex = currentPitchIndex + direction * stepSize
        nextIndex = clamp(nextIndex, 0, scalePitches.count - 1)

        // Gently pull back toward the register center so long walks don't
        // drift out of the comfortable range.
        let centerIndex = nearestIndex(scalePitches: scalePitches, target: Int(conditioning.registerCenter))
        if abs(nextIndex - centerIndex) > 8 {
            nextIndex = centerIndex
        }

        currentPitchIndex = nextIndex
        return scalePitches[nextIndex]
    }

    private var lastDirection: Int = 1

    private func nearestIndex(scalePitches: [Int], target: Int) -> Int {
        var bestIndex = 0
        var bestDistance = Int.max
        for (i, pitch) in scalePitches.enumerated() {
            let distance = abs(pitch - target)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = i
            }
        }
        return bestIndex
    }
}

private extension ConditioningVector {
    /// energy isn't carried directly on ConditioningVector; noteDensity and
    /// velocity both derive from it, so reconstruct a normalized proxy for
    /// walk dynamics (step-size / direction-change probability).
    var energyProxy: Float {
        let densityRange: ClosedRange<Float> = 0.5...8
        return clamp((noteDensity - densityRange.lowerBound) / (densityRange.upperBound - densityRange.lowerBound), 0, 1)
    }
}
