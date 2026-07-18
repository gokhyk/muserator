import XCTest
@testable import GestureComposer

final class CompositionRecorderTests: XCTestCase {

    /// Half a MIDI-file tick (480 ppq) of slack for beat values that survive
    /// the write/parse round trip, plus Float32 duration storage.
    private let tickAccuracy = 2.0 / 480.0

    private func fixedConditioning() -> ConditioningVector {
        ConditioningVector(noteDensity: 4, velocity: 90, registerCenter: 60, articulation: 0.5, tension: 0.3)
    }

    /// M2 acceptance test: a deterministic replay session (seeded M1 generator)
    /// recorded to a .mid file decodes to the exact expected note list.
    func testSeededSessionRoundTripsThroughMIDIFile() throws {
        let key = MusicalKey.cMajor
        let conditioning = fixedConditioning()

        // Feed the recorder incrementally, like the live generation ticks do,
        // quantizing pitches exactly as MIDIEventBus does before playback.
        let generator = RuleBasedGenerator()
        generator.reset(key: key, seed: 42)
        let recorder = CompositionRecorder()
        recorder.begin(key: key, tempoBPM: 120, instrumentID: "test")

        var expected: [NoteEvent] = []
        for beat in stride(from: 1.0, through: 8.0, by: 1.0) {
            let quantized = generator.nextEvents(until: beat, conditioning: conditioning).map { event in
                var q = event
                q.pitch = ScaleQuantizer.quantize(pitch: event.pitch, key: key)
                return q
            }
            expected.append(contentsOf: quantized)
            recorder.record(quantized)
        }
        XCTAssertFalse(expected.isEmpty)

        let session = try XCTUnwrap(recorder.finish())
        XCTAssertEqual(session.noteCount, expected.count)
        XCTAssertEqual(session.key, key)
        XCTAssertEqual(session.tempoBPM, 120)
        let expectedLastEnd = expected.map { $0.startBeat + $0.durationBeats }.max()!
        XCTAssertEqual(session.durationSeconds, expectedLastEnd * 60 / 120, accuracy: 0.001)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-test-\(UUID().uuidString).mid")
        defer { try? FileManager.default.removeItem(at: url) }
        try session.sequence.write(to: url)

        let decoded = try MIDISequence(contentsOf: url).notes()
        XCTAssertEqual(decoded.count, expected.count)
        for (decodedNote, expectedNote) in zip(decoded, expected) {
            XCTAssertEqual(decodedNote.pitch, expectedNote.pitch)
            XCTAssertEqual(decodedNote.velocity, expectedNote.velocity)
            XCTAssertEqual(decodedNote.startBeat, expectedNote.startBeat, accuracy: tickAccuracy)
            XCTAssertEqual(decodedNote.durationBeats, expectedNote.durationBeats, accuracy: tickAccuracy)
        }

        // And the replay is deterministic: a fresh generator with the same
        // seed reproduces the identical note list.
        let replay = RuleBasedGenerator()
        replay.reset(key: key, seed: 42)
        var replayed: [NoteEvent] = []
        for beat in stride(from: 1.0, through: 8.0, by: 1.0) {
            replayed.append(contentsOf: replay.nextEvents(until: beat, conditioning: conditioning).map { event in
                var q = event
                q.pitch = ScaleQuantizer.quantize(pitch: event.pitch, key: key)
                return q
            })
        }
        XCTAssertEqual(replayed, expected)
    }

    func testFinishWithoutBeginReturnsNil() {
        XCTAssertNil(CompositionRecorder().finish())
    }

    func testFinishResetsRecorder() {
        let recorder = CompositionRecorder()
        recorder.begin(key: .aMinor, tempoBPM: 100, instrumentID: "test")
        recorder.record([NoteEvent(pitch: 60, velocity: 80, startBeat: 0, durationBeats: 1)])
        XCTAssertNotNil(recorder.finish())
        XCTAssertNil(recorder.finish())
    }

    func testRecordAfterFinishIsIgnored() {
        let recorder = CompositionRecorder()
        recorder.begin(key: .cMajor, tempoBPM: 100, instrumentID: "test")
        _ = recorder.finish()
        // Must not crash or resurrect a session (late generation ticks race stop()).
        recorder.record([NoteEvent(pitch: 60, velocity: 80, startBeat: 0, durationBeats: 1)])
        XCTAssertNil(recorder.finish())
    }

    func testEmptySessionHasZeroNotesAndDuration() throws {
        let recorder = CompositionRecorder()
        recorder.begin(key: .cMajor, tempoBPM: 100, instrumentID: "test")
        let session = try XCTUnwrap(recorder.finish())
        XCTAssertEqual(session.noteCount, 0)
        XCTAssertEqual(session.durationSeconds, 0)
    }
}
