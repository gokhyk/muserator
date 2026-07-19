import XCTest
@testable import GestureComposer

final class MusicalityGuardTests: XCTestCase {
    private func conditioning(tension: Float) -> ConditioningVector {
        ConditioningVector(noteDensity: 2, velocity: 80, registerCenter: 60,
                           articulation: 0.6, tension: tension)
    }

    private func makeGuard(key: MusicalKey = .cMajor, seed: UInt64 = 7) -> MusicalityGuard {
        let guard_ = MusicalityGuard()
        guard_.reset(key: key, seed: seed)
        return guard_
    }

    func testOutOfScalePitchIsResampledAtZeroTension() {
        let guard_ = makeGuard()
        // 61 (C#) is not in C major; at tension 0 it must always be masked.
        let events = (0..<20).map {
            NoteEvent(pitch: 61, velocity: 80, startBeat: Double($0), durationBeats: 0.5)
        }
        let processed = guard_.process(events, conditioning: conditioning(tension: 0))
        for event in processed {
            XCTAssertTrue(MusicalKey.cMajor.pitchClasses.contains(Int(event.pitch) % 12),
                          "pitch \(event.pitch) escaped the scale mask at tension 0")
        }
    }

    func testHighTensionPermitsSomeChromaticism() {
        let guard_ = makeGuard()
        let events = (0..<200).map {
            NoteEvent(pitch: 61, velocity: 80, startBeat: Double($0) * 0.25, durationBeats: 0.2)
        }
        let processed = guard_.process(events, conditioning: conditioning(tension: 1))
        let chromaticCount = processed.filter { !MusicalKey.cMajor.pitchClasses.contains(Int($0.pitch) % 12) }.count
        XCTAssertGreaterThan(chromaticCount, 0, "tension 1 should let some chromatic pitches through")
        XCTAssertLessThan(chromaticCount, processed.count, "even at tension 1 masking still applies sometimes")
    }

    func testInScalePitchesPassUnchanged() {
        let guard_ = makeGuard()
        let events = [NoteEvent(pitch: 60, velocity: 80, startBeat: 1.0, durationBeats: 0.5)]
        let processed = guard_.process(events, conditioning: conditioning(tension: 0))
        XCTAssertEqual(processed[0].pitch, 60)
    }

    func testOnsetsQuantizeToGridWithinJitter() {
        let guard_ = makeGuard()
        let events = [
            NoteEvent(pitch: 60, velocity: 80, startBeat: 1.07, durationBeats: 0.5),   // → 1.0
            NoteEvent(pitch: 62, velocity: 80, startBeat: 2.62, durationBeats: 0.5),   // → 2.5
        ]
        let processed = guard_.process(events, conditioning: conditioning(tension: 0))
        XCTAssertEqual(processed[0].startBeat, 1.0, accuracy: MusicalityGuard.jitterBeats + 1e-9)
        XCTAssertEqual(processed[1].startBeat, 2.5, accuracy: MusicalityGuard.jitterBeats + 1e-9)
    }

    func testVelocityClampsToRange() {
        let guard_ = makeGuard()
        let events = [
            NoteEvent(pitch: 60, velocity: 5, startBeat: 0, durationBeats: 0.5),
            NoteEvent(pitch: 64, velocity: 127, startBeat: 1, durationBeats: 0.5),
        ]
        let processed = guard_.process(events, conditioning: conditioning(tension: 0))
        XCTAssertEqual(processed[0].velocity, MusicalityGuard.velocityRange.lowerBound)
        XCTAssertEqual(processed[1].velocity, MusicalityGuard.velocityRange.upperBound)
    }

    func testSameSeedProducesIdenticalOutput() {
        let events = (0..<50).map {
            NoteEvent(pitch: UInt8(55 + ($0 % 20)), velocity: 90,
                      startBeat: Double($0) * 0.3, durationBeats: 0.4)
        }
        let a = makeGuard(seed: 42).process(events, conditioning: conditioning(tension: 0.7))
        let b = makeGuard(seed: 42).process(events, conditioning: conditioning(tension: 0.7))
        XCTAssertEqual(a, b, "guard must be deterministic for a fixed seed (replay contract)")
    }
}
