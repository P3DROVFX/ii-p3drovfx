# Mixer editor API

Use `MusicMix.openEditor(playlistId, fromTrack, toTrack)` to edit a pair.
It copies live queue roles and looks up the saved transition. Bind the view
to `MusicMix.editor`. Check `loading`, `loadError` and `draft` before drawing.
Closing or switching pairs invalidates pending loads and stops the preview.

- Treat `draft` as a snapshot. Call `patch(changes, recordUndo, waveChanged)`
  with replacement values for changed fields. For a drag, call
  `pushUndoSnapshot()` once and pass `false` for subsequent undo recording.
  Set `waveChanged` when the waveform needs repainting. Listen for
  `refreshed(wave, slots)` to invalidate view caches.
- Use `applyPreset(name)`, `applySubpreset(kind, name)` (volume, eq or filter)
  and `applyFxType(isDeckA, type, slot)`. The daemon supplies schema 2
  patches from `mix_presets.editor_catalog()`. Auto asks the daemon to
  recalculate the transition. A newer edit supersedes that request.
- Use `MusicMix.previewDraft(callback)` and `MusicMix.preview.stop()`.
  Edits automatically update the active preview. The preview retains
  only the latest pending edit while an update is in flight.
- Call `save(callback)` on the editor. Disable edits while `saving`.
  Success closes the session. Failure keeps the draft and history for retry.
  Use `close()` to discard the draft.

Playback controls belong to `MusicMix.playback`. Track summaries and
analysis progress belong to `MusicMix.analysis`. Import, export and
file dialogs belong to `MusicMix.files`. Keep process and request handling
inside `MusicMix.backend`. The player continues to own the queue.

## Local checks

The optional dependency groups are `music-mixer` and
`music-mixer-rubberband` in the shell dependency manifest.
Run these checks from this directory with the Python audio dependencies
available. The Qt tests use a fake transport and require no running shell.

```sh
QT_QPA_PLATFORM=offscreen qmltestrunner-qt6 -input tests/mix
node tests/mix_controls.cjs
python3 -m unittest test_mix_integration test_sources
python3 test_mix_reorder.py
OPENBLAS_NUM_THREADS=1 python3 test_mix_backend.py
```
