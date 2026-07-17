# M3 — Generative Model Integration (Core ML)

Goal: swap RuleBasedGenerator for a Core ML sequence model behind the same
NoteGenerator protocol, gated by a feature flag. Same latency budget.
Prereq: the training/ project has produced Model.mlpackage + tokenizer.json.
iOS sessions do NOT touch training/ code — treat the model as an artifact.

## Inputs (artifacts copied into the app bundle)
- Model.mlpackage — autoregressive event model, conditioning vector input,
  context window 128 tokens.
- tokenizer.json — vocab + bucket definitions:
  NOTE_ON(48–84), DURATION(16 buckets), VELOCITY(8 buckets), TIME_SHIFT(grid).
- parity_vectors.json — token sequences with expected decoded NoteEvents.

## CoreMLGenerator (`Sources/Generation/`)
- Implements NoteGenerator; selected via GeneratorFlag (debug settings toggle).
- Maintains rolling token context; each generation tick:
  1. Project ConditioningVector into model conditioning input.
  2. Sample next tokens (temperature ~0.9, top-k 40) until one beat is covered.
  3. Decode tokens → NoteEvents using SwiftTokenizer.
- Post-processing (non-negotiable, shared with rule engine — extract into
  MusicalityGuard if not already):
  - Scale mask: out-of-scale pitches resampled unless tension permits.
  - Onset quantize to swing-aware grid + small humanization jitter.
  - Velocity clamp [30, 118].
- Run inference on a dedicated queue; if a tick overruns its deadline, fall
  back to RuleBasedGenerator for that beat and log it (never starve audio).

## SwiftTokenizer (`Sources/Generation/Tokenizer/`)
- Mirrors tokenizer.json exactly.
- Parity test: decode parity_vectors.json → assert exact NoteEvent equality.
  This test is the contract with the Python side; it must never be skipped.

## Exit criteria
- A/B toggle: model output is noticeably more musical/varied than rules.
- Latency probe shows no regression vs M1.
- Parity tests green.
