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

// M2: a finished recording, handed from CompositionRecorder to LibraryStore.
// MIDISequence is the owning wrapper around a CoreAudio MusicSequence.
struct RecordedSession {
    let sequence: MIDISequence
    let durationSeconds: TimeInterval
    let key: MusicalKey
    let tempoBPM: Double
    let instrumentID: String
    let noteCount: Int
}

protocol CompositionRecording: AnyObject {
    func begin(key: MusicalKey, tempoBPM: Double, instrumentID: String)
    func record(_ events: [NoteEvent])   // scale-quantized, as played
    func finish() -> RecordedSession?
}

protocol LibraryStoring: AnyObject {
    var compositions: [Composition] { get }
    @discardableResult
    func add(_ session: RecordedSession, title: String) throws -> Composition
    func rename(_ id: UUID, to title: String) throws
    func delete(_ id: UUID) throws
    func midiFileURL(for composition: Composition) -> URL
}

protocol CompositionPlaying: AnyObject {
    var isPlaying: Bool { get }
    var duration: TimeInterval { get }
    var currentPosition: TimeInterval { get }
    func load(midiFileURL: URL) throws
    func play()
    func pause()
    func seek(to position: TimeInterval)
}

// M3: shared post-processing for all generators (scale mask, onset
// quantize/humanize, velocity clamp), applied at the MIDIEventBus choke
// point — which is why MIDIEventScheduling.schedule carries conditioning.
protocol MusicalityGuarding: AnyObject {
    func reset(key: MusicalKey, seed: UInt64?)
    func process(_ events: [NoteEvent], conditioning: ConditioningVector) -> [NoteEvent]
}

// M3: Swift mirror of the training-side tokenizer; parity enforced against
// parity_vectors.json.
protocol NoteTokenizing {
    func decode(_ tokens: [Int]) -> [NoteEvent]
    func encode(_ events: [NoteEvent]) -> [Int]
}

// M4: personalization. UserProfile.featureRanges keys and mappingWeights
// columns follow MappedFeature order (energy, smoothness, tilt, yawRate)
// plus a trailing bias column; rows are the five conditioning outputs.
protocol ProfileFitting {
    func fit(_ recordings: [CalibrationPrompt: [MotionFeatureVector]]) -> UserProfile?
}

protocol UserProfileStoring: AnyObject {
    func load() -> UserProfile?
    func save(_ profile: UserProfile) throws
    func delete() throws
}
```

Tokenizer config (M3) lives in tokenizer.json bundled from training/; the Swift
mirror must pass parity tests against parity_vectors.json.
