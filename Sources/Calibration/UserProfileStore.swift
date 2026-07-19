import Foundation

/// JSON persistence for the single per-user profile in Application Support
/// (docs/m4-personalization.md). On-device only — no network, per CLAUDE.md.
final class UserProfileStore: UserProfileStoring {
    private let fileURL: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GestureComposer", isDirectory: true)
        fileURL = base.appendingPathComponent("user_profile.json")
    }

    func load() -> UserProfile? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(UserProfile.self, from: data)
        } catch {
            #if DEBUG
            print("UserProfileStore: failed to decode profile: \(error)")
            #endif
            return nil
        }
    }

    func save(_ profile: UserProfile) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profile)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }

    func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}
