import XCTest
@testable import GestureComposer

final class RuleBasedGeneratorTests: XCTestCase {
    private func fixedConditioning() -> ConditioningVector {
        ConditioningVector(noteDensity: 2, velocity: 90, registerCenter: 60, articulation: 0.6, tension: 0.3)
    }

    /// Deterministic replay: same seed + same conditioning sequence -> exact same NoteEvent list.
    func testFixedSeedProducesExactReproducibleNoteList() {
        let conditioning = fixedConditioning()

        let generatorA = RuleBasedGenerator()
        generatorA.reset(key: .cMajor, seed: 42)
        let eventsA = generatorA.nextEvents(until: 8, conditioning: conditioning)

        let generatorB = RuleBasedGenerator()
        generatorB.reset(key: .cMajor, seed: 42)
        let eventsB = generatorB.nextEvents(until: 8, conditioning: conditioning)

        XCTAssertFalse(eventsA.isEmpty)
        XCTAssertEqual(eventsA, eventsB)
    }

    func testDifferentSeedsProduceDifferentNoteLists() {
        let conditioning = fixedConditioning()

        let generatorA = RuleBasedGenerator()
        generatorA.reset(key: .cMajor, seed: 1)
        let eventsA = generatorA.nextEvents(until: 8, conditioning: conditioning)

        let generatorB = RuleBasedGenerator()
        generatorB.reset(key: .cMajor, seed: 2)
        let eventsB = generatorB.nextEvents(until: 8, conditioning: conditioning)

        XCTAssertNotEqual(eventsA, eventsB)
    }

    func testGeneratedPitchesStayWithinKeyScale() {
        let conditioning = fixedConditioning()
        let generator = RuleBasedGenerator()
        generator.reset(key: .dDorian, seed: 7)
        let events = generator.nextEvents(until: 16, conditioning: conditioning)

        let validPitchClasses = MusicalKey.dDorian.pitchClasses
        XCTAssertFalse(events.isEmpty)
        for event in events {
            XCTAssertTrue(validPitchClasses.contains(Int(event.pitch) % 12), "pitch \(event.pitch) not in dDorian scale")
        }
    }

    func testNoteDensityControlsEventCount() {
        let generator = RuleBasedGenerator()
        generator.reset(key: .cMajor, seed: 5)
        let sparse = generator.nextEvents(until: 8, conditioning: ConditioningVector(
            noteDensity: 0.5, velocity: 80, registerCenter: 60, articulation: 0.6, tension: 0
        ))

        let generator2 = RuleBasedGenerator()
        generator2.reset(key: .cMajor, seed: 5)
        let dense = generator2.nextEvents(until: 8, conditioning: ConditioningVector(
            noteDensity: 8, velocity: 80, registerCenter: 60, articulation: 0.6, tension: 0
        ))

        XCTAssertLessThan(sparse.count, dense.count)
    }

    func testCallingUntilBeforeCursorReturnsEmpty() {
        let generator = RuleBasedGenerator()
        generator.reset(key: .cMajor, seed: 1)
        _ = generator.nextEvents(until: 4, conditioning: fixedConditioning())
        let events = generator.nextEvents(until: 1, conditioning: fixedConditioning())
        XCTAssertTrue(events.isEmpty)
    }

    func testIncrementalCallsCoverSameRangeAsSingleCall() {
        let conditioning = fixedConditioning()

        let incremental = RuleBasedGenerator()
        incremental.reset(key: .cMajor, seed: 99)
        var incrementalEvents: [NoteEvent] = []
        for beat in stride(from: 1.0, through: 8.0, by: 1.0) {
            incrementalEvents.append(contentsOf: incremental.nextEvents(until: beat, conditioning: conditioning))
        }

        let single = RuleBasedGenerator()
        single.reset(key: .cMajor, seed: 99)
        let singleEvents = single.nextEvents(until: 8, conditioning: conditioning)

        XCTAssertEqual(incrementalEvents, singleEvents)
    }
}
