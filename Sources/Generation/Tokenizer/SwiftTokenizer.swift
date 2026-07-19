import Foundation

/// Mirrors the training-side tokenizer exactly (see tokenizer.json).
///
/// Grammar: a note is PITCH, VELOCITY, DURATION in that order; TIME_SHIFT
/// tokens advance the running cursor between notes; BOS/EOS/PAD carry no
/// musical content. Duration and shift bins are stored in seconds and
/// converted to beats by dividing by grid_step_sec.
///
/// The parity tests against parity_vectors.json are the contract with the
/// Python side; any decode-rule change must keep them green.
struct SwiftTokenizer: NoteTokenizing {
    let config: TokenizerConfig

    init(config: TokenizerConfig) {
        self.config = config
    }

    // MARK: - Token classification

    enum TokenKind: Equatable {
        case pad, bos, eos
        case pitch(UInt8)
        case velocity(UInt8)
        case durationBeats(Double)
        case shiftBeats(Double)
        case unknown
    }

    func kind(of token: Int) -> TokenKind {
        if token == config.special.pad { return .pad }
        if token == config.special.bos { return .bos }
        if token == config.special.eos { return .eos }
        if token >= config.pitchTokenStart && token < config.pitchTokenStart + config.pitchCount {
            return .pitch(UInt8(config.pitchOffset + token - config.pitchTokenStart))
        }
        if token >= config.velocityTokenStart && token < config.velocityTokenStart + config.velocityBins.count {
            return .velocity(UInt8(clamping: config.velocityBins[token - config.velocityTokenStart]))
        }
        if token >= config.durationTokenStart && token < config.durationTokenStart + config.durationBinsSec.count {
            return .durationBeats(config.durationBinsSec[token - config.durationTokenStart] / config.gridStepSec)
        }
        if token >= config.shiftTokenStart && token < config.shiftTokenStart + config.shiftBinsSec.count {
            return .shiftBeats(config.shiftBinsSec[token - config.shiftTokenStart] / config.gridStepSec)
        }
        return .unknown
    }

    // MARK: - Decoding

    /// Incremental decoder used both for whole sequences (decode(_:)) and by
    /// CoreMLGenerator to consume sampled tokens one at a time.
    struct StreamingDecoder {
        let tokenizer: SwiftTokenizer
        private(set) var cursorBeats: Double = 0
        private var pendingPitch: UInt8?
        private var pendingVelocity: UInt8?

        init(tokenizer: SwiftTokenizer) {
            self.tokenizer = tokenizer
        }

        /// Forces the cursor forward (never backward); used when fallback
        /// generation covers a beat range outside the token stream.
        mutating func advanceCursor(to beats: Double) {
            cursorBeats = max(cursorBeats, beats)
        }

        /// Pulls the cursor back to a cap (never forward). This is a
        /// generator-side live policy hook (bounded rests), not part of the
        /// tokenizer contract — decode(_:) never uses it, so parity with the
        /// Python side is unaffected.
        mutating func limitCursor(to maxBeats: Double) {
            cursorBeats = min(cursorBeats, maxBeats)
        }

        /// Feeds one token; returns a completed NoteEvent if this token
        /// finished one. EOS/PAD/BOS and unknown tokens are inert.
        mutating func consume(_ token: Int) -> NoteEvent? {
            switch tokenizer.kind(of: token) {
            case .pitch(let pitch):
                pendingPitch = pitch          // an unfinished previous note is dropped
                pendingVelocity = nil
            case .velocity(let velocity):
                pendingVelocity = velocity
            case .durationBeats(let beats):
                guard let pitch = pendingPitch, let velocity = pendingVelocity else { return nil }
                pendingPitch = nil
                pendingVelocity = nil
                return NoteEvent(pitch: pitch, velocity: velocity,
                                 startBeat: cursorBeats, durationBeats: beats)
            case .shiftBeats(let beats):
                cursorBeats += beats
            case .pad, .bos, .eos, .unknown:
                break
            }
            return nil
        }
    }

    func makeStreamingDecoder() -> StreamingDecoder {
        StreamingDecoder(tokenizer: self)
    }

    func decode(_ tokens: [Int]) -> [NoteEvent] {
        var decoder = makeStreamingDecoder()
        var events: [NoteEvent] = []
        for token in tokens {
            if case .eos = kind(of: token) { break }
            if let event = decoder.consume(token) {
                events.append(event)
            }
        }
        return events
    }

    // MARK: - Encoding

    /// Inverse mapping with nearest-bin quantization, used to keep the model
    /// context coherent when rule-based fallback events are injected.
    /// Returns body tokens only (no BOS/EOS).
    func encode(_ events: [NoteEvent]) -> [Int] {
        var tokens: [Int] = []
        var cursorBeats = 0.0

        for event in events.sorted(by: { $0.startBeat < $1.startBeat }) {
            // Advance the cursor with shift tokens (bins are integer beats,
            // 1...12). Greedy largest-first; deltas below half the smallest
            // bin are dropped.
            var delta = event.startBeat - cursorBeats
            let shiftBeats = config.shiftBinsSec.map { $0 / config.gridStepSec }
            while delta >= shiftBeats.first! / 2 {
                let index = shiftBeats.lastIndex(where: { $0 <= delta }) ?? 0
                tokens.append(config.shiftTokenStart + index)
                cursorBeats += shiftBeats[index]
                delta = event.startBeat - cursorBeats
            }

            let pitch = min(max(Int(event.pitch), config.pitchOffset),
                            config.pitchOffset + config.pitchCount - 1)
            tokens.append(config.pitchTokenStart + pitch - config.pitchOffset)
            tokens.append(config.velocityTokenStart + nearestIndex(
                in: config.velocityBins.map(Double.init), to: Double(event.velocity)))
            tokens.append(config.durationTokenStart + nearestIndex(
                in: config.durationBinsSec.map { $0 / config.gridStepSec }, to: event.durationBeats))
        }
        return tokens
    }

    private func nearestIndex(in bins: [Double], to value: Double) -> Int {
        var bestIndex = 0
        var bestDistance = Double.infinity
        for (i, bin) in bins.enumerated() where abs(bin - value) < bestDistance {
            bestDistance = abs(bin - value)
            bestIndex = i
        }
        return bestIndex
    }
}
