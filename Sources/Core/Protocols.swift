import Foundation

// MARK: - Shared types (kept in sync with docs/data-model.md)

enum MusicalKey: String, Codable, CaseIterable {
    case cMajor, aMinor, cPentatonic, dDorian
}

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

struct NoteEvent: Equatable {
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

// MARK: - M1 pipeline protocols
// Every non-UI pipeline component builds against one of these, per CLAUDE.md.

protocol MotionFeatureExtracting: AnyObject {
    var onFeatureVector: ((MotionFeatureVector) -> Void)? { get set }
    func start()
    func stop()
}

protocol GestureMapping {
    func map(_ features: MotionFeatureVector) -> ConditioningVector
}

protocol MIDIEventScheduling: AnyObject {
    /// Conditioning rides along so the shared MusicalityGuard post-processing
    /// (tension-aware scale mask etc.) can be applied at the choke point.
    func schedule(_ events: [NoteEvent], conditioning: ConditioningVector, beatClock: BeatClock)
}

/// Shared post-processing between all NoteGenerators (M3): scale mask,
/// swing-aware onset quantize + humanization, velocity clamp. Seeded so
/// deterministic replay holds.
protocol MusicalityGuarding: AnyObject {
    func reset(key: MusicalKey, seed: UInt64?)
    func process(_ events: [NoteEvent], conditioning: ConditioningVector) -> [NoteEvent]
}

/// Swift mirror of the training-side tokenizer (M3). Parity with the Python
/// implementation is enforced by tests against parity_vectors.json.
protocol NoteTokenizing {
    func decode(_ tokens: [Int]) -> [NoteEvent]
    func encode(_ events: [NoteEvent]) -> [Int]
}

// MARK: - M4 personalization protocols

/// Fits a UserProfile from per-prompt calibration recordings. Returns nil
/// when there is not enough data to fit (the flow asks the user to retry).
protocol ProfileFitting {
    func fit(_ recordings: [CalibrationPrompt: [MotionFeatureVector]]) -> UserProfile?
}

/// On-device persistence for the per-user profile (Application Support).
protocol UserProfileStoring: AnyObject {
    func load() -> UserProfile?
    func save(_ profile: UserProfile) throws
    func delete() throws
}

protocol SoundEngine: AnyObject {
    func start() throws
    func stop()
    func scheduleNoteOn(pitch: UInt8, velocity: UInt8, atHostTime hostTime: UInt64)
    func scheduleNoteOff(pitch: UInt8, atHostTime hostTime: UInt64)
}

/// Precise host-time execution used by SoundEngine implementations. Firing
/// order follows host times, not enqueue order — overlapping notes depend
/// on this.
protocol HostTimeScheduling: AnyObject {
    func schedule(atHostTime hostTime: UInt64, action: @escaping () -> Void)
    func cancelAll()
}

// MARK: - M2 recording / library / playback protocols

/// A finished recording: the in-memory MusicSequence (wrapped so it is
/// disposed correctly) plus the metadata needed to save it as a Composition.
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
    /// Called with scale-quantized events, exactly as sent to the SoundEngine.
    func record(_ events: [NoteEvent])
    /// Returns nil if begin() was never called. Recorder is reset either way.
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
