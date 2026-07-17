# M2 — Compositions, Library, Export

Goal: full loop from session → saved composition → playback → shared .mid file.
Prereq: M1 merged. Read docs/data-model.md for shared types.

## CompositionRecorder (`Sources/Recording/`)
- Subscribes to the same NoteEvent stream the AudioEngine plays.
- Builds a MusicSequence in real time: tempo track + one instrument track.
- On stop: return an in-memory sequence + metadata (duration, key, tempo, instrument).
- Write .mid to Documents/compositions/<uuid>.mid via MusicSequenceFileCreate.

## Library (`Sources/Library/`)
- Persistence: compositions.json (array of Composition, Codable) + midi files.
  No SwiftData/Core Data.
- LibraryStore: load/save/rename/delete; unit-test with a temp directory.

## Playback
- AVMIDIPlayer initialized with the .mid data and the SAME bundled SoundFont
  used live, so playback matches what the user heard.
- Simple transport: play/pause, progress bar.

## UI
- Home screen: composition list (title, date, duration), swipe to delete,
  tap to open player sheet, prominent "New Session" button.
- Save sheet after Stop: auto-name "Session <date>", rename field, Keep/Discard.

## Export
- ShareLink with the .mid file. (.m4a export is M5 — leave a stub.)

## Tests
- Record a deterministic replay session (M1 seeded generator) → assert the
  produced .mid decodes to the exact expected note list (parse with MusicSequence).
- LibraryStore CRUD round-trip.
