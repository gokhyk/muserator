import Foundation

extension MusicalKey {
    /// Root pitch class (0 = C .. 11 = B).
    var rootPitchClass: Int {
        switch self {
        case .cMajor, .cPentatonic: return 0
        case .aMinor: return 9
        case .dDorian: return 2
        }
    }

    /// Scale degree offsets in semitones from the root, one octave.
    var scaleIntervals: [Int] {
        switch self {
        case .cMajor: return [0, 2, 4, 5, 7, 9, 11]
        case .aMinor: return [0, 2, 3, 5, 7, 8, 10]
        case .cPentatonic: return [0, 2, 4, 7, 9]
        case .dDorian: return [0, 2, 3, 5, 7, 9, 10]
        }
    }

    var pitchClasses: Set<Int> {
        Set(scaleIntervals.map { (rootPitchClass + $0 + 12) % 12 })
    }

    /// All MIDI pitches in `range` that belong to this scale, ascending.
    func pitches(in range: ClosedRange<Int>) -> [Int] {
        let classes = pitchClasses
        return range.filter { classes.contains((($0 % 12) + 12) % 12) }
    }
}

/// Central scale-constraint mask. Every generated pitch — regardless of
/// which NoteGenerator produced it — passes through this before playback.
enum ScaleQuantizer {
    static func quantize(pitch: UInt8, key: MusicalKey, range: ClosedRange<Int> = 0...127) -> UInt8 {
        let candidates = key.pitches(in: range)
        guard !candidates.isEmpty else { return pitch }
        let target = Int(pitch)
        let nearest = candidates.min { abs($0 - target) < abs($1 - target) }!
        return UInt8(clamping: nearest)
    }
}
