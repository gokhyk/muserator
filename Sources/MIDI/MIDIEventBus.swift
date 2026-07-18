import Foundation

/// Bridges generator output to the sound engine. Every pitch is passed
/// through ScaleQuantizer here — the single choke point that guarantees
/// the hard constraint "all generated pitches pass through scale-constraint
/// masking before playback," regardless of which NoteGenerator produced them.
final class MIDIEventBus: MIDIEventScheduling {
    private let key: MusicalKey
    private weak var soundEngine: SoundEngine?
    private weak var recorder: CompositionRecording?

    init(key: MusicalKey, soundEngine: SoundEngine, recorder: CompositionRecording? = nil) {
        self.key = key
        self.soundEngine = soundEngine
        self.recorder = recorder
    }

    func schedule(_ events: [NoteEvent], beatClock: BeatClock) {
        var quantized: [NoteEvent] = []
        quantized.reserveCapacity(events.count)

        for event in events {
            let pitch = ScaleQuantizer.quantize(pitch: event.pitch, key: key)
            let onHostTime = beatClock.hostTime(forBeat: event.startBeat)
            let offHostTime = beatClock.hostTime(forBeat: event.startBeat + event.durationBeats)

            soundEngine?.scheduleNoteOn(pitch: pitch, velocity: event.velocity, atHostTime: onHostTime)
            soundEngine?.scheduleNoteOff(pitch: pitch, atHostTime: offHostTime)

            var recorded = event
            recorded.pitch = pitch
            quantized.append(recorded)
        }

        // The recorder sees exactly what the sound engine plays: quantized
        // pitches, post scale-masking.
        recorder?.record(quantized)
    }
}
