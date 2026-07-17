import XCTest
@testable import GestureComposer

final class ScaleQuantizerTests: XCTestCase {
    func testInScalePitchIsUnchanged() {
        // C4 = 60 is in C major.
        XCTAssertEqual(ScaleQuantizer.quantize(pitch: 60, key: .cMajor), 60)
    }

    func testOutOfScalePitchSnapsToNearestScaleTone() {
        // C#4 = 61 is not in C major; nearest is C (60) or D (62), both equidistant -> min() picks 60.
        let quantized = ScaleQuantizer.quantize(pitch: 61, key: .cMajor)
        XCTAssertTrue([60, 62].contains(Int(quantized)))
    }

    func testQuantizedPitchIsAlwaysInScale() {
        for key in MusicalKey.allCases {
            for raw in UInt8(21)...UInt8(108) {
                let quantized = ScaleQuantizer.quantize(pitch: raw, key: key)
                XCTAssertTrue(key.pitchClasses.contains(Int(quantized) % 12),
                              "\(quantized) not in \(key) scale (raw \(raw))")
            }
        }
    }

    func testPentatonicHasFewerPitchClassesThanDiatonic() {
        XCTAssertEqual(MusicalKey.cPentatonic.pitchClasses.count, 5)
        XCTAssertEqual(MusicalKey.cMajor.pitchClasses.count, 7)
    }
}
