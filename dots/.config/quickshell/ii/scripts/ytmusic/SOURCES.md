# Local & Jellyfin Sources (`sources.py` / `Sources.kt`)

Backend support for local music folders and Jellyfin servers integrated with the Kotlin JSONL backend (`scripts/ytmusic/music`) and `mpv`.

## Dependencies

- **Required:** `python3` (3.11+), `mpv`, `java` (or built native binary via `kotlin/native-build`).
- **Optional (recommended):**
  - `mutagen` — fast tag, duration, format, and embedded artwork extraction for FLAC/MP3/M4A/Opus/Ogg.
  - `ffprobe` / `ffmpeg` — metadata fallback when `mutagen` is unavailable or fails on a file (also used by offline tests).
  - `secret-tool` (libsecret) — reads server tokens saved in the desktop keyring by older versions.

## State, Cache & Token Storage

- State directory: `$XDG_STATE_HOME/ii-music/sources` (override: `II_MUSIC_SOURCES_DIR`), permissions `0700`.
  - `config.json` — configured folders, server metadata (never passwords/tokens), and settings (`watch`, `lyrics`, `covers`, `skipShort`, `quality`, `report`).
  - `local_index.json` — persistent recursive track index keyed by `local:<sha1>` with `mtime`+`size` caching.
  - `local_state.json` — local likes, play counts, history, and app playlists.
  - `cache_<serverId>.json` — offline catalog fallback scoped by account (`_account`) and enabled libraries (`_libs`).
- Artwork cache: `$XDG_CACHE_HOME/ii-music/sources` (override: `II_MUSIC_SOURCES_CACHE_DIR`), permissions `0700`.
- **Jellyfin credentials:**
  - `$stateDir/secrets/<serverId>.json`, `0600` in a `0700` directory. Never the password: a Jellyfin access token, or the salted hash OpenSubsonic sends.
  - The keyring was the first choice until 2026-12-26: a locked, slow or session-only one returns nothing after a reboot, and the server looked signed out. A token still only there (`secret-tool`, `application=ii-music`, `type=jellyfin`, `server=<serverId>`) is copied to the file on first read.
  - `II_MUSIC_NO_KEYRING_FALLBACK=1` keeps tokens in the keyring only; `II_MUSIC_SOURCES_CRED_BACKEND=file` never touches the keyring (tests).
  - Tokens are passed to `mpv` exclusively via the IPC socket (`http-header-fields: X-Emby-Token: ...`), never via argv, URLs, `config.json`, caches, or JSONL responses.

## Operations & Behavior Notes

- Local scans run asynchronously when served over JSONL, emitting `sourceScanProgress` and `sourcesUpdated` events.
- `sourceCatalog` for Jellyfin returns `offline: false` on live fetch and `offline: true` on cache fallback or missing credentials.
- Changing `serverLibraries` via `sourceSettings` invalidates that server's cached catalog.
- Streaming quality: `"original"` uses `/Audio/{id}/stream?static=true` (`PlayMethod: DirectStream`); `"320"` / `"128"` use `/Audio/{id}/universal` (`PlayMethod: Transcode`).
- Local and Jellyfin IDs (`local:...`, `jf-...:...`) are isolated from YouTube Music `historySync`, `autoplay` radio, stream preload, and Discord's YouTube link button.

## Running Tests (Offline, No Keyring Writes)

```bash
# Unit & mock Jellyfin integration tests
python3 -m unittest discover -s scripts/ytmusic -p "test_sources.py" -v

# Paging & async local scan tests
python3 -m unittest discover -s scripts/ytmusic/tests -p "test_source_paging.py" -v

# Opt-in end-to-end Kotlin JSONL + silent mpv + mock Jellyfin test
python3 scripts/ytmusic/tests/sources_e2e.py
```
