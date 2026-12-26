# ii Video

Standalone Material 3 Expressive video player for the ii Quickshell desktop shell (Qt 6.11 / QML).

## Architecture

- Entry: `apps/video.qml` instantiates `apps/video/VideoWindow.qml` in its own `qs -p` process.
- Rendering: `QSG_RHI_BACKEND=opengl` (required for libmpv OpenGL interop).
- View lifecycle: `home/HomeShell.qml` and `stage/StagePage.qml` are loaded by URL through two mutually exclusive `Loader`s. Switching to the player calls `VideoLibrary.release()` and schedules `gc()`.
- Shared playback component: `modules/common/video/VideoPlayer.qml` loads `MpvEngine.qml` (import `MpvPlayer`) by URL and falls back to `QtEngine.qml` (QtMultimedia) only when the plugin is missing or fails to initialize.
- State singletons (`apps/video/`): `VideoStore.qml`, `VideoQueue.qml`, `VideoLibrary.qml`, `VideoMpris.qml`.

## Files

- `apps/video.qml` — Process entry point and `IpcHandler` target `"video"`.
- `apps/video/VideoAudioOutputs.qml` — Output devices worth offering: one sound API, plugged-in sinks only, named as in the shell's mixer (`library.py audio-outputs`).
- `apps/video/VideoWindow.qml` — Window shell, floating size persistence, fullscreen (through Hyprland when it is running), file/folder/subtitle/playlist picker `Process` (`library.py pick-*` → `scripts/portal_pick.py`, the FileChooser portal the user configured; never a toolkit dialog), URL side sheet loader.
- `apps/video/home/` (`qs.video.home`):
  - `HomeShell.qml` — App bar, collapsible navigation rail (bottom bar below 700 px), page slab, toast banner.
  - `HomeTopBar.qml`, `HomeRail.qml`, `HomeBottomBar.qml` — Navigation chrome.
  - `HomePage.qml` — Continue watching hero, horizontal shelves, folders, drag-and-drop empty state.
  - `LibraryPage.qml` — Filter chips, sort menu, grid/list views with `reuseItems`.
  - `PlaylistsPage.qml` — Saved `.m3u8` playlists with thumb mosaics, import, rename, delete, save queue.
  - `SettingsPage.qml`, `SettingsSection.qml`, `SettingsRow.qml` — Grouped M3E settings wired to `VideoStore` keys, `default_player.py`, `build-mpv-player-plugin.sh`, and `VideoShortcuts.list()`.
  - `VideoTile.qml`, `VideoTileMenu.qml`, `WavyProgress.qml`, `UrlSheet.qml`, `HomeShapes.js`.
- `apps/video/tests/home/` — Off-screen screenshot and PSS measurement scripts.

## Engine

The `MpvPlayer` plugin (`plugins/mpv-player/`) provides libmpv playback, seek previews, MPRIS and idle inhibition in C++ without helper daemons. Nobody has to compile it:

- The CI (`.github/workflows/mpv-player.yml`) builds one binary per architecture on Debian 13, loads it on Debian, Ubuntu, Fedora and Arch, and publishes it as a pre-release tagged with the hash of the sources.
- `scripts/video/player-plugin.sh ensure` downloads the build of exactly these sources, checks its SHA-256 and swaps it into `~/.local/lib/qt6/qml/MpvPlayer`. The updater calls it, and so does the app (`VideoEngineSetup.qml`) when it opens.
- The only run-time requirement is libmpv (`mpv`, `mpv-libs` or `libmpv2`), which the shell's package lists contain.
- While the plugin is downloading a video waits up to 6 s; after that, or when there is no plugin, it plays with QtMultimedia.

To compile it on this computer instead use Settings → System → Rebuild manually, or:

```bash
bash scripts/video/build-mpv-player-plugin.sh --status   # what is missing, with the command that installs it
bash scripts/video/build-mpv-player-plugin.sh
```

`launch.sh` picks the integrated GPU only when the compositor draws on it (`compositor_gpu.py`): a window drawn by another GPU than the compositor's can come out black.

## Fallback

When `MpvPlayer` is unavailable, fails to initialize, or `backend` is set to `"qt"`, `VideoPlayer.qml` switches to `QtEngine.qml` (QtMultimedia) while carrying source, position, pause state, and volume.

## Settings & Persistence

- Settings: `${XDG_STATE_HOME}/quickshell/user/apps/video.json` (sparse overrides against `apps/video/logic/VideoSettings.js`).
- History & favourites: `${XDG_STATE_HOME}/quickshell/user/apps/video-history.json`.
- Playlists: `${XDG_STATE_HOME}/quickshell/user/apps/video-playlists/*.m3u8`.
- Window size (floating only): `${XDG_STATE_HOME}/quickshell/user/apps/video-window.json`.
- Thumbnail cache (same folder as the Gallery, own keys): `${XDG_CACHE_HOME}/quickshell/gallery_thumbs/`.

## Keyboard Shortcuts

Defined in `modules/common/video/VideoShortcuts.js` and listed in Settings. Global window shortcuts: `Ctrl+O` (open file), `Ctrl+Shift+O` (add folder to the library), `Ctrl+L` (open URL), `Ctrl+,` (settings), `Ctrl+W` (close).

## IPC

`IpcHandler` target `"video"`:
- `open()`
- `openPath(path)`
- `openFiles(listFile)`
- `enqueueFiles(listFile)`
- `page(id)` (`home`, `library`, `playlists`, `settings`, `player`)
- `toggle()`
- `quit()`

## Tests & Memory Measurements

Run the off-screen screenshot suite (virtual KWin, temporary XDG/HOME, ffmpeg fixtures):

```bash
python3 apps/video/tests/home/shots.py ~/.cache/ii-video-work/home-shots
```

Suites: `apps/video/tests/run_logic.sh`, `apps/video/tests/run_qml.py`, `apps/video/tests/stage/shots.py`, `scripts/tests/test_video_{library,launch,defaults,registration}.py`, `plugins/mpv-player/tests/run.sh`, and `apps/gallery/tests/run.py` for the shared player inside Gallery.

Whole app started by `launch.sh --run` in a virtual compositor, PSS from `smaps_rollup`, on an Intel iGPU (Mesa, VA-API zero-copy), release build of the plugin:

| Case | PSS | CPU (one core) |
| --- | --- | --- |
| Home | 76 MB | 0 % |
| 1080p H.264, 24 fps | 127–137 MB | 8–13 % |
| 4K HEVC 10 bit | 180–185 MB | 11–15 % |

In-process page measurements (`python3 apps/video/tests/home/measure_ram.py`, same GPU, two runs): home 90 MB, library with 1500 videos 98 MB, settings 112 MB. Home, then a video, then home again: 90, 150, 145–147 MB.

When the compositor draws on an NVIDIA GPU the figures are higher, because of its OpenGL driver: home 102 MB, 1080p 202–235 MB, 4K HEVC 10 bit 307–390 MB (same videos).

## Known Limits

- Keyboard shortcuts list is read-only (remapping is not implemented).
- Thumbnail generation requires `ffmpeg` / `ffprobe` via `scripts/video/library.py`.
- Thumbnails come from, in order: a picture named like the video, the cover inside the file, the first of five moments that is not dark or flat. `library.py thumbs` reads paths while stdin stays open and answers each as soon as it is ready, a few at a time in parallel.
- A folder shows its own `folder`/`cover`/`poster` picture when it has one.
- Motion: `VideoStyle` holds the tokens. A page or view leaves, is replaced, and the next one arrives; two never exist at once. The library drives all its tiles from one animation (`LibraryPage.entered()`), because grid delegates are reused.
- `SettingsPage` only displays plugin status when `build-mpv-player-plugin.sh` is reachable.
- After a video is closed, the memory of the libraries and pools the player loaded stays with the process until the app closes. It does not grow with further videos.
- On hybrid laptops `launch.sh` picks the integrated GPU (`"gpu": "system"` in `video.json` turns this off). The variables it sets are inherited by programs that the app opens.
- Picture-in-Picture is a floating pinned window only on Hyprland; elsewhere the compact layout is shown in the normal window.
