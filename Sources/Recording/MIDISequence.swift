import AudioToolbox

/// Owning wrapper around a CoreAudio MusicSequence so ownership is explicit
/// and disposal is automatic. All beat values are MusicTimeStamps (quarter
/// notes), matching NoteEvent.startBeat directly.
final class MIDISequence {
    enum SequenceError: Error {
        case osStatus(OSStatus, operation: String)
    }

    /// Standard MIDI file resolution used for export (ticks per quarter note).
    static let ticksPerQuarterNote: Int16 = 480

    let sequence: MusicSequence

    /// Creates an empty sequence with a tempo event and one instrument track.
    init(tempoBPM: Double) throws {
        var newSequence: MusicSequence?
        try Self.check(NewMusicSequence(&newSequence), "NewMusicSequence")
        sequence = newSequence!

        var tempoTrack: MusicTrack?
        try Self.check(MusicSequenceGetTempoTrack(sequence, &tempoTrack), "MusicSequenceGetTempoTrack")
        try Self.check(MusicTrackNewExtendedTempoEvent(tempoTrack!, 0, tempoBPM), "MusicTrackNewExtendedTempoEvent")

        var newTrack: MusicTrack?
        try Self.check(MusicSequenceNewTrack(sequence, &newTrack), "MusicSequenceNewTrack")
        instrumentTrack = newTrack!
    }

    /// Loads an existing .mid file (used by playback metadata and tests).
    init(contentsOf url: URL) throws {
        var newSequence: MusicSequence?
        try Self.check(NewMusicSequence(&newSequence), "NewMusicSequence")
        sequence = newSequence!

        do {
            try Self.check(
                MusicSequenceFileLoad(sequence, url as CFURL, .midiType, MusicSequenceLoadFlags()),
                "MusicSequenceFileLoad"
            )
        } catch {
            DisposeMusicSequence(sequence)
            throw error
        }

        var firstTrack: MusicTrack?
        try? Self.check(MusicSequenceGetIndTrack(sequence, 0, &firstTrack), "MusicSequenceGetIndTrack")
        instrumentTrack = firstTrack
    }

    deinit {
        DisposeMusicSequence(sequence)
    }

    /// The single instrument track (per spec: tempo track + one instrument track).
    private(set) var instrumentTrack: MusicTrack?

    func addNote(_ event: NoteEvent) throws {
        guard let track = instrumentTrack else { return }
        var message = MIDINoteMessage(
            channel: 0,
            note: event.pitch,
            velocity: event.velocity,
            releaseVelocity: 0,
            duration: Float32(event.durationBeats)
        )
        try Self.check(
            MusicTrackNewMIDINoteEvent(track, MusicTimeStamp(event.startBeat), &message),
            "MusicTrackNewMIDINoteEvent"
        )
    }

    func write(to url: URL) throws {
        try Self.check(
            MusicSequenceFileCreate(sequence, url as CFURL, .midiType, .eraseFile, Self.ticksPerQuarterNote),
            "MusicSequenceFileCreate"
        )
    }

    /// All note events across instrument tracks, in beat time, sorted by start.
    func notes() throws -> [NoteEvent] {
        var trackCount: UInt32 = 0
        try Self.check(MusicSequenceGetTrackCount(sequence, &trackCount), "MusicSequenceGetTrackCount")

        var events: [NoteEvent] = []
        for trackIndex in 0..<trackCount {
            var track: MusicTrack?
            try Self.check(MusicSequenceGetIndTrack(sequence, trackIndex, &track), "MusicSequenceGetIndTrack")

            var iterator: MusicEventIterator?
            try Self.check(NewMusicEventIterator(track!, &iterator), "NewMusicEventIterator")
            defer { DisposeMusicEventIterator(iterator!) }

            var hasEvent = DarwinBoolean(false)
            MusicEventIteratorHasCurrentEvent(iterator!, &hasEvent)
            while hasEvent.boolValue {
                var timestamp: MusicTimeStamp = 0
                var eventType: MusicEventType = 0
                var eventData: UnsafeRawPointer?
                var eventDataSize: UInt32 = 0
                try Self.check(
                    MusicEventIteratorGetEventInfo(iterator!, &timestamp, &eventType, &eventData, &eventDataSize),
                    "MusicEventIteratorGetEventInfo"
                )

                if eventType == kMusicEventType_MIDINoteMessage, let data = eventData {
                    let note = data.load(as: MIDINoteMessage.self)
                    events.append(NoteEvent(
                        pitch: note.note,
                        velocity: note.velocity,
                        startBeat: Double(timestamp),
                        durationBeats: Double(note.duration)
                    ))
                }

                MusicEventIteratorNextEvent(iterator!)
                MusicEventIteratorHasCurrentEvent(iterator!, &hasEvent)
            }
        }
        return events.sorted { $0.startBeat < $1.startBeat }
    }

    private static func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw SequenceError.osStatus(status, operation: operation) }
    }
}
