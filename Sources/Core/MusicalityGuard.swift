import Foundation

/// The single post-processing choke point for generated notes, shared by all
/// NoteGenerators (rule-based and Core ML) via MIDIEventBus:
///
/// 1. Scale mask — out-of-scale pitches are resampled to the nearest scale
///    tone unless tension permits them through (chromaticism scales with
///    conditioning.tension). This is where CLAUDE.md's "all generated pitches
///    pass through scale-constraint masking" now lives.
/// 2. Onset quantize to a swing-aware 16th grid plus a small humanization
///    jitter, so model output locks to the pulse without sounding robotic.
/// 3. Velocity clamp to [30, 118].
///
/// All randomness comes from the seeded RNG so deterministic replay holds:
/// the same seed and event stream produce the same processed output.
final class MusicalityGuard: MusicalityGuarding {
    private var key: MusicalKey = .cMajor
    private var rng = SeededRandomNumberGenerator(seed: 0)

    /// 16th notes (beat = quarter note).
    static let gridBeats = 0.25
    /// Fraction of a grid step that off-beat 16ths are delayed. 0 = straight;
    /// M5 exposes this as a style control.
    var swing = 0.0
    static let jitterBeats = 0.015
    static let velocityRange: ClosedRange<UInt8> = 30...118
    /// Probability that an out-of-scale pitch survives at tension == 1.
    static let maxChromaticProbability = 0.6

    func reset(key: MusicalKey, seed: UInt64?) {
        self.key = key
        rng = SeededRandomNumberGenerator(seed: seed ?? 0)
    }

    func process(_ events: [NoteEvent], conditioning: ConditioningVector) -> [NoteEvent] {
        let tension = Double(clamp(conditioning.tension, 0, 1))
        return events.map { event in
            var out = event

            // 1. Tension-gated scale mask.
            let pitchClass = ((Int(event.pitch) % 12) + 12) % 12
            if !key.pitchClasses.contains(pitchClass) {
                let allowProbability = tension * Self.maxChromaticProbability
                if Double.random(in: 0..<1, using: &rng) >= allowProbability {
                    out.pitch = ScaleQuantizer.quantize(pitch: event.pitch, key: key)
                }
            }

            // 2. Swing-aware grid quantize + humanization jitter.
            let gridIndex = (event.startBeat / Self.gridBeats).rounded()
            var start = gridIndex * Self.gridBeats
            if Int(gridIndex) % 2 != 0 {
                start += swing * Self.gridBeats
            }
            start += Double.random(in: -Self.jitterBeats...Self.jitterBeats, using: &rng)
            out.startBeat = max(0, start)

            // 3. Velocity clamp.
            out.velocity = min(max(event.velocity, Self.velocityRange.lowerBound), Self.velocityRange.upperBound)

            return out
        }
    }
}
