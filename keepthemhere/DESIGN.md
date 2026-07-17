# GestureComposer — Design Document

An iOS app that lets users compose original music through phone movement. A generative model trained on a MIDI corpus produces musically coherent output; the user's gestures steer generation in real time; a per-user calibration layer learns each person's movement vocabulary. Compositions are saved and exportable as MIDI and audio.

---

## 1. Product Definition

### Core loop
1. User starts a session and moves the phone.
2. Motion is translated into expressive control parameters.
3. A generative model emits MIDI notes conditioned on those parameters, constrained to be musical (in key, rhythmically coherent).
4. Notes play with <20 ms perceived latency.
5. The session is recorded as a composition the user can name, replay, edit lightly, and export (.mid, .m4a).

### Product stance
- The output is **the user's composition** — recording, a library, and export are first-class, not afterthoughts.
- The user should sound good in the first 30 seconds with zero musical training ("guaranteed musicality").
- Personalization is invisible: a short onboarding calibration plus continuous adaptation.

### Non-goals (v1)
- No multi-user / collaborative sessions.
- No audio-input analysis (MIDI-domain only).
- No DAW-grade editing — trim, undo take, and regenerate section only.
- No cloud training; all personalization is on-device.

---

## 2. Architecture Overview

```
┌─────────────────────────────────────────────────────────┐
│ iOS App (Swift / SwiftUI)                               │
│                                                         │
│  CoreMotion ──► MotionFeatureExtractor ──► GestureMapper│
│   (100 Hz)        (rolling features)      (per-user,    │
│                                            Core ML)     │
│                                               │         │
│                                               ▼         │
│                              GenerativeEngine (Core ML) │
│                                               │         │
│                                               ▼         │
│    CompositionRecorder ◄── MIDIEventBus ──► AudioEngine │
│      (MusicSequence)                      (AVAudioEngine│
│           │                                + Sampler)   │
│           ▼                                             │
│    Library / Export (.mid, .m4a)                        │
└─────────────────────────────────────────────────────────┘

Offline (Python, separate repo/dir):
Lakh MIDI ──► preprocessing (pretty_midi, music21) ──► train
sequence model (PyTorch) ──► coremltools ──► .mlpackage → app
```

---

## 3. Components

### 3.1 Motion layer (`MotionFeatureExtractor`)
- Source: `CMMotionManager.deviceMotion` at 100 Hz (fused attitude, rotationRate, userAcceleration — gravity already removed).
- Maintain a ring buffer (~1 s window). Compute per-frame and windowed features:
  - **energy**: RMS of userAcceleration magnitude
  - **smoothness**: jerk (derivative of acceleration), inverted/normalized
  - **tilt**: pitch/roll from attitude (vertical position of phone)
  - **rotation**: yaw rate and cumulative rotation
  - **periodicity**: autocorrelation peak of energy signal (detects rhythmic shaking/swaying); derived tempo estimate
  - **directionality**: dominant axis of motion
- Output a `MotionFeatureVector` at a fixed control rate (~30 Hz) on a dedicated queue. Never touch the UI thread.
- Apply a low-pass filter (e.g., one-pole, cutoff ~8 Hz) to raw signals before feature computation.

### 3.2 Gesture mapping / personalization (`GestureMapper`)
- Translates `MotionFeatureVector` → `ConditioningVector` for the generative model:
  - energy → note density + velocity
  - tilt (pitch axis) → pitch register (octave center)
  - smoothness → articulation (legato ↔ staccato) + sustain
  - rotation/yaw → harmonic tension (diatonic ↔ chromatic weighting)
  - periodicity/tempo estimate → generation tempo sync
- **Default mapping**: hand-tuned linear ranges so the app works before calibration.
- **Calibration (onboarding, ~60 s)**: prompt the user to perform expressive extremes ("move calmly", "move with energy", "reach high", "reach low", "make it choppy", "make it flow"). Record feature distributions; fit per-user normalization (min/max or z-score per feature) and a small ridge regression from features → conditioning space. Store in `UserProfile` (Codable, on-disk).
- **Continuous adaptation**: slowly update feature ranges with an exponential moving average during normal sessions so the mapping tracks the user over time. Provide a "recalibrate" action in settings.
- Keep this deterministic and testable — it is plain Swift math (Accelerate/vDSP), not a neural net, in v1.

### 3.3 Generative engine (`GenerativeEngine`)
- A compact autoregressive sequence model over a MIDI-event token vocabulary (note-on pitch, duration bucket, velocity bucket, time-shift), trained offline (see §5), converted to Core ML.
- Runs on a dedicated generation thread. Every control tick it samples the next chunk of events conditioned on `ConditioningVector` (concatenated/projected into the model's conditioning input) and current key/scale context.
- **Musicality guarantees (post-processing, non-negotiable):**
  - Constrain sampled pitches to the session key/scale via masked sampling; chromatic notes allowed proportional to the tension parameter.
  - Quantize onsets to a swing-aware grid derived from the session tempo; humanize with small jitter.
  - Velocity floor/ceiling to avoid inaudible or harsh notes.
- **Fallback path (build this FIRST — Milestone 1):** a rule-based generator (scale-constrained arpeggiator/melody walker driven by the same `ConditioningVector`). It validates the whole pipeline before ML exists and remains a graceful fallback if the model fails to load.
- Session settings: key, scale (major/minor/pentatonic/dorian), tempo (manual or motion-derived), instrument.

### 3.4 Audio layer (`AudioEngine`)
- `AVAudioEngine` + `AVAudioUnitSampler` loading a bundled SoundFont (.sf2) with 4–8 curated instruments (piano, e-piano, pluck, pad, marimba, synth lead).
- Schedule note events against the audio clock (host time), not `Date()`/UI timers.
- Latency budget: motion callback → sound out ≤ 20 ms. Request a small IOBufferDuration (~5 ms) via `AVAudioSession`; category `.playback`.
- Optional light reverb (`AVAudioUnitReverb`) — keep the chain minimal.

### 3.5 Composition & library (`CompositionRecorder`, `Library`)
- Record every generated event into a `MusicSequence` in real time (tempo track + one instrument track for v1).
- On stop: auto-name (date-based), show save/discard, write `.mid` to app documents.
- Library screen: list compositions with playback (`AVMIDIPlayer` using the same SoundFont), rename, delete.
- Export: share sheet with `.mid` always; `.m4a` via offline render of the sequence through `AVAudioEngine` manual rendering mode.
- Light editing (v1.1, design for it now): trim start/end, "regenerate from here".

### 3.6 UI (SwiftUI)
Screens:
1. **Home / Library** — compositions list, big "New Session" button.
2. **Session** — minimal while playing: key/instrument/tempo picker (pre-roll), record indicator, real-time visualization of motion energy and notes (simple particle or bar visual; keep GPU-light), stop button.
3. **Save sheet** — name, keep/discard.
4. **Onboarding / Calibration** — guided 60-second flow, one prompt per screen with progress.
5. **Settings** — recalibrate, instrument defaults, latency test.
- Design language: dark, immersive session screen; motion visual is the hero. Haptics on session start/stop only (haptics during play would pollute the accelerometer).

---

## 4. Data Model

```swift
struct UserProfile: Codable {
    var featureRanges: [FeatureID: ClosedRange<Float>]
    var mappingWeights: [[Float]]      // ridge regression matrix
    var calibrationDate: Date?
}

struct Composition: Codable, Identifiable {
    let id: UUID
    var title: String
    var createdAt: Date
    var duration: TimeInterval
    var key: MusicalKey
    var tempoBPM: Double
    var instrumentID: String
    var midiFileURL: URL              // relative to documents
}
```
Persistence: JSON files + documents directory for v1. No Core Data/SwiftData needed yet.

---

## 5. Offline Training Pipeline (Python, `training/` directory)

- **Corpus**: Lakh MIDI Dataset (LMD-matched subset is fine); optionally MAESTRO for expressive timing statistics.
- **Preprocessing** (`pretty_midi` + `music21`):
  - Filter: monophonic-friendly melody tracks, 4/4, reasonable tempo range; transpose all to C major / A minor.
  - Tokenize to event vocabulary: NOTE_ON(pitch 48–84), DURATION(16 buckets), VELOCITY(8 buckets), TIME_SHIFT(grid steps).
  - Derive per-window conditioning labels from the data itself (note density, mean velocity, register, chromaticism, articulation) so the model learns conditioned generation.
- **Model**: small Transformer decoder (≈4 layers, d_model 256, ≤10 M params) with conditioning vector added to token embeddings via FiLM or concat+projection. Target: fast enough for real-time chunked sampling on an iPhone Neural Engine.
- **Training**: PyTorch; standard next-token cross-entropy; hold out a validation split; track conditioned-generation fidelity (does high density conditioning actually raise density?).
- **Export**: `coremltools` → `.mlpackage` with a fixed-length context window (e.g., 128 tokens) and stateful KV-cache if feasible; otherwise sliding-window re-encode (acceptable at small size).
- Ship the tokenizer config (vocab, buckets, grid) as JSON bundled into the app; Swift decoder must mirror it exactly. Add a shared test vector file (tokens → expected notes) used by both Python and Swift tests.

---

## 6. Milestones

**M1 — Feel prototype (no ML)**
Motion pipeline → default GestureMapper → rule-based generator → AVAudioEngine sampler. Session screen only, no persistence. Exit criterion: moving the phone feels expressive and latency is imperceptible on device.

**M2 — Compositions**
CompositionRecorder, save/library/playback, .mid export. Exit: full loop from session to shared MIDI file.

**M3 — Generative model**
Training pipeline, Core ML integration behind the same engine protocol as the rule-based generator (swap via feature flag). Exit: model output is clearly more musical/varied than rules, same latency budget.

**M4 — Personalization**
Calibration flow, per-user mapping, continuous adaptation. Exit: two people with different movement styles get comparably expressive control.

**M5 — Polish**
Audio export (.m4a), instruments, visualization polish, onboarding, latency test screen.

---

## 7. Technical Constraints & Decisions

- **Latency is the product.** Every architectural choice defers to the ≤20 ms budget. Audio scheduling on host time; generation runs ahead of the playhead by one small chunk (~1 beat) so conditioning changes feel immediate but playback never starves.
- **Threading**: motion queue (100 Hz) → feature/control queue (30 Hz) → generation thread → audio render thread. Lock-free ring buffers or `os_unfair_lock`-guarded snapshots between stages; never block the audio thread.
- **Protocols over concretions**: `NoteGenerator` protocol implemented by `RuleBasedGenerator` and `CoreMLGenerator` so M1 code survives M3.
- **Testing**: unit tests for feature extraction (synthetic motion signals), tokenizer parity tests (shared vectors with Python), and a "deterministic session" replay mode (recorded motion → reproducible composition) for regression testing.
- **Devices**: target iOS 17+, iPhone 12 and newer (Neural Engine perf).
- **Privacy**: all motion data and profiles stay on device; no analytics on motion in v1.

## 8. Open Questions (decide during build)
- Chord/accompaniment track in addition to melody (v1.1?) — affects tokenizer design; leave vocabulary room now.
- Motion-derived tempo vs. fixed tempo as default for new users.
- Whether calibration regression should be replaced by a small Core ML personal model once EMA adaptation data exists.
