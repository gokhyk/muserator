import CoreML
import Foundation

/// Autoregressive Core ML event model behind the NoteGenerator protocol.
///
/// Each tick: project the ConditioningVector into the model's normalized
/// conditioning input, sample tokens (temperature 0.9, top-k 40, seeded RNG
/// so replay stays deterministic) until the requested beat is covered, and
/// decode them through SwiftTokenizer.
///
/// Time units: the model's duration/shift bins are in *seconds*
/// (duration_bins_sec / shift_bins_sec); SwiftTokenizer decodes them into
/// grid units of grid_step_sec (0.125 s), which equal musical beats only at
/// 480 BPM. This generator converts grid time to real musical time at the
/// session tempo (beatsPerGridUnit) — without this, everything the model
/// plays is stretched ~5× at typical tempos.
///
/// Latency guard: nextEvents() runs on the session's generation queue with a
/// hard per-tick budget. If sampling overruns the budget (or prediction
/// fails), the remainder of the tick is filled by RuleBasedGenerator and the
/// overrun is logged — audio is never starved. Fallback events are re-encoded
/// into the token context so the model stays coherent across the gap.
final class CoreMLGenerator: NoteGenerator {
    struct ConditioningStats: Codable {
        let features: [String]
        let mean: [Double]
        let std: [Double]
    }

    static let contextLength = 128
    /// Budget per generation tick; SessionEngine ticks every 50 ms.
    static let tickBudgetSeconds = 0.030
    /// Hard cap so a shift-less token stream cannot spin the loop.
    static let maxTokensPerTick = 96
    static let temperature = 0.9
    static let topK = 40
    /// Live-instrument policy: the model may rest, but never longer than
    /// this past the last note. Beyond it, shift/EOS tokens are masked out
    /// of sampling (forcing a note) and oversized shifts are clamped. The
    /// trained model strongly favors SHIFT tokens after BOS; without this
    /// cap a session can start with unbounded silence.
    static let maxRestBeats = 4.0
    /// Live-instrument policy: duration bins go up to 64 beats (~38 s at
    /// 100 BPM); cap sustained notes to something playable. Token context
    /// keeps the original duration token — only the emitted event is capped.
    static let maxNoteBeats = 8.0

    /// Session tempo; SessionEngine sets it via GeneratorFlag.makeGenerator.
    var tempoBPM: Double

    /// Musical beats per decoded grid unit at the session tempo.
    var beatsPerGridUnit: Double {
        tokenizer.config.gridStepSec * tempoBPM / 60.0
    }

    private var musicalCursor: Double {
        decoder.cursorBeats * beatsPerGridUnit
    }

    private let model: MLModel
    private let tokenizer: SwiftTokenizer
    private let stats: ConditioningStats
    private let fallback = RuleBasedGenerator()

    private var context: [Int] = []
    private var decoder: SwiftTokenizer.StreamingDecoder
    private var rng = SeededRandomNumberGenerator(seed: 0)
    /// Start of the most recent note; anchors the bounded-rest cap.
    private var lastNoteBeat = 0.0
    /// Ticks (or partial ticks) served by the rule-based fallback; surfaced
    /// for the latency probe.
    private(set) var fallbackTickCount = 0

    /// MLModel loading is expensive; share one instance across sessions.
    private static let sharedModel: MLModel? = {
        guard let url = Bundle.main.url(forResource: "Model", withExtension: "mlmodelc") else {
            return nil
        }
        return try? MLModel(contentsOf: url)
    }()

    init?(tempoBPM: Double = 120) {
        self.tempoBPM = tempoBPM
        guard let model = Self.sharedModel,
              let config = try? TokenizerConfig.loadBundled(),
              let statsURL = Bundle.main.url(forResource: "cond_stats", withExtension: "json"),
              let stats = try? JSONDecoder().decode(ConditioningStats.self, from: Data(contentsOf: statsURL))
        else {
            #if DEBUG
            print("CoreMLGenerator: bundled model/tokenizer/stats unavailable")
            #endif
            return nil
        }
        self.model = model
        self.stats = stats
        tokenizer = SwiftTokenizer(config: config)
        decoder = tokenizer.makeStreamingDecoder()
        context = [config.special.bos]
    }

    func reset(key: MusicalKey, seed: UInt64?) {
        rng = SeededRandomNumberGenerator(seed: seed ?? 0)
        decoder = tokenizer.makeStreamingDecoder()
        context = [tokenizer.config.special.bos]
        fallbackTickCount = 0
        lastNoteBeat = 0
        fallback.reset(key: key, seed: seed)
    }

    func nextEvents(until beat: Double, conditioning: ConditioningVector) -> [NoteEvent] {
        guard musicalCursor < beat else { return [] }

        let tickStart = CFAbsoluteTimeGetCurrent()
        let unitScale = beatsPerGridUnit
        var events: [NoteEvent] = []
        var tokensThisTick = 0

        while musicalCursor < beat {
            let overBudget = CFAbsoluteTimeGetCurrent() - tickStart > Self.tickBudgetSeconds
            if overBudget || tokensThisTick >= Self.maxTokensPerTick {
                events += fallbackFill(until: beat, conditioning: conditioning, reason: "tick budget exceeded")
                break
            }
            guard let logits = predictLogits(conditioning: conditioning) else {
                events += fallbackFill(until: beat, conditioning: conditioning, reason: "prediction failed")
                break
            }

            let restCap = lastNoteBeat + Self.maxRestBeats
            let starving = musicalCursor >= restCap
            let token = sample(from: logits, forceNote: starving)
            tokensThisTick += 1

            if token == tokenizer.config.special.eos {
                // Phrase boundary: keep the musical cursor, restart the context.
                context = [tokenizer.config.special.bos]
                continue
            }
            appendToContext(token)
            if var event = decoder.consume(token) {
                // Grid units → musical beats at the session tempo.
                event.startBeat *= unitScale
                event.durationBeats = min(event.durationBeats * unitScale, Self.maxNoteBeats)
                events.append(event)
                lastNoteBeat = max(lastNoteBeat, event.startBeat)
            } else if musicalCursor > restCap {
                // Oversized shift: bound the rest.
                decoder.limitCursor(to: restCap / unitScale)
            }
        }
        return events
    }

    // MARK: - Fallback

    private func fallbackFill(until beat: Double, conditioning: ConditioningVector, reason: String) -> [NoteEvent] {
        fallbackTickCount += 1
        #if DEBUG
        print("CoreMLGenerator: falling back to rules for beat \(musicalCursor)..\(beat) (\(reason))")
        #endif

        // Bring the rule generator's internal cursor up to ours (discarding
        // the gap), then generate the remainder of the tick. The rule
        // generator already works in musical beats — no conversion.
        _ = fallback.nextEvents(until: musicalCursor, conditioning: conditioning)
        let events = fallback.nextEvents(until: beat, conditioning: conditioning)

        // Re-encode into the token context (relative to the current cursor,
        // converted back to grid units) so the model continues from something
        // coherent. Spacing is coarsened by the shift bins; fine for context.
        let unitScale = beatsPerGridUnit
        let base = musicalCursor
        let relative = events.map { event in
            var e = event
            e.startBeat = (e.startBeat - base) / unitScale
            e.durationBeats /= unitScale
            return e
        }
        for token in tokenizer.encode(relative) {
            appendToContext(token)
            _ = decoder.consume(token)
        }
        decoder.advanceCursor(to: beat / unitScale)
        if let lastStart = events.last?.startBeat {
            lastNoteBeat = max(lastNoteBeat, lastStart)
        }
        return events
    }

    // MARK: - Model I/O

    private func predictLogits(conditioning: ConditioningVector) -> [Float]? {
        do {
            let ids = try MLMultiArray(shape: [1, NSNumber(value: Self.contextLength)], dataType: .int32)
            let pad = tokenizer.config.special.pad
            let tail = context.suffix(Self.contextLength)
            let offset = Self.contextLength - tail.count
            for i in 0..<offset {
                ids[i] = NSNumber(value: pad)
            }
            for (i, token) in tail.enumerated() {
                ids[offset + i] = NSNumber(value: Int32(token))
            }

            let cond = try MLMultiArray(shape: [1, 5], dataType: .float32)
            for (i, value) in normalizedConditioning(conditioning).enumerated() {
                cond[i] = NSNumber(value: value)
            }

            let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "input_ids": MLFeatureValue(multiArray: ids),
                "cond_vec": MLFeatureValue(multiArray: cond),
            ]))
            guard let logits = output.featureValue(for: "logits")?.multiArrayValue else { return nil }
            return (0..<logits.count).map { logits[$0].floatValue }
        } catch {
            #if DEBUG
            print("CoreMLGenerator: prediction error: \(error)")
            #endif
            return nil
        }
    }

    /// Projects ConditioningVector into the model's five normalized inputs,
    /// in cond_stats.json feature order: note_density, mean_velocity,
    /// register_center, chromaticism, articulation. Training normalized
    /// note_density to [0, 1] (its stats are unit-scale), so the raw
    /// [0.5, 8] notes-per-beat value is unit-scaled first; the other four
    /// are z-scored from their raw ranges.
    private func normalizedConditioning(_ c: ConditioningVector) -> [Float] {
        let densityUnit = (Double(c.noteDensity) - 0.5) / 7.5
        let raw = [
            densityUnit,
            Double(c.velocity),
            Double(c.registerCenter),
            Double(c.tension),
            Double(c.articulation),
        ]
        return raw.enumerated().map { index, value in
            Float((value - stats.mean[index]) / max(stats.std[index], 1e-6))
        }
    }

    // MARK: - Sampling

    /// forceNote masks shift and EOS tokens (bounded-rest policy), leaving
    /// only pitch/velocity/duration tokens so a note must materialize.
    private func sample(from logits: [Float], forceNote: Bool) -> Int {
        var banned: Set<Int> = [tokenizer.config.special.pad, tokenizer.config.special.bos]
        if forceNote {
            banned.insert(tokenizer.config.special.eos)
            let shifts = tokenizer.config.shiftTokenStart..<(tokenizer.config.shiftTokenStart + tokenizer.config.shiftBinsSec.count)
            banned.formUnion(shifts)
        }
        var indexed = logits.enumerated().filter { !banned.contains($0.offset) }
        indexed.sort { $0.element > $1.element }
        let top = Array(indexed.prefix(Self.topK))

        let scaled = top.map { Double($0.element) / Self.temperature }
        let maxLogit = scaled.max() ?? 0
        let weights = scaled.map { exp($0 - maxLogit) }
        let total = weights.reduce(0, +)

        var remaining = Double.random(in: 0..<1, using: &rng) * total
        for (candidate, weight) in zip(top, weights) {
            remaining -= weight
            if remaining <= 0 {
                return candidate.offset
            }
        }
        return top.last?.offset ?? tokenizer.config.special.eos
    }

    private func appendToContext(_ token: Int) {
        context.append(token)
        if context.count > Self.contextLength {
            context.removeFirst(context.count - Self.contextLength)
        }
    }
}
