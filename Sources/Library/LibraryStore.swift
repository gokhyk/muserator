import Foundation

/// Persists the composition library as compositions.json plus one .mid file
/// per composition under the store's root directory (Documents by default;
/// tests inject a temp directory). Plain Codable JSON — no SwiftData/Core Data.
final class LibraryStore: ObservableObject, LibraryStoring {
    enum StoreError: Error {
        case compositionNotFound(UUID)
    }

    @Published private(set) var compositions: [Composition] = []

    private let rootDirectory: URL
    private var indexFileURL: URL { rootDirectory.appendingPathComponent("compositions.json") }
    private var midiDirectory: URL { rootDirectory.appendingPathComponent("compositions", isDirectory: true) }

    init(directory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        rootDirectory = directory
        load()
    }

    // MARK: - CRUD

    @discardableResult
    func add(_ session: RecordedSession, title: String) throws -> Composition {
        try FileManager.default.createDirectory(at: midiDirectory, withIntermediateDirectories: true)

        let id = UUID()
        let relativePath = "compositions/\(id.uuidString).mid"
        try session.sequence.write(to: rootDirectory.appendingPathComponent(relativePath))

        let composition = Composition(
            id: id,
            title: title,
            createdAt: Date(),
            duration: session.durationSeconds,
            key: session.key,
            tempoBPM: session.tempoBPM,
            instrumentID: session.instrumentID,
            midiFileRelativePath: relativePath
        )
        compositions.append(composition)
        try persist()
        return composition
    }

    func rename(_ id: UUID, to title: String) throws {
        guard let index = compositions.firstIndex(where: { $0.id == id }) else {
            throw StoreError.compositionNotFound(id)
        }
        compositions[index].title = title
        try persist()
    }

    func delete(_ id: UUID) throws {
        guard let index = compositions.firstIndex(where: { $0.id == id }) else {
            throw StoreError.compositionNotFound(id)
        }
        let midiURL = midiFileURL(for: compositions[index])
        compositions.remove(at: index)
        try persist()
        try? FileManager.default.removeItem(at: midiURL)
    }

    func midiFileURL(for composition: Composition) -> URL {
        rootDirectory.appendingPathComponent(composition.midiFileRelativePath)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: indexFileURL) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            compositions = try decoder.decode([Composition].self, from: data)
        } catch {
            #if DEBUG
            print("LibraryStore: failed to decode compositions.json: \(error)")
            #endif
        }
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(compositions)
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try data.write(to: indexFileURL, options: .atomic)
    }
}
