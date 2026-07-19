import XCTest
@testable import GestureComposer

final class CompositionPlayerTests: XCTestCase {
    private var midiFileURL: URL!

    override func setUpWithError() throws {
        // A real 2-beat .mid at 120 BPM, produced by the same recorder path
        // the app uses (duration: last note ends at beat 2 -> 1 second).
        let recorder = CompositionRecorder()
        recorder.begin(key: .cMajor, tempoBPM: 120, instrumentID: "test")
        recorder.record([
            NoteEvent(pitch: 60, velocity: 80, startBeat: 0, durationBeats: 1),
            NoteEvent(pitch: 64, velocity: 80, startBeat: 1, durationBeats: 1),
        ])
        let session = try XCTUnwrap(recorder.finish())

        midiFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("player-tests-\(UUID().uuidString).mid")
        try session.sequence.write(to: midiFileURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: midiFileURL)
    }

    func testLoadExposesDurationAndStartsPausedAtZero() throws {
        let player = CompositionPlayer()
        try player.load(midiFileURL: midiFileURL)

        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentPosition, 0)
        XCTAssertGreaterThan(player.duration, 0)
    }

    func testLoadMissingFileThrows() {
        let player = CompositionPlayer()
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("does-not-exist-\(UUID().uuidString).mid")
        XCTAssertThrowsError(try player.load(midiFileURL: missing))
    }

    func testSeekClampsToValidRange() throws {
        let player = CompositionPlayer()
        try player.load(midiFileURL: midiFileURL)

        player.seek(to: -5)
        XCTAssertEqual(player.currentPosition, 0)

        player.seek(to: player.duration + 100)
        XCTAssertEqual(player.currentPosition, player.duration, accuracy: 0.01)

        let middle = player.duration / 2
        player.seek(to: middle)
        XCTAssertEqual(player.currentPosition, middle, accuracy: 0.01)
    }

    func testPauseAndSeekBeforeLoadAreSafeNoOps() {
        let player = CompositionPlayer()
        player.pause()
        player.seek(to: 3)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentPosition, 0)
        XCTAssertEqual(player.duration, 0)
    }
}
