import XCTest
@testable import GestureComposer

final class LibraryStoreTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    private func makeSession() throws -> RecordedSession {
        let recorder = CompositionRecorder()
        recorder.begin(key: .cMajor, tempoBPM: 110, instrumentID: "test")
        recorder.record([
            NoteEvent(pitch: 60, velocity: 80, startBeat: 0, durationBeats: 0.5),
            NoteEvent(pitch: 64, velocity: 85, startBeat: 1, durationBeats: 0.5),
        ])
        return try XCTUnwrap(recorder.finish())
    }

    func testAddWritesMIDIFileAndPersistsMetadata() throws {
        let store = LibraryStore(directory: tempDirectory)
        let composition = try store.add(makeSession(), title: "First Take")

        XCTAssertEqual(store.compositions.count, 1)
        XCTAssertEqual(composition.title, "First Take")
        XCTAssertEqual(composition.key, .cMajor)
        XCTAssertEqual(composition.tempoBPM, 110)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.midiFileURL(for: composition).path))

        // A fresh store over the same directory loads the same library.
        let reloaded = LibraryStore(directory: tempDirectory)
        XCTAssertEqual(reloaded.compositions.map(\.id), [composition.id])
        XCTAssertEqual(reloaded.compositions.first?.title, "First Take")
    }

    func testSavedMIDIFileDecodesToRecordedNotes() throws {
        let store = LibraryStore(directory: tempDirectory)
        let composition = try store.add(makeSession(), title: "Decode Check")

        let notes = try MIDISequence(contentsOf: store.midiFileURL(for: composition)).notes()
        XCTAssertEqual(notes.map(\.pitch), [60, 64])
    }

    func testRenamePersistsAcrossReload() throws {
        let store = LibraryStore(directory: tempDirectory)
        let composition = try store.add(makeSession(), title: "Old Name")

        try store.rename(composition.id, to: "New Name")
        XCTAssertEqual(store.compositions.first?.title, "New Name")

        let reloaded = LibraryStore(directory: tempDirectory)
        XCTAssertEqual(reloaded.compositions.first?.title, "New Name")
    }

    func testDeleteRemovesEntryAndMIDIFile() throws {
        let store = LibraryStore(directory: tempDirectory)
        let composition = try store.add(makeSession(), title: "Doomed")
        let midiURL = store.midiFileURL(for: composition)

        try store.delete(composition.id)
        XCTAssertTrue(store.compositions.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: midiURL.path))

        let reloaded = LibraryStore(directory: tempDirectory)
        XCTAssertTrue(reloaded.compositions.isEmpty)
    }

    func testRenameUnknownIDThrows() {
        let store = LibraryStore(directory: tempDirectory)
        XCTAssertThrowsError(try store.rename(UUID(), to: "Nope"))
    }

    func testDeleteUnknownIDThrows() {
        let store = LibraryStore(directory: tempDirectory)
        XCTAssertThrowsError(try store.delete(UUID()))
    }
}
