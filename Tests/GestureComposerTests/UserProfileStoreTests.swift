import XCTest
@testable import GestureComposer

final class UserProfileStoreTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("profile-store-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    private func makeProfile() -> UserProfile {
        UserProfile(
            featureRanges: [
                "energy": 0.1...0.8,
                "smoothness": 0.2...0.9,
                "tilt": -0.5...0.5,
                "yawRate": 0.3...4.0,
            ],
            mappingWeights: (0..<5).map { row in (0..<5).map { Float(row) * 0.1 + Float($0) * 0.01 } },
            calibrationDate: Date()
        )
    }

    func testSaveLoadRoundTrip() throws {
        let store = UserProfileStore(directory: tempDirectory)
        XCTAssertNil(store.load())

        let profile = makeProfile()
        try store.save(profile)

        let loaded = try XCTUnwrap(UserProfileStore(directory: tempDirectory).load())
        XCTAssertEqual(loaded.featureRanges, profile.featureRanges)
        XCTAssertEqual(loaded.mappingWeights, profile.mappingWeights)
        XCTAssertNotNil(loaded.calibrationDate)
    }

    func testDeleteRemovesProfile() throws {
        let store = UserProfileStore(directory: tempDirectory)
        try store.save(makeProfile())
        XCTAssertNotNil(store.load())

        try store.delete()
        XCTAssertNil(store.load())
        // Deleting again is a no-op, not an error.
        XCTAssertNoThrow(try store.delete())
    }

    func testOverwriteKeepsLatest() throws {
        let store = UserProfileStore(directory: tempDirectory)
        try store.save(makeProfile())

        var updated = makeProfile()
        updated.featureRanges["energy"] = 0.0...0.5
        try store.save(updated)

        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.featureRanges["energy"], 0.0...0.5)
    }
}
