import Foundation

/// Swift mirror of tokenizer.json, produced by the training/ project.
/// Field-for-field: any change on the Python side must be reflected here and
/// is guarded by the parity tests (the contract between the two sides).
struct TokenizerConfig: Codable, Equatable {
    struct SpecialTokens: Codable, Equatable {
        let pad: Int
        let bos: Int
        let eos: Int

        enum CodingKeys: String, CodingKey {
            case pad = "PAD"
            case bos = "BOS"
            case eos = "EOS"
        }
    }

    let vocabSize: Int
    let special: SpecialTokens
    let pitchOffset: Int
    let pitchCount: Int
    let pitchTokenStart: Int
    let velocityBins: [Int]
    let velocityTokenStart: Int
    let durationBinsSec: [Double]
    let durationTokenStart: Int
    let shiftBinsSec: [Double]
    let shiftTokenStart: Int
    let gridStepSec: Double

    enum CodingKeys: String, CodingKey {
        case vocabSize = "vocab_size"
        case special
        case pitchOffset = "pitch_offset"
        case pitchCount = "pitch_count"
        case pitchTokenStart = "pitch_token_start"
        case velocityBins = "velocity_bins"
        case velocityTokenStart = "velocity_token_start"
        case durationBinsSec = "duration_bins_sec"
        case durationTokenStart = "duration_token_start"
        case shiftBinsSec = "shift_bins_sec"
        case shiftTokenStart = "shift_token_start"
        case gridStepSec = "grid_step_sec"
    }

    static func load(from url: URL) throws -> TokenizerConfig {
        try JSONDecoder().decode(TokenizerConfig.self, from: Data(contentsOf: url))
    }

    /// The bundled config (tokenizer.json is copied into the app bundle).
    static func loadBundled() throws -> TokenizerConfig {
        guard let url = Bundle.main.url(forResource: "tokenizer", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try load(from: url)
    }
}
