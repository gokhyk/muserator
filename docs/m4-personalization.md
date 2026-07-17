# M4 — Personalization

Goal: two people with very different movement styles get comparably expressive
control. Replaces GestureMapper's hand-tuned ranges with a per-user profile.

## Calibration flow (`Sources/Calibration/`)
- Guided ~60 s onboarding, one prompt per screen with progress:
  "move calmly" / "move with energy" / "reach high" / "reach low" /
  "make it choppy" / "make it flow".
- Each prompt records ~8 s of MotionFeatureVectors (reuse M1 extractor).
- Fit per-user feature normalization (5th–95th percentile ranges) and a ridge
  regression from normalized features → conditioning targets implied by the
  prompts. Plain Swift + Accelerate; no Core ML here in v1.
- Persist as UserProfile (see docs/data-model.md) in Application Support.

## GestureMapper changes
- If a UserProfile exists: normalize with profile ranges, apply regression,
  blend 80/20 with the default mapping (safety rail against degenerate fits).
- If not: current default mapping (app must remain fully usable uncalibrated).

## Continuous adaptation
- During normal sessions, update feature ranges with an EMA (alpha ~0.02 per
  session) so the mapping tracks the user over time.
- Settings: "Recalibrate" (rerun flow) and "Reset to defaults".

## Tests
- Synthetic "big mover" vs "small mover" calibration data → both profiles map
  their own extremes to approximately the full conditioning range.
- Degenerate calibration (user barely moved) → mapper falls back toward
  defaults, never divides by ~zero ranges.
