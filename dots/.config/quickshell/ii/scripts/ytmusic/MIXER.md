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

- Kick marks: `MixLogic.kickTimes` finds where the bass jumps in `waveformLow`,
  `kickPlaces` puts the hits on the timeline of the mix (`MixEditorKickLayer`) and
  `kickOffset` tells how late B's come after A's. `alignKicks()` moves B by that much.
  The marks are off with `MusicStore.mixKickMarks`.

Names belong to the interface. The engine, the catalogue and `MusicMixLogic` deal in ids
(`echo_drop`, `clash`, `lpf`); `MixNames.qml` holds what each one is called, through
`Translation.tr`. A new style needs a line there, or `test_mix_automix` fails.

Playback controls belong to `MusicMix.playback`. Track summaries and
analysis progress belong to `MusicMix.analysis`. Import, export and
file dialogs belong to `MusicMix.files`. Keep process and request handling
inside `MusicMix.backend`. The player continues to own the queue.

## Playing

The mixer is optional: `MusicStore.mixer` (Preferences, Audio) is off by default,
and `MusicMix.enabled` hides every entry point and stops the daemon.

- `playQueue` with `keep` leaves the current song sounding until the new one is
  ready, and takes over a song already coming in through a transition. Turning Mix
  on in the middle of a song sends `prepare` first for the same reason.
- Events carry the `uid` of the row. The queue may have moved since they were
  sent, so match by it, never by index.
- `AudioCache.prefetch` takes a priority: 0 to 2 for the songs about to play, up to
  5 for the rest of the queue ahead, 10 for long lists (one at a time). A long playlist
  keeps 60 songs waiting at once, the next joining as each is done, and `drop_batches` cancels
  the rest of the list left behind. A file over 20 minutes (`MAX_SONG_SEC`) is not analysed: it is
  a set, not a song, and the analysis holds the whole file in memory. It plays with a plain fade.
- `mix_cache.pin(path)` / `unpin(path)` count who holds a file open. `StreamDeckSource`
  does it for deck A, deck B and the preview, and `_evict_lru` skips what is pinned. `.part`
  files go when the process that wrote them is gone or after five quiet minutes.
- The audio thread never waits for a plan, the database or a decoder closing: those run on
  the `mix-ahead` thread and `_transition_for` returns the last plan until the new one is in.
  At the end of a mix deck B is swapped into a spare `DeckDSP` that is ready beforehand.
- While a mix brings a song in, `incomingPosition` in the status is where that song is. The
  lyrics of Relief use it from the middle of the mix on.
- `MusicPlayer.feedQueue()` loads the next page of the queue and, under Mix,
  adds recommendations when few songs are left. `improveNextMix()` asks for the
  analysis of the next 12 songs (`_analyzeAhead`) and lines up the free ones with
  `MixLogic.chainAhead()`: radio picks, recommendations and free queue entries. When none of
  those goes with the song playing (`MixLogic.nothingFits`), `_findCompany` looks among the liked
  and known songs already analyzed (daemon op `compatible`), then asks for another batch. Playlist and liked tracks follow the
  order on the page. `syncPlaylistOrder()` preserves the active UID, shuffled
  queues and manually placed rows, and waits for a running transition to end.
- `MixCollectionPage` supplies the shared playlist delegate and editor to
  `PlaylistPage`, `SourceCollectionView` and an open folder of `SourceLibraryView`.
  Unavailable source entries remain removable below the playable set.
- A folder is the set `<source>:folder:<path>` with the songs of its subfolders, and its rows in
  the queue have `sourcePage` "folder". `MusicNav.go("folder", {id})` opens it.
- `MusicStore.mixAlways` makes Mix a mode, like shuffle: `wantsMix` takes over whatever
  plays, even a single song. The Mix button in Now Playing and in the queue is this
  switch. Turning Mix off in one playlist only marks that playlist (`mixOff`).
- `MusicMix` also puts a playlist in a fitting order once its songs are analyzed
  (`_arrangeSets`). `orderByHand` in the playlist state stops that.
- `MusicStore.mixTaste` is sent as `mixStyle` (`smooth`, `club`, `wild`). It picks the
  automatic moves, always the same one for a pair. `autoPlans` tells what they will be, and
  `MusicMix.shownTransition()` is what lists should show.
- During synchronized transitions, song B may move up to 2 semitones when both
  key estimates are confident (`key_match`, `key_shift_b`). It slides back to its
  own key after the transition.
- Between transitions the source skips the stretcher, which changes the sound even
  at 100% speed (`DeckDSP._pull_source`).

## Live desk

- `setLiveControl` takes `eqLow`, `eqMid`, `eqHigh`, `filter`, `fxPad` and `fxAmount` for `deck`
  `a` or `b`, or for both without it. `tempoScale` and `fader` belong to the whole mix. The knobs
  multiply or shift what the transition does. When B takes over, its knobs go with it, deck B is
  neutral again and a `liveState` event tells the app. The pads are in `LiveDeck.PADS`.
- `triggerMixNow` with `by_hand` starts B on a bar of A and gives the way to the crossfader:
  both curves are flat, the tempo stays at A's (`hold_a`) when both grids are steady, and
  `transitionProgress` is the fader. At 1 the songs change places. In the last
  `HAND_GLIDE_SEC` of A the fader goes to B by itself. `handBack` drops B.
- A seek during a mix by hand drops it. During an automatic transition the fader only shows
  the progress.
- `test_mix_live.py` steps the engine block by block and measures the sound.

## Automatic transitions

Analysis v9 stores compact `introProfile` and `outroProfile` objects in SQLite
and includes them in the events and summaries used by the queue. The worker
upgrades older rows in the background and keeps manual BPM corrections.

- Compare 250 ms RMS windows with the track's 80th percentile. Measure a
  sustained fade over up to 12 seconds and the rate of attacks over four.
  Spectral flux helps distinguish attacks from small fluctuations in steady tones.
  The vocal score estimates sustained energy in the voice band. Instruments
  in that band can also trigger it.
- Keep `_boundary_cost` and `MusicMixLogic.pairReorderCost` in sync. A quiet
  ending favours a quiet opening. The whole song contributes its intensity, attack
  density in eight-second sections, bass proportion and the absolute tempo jump.
  Half/double matching is useful for sync but does not erase tempo changes.
- `pair_reorder_cost` counts half and double time as a smaller step than the numbers say, not
  as none, and a key clash the mix can repair as less than one it only guesses at. The exact
  search then adds `_trouble`: what is left of the planner's harm for the five likeliest
  next songs of each, so the order also knows which transitions really work.
- `bodyIntensity` (`_intensity`) is how hard a song hits as a whole: loudness, how much its mids
  and highs keep changing, and the attacks heard in them. Two songs with the same tempo, key and
  quiet edges can be a ballad and hyperpop, and nothing else in the cost tells them apart. Attacks
  are counted against a fixed step, not the song's own peaks: a wall of sound had hardly any.
  Rise, wave and cooldown follow it too. The cost ignores it when either song was analysed before v9.
- `_estimate_bpm` halves a tempo of 150 or more when the hits are too dense for it and barely
  repeat (a calm song counted twice).
- Smooth uses an exact directed path for up to 13 blocks and tries tempo-sorted
  seeds alongside nearest neighbours for larger sets. Edited pairs stay linked
  except for measured jumps of at least 40 BPM in Smooth. Keep their settings
  so that joining the same pair again restores the edit.
- The analysis also stores `edges`: bass, mids and highs in absolute dBFS, attacks and
  voice, four times a second, for the first 40 s and the last 64 s. `store.get`
  returns them. Summaries do not, so plan from the whole analysis (`_plan_meta`).
- `mix_planner.py` picks the move. Each entry of `RECIPES` is tried at every
  downbeat near the end of A, with several lengths. The curves are applied to
  the edge maps and `_harm` counts seconds of trouble: holes in level or bass,
  two basses or two voices at once, drums out of step, clashing keys, music
  thrown away. `_fits` says how well a move suits the two sounds. A small
  preference tied to the pair keeps a set varied; the same pair always gets the
  same move, because `autoPlans` announces what will play.
- The overlap is at most 16 s, and at most 12 s (or 10% of A) of the ending can
  be left out. Drums that stop and come back are a break, not the end.
- `ease` (0 to 1) says how much time a pair has: slow or soft at both edges. It adds up to
  10 s of overlap (more under a whispered intro), charges for hurrying, forgives a little of
  the songs' own fades and lets keys be matched without locked beats. `drift`, `bridge`,
  `trail` and `melt` live on `soft`, the part of it that comes from the songs and not from a
  whispered intro.
- `_arrives` finds when a quiet intro turns into the song and `_variant(name, attack, turn)`
  moves the middle of a free move there, so A holds until B is really present.
- `CRAFT` and `_craft` are the other side: when a pair is not calm, moves that work the desk
  (muffle, thinning, a cut bass, effects, loops) are preferred to plain blends, a little in
  Smooth and clearly in Club and Wild. `muffle_out`, `muffle_drop`, `bass_tease`, `door_open`
  and `bass_trade` exist for this. `SEASON` changes the effect behind `muffle_out` per pair.
- `bass_takeover` puts the first bass of B where a bass of A would have hit, best after a rest
  of A's bass. It goes by `bassHits` (`bass_hits` in `mix_analyzer.py`), the real strikes, and not
  by the beat grid, which may count from another beat and runs some hundredths early. They are
  read from the saved waveform at every `AnalysisStore.get`, so no song is analyzed again. A song
  that opens on such a strike has its first beat there for every other move too.
- In moves with a `drop`, B starts early only by a real pickup. Drums before the first bar line of
  B are not one: they wait for A to leave (`lead_in` in `plan`), because the beats are not locked there.
- `_sung` finds a B that opens with a bare voice. `voice_first` puts that voice in front from
  its first word and keeps A muffled under it. Without drums the analyzer cannot tell a voice
  from a pad, so a pad may get the same treatment.
- Beats are locked only if both grids stay within `GRID_SLIP` of a constant tempo for four
  bars, which is what the engine assumes. Live drummers and guessed grids get free moves.
- Bars are still counted in four beats. The analyzer does not know 3/4 or 6/8.
- Smooth uses only blends, reverbs, held chords, echoes and the reversed swell. Moves in `HARD` never
  join two calm songs. To add a move, write its macro in `mix_presets.py`, then
  its line in `RECIPES` and its liking in `_fits`.
- Songs still on an older analysis use their bar profiles, and unknown ones a
  one-bar fade, until the worker gets to them.
- Extra effects live in `mix_fx.py`. Inserts change the song; the wet ones add
  sound beside it, and `WetTail` lets them ring up to 4 s after A has left.
  `_fx_tail` holds that. `_tail` is the fade of a song that was skipped.
- The activity gate at −45 dBFS is for analysis. Only the much quieter leading
  silence below −80 dBFS is eligible for trimming, with 100 ms of preroll.
  Before v6 the suggested cue could point to a later downbeat or drop.
  Playback, the editor and export now recompute saved Auto pairs. A cue
  edited by hand changes the pair to custom. Echo Drop delays B with a
  negative cue while the fader is closed.

Design references include [Mixxx Auto DJ](https://manual.mixxx.org/2.7/en/chapters/djing_with_mixxx),
[Essentia FadeDetection](https://essentia.upf.edu/reference/std_FadeDetection.html)
and [Vande Veire and De Bie on automatic DJ mixing](https://link.springer.com/article/10.1186/s13636-018-0134-8).
The signal analysis uses the existing NumPy and SciPy dependencies.

## Missing packages

`mix_install.py` detects the distribution and writes the install command for
only what is missing. The daemon sends it in `dependencies.install`, and
`MixDepsCard` shows it. To support another distribution, add an entry to
`_FAMILIES`. `MixBackend.recheck(callback)` restarts the daemon to look again.

## Local checks

The optional dependency groups are `music-mixer` and
`music-mixer-rubberband` in the shell dependency manifest.
Run these checks from this directory with the Python audio dependencies
available. The Qt tests use a fake transport and require no running shell.

```sh
QT_QPA_PLATFORM=offscreen qmltestrunner-qt6 -input tests/mix
node tests/mix_controls.cjs
python3 -m unittest test_mix_automix test_mix_cache test_mix_integration test_sources
python3 test_mix_reorder.py
python3 test_mix_install.py
python3 ../../apps/music/tests/test_mix_player.py
MUSIC_ISOLATE_XDG=1 MUSIC_SEED_MIX=1 python3 ../../apps/music/tests/run_test.py mix_collection.qml
OPENBLAS_NUM_THREADS=1 python3 test_mix_backend.py
```
