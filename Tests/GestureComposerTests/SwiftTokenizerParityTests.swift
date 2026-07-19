import XCTest
@testable import GestureComposer

/// The contract with the Python training side (docs/m3-generative-model.md):
/// decoding parity_vectors.json must reproduce the expected NoteEvents
/// exactly. This suite must never be skipped — a missing resource is a
/// failure, not a skip.
final class SwiftTokenizerParityTests: XCTestCase {
    private struct ParityCase: Codable {
        let caseName: String
        let tokens: [Int]
        let expectedNotes: [ExpectedNote]

        enum CodingKeys: String, CodingKey {
            case caseName = "case"
            case tokens
            case expectedNotes = "expected_notes"
        }
    }

    private struct ExpectedNote: Codable {
        let pitch: UInt8
        let velocity: UInt8
        let startBeat: Double
        let durationBeats: Double

        enum CodingKeys: String, CodingKey {
            case pitch
            case velocity
            case startBeat = "start_beat"
            case durationBeats = "duration_beats"
        }
    }

    /// The Python side writes expected beat values rounded to 6 decimal
    /// places, so "exact" for the continuous fields means equality at 1e-6;
    /// pitch and velocity are integers and compared strictly.
    private let beatAccuracy = 1e-6

    private func loadCases() throws -> [ParityCase] {
        let url = try XCTUnwrap(
            Bundle(for: SwiftTokenizerParityTests.self)
                .url(forResource: "parity_vectors", withExtension: "json"),
            "parity_vectors.json missing from test bundle — parity must never be skipped"
        )
        return try JSONDecoder().decode([ParityCase].self, from: Data(contentsOf: url))
    }

    private func makeTokenizer() throws -> SwiftTokenizer {
        SwiftTokenizer(config: try TokenizerConfig.loadBundled())
    }

    func testDecodeMatchesParityVectorsExactly() throws {
        let tokenizer = try makeTokenizer()
        let cases = try loadCases()
        XCTAssertFalse(cases.isEmpty)

        for parityCase in cases {
            let decoded = tokenizer.decode(parityCase.tokens)
            XCTAssertEqual(
                decoded.count, parityCase.expectedNotes.count,
                "case \(parityCase.caseName): note count mismatch"
            )
            for (index, (note, expected)) in zip(decoded, parityCase.expectedNotes).enumerated() {
                XCTAssertEqual(note.pitch, expected.pitch,
                               "case \(parityCase.caseName) note \(index): pitch")
                XCTAssertEqual(note.velocity, expected.velocity,
                               "case \(parityCase.caseName) note \(index): velocity")
                XCTAssertEqual(note.startBeat, expected.startBeat, accuracy: beatAccuracy,
                               "case \(parityCase.caseName) note \(index): startBeat")
                XCTAssertEqual(note.durationBeats, expected.durationBeats, accuracy: beatAccuracy,
                               "case \(parityCase.caseName) note \(index): durationBeats")
            }
        }
    }

    /// Encode is the app-side inverse (used to feed fallback events into the
    /// model context): decoded parity notes re-encode and re-decode to the
    /// same notes, since they sit exactly on bin values.
    func testEncodeDecodeRoundTripOnParityNotes() throws {
        let tokenizer = try makeTokenizer()
        for parityCase in try loadCases() {
            let decoded = tokenizer.decode(parityCase.tokens)
            let roundTripped = tokenizer.decode(tokenizer.encode(decoded))
            XCTAssertEqual(roundTripped.count, decoded.count, "case \(parityCase.caseName)")
            for (note, original) in zip(roundTripped, decoded) {
                XCTAssertEqual(note.pitch, original.pitch, "case \(parityCase.caseName)")
                XCTAssertEqual(note.velocity, original.velocity, "case \(parityCase.caseName)")
                XCTAssertEqual(note.startBeat, original.startBeat, accuracy: beatAccuracy,
                               "case \(parityCase.caseName)")
                XCTAssertEqual(note.durationBeats, original.durationBeats, accuracy: beatAccuracy,
                               "case \(parityCase.caseName)")
            }
        }
    }
}
