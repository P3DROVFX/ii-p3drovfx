#!/usr/bin/env python3
"""Download single songs, albums, and playlists from YouTube Music for ii Music.

Reads a single JSON job object from stdin and emits JSONL progress events on stdout.
Uses the pinned ii-music uv environment (yt-dlp, mutagen) and system ffmpeg.
Downloads and converts inside an isolated per-track temporary directory inside targetDir
before atomically moving the finished file into place, so cancelled/failed runs never
leave partial files or touch existing user sidecar images.
Never logs cookies, session headers, or signed stream URLs.
"""

from __future__ import annotations

import ctypes
import json
import os
import re
import shlex
import signal
import sys
import tempfile
import unicodedata
from pathlib import Path
from typing import Any

from yt_dlp import YoutubeDL
import yt_dlp
from yt_dlp.utils import DownloadError

import signed_audio
import song_lyrics

try:
    import mutagen
    from mutagen.id3 import ID3, USLT
    from mutagen.mp4 import MP4
except ImportError:  # pragma: no cover
    mutagen = None

OPTIONS_SCHEMA_PATH = Path(__file__).resolve().with_name("download_options.json")


def _load_schema() -> dict[str, Any]:
    return json.loads(OPTIONS_SCHEMA_PATH.read_text(encoding="utf-8"))


SCHEMA = _load_schema()
DEFAULTS: dict[str, Any] = dict(SCHEMA["defaults"])
VALID_MEDIA_TYPES = {entry["id"] for entry in SCHEMA["mediaTypes"]}
VALID_AUDIO_FORMATS = {entry["id"] for entry in SCHEMA["audioFormats"]}
VALID_BITRATES = {int(entry["value"]) for entry in SCHEMA["audioBitrates"]}
VALID_VIDEO_RESOLUTIONS = {int(entry["value"]) for entry in SCHEMA["videoResolutions"]}
VALID_ORGANIZATIONS = {entry["id"] for entry in SCHEMA["organizations"]}
MIN_FREE_BYTES = int(SCHEMA.get("minFreeBytes", 10 * 1024 * 1024))

VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
AUDIO_EXTS = {".mp3", ".m4a", ".opus", ".ogg", ".flac", ".webm", ".aac", ".mka", ".wav"}
BAD_FILENAME_RE = re.compile(r'[<>:"/\\|?*\x00-\x1f\x7f]')
WHITESPACE_RE = re.compile(r"\s+")

# Keys from MediaDownloaderService extraArgs that must never override the worker contract.
BLOCKED_EXTRA_OPT_KEYS = {
    "outtmpl",
    "paths",
    "ignoreconfig",
    "noplaylist",
    "quiet",
    "no_warnings",
    "noprogress",
    "progress_hooks",
    "postprocessor_hooks",
    "postprocessors",
    "writethumbnail",
    "format",
    "merge_output_format",
    "logger",
}

_cancelled = False


def _on_signal(signum: int, _frame: Any) -> None:
    global _cancelled
    if _cancelled:
        return  # already unwinding: a second signal must not interrupt the cleanup
    _cancelled = True
    raise KeyboardInterrupt


def emit(event: str, **payload: Any) -> None:
    msg = {"event": event, **payload}
    print(json.dumps(msg, ensure_ascii=False, allow_nan=False), flush=True)


def sanitize_name(raw: str, fallback: str, max_bytes: int = 120) -> str:
    text = unicodedata.normalize("NFC", str(raw or ""))
    text = BAD_FILENAME_RE.sub(" ", text)
    text = WHITESPACE_RE.sub(" ", text).strip(" .")
    if text in ("", ".", ".."):
        text = fallback
    encoded = text.encode("utf-8")
    if len(encoded) > max_bytes:
        text = encoded[:max_bytes].decode("utf-8", errors="ignore").rstrip(" .")
    return text or fallback


def clean_artist(raw: Any) -> str:
    if isinstance(raw, list):
        parts = [
            (a.get("name", "") if isinstance(a, dict) else str(a or "")).strip()
            for a in raw
        ]
        artist = ", ".join(p for p in parts if p)
    else:
        artist = str(raw or "").strip()
    return artist.removesuffix(" - Topic").strip()


def sanitize_error(exc: Exception) -> str:
    return re.sub(r"\S+://\S+", "", str(exc)).strip()[:240]


def classify_error(message: str) -> str:
    lower = message.lower()
    if "confirm your age" in lower or "age-restricted" in lower or "age restricted" in lower or "sign in to confirm" in lower:
        return "age_restricted"
    if any(
        token in lower
        for token in (
            "video is unavailable",
            "video is private",
            "video is not available",
            "private video",
            "has been removed",
            "no longer available",
            "not made this video available",
            "account has been terminated",
            "copyright",
        )
    ):
        return "unavailable"
    if "no space left" in lower or "disk full" in lower or "enospc" in lower:
        return "no_space"
    if any(
        token in lower
        for token in (
            "timed out",
            "timeout",
            "connection",
            "network",
            "name or service not known",
            "temporary failure",
            "urlopen error",
            "http error 5",
        )
    ):
        return "network"
    return "failed"


def expected_extension(prefs: dict[str, Any]) -> str | None:
    if prefs["mediaType"] == "video":
        return ".mp4"
    fmt = prefs["audioFormat"]
    if fmt == "best":
        return None
    return f".{fmt}"


def find_existing_file(target_dir: Path, stem: str, prefs: dict[str, Any]) -> Path | None:
    ext = expected_extension(prefs)
    if ext is not None:
        candidate = target_dir / f"{stem}{ext}"
        if candidate.is_file() and candidate.stat().st_size > 0:
            return candidate
        return None
    for audio_ext in AUDIO_EXTS:
        candidate = target_dir / f"{stem}{audio_ext}"
        if candidate.is_file() and candidate.stat().st_size > 0:
            return candidate
    return None


def parse_extra_ydl_opts(extra_args: str) -> dict[str, Any]:
    raw = str(extra_args or "").strip()
    if not raw:
        return {}
    try:
        tokens = shlex.split(raw)
    except ValueError:
        return {}
    if not tokens:
        return {}
    try:
        base_opts = yt_dlp.parse_options([]).ydl_opts
        parsed_opts = yt_dlp.parse_options(tokens).ydl_opts
    except (Exception, SystemExit):
        return {}
    overrides: dict[str, Any] = {}
    for key, value in parsed_opts.items():
        if key in BLOCKED_EXTRA_OPT_KEYS:
            continue
        if base_opts.get(key) != value:
            overrides[key] = value
    return overrides


def build_video_format_string(video_resolution: int) -> str:
    if video_resolution > 0:
        return (
            f"bestvideo[ext=mp4][height<={video_resolution}]+bestaudio[ext=m4a]/"
            f"bestvideo[height<={video_resolution}]+bestaudio/"
            f"best[height<={video_resolution}]/best"
        )
    return "bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/bestvideo+bestaudio/best"


def normalize_network(raw: Any) -> dict[str, Any]:
    src = raw if isinstance(raw, dict) else {}
    proxy = str(src.get("proxy") or "").strip()
    try:
        rate_limit = max(0, int(src.get("rateLimit") or 0))
    except (TypeError, ValueError):
        rate_limit = 0
    extra_args = str(src.get("extraArgs") or "").strip()
    return {
        "proxy": proxy,
        "rateLimit": rate_limit,
        "extraArgs": extra_args,
        "geniusKey": str(src.get("geniusKey") or "").strip(),
    }


def build_ydl_options(
    stage_dir: Path,
    stem: str,
    prefs: dict[str, Any],
    network: dict[str, Any],
    *,
    allow_cover: bool,
    progress_hook: Any,
) -> dict[str, Any]:
    media_type = prefs["mediaType"]
    audio_format = prefs["audioFormat"]
    audio_bitrate = prefs["audioBitrate"]
    video_resolution = prefs["videoResolution"]
    embed_metadata = prefs["embedMetadata"]
    embed_cover = prefs["embedCoverArt"] and allow_cover

    outtmpl = str(stage_dir / f"{stem}.%(ext)s")
    postprocessors: list[dict[str, Any]] = []

    if media_type == "video":
        fmt = build_video_format_string(video_resolution)
    elif audio_format == "best":
        fmt = "ba[ext=m4a]/ba[ext=opus]/ba[ext=webm]/ba/b"
        if embed_cover:
            postprocessors.append({"key": "FFmpegExtractAudio", "preferredcodec": "best"})
    else:
        fmt = "ba/b"
        pp_codec = "vorbis" if audio_format == "ogg" else audio_format
        if audio_format in ("mp3", "m4a", "opus", "ogg") and audio_bitrate > 0:
            pp_quality = str(audio_bitrate)
        else:
            pp_quality = "0"
        postprocessors.append(
            {
                "key": "FFmpegExtractAudio",
                "preferredcodec": pp_codec,
                "preferredquality": pp_quality,
            }
        )

    if embed_metadata:
        postprocessors.append({"key": "FFmpegMetadata", "add_metadata": True})

    if embed_cover:
        postprocessors.append({"key": "FFmpegThumbnailsConvertor", "format": "jpg"})
        postprocessors.append({"key": "EmbedThumbnail", "already_have_thumbnail": False})

    opts: dict[str, Any] = {
        "ignoreconfig": True,
        "noplaylist": True,
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "restrictfilenames": False,
        "outtmpl": {"default": outtmpl},
        "format": fmt,
        "postprocessors": postprocessors,
        "writethumbnail": embed_cover,
        "js_runtimes": {"node": {}},
        "socket_timeout": 20,
        "retries": 3,
        "fragment_retries": 3,
        "extractor_retries": 2,
        "progress_hooks": [progress_hook],
        "concurrent_fragment_downloads": 1,
    }
    if media_type == "video":
        opts["merge_output_format"] = "mp4"

    # Reuse shell MediaDownloaderService network settings (proxy, rate limit, extra args).
    extra_overrides = parse_extra_ydl_opts(network.get("extraArgs", ""))
    for key, value in extra_overrides.items():
        opts[key] = value
    if network.get("proxy"):
        opts["proxy"] = network["proxy"]
    if int(network.get("rateLimit") or 0) > 0:
        opts["ratelimit"] = int(network["rateLimit"]) * 1024

    return opts


def locate_staged_file(stage_dir: Path, stem: str, prefs: dict[str, Any], info: dict[str, Any] | None) -> Path | None:
    """Locate the finished media file strictly inside stage_dir."""
    stage_real = stage_dir.resolve()

    def _inside_stage(candidate: Path) -> bool:
        try:
            resolved = candidate.resolve()
            return resolved.parent == stage_real and resolved.is_file() and resolved.stat().st_size > 0
        except OSError:
            return False

    if isinstance(info, dict):
        requested = info.get("requested_downloads") or []
        for entry in requested:
            fp = entry.get("filepath")
            if fp and _inside_stage(Path(fp)):
                return Path(fp)
        fp = info.get("filepath") or info.get("_filename")
        if fp and _inside_stage(Path(fp)):
            return Path(fp)

    found = find_existing_file(stage_dir, stem, prefs)
    if found is not None and _inside_stage(found):
        return found
    return None


def apply_tags(
    file_path: Path,
    track: dict[str, Any],
    *,
    collection_title: str,
    collection_kind: str,
    total_tracks: int,
) -> None:
    if mutagen is None:
        return
    try:
        audio = mutagen.File(str(file_path), easy=True)
        if audio is None:
            return
        if audio.tags is None:
            try:
                audio.add_tags()
            except Exception:
                pass
        title = str(track.get("title") or "").strip()
        artist = clean_artist(track.get("artist") or track.get("artists"))
        album = str(track.get("album") or "").strip()
        if not album and collection_kind == "album" and collection_title:
            album = collection_title
        track_num = int(track.get("trackNumber") or 0)

        def maybe_set(key: str, val: str) -> None:
            if not val:
                return
            try:
                audio[key] = [val]
            except Exception:
                pass

        maybe_set("title", title)
        maybe_set("artist", artist)
        maybe_set("album", album)
        if collection_kind == "album" and track_num > 0:
            tag_val = f"{track_num}/{total_tracks}" if total_tracks > 0 else str(track_num)
            maybe_set("tracknumber", tag_val)
        audio.save()
    except Exception:
        # Never fail an otherwise completed download due to optional tag updates.
        pass


def embed_lyrics(file_path: Path, track: dict[str, Any], network: dict[str, Any], *, only_own: bool = False) -> str:
    """Save the lyrics in the file's tags, unless it has some; returns the source they came from.
    Never fails the download.

    only_own: an existing file is touched only when its tags name this very video.
    """
    if mutagen is None:
        return ""
    try:
        audio = mutagen.File(str(file_path))
        if audio is None:
            return ""
        if only_own and (not audio.tags or track["videoId"] not in audio.tags.pprint()):
            return ""
        if audio.tags is None:
            audio.add_tags()
        tags = audio.tags
        if isinstance(tags, ID3):
            present = bool(tags.getall("USLT"))
        else:
            key = "\xa9lyr" if isinstance(audio, MP4) else "LYRICS"
            present = bool(tags.get(key))
        if present:
            return ""
        artist = clean_artist(track.get("artist") or track.get("artists"))
        text, source = song_lyrics.find(track, artist, float(getattr(audio.info, "length", 0) or 0), network)
        if not text:
            return ""
        if isinstance(tags, ID3):
            tags.add(USLT(encoding=3, lang="und", desc="", text=text))
        else:
            tags[key] = [text]
        audio.save()
        return source
    except Exception:
        return ""


def download_single(
    video_id: str,
    stage_dir: Path,
    stem: str,
    prefs: dict[str, Any],
    network: dict[str, Any],
    *,
    index: int,
    total: int,
    title: str,
    signed: bool,
    allow_cover: bool,
) -> Path | None:
    last_percent = -1

    def progress_hook(data: dict[str, Any]) -> None:
        nonlocal last_percent
        if _cancelled:
            raise KeyboardInterrupt
        status = data.get("status")
        if status == "downloading":
            total_bytes = data.get("total_bytes") or data.get("total_bytes_estimate") or 0
            downloaded_bytes = data.get("downloaded_bytes") or 0
            if total_bytes > 0:
                pct = max(0, min(99, int(downloaded_bytes * 100 / total_bytes)))
                if pct >= last_percent + 5 or last_percent < 0:
                    last_percent = pct
                    emit("progress", index=index, total=total, percent=pct, title=title)
        elif status == "finished":
            if last_percent < 100:
                last_percent = 100
                emit("progress", index=index, total=total, percent=100, title=title)

    opts = build_ydl_options(stage_dir, stem, prefs, network, allow_cover=allow_cover, progress_hook=progress_hook)
    url = f"https://www.youtube.com/watch?v={video_id}"

    if signed:
        session = signed_audio.web_session()
        if not session:
            raise RuntimeError("no_web_session")
        with YoutubeDL(opts, auto_init=False) as ydl:
            ydl.add_info_extractor(signed_audio.SignedYoutubeIE())
            for cookie in signed_audio.cookies(session):
                ydl.cookiejar.set_cookie(cookie)
            info = ydl.extract_info(url, download=True)
    else:
        with YoutubeDL(opts) as ydl:
            info = ydl.extract_info(url, download=True)

    return locate_staged_file(stage_dir, stem, prefs, info)


def normalize_prefs(raw: dict[str, Any]) -> dict[str, Any]:
    default_path = str(Path.home() / "Music" / "ii-music")
    path_raw = str(raw.get("path") or "").strip() or default_path
    media_type = str(raw.get("mediaType") or DEFAULTS["mediaType"]).strip().lower()
    if media_type not in VALID_MEDIA_TYPES:
        media_type = DEFAULTS["mediaType"]
    audio_format = str(raw.get("audioFormat") or DEFAULTS["audioFormat"]).strip().lower()
    if audio_format not in VALID_AUDIO_FORMATS:
        audio_format = DEFAULTS["audioFormat"]
    try:
        audio_bitrate = int(raw.get("audioBitrate", DEFAULTS["audioBitrate"]))
    except (TypeError, ValueError):
        audio_bitrate = int(DEFAULTS["audioBitrate"])
    if audio_bitrate not in VALID_BITRATES:
        audio_bitrate = int(DEFAULTS["audioBitrate"])
    try:
        video_resolution = int(raw.get("videoResolution", DEFAULTS["videoResolution"]))
    except (TypeError, ValueError):
        video_resolution = int(DEFAULTS["videoResolution"])
    if video_resolution not in VALID_VIDEO_RESOLUTIONS:
        video_resolution = int(DEFAULTS["videoResolution"])
    organization = str(raw.get("organization") or DEFAULTS["organization"]).strip().lower()
    if organization not in VALID_ORGANIZATIONS:
        organization = DEFAULTS["organization"]
    return {
        "path": str(Path(path_raw).expanduser()),
        "mediaType": media_type,
        "audioFormat": audio_format,
        "audioBitrate": audio_bitrate,
        "videoResolution": video_resolution,
        "organization": organization,
        "writeM3u": bool(raw.get("writeM3u", DEFAULTS["writeM3u"])),
        "embedMetadata": bool(raw.get("embedMetadata", DEFAULTS["embedMetadata"])),
        "embedCoverArt": bool(raw.get("embedCoverArt", DEFAULTS["embedCoverArt"])),
        "embedLyrics": bool(raw.get("embedLyrics", DEFAULTS["embedLyrics"])),
    }


def make_track_stem(
    track: dict[str, Any],
    index: int,
    total: int,
    kind: str,
    organization: str,
    used_stems: set[str],
) -> str:
    title = str(track.get("title") or "").strip() or track["videoId"]
    artist = clean_artist(track.get("artist") or track.get("artists"))
    base = f"{artist} - {title}" if artist else title
    stem = sanitize_name(base, track["videoId"], max_bytes=120)
    if kind in ("playlist", "album") and organization == "subfolder" and total > 1:
        pad = max(2, len(str(total)))
        stem = sanitize_name(f"{index + 1:0{pad}d} - {base}", track["videoId"], max_bytes=130)
    if stem.lower() in used_stems:
        stem = sanitize_name(f"{stem} ({track['videoId']})", track["videoId"], max_bytes=140)
    used_stems.add(stem.lower())
    return stem


def write_m3u(target_dir: Path, collection_title: str, entries: list[tuple[Path, dict[str, Any]]]) -> str:
    if not entries:
        return ""
    m3u_name = sanitize_name(collection_title, "playlist", max_bytes=110) + ".m3u"
    m3u_path = target_dir / m3u_name
    lines = ["#EXTM3U"]
    for file_path, track in entries:
        try:
            rel = file_path.relative_to(target_dir).as_posix()
        except ValueError:
            rel = file_path.name
        duration = int(track.get("duration") or -1)
        if duration <= 0:
            duration = -1
        artist = clean_artist(track.get("artist") or track.get("artists"))
        title = str(track.get("title") or file_path.stem).strip()
        label = f"{artist} - {title}" if artist else title
        lines.append(f"#EXTINF:{duration},{label}")
        lines.append(rel)
    m3u_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return str(m3u_path)


def _clear_stage(stage_dir: Path) -> None:
    for child in list(stage_dir.iterdir()):
        if child.is_file() or child.is_symlink():
            try:
                child.unlink()
            except OSError:
                pass


def run_job(job: dict[str, Any]) -> int:
    kind = str(job.get("kind") or "song").strip().lower()
    if kind not in ("song", "album", "playlist"):
        emit("error", reason="invalid_kind")
        return 2

    raw_tracks = job.get("tracks")
    if not isinstance(raw_tracks, list) or not raw_tracks:
        emit("error", reason="no_tracks")
        return 2

    tracks: list[dict[str, Any]] = []
    for item in raw_tracks:
        if not isinstance(item, dict):
            continue
        vid = str(item.get("videoId") or "").strip()
        if not VIDEO_ID_RE.match(vid):
            continue
        tracks.append({**item, "videoId": vid})

    if not tracks:
        emit("error", reason="no_valid_tracks")
        return 2

    prefs = normalize_prefs(job.get("prefs") if isinstance(job.get("prefs"), dict) else {})
    network = normalize_network(job.get("network"))
    collection_title = str(job.get("title") or "").strip()
    base_dir = Path(prefs["path"])
    if kind in ("playlist", "album") and prefs["organization"] == "subfolder":
        folder_name = sanitize_name(collection_title, kind, max_bytes=110)
        target_dir = base_dir / folder_name
    else:
        target_dir = base_dir

    try:
        target_dir.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        emit("error", reason="mkdir_failed", detail=sanitize_error(exc))
        return 1

    total = len(tracks)
    downloaded = 0
    skipped = 0
    failed = 0
    total_bytes = 0
    last_file = ""
    m3u_entries: list[tuple[Path, dict[str, Any]]] = []
    used_stems: set[str] = set()

    emit("start", total=total, targetDir=str(target_dir), kind=kind, title=collection_title)

    for idx, track in enumerate(tracks):
        vid = track["videoId"]
        title = str(track.get("title") or vid).strip()
        stem = make_track_stem(track, idx, total, kind, prefs["organization"], used_stems)
        emit("trackStart", index=idx, total=total, title=title, videoId=vid)

        lyrics_source = ""
        existing = find_existing_file(target_dir, stem, prefs)
        if existing is not None:
            skipped += 1
            last_file = str(existing)
            if prefs["embedLyrics"]:
                lyrics_source = embed_lyrics(existing, track, network, only_own=True)
            m3u_entries.append((existing, track))
            emit("trackDone", index=idx, total=total, title=title, path=str(existing), bytes=existing.stat().st_size, skipped=True, lyrics=lyrics_source)
            continue

        try:
            st = os.statvfs(target_dir)
            if st.f_bavail * st.f_frsize < MIN_FREE_BYTES:
                failed += total - idx
                emit("trackError", index=idx, total=total, title=title, videoId=vid, reason="no_space", detail="Not enough free disk space")
                break
        except OSError:
            pass

        final_path: Path | None = None
        err_reason = "failed"
        err_detail = ""
        signed_tried = False

        try:
            # Stage download, conversion, cover art, and tagging inside a temp dir on the same filesystem.
            # Nothing enters target_dir until the entire pipeline succeeds and os.replace moves the result.
            with tempfile.TemporaryDirectory(prefix=".ii-dl-", dir=target_dir) as tmp_raw:
                stage_dir = Path(tmp_raw)
                staged_file: Path | None = None
                try:
                    staged_file = download_single(
                        vid, stage_dir, stem, prefs, network, index=idx, total=total, title=title, signed=False, allow_cover=True
                    )
                except (DownloadError, Exception) as first_exc:
                    if _cancelled or isinstance(first_exc, KeyboardInterrupt):
                        raise
                    err_detail = sanitize_error(first_exc)
                    err_reason = classify_error(err_detail)
                    if err_reason == "age_restricted":
                        signed_tried = True
                        _clear_stage(stage_dir)
                        try:
                            staged_file = download_single(
                                vid, stage_dir, stem, prefs, network, index=idx, total=total, title=title, signed=True, allow_cover=True
                            )
                        except (DownloadError, RuntimeError, Exception) as signed_exc:
                            if _cancelled or isinstance(signed_exc, KeyboardInterrupt):
                                raise
                            if str(signed_exc) != "no_web_session":
                                err_detail = sanitize_error(signed_exc)
                                err_reason = classify_error(err_detail)
                    elif prefs["embedCoverArt"] and ("thumbnail" in err_detail.lower() or "embedthumbnail" in err_detail.lower() or "mutagen" in err_detail.lower()):
                        _clear_stage(stage_dir)
                        staged_file = download_single(
                            vid, stage_dir, stem, prefs, network, index=idx, total=total, title=title, signed=signed_tried, allow_cover=False
                        )

                if staged_file is not None and staged_file.is_file() and staged_file.stat().st_size > 0:
                    if prefs["embedMetadata"]:
                        apply_tags(
                            staged_file,
                            track,
                            collection_title=collection_title,
                            collection_kind=kind,
                            total_tracks=total,
                        )
                    if prefs["embedLyrics"]:
                        lyrics_source = embed_lyrics(staged_file, track, network)
                    if _cancelled:
                        raise KeyboardInterrupt
                    target_file = target_dir / f"{stem}{staged_file.suffix.lower()}"
                    os.replace(staged_file, target_file)
                    final_path = target_file
        except KeyboardInterrupt:
            emit(
                "cancelled",
                downloaded=downloaded,
                skipped=skipped,
                failed=failed,
                total=total,
                totalBytes=total_bytes,
                targetDir=str(target_dir),
                lastFile=last_file,
            )
            return 130
        except OSError as io_exc:
            err_detail = sanitize_error(io_exc)
            err_reason = classify_error(err_detail)
        except Exception as retry_exc:
            err_detail = sanitize_error(retry_exc)
            err_reason = classify_error(err_detail)

        if final_path is not None and final_path.is_file() and final_path.stat().st_size > 0:
            file_bytes = final_path.stat().st_size
            total_bytes += file_bytes
            downloaded += 1
            last_file = str(final_path)
            m3u_entries.append((final_path, track))
            emit("trackDone", index=idx, total=total, title=title, path=str(final_path), bytes=file_bytes, skipped=False, lyrics=lyrics_source)
        else:
            if err_reason == "no_space":
                failed += total - idx
                emit("trackError", index=idx, total=total, title=title, videoId=vid, reason=err_reason, detail=err_detail)
                break
            failed += 1
            emit("trackError", index=idx, total=total, title=title, videoId=vid, reason=err_reason, detail=err_detail)

    m3u_path = ""
    if kind in ("playlist", "album") and prefs["writeM3u"] and m3u_entries:
        try:
            m3u_path = write_m3u(target_dir, collection_title or kind, m3u_entries)
        except OSError:
            m3u_path = ""

    emit(
        "done",
        downloaded=downloaded,
        skipped=skipped,
        failed=failed,
        total=total,
        totalBytes=total_bytes,
        targetDir=str(target_dir),
        m3uPath=m3u_path,
        lastFile=last_file,
    )
    return 0 if (downloaded > 0 or skipped > 0) else 1


def run_guarded() -> int:
    """Run the job in a child that outlives the app long enough to clean up.

    Quitting ii Music kills its direct children outright, before the staging dir can be
    removed. The parent only relays signals; when it is killed, the kernel sends the child
    SIGTERM, which cancels the download the normal way.
    """
    guard = os.getpid()
    signals = (signal.SIGINT, signal.SIGTERM)
    signal.pthread_sigmask(signal.SIG_BLOCK, signals)
    child = os.fork()
    if child == 0:
        for signum in signals:
            signal.signal(signum, _on_signal)
        pr_set_pdeathsig = 1
        ctypes.CDLL(None).prctl(pr_set_pdeathsig, signal.SIGTERM)
        if os.getppid() != guard:
            return 130
        try:
            signal.pthread_sigmask(signal.SIG_UNBLOCK, signals)
            return main()
        except KeyboardInterrupt:
            return 130
    for signum in signals:
        signal.signal(signum, lambda received, _frame: os.kill(child, received))
    signal.pthread_sigmask(signal.SIG_UNBLOCK, signals)
    return os.waitstatus_to_exitcode(os.waitpid(child, 0)[1])


def main() -> int:
    raw = sys.stdin.readline()
    if not raw.strip():
        emit("error", reason="empty_job")
        return 2
    try:
        job = json.loads(raw)
    except ValueError:
        emit("error", reason="invalid_json")
        return 2
    if not isinstance(job, dict):
        emit("error", reason="invalid_job")
        return 2
    return run_job(job)


if __name__ == "__main__":
    sys.exit(run_guarded())
