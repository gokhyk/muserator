import Foundation

/// Bridges generator output to the sound engine. Every event passes through
/// MusicalityGuard here — the single choke point that guarantees the hard
/// constraint "all generated pitches pass through scale-constraint masking
/// before playback" (tension-aware since M3), plus the shared onset
/// quantize/humanize and velocity clamp, regardless of which NoteGenerator
/// produced the events.
final class MIDIEventBus: MIDIEventScheduling {
    private let musicalityGuard: MusicalityGuarding
    private weak var soundEngine: SoundEngine?
    private weak var recorder: CompositionRecording?

    init(musicalityGuard: MusicalityGuarding, soundEngine: SoundEngine, recorder: CompositionRecording? = nil) {
        self.musicalityGuard = musicalityGuard
        self.soundEngine = soundEngine
        self.recorder = recorder
    }

    func schedule(_ events: [NoteEvent], conditioning: ConditioningVector, beatClock: BeatClock) {
        let processed = musicalityGuard.process(events, conditioning: conditioning)

        for event in processed {
            let onHostTime = beatClock.hostTime(forBeat: event.startBeat)
            let offHostTime = beatClock.hostTime(forBeat: event.startBeat + event.durationBeats)

            soundEngine?.scheduleNoteOn(pitch: event.pitch, velocity: event.velocity, atHostTime: onHostTime)
            soundEngine?.scheduleNoteOff(pitch: event.pitch, atHostTime: offHostTime)
        }

        // The recorder sees exactly what the sound engine plays: post-guard.
        recorder?.record(processed)
    }
}
