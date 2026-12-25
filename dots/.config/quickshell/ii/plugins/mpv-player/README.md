# MpvPlayer

Native Qt 6 QML module (`import MpvPlayer 1.0`) backing **ii Video** with low RAM overhead and zero helper processes.

## Types

- **`MpvVideo`** (`QQuickFramebufferObject`): Full libmpv playback item matching the ii Video engine contract (tracks, chapters, external subtitles, A-B loop, frame step, picture adjustments, zoom/pan, fillMode, quality presets, audio normalization, device list, `mediaInfo()`).
- **`SeekPreview`** (`QQuickItem`): Software keyframe thumbnail decoder for local files using a second libmpv handle (`MPV_RENDER_API_TYPE_SW`, `"bgr0"`). Single worker thread, max 2 decoder threads, skips loop filter, caps width at 480 px (item size × dpr), 24-entry LRU cache, frees render context, handle, thread, and cache 5 s after `active` becomes `false` or when the source empties.
- **`MprisPlayer`** (`QObject`): Native D-Bus MPRIS2 (`org.mpris.MediaPlayer2.<serviceSuffix>`) on a dedicated `QDBusConnection`. Coalesced `PropertiesChanged`, on-demand `Position` read from `engine.position`, `Seeked` signal, strips credentials/query from `xesam:url`.
- **`IdleGuard`** (`QObject`): Async idle inhibition via `org.freedesktop.ScreenSaver.Inhibit` on the session bus with automatic fallback to `org.freedesktop.login1.Manager.Inhibit("idle", ..., "block")` on the system bus.

## Key libmpv Options

- `config=no`, `load-scripts=no`, and all built-in Lua scripts (`osc`, `load-console`, `load-osd-console`, `load-auto-profiles`, `load-select`, `load-commands`, `load-positioning`, `load-context-menu`, `load-stats-overlay`) disabled to avoid Lua VM memory usage.
- `cache=auto`, `demuxer-max-bytes=32MiB`, `demuxer-max-back-bytes=8MiB` (raised to `64MiB` / `16MiB` for HTTP(S) sources).
- `hwdec=vaapi,vaapi-copy,nvdec,nvdec-copy` with `vaapi-device` picked from `/sys/class/drm/renderD*/device/vendor` (`0x8086` Intel or `0x1002` AMD) so CUDA is not initialized unnecessarily.
- `keep-open=yes` so natural EOF sets `eof-reached`, emits `ended()` once, and `play()` restarts from 0.
- `ytdl=no` by default; enabled only at runtime for non-direct HTTP(S) URLs when `yt-dlp` is in `PATH`.
- `MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME=0`, FBO with `NoAttachment`, `mpv_render_context_report_swap` on `frameSwapped`, and `mpv_terminate_destroy` offloaded to a detached thread after the render context is freed.
- Set `II_VIDEO_AO=null` to override audio output (used in tests).

## Build

```bash
./scripts/video/build-mpv-player-plugin.sh                  # ~/.local/lib/qt6/qml
./scripts/video/build-mpv-player-plugin.sh --prefix DIR     # custom prefix
./scripts/video/build-mpv-player-plugin.sh --status         # JSON status incl. qtMismatch
./scripts/video/build-mpv-player-plugin.sh --system         # Qt's system qml dir (sudo)
./scripts/video/build-mpv-player-plugin.sh --install-deps   # install missing build deps
```

## Tests

```bash
./plugins/mpv-player/tests/run.sh
```

Generates synthetic media with `ffmpeg` (`lavfi`), starts an isolated `dbus-run-session` + headless `kwin_wayland --virtual`, and exercises playback, errors, seek, tracks, subtitles, chapters, EOF, A-B loop, rapid source switching, create/destroy RSS, non-OpenGL RHI fallback, `SeekPreview`, `MprisPlayer` via `gdbus`, `IdleGuard` with a fake ScreenSaver service, and frame non-blackness.
