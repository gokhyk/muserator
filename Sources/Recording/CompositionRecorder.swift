import Foundation

/// Builds a MusicSequence in real time from the quantized NoteEvent stream —
/// the same events, post scale-masking, that the SoundEngine plays.
///
/// Threading: record() arrives on the generation queue while begin()/finish()
/// come from the main thread; the lock makes each call atomic, and record()
/// after finish() is a safe no-op (late generation ticks can race stop()).
final class CompositionRecorder: CompositionRecording {
    private struct ActiveRecording {
        let sequence: MIDISequence
        let key: MusicalKey
        let tempoBPM: Double
        let instrumentID: String
        var noteCount = 0
        var lastNoteEndBeat = 0.0
    }

    private let lock = NSLock()
    private var active: ActiveRecording?

    func begin(key: MusicalKey, tempoBPM: Double, instrumentID: String) {
        lock.lock()
        defer { lock.unlock() }
        do {
            let sequence = try MIDISequence(tempoBPM: tempoBPM)
            active = ActiveRecording(
                sequence: sequence, key: key, tempoBPM: tempoBPM, instrumentID: instrumentID
            )
        } catch {
            active = nil
            #if DEBUG
            print("CompositionRecorder: failed to create sequence: \(error)")
            #endif
        }
    }

    func record(_ events: [NoteEvent]) {
        lock.lock()
        defer { lock.unlock() }
        guard var recording = active else { return }
        for event in events {
            do {
                try recording.sequence.addNote(event)
                recording.noteCount += 1
                recording.lastNoteEndBeat = max(recording.lastNoteEndBeat, event.startBeat + event.durationBeats)
            } catch {
                #if DEBUG
                print("CompositionRecorder: failed to add note: \(error)")
                #endif
            }
        }
        active = recording
    }

    func finish() -> RecordedSession? {
        lock.lock()
        defer { lock.unlock() }
        guard let recording = active else { return nil }
        active = nil
        return RecordedSession(
            sequence: recording.sequence,
            durationSeconds: recording.lastNoteEndBeat * 60.0 / recording.tempoBPM,
            key: recording.key,
            tempoBPM: recording.tempoBPM,
            instrumentID: recording.instrumentID,
            noteCount: recording.noteCount
        )
    }
}
