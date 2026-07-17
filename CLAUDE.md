# GestureComposer — Claude Code Contract

iOS app (Swift/SwiftUI, iOS 17+): users compose original music by moving their phone.
Motion → gesture features → generative note engine → MIDI events → AVAudioEngine sampler.
Compositions are recorded (MusicSequence) and exportable (.mid, .m4a).

## Architecture (fixed — do not restructure without asking)
```
CoreMotion(100Hz) → MotionFeatureExtractor(30Hz control rate)
  → GestureMapper(per-user) → ConditioningVector
  → NoteGenerator (protocol: RuleBasedGenerator | CoreMLGenerator)
  → MIDIEventBus → AudioEngine (AVAudioEngine + AVAudioUnitSampler)
                 → CompositionRecorder (MusicSequence) → Library/Export
```

## Hard constraints
- Motion-to-sound latency ≤ 20 ms. Schedule notes on audio host time, never UI timers.
- Never block the audio render thread. Stage handoffs via snapshots/ring buffers.
- All generated pitches pass through scale-constraint masking before playback.
- Personalization is on-device only; no network calls anywhere in v1.

## Conventions
- Swift 5.10, SwiftUI, no external dependencies unless a doc says otherwise.
- Every component implements a protocol defined in `Sources/Core/Protocols.swift`; build against protocols, not concretions.
- Unit tests accompany every non-UI component (XCTest). Feature extraction is tested with synthetic motion signals.
- Deterministic replay: any recorded motion trace must reproduce the same composition (given fixed RNG seed).

## Detailed specs — read ONLY the one for the current task
- docs/m1-feel-prototype.md — motion pipeline, default mapping, rule-based generator, audio engine, session screen
- docs/m2-compositions.md — recording, library, playback, .mid export
- docs/m3-generative-model.md — Core ML engine integration (model built separately in training/)
- docs/m4-personalization.md — calibration flow, per-user mapping, adaptation
- docs/m5-polish.md — audio export, instruments, visualization, onboarding
- docs/data-model.md — shared types (UserProfile, Composition, MusicalKey, tokenizer config)

The `training/` directory (Python) is a separate project with its own CLAUDE.md. Never index or modify it from iOS sessions.
