import Foundation

/// Audio (.m4a) export lands in M5 (docs/m5-polish.md). M2 ships .mid sharing
/// only; this stub keeps the call site explicit until then.
enum M4AExporter {
    enum ExportError: Error {
        case notImplemented
    }

    static func export(composition: Composition, midiFileURL: URL) throws -> URL {
        throw ExportError.notImplemented
    }
}
