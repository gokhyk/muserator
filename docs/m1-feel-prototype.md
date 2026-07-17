# M1 — Feel Prototype (no ML, no persistence)

Goal: moving the phone produces expressive, musical sound with imperceptible latency.
Exit criterion: on a physical iPhone, gestures feel like they *play* the music. If this fails, nothing else matters.

## Scope
Session screen only. No saving, no library, no calibration. Rule-based generation only.

## Components to build

### MotionFeatureExtractor (`Sources/Motion/`)
- CMMotionManager.deviceMotion at 100 Hz on a dedicated OperationQueue.
- 1 s ring buffer of (attitude, rotationRate, userAcceleration).
- One-pole low-pass filter (cutoff ~8 Hz) on raw signals.
- Emit `MotionFeatureVector` at 30 Hz:
  - energy: RMS of userAcceleration magnitude
  - smoothness: inverse normalized jerk
  - tilt: attitude pitch, normalized [-1, 1]
  - rotationRate: yaw rate
  - periodicity: autocorrelation peak of energy window → optional tempo estimate
  - dominantAxis: argmax of per-axis acceleration variance
- Pure functions where possible; test with synthetic sine/impulse signals.

### GestureMapper (`Sources/Mapping/`)
- Hand-tuned default linear ranges (no user profile yet):
  - energy → noteDensity [0.5–8 notes/beat] + velocity [40–115]
  - tilt → registerCenter [MIDI 48–84]
  - smoothness → articulation [staccato 0.2 – legato 1.0 gate ratio]
  - yaw rate magnitude → tension [0 = strict diatonic, 1 = chromatic allowed]
- Output `ConditioningVector`. Plain Swift math (use Accelerate/vDSP for windows).

### RuleBasedGenerator (`Sources/Generation/`)
- Implements `NoteGenerator` protocol (define in Protocols.swift):
  `func nextEvents(until beat: Double, conditioning: ConditioningVector) -> [NoteEvent]`
- Scale-constrained melody walker: random walk over scale degrees, step size and
  direction-change probability driven by energy; leap probability by tension;
  octave center by registerCenter; gate length by articulation.
- Generate one beat ahead of the playhead so conditioning feels immediate.
- Seeded RNG injected for deterministic tests.

### AudioEngine (`Sources/Audio/`)
- AVAudioSession: .playback, preferredIOBufferDuration ≈ 0.005.
- AVAudioEngine + AVAudioUnitSampler loading bundled .sf2 (start with a free GM
  SoundFont, piano program). Optional light AVAudioUnitReverb (wet ≤ 15%).
- Beat clock derived from mach host time at fixed tempo (default 100 BPM).
- Schedule NoteEvents via sampler startNote/stopNote at computed host times.

### Session screen (`Sources/UI/`)
- SwiftUI: pre-roll picker (key: C/Am/Cpent; tempo slider), Start/Stop,
  live energy bar + last-8-notes strip (keep it cheap; no Metal yet).
- Haptic on start/stop only (haptics during play pollute the accelerometer).

## Threading
motion queue (100 Hz) → control queue (30 Hz) → generation queue → audio thread.
Handoff via immutable snapshots. Audio thread only reads pre-scheduled events.

## Tests
- Feature extractor: synthetic signals → expected feature values.
- Generator: fixed seed + fixed conditioning sequence → exact note list.
- Latency probe: debug overlay showing motion-timestamp → schedule-time delta.
