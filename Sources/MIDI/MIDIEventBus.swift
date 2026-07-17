import Foundation

/// Bridges generator output to the sound engine. Every pitch is passed
/// through ScaleQuantizer here — the single choke point that guarantees
/// the hard constraint "all generated pitches pass through scale-constraint
/// masking before playback," regardless of which NoteGenerator produced them.
final class MIDIEventBus: MIDIEventScheduling {
    private let key: MusicalKey
    private weak var soundEngine: SoundEngine?

    init(key: MusicalKey, soundEngine: SoundEngine) {
        self.key = key
        self.soundEngine = soundEngine
    }

    func schedule(_ events: [NoteEvent], beatClock: BeatClock) {
        for event in events {
            let pitch = ScaleQuantizer.quantize(pitch: event.pitch, key: key)
            let onHostTime = beatClock.hostTime(forBeat: event.startBeat)
            let offHostTime = beatClock.hostTime(forBeat: event.startBeat + event.durationBeats)

            soundEngine?.scheduleNoteOn(pitch: pitch, velocity: event.velocity, atHostTime: onHostTime)
            soundEngine?.scheduleNoteOff(pitch: pitch, atHostTime: offHostTime)
        }
    }
}
