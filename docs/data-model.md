# Shared Data Model & Types

Single source of truth for types used across milestones. Implement in
`Sources/Core/`. Keep this file in sync with the code.

```swift
enum MusicalKey: String, Codable { case cMajor, aMinor, cPentatonic, dDorian }

struct MotionFeatureVector {           // produced at 30 Hz
    var energy: Float                  // [0, 1] after normalization
    var smoothness: Float              // [0, 1]
    var tilt: Float                    // [-1, 1]
    var yawRate: Float                 // rad/s, signed
    var periodicity: Float?            // autocorrelation peak, nil if none
    var tempoEstimateBPM: Double?
    var dominantAxis: Int              // 0=x 1=y 2=z
    var timestamp: TimeInterval        // host time
}

struct ConditioningVector {
    var noteDensity: Float             // notes per beat [0.5, 8]
    var velocity: Float                // [40, 115]
    var registerCenter: Float          // MIDI [48, 84]
    var articulation: Float            // gate ratio [0.2, 1.0]
    var tension: Float                 // [0, 1] diatonic→chromatic
}

struct NoteEvent {
    var pitch: UInt8
    var velocity: UInt8
    var startBeat: Double
    var durationBeats: Double
}

protocol NoteGenerator {
    func nextEvents(until beat: Double,
                    conditioning: ConditioningVector) -> [NoteEvent]
    func reset(key: MusicalKey, seed: UInt64?)
}

struct UserProfile: Codable {
    var featureRanges: [String: ClosedRange<Float>]
    var mappingWeights: [[Float]]
    var calibrationDate: Date?
}

struct Composition: Codable, Identifiable {
    let id: UUID
    var title: String
    var createdAt: Date
    var duration: TimeInterval
    var key: MusicalKey
    var tempoBPM: Double
    var instrumentID: String
    var midiFileRelativePath: String
}
```

Tokenizer config (M3) lives in tokenizer.json bundled from training/; the Swift
mirror must pass parity tests against parity_vectors.json.
