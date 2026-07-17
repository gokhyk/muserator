# M5 — Polish

## Audio export
- .m4a via AVAudioEngine manual rendering mode: load the composition's
  MusicSequence with AVAudioSequencer attached to an offline engine using the
  same SoundFont; render to file; AVAssetExportSession if transcoding needed.
- Share sheet offers both .mid and .m4a.

## Instruments
- Curate 4–8 SoundFont programs: piano, e-piano, pluck, pad, marimba, synth lead.
- Instrument picker in pre-roll; store per-composition (already in data model).

## Visualization
- Upgrade session visual: particle/ribbon driven by energy + pitch (SwiftUI
  Canvas or TimelineView first; Metal only if profiling demands it).
- Keep GPU cost bounded; frame drops must not affect audio threads.

## Onboarding
- First-launch: 3-screen intro → calibration flow (M4) → first session.
- Motion permission rationale copy.

## Latency test screen (Settings)
- Tap-to-tone round trip estimate + display of motion→schedule delta stats.

## App polish checklist
- App icon, launch screen, dark-mode-only session screen.
- Empty-state for library. Error states: SoundFont load failure, model load
  failure (falls back to rules with a subtle notice).
