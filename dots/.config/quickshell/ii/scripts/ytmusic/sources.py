#!/usr/bin/env python3
"""Persistent local music indexer and Jellyfin client helper for ii Music.

Communicates via JSONL on stdin/stdout when run directly.
Never emits tokens, passwords, or auth headers to stdout, stderr, config, or caches.
"""

from __future__ import annotations

import base64
import datetime as dt
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any

from subsonic import SubsonicClient

try:
    import mutagen
    from mutagen.flac import FLAC, Picture
    from mutagen.id3 import ID3
    from mutagen.mp4 import MP4
except ImportError:  # pragma: no cover - optional fallback to ffprobe
    mutagen = None
    FLAC = Picture = ID3 = MP4 = None

AUDIO_EXTENSIONS = {
    ".flac",
    ".mp3",
    ".m4a",
    ".aac",
    ".ogg",
    ".opus",
    ".wav",
    ".wma",
    ".alac",
    ".aiff",
    ".aif",
    ".wv",
    ".ape",
    ".mka",
}
PLAYLIST_EXTENSIONS = {".m3u", ".m3u8"}
OPENED_FILES_MAX = 500
CUE_EXTENSIONS = {".cue"}
_CUE_FILE_RE = re.compile(r'^FILE\s+(?:"([^"]+)"|(\S+))\s+\S+', re.IGNORECASE)
_CUE_TRACK_RE = re.compile(r"^TRACK\s+(\d+)\s+(\S+)", re.IGNORECASE)
_CUE_INDEX_RE = re.compile(r"^INDEX\s+(\d+)\s+(\d+):(\d{2}):(\d{2})", re.IGNORECASE)
_CUE_REM_RE = re.compile(r"^REM\s+(\S+)\s+(.*)$", re.IGNORECASE)
COVER_NAMES = (
    "cover.jpg",
    "cover.jpeg",
    "cover.png",
    "cover.webp",
    "folder.jpg",
    "folder.jpeg",
    "folder.png",
    "folder.webp",
    "album.jpg",
    "album.png",
    "front.jpg",
    "front.png",
    "artwork.jpg",
    "artwork.png",
)
DEFAULT_SETTINGS = {
    "watch": True,
    "lyrics": True,
    "covers": True,
    "skipShort": False,
    "quality": "original",
    "report": True,
}
VALID_QUALITIES = {"original", "320", "128"}
LRC_LINE_RE = re.compile(r"^((?:\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\])+)(.*)$")
LRC_TIME_RE = re.compile(r"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]")
SOURCE_ID_RE = re.compile(r"^(?:local:[A-Za-z0-9_-]{8,64}|jf-[A-Za-z0-9_-]+:[A-Za-z0-9_-]+)$")
SAFE_SERVER_ID_RE = re.compile(r"^jf-[A-Za-z0-9_-]{4,40}$")
SAFE_ITEM_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")
JELLYFIN_TRACK_FIELDS = "Genres,DateCreated,MediaSources,Path"
JELLYFIN_PLAYLIST_FIELDS = "DateCreated"
JELLYFIN_PAGE_SIZE = 500
JELLYFIN_MAX_PAGES = 2000
JELLYFIN_PLAYLIST_TTL_SECONDS = 30.0
PLAYLIST_CREATE_MAX_ITEMS = 2000

_STABLE_OFFLINE_REASONS = frozenset({
    "auth_failed",
    "network_error",
    "timeout",
    "server_offline",
    "server_error",
    "not_found",
    "invalid_url",
    "no_credentials",
    "unknown",
})


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Refuse HTTP redirects so Authorization/X-Emby-Token headers never leak."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_NO_REDIRECT_OPENER = urllib.request.build_opener(_NoRedirectHandler())

_output_lock = threading.Lock()


class SourceError(Exception):
    def __init__(self, code: str, reason: str = ""):
        super().__init__(code)
        self.code = code
        self.reason = reason


def _offline_reason(exc: SourceError) -> str:
    candidate = (exc.reason or exc.code or "").strip()
    if candidate in _STABLE_OFFLINE_REASONS:
        return candidate
    if exc.code == "server_offline":
        return "network_error"
    return "unknown"


def emit(**message: Any) -> None:
    with _output_lock:
        print(json.dumps(message, ensure_ascii=False, allow_nan=False), flush=True)


def _state_dir() -> Path:
    override = os.environ.get("II_MUSIC_SOURCES_DIR", "").strip()
    if override:
        return Path(override)
    base = os.environ.get("XDG_STATE_HOME", "").strip() or os.path.join(
        str(Path.home()), ".local", "state"
    )
    return Path(base) / "ii-music" / "sources"


def _cache_dir() -> Path:
    override = os.environ.get("II_MUSIC_SOURCES_CACHE_DIR", "").strip()
    if override:
        return Path(override)
    base = os.environ.get("XDG_CACHE_HOME", "").strip() or os.path.join(
        str(Path.home()), ".cache"
    )
    return Path(base) / "ii-music" / "sources"


def _ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def _write_json_atomic(path: Path, data: Any, private: bool = True) -> None:
    _ensure_private_dir(path.parent)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-", suffix=".json", dir=str(path.parent))
    try:
        if private:
            try:
                os.chmod(tmp_name, 0o600)
            except OSError:
                pass
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, allow_nan=False)
        os.replace(tmp_name, path)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass


def _read_json(path: Path, default: Any) -> Any:
    try:
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        pass
    return default


def _local_id(real_path: str) -> str:
    digest = hashlib.sha1(real_path.encode("utf-8", "surrogateescape")).hexdigest()[:16]
    return f"local:{digest}"


def _local_cue_id(cue_key: str, track_number: int, audio_real: str) -> str:
    raw = f"cue:{cue_key}\0{track_number}\0{audio_real}"
    digest = hashlib.sha1(raw.encode("utf-8", "surrogateescape")).hexdigest()[:16]
    return f"local:{digest}"


def _server_id(norm_url: str) -> str:
    digest = hashlib.sha1(norm_url.lower().encode("utf-8")).hexdigest()[:10]
    return f"jf-{digest}"


def _normalize_url(raw: str) -> str:
    url = (raw or "").strip()
    if not url:
        raise SourceError("invalid_url")
    if "://" not in url:
        url = "https://" + url
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        raise SourceError("invalid_url")
    if parsed.username is not None or parsed.password is not None or "@" in parsed.netloc:
        raise SourceError("invalid_url")
    if parsed.query or parsed.params:
        raise SourceError("invalid_url")
    path = parsed.path.rstrip("/")
    netloc = parsed.netloc
    return urllib.parse.urlunparse((parsed.scheme, netloc, path, "", "", ""))


def _account_cache_key(server_id: str, user_id: str) -> str:
    return hashlib.sha256(f"{server_id}:{user_id}".encode("utf-8")).hexdigest()[:24]


def _parse_iso_ts(raw: str | None) -> int:
    if not raw:
        return 0
    try:
        cleaned = raw.replace("Z", "+00:00")
        # Truncate fractional seconds beyond 6 digits for Python <3.11 edge cases
        cleaned = re.sub(r"(\.\d{6})\d+", r"\1", cleaned)
        return int(dt.datetime.fromisoformat(cleaned).timestamp())
    except ValueError:
        return 0


def _parse_year(raw: Any) -> int:
    if raw is None or isinstance(raw, bool):
        return 0
    match = re.search(r"(?<!\d)(\d{4})(?!\d)", str(raw))
    if not match:
        return 0
    year = int(match.group(1))
    return year if 1000 <= year <= 2100 else 0


def _parse_index_number(raw: Any) -> int:
    if raw is None or isinstance(raw, bool):
        return 0
    if isinstance(raw, (int, float)):
        val = int(raw)
        return val if val > 0 else 0
    text = str(raw).strip()
    if not text:
        return 0
    head = text.split("/", 1)[0].strip()
    match = re.match(r"^(\d+)", head)
    if not match:
        return 0
    val = int(match.group(1))
    return val if val > 0 else 0


def _local_album_id(album: str, album_artist: str, release_id: str, folder: str) -> str:
    clean_album = (album or "").strip()
    if not clean_album:
        return ""
    clean_rid = (release_id or "").strip()
    clean_aa = (album_artist or "").strip()
    if clean_rid:
        key = f"rid:{clean_rid.lower()}"
    elif clean_aa:
        key = f"aa:{clean_aa.lower()}\0{clean_album.lower()}"
    else:
        norm_folder = re.sub(r"[/\\](?:disc|disk|cd)\s*\d+$", "", str(folder or ""), flags=re.IGNORECASE)
        key = f"dir:{norm_folder}\0{clean_album.lower()}"
    digest = hashlib.sha1(key.encode("utf-8", "surrogateescape")).hexdigest()[:16]
    return f"local:album:{digest}"


def _extract_playlist_permissions(pl: dict[str, Any]) -> dict[str, bool]:
    perms: dict[str, bool] = {}
    can_edit = pl.get("CanEdit")
    can_delete = pl.get("CanDelete")
    is_locked = pl.get("IsLocked")
    if isinstance(can_edit, bool):
        perms["editable"] = can_edit
    if isinstance(can_delete, bool):
        perms["canDelete"] = can_delete
    if isinstance(is_locked, bool):
        perms["readOnly"] = is_locked
        if "editable" not in perms and is_locked:
            perms["editable"] = False
    return perms


def _validate_playlist_video_ids(source: str, raw_ids: Any) -> list[str]:
    if not isinstance(raw_ids, list) or len(raw_ids) > PLAYLIST_CREATE_MAX_ITEMS:
        raise SourceError("invalid_request")
    prefix = "local:" if source == "local" else f"{source}:"
    validated: list[str] = []
    for raw in raw_ids:
        if not isinstance(raw, str):
            raise SourceError("invalid_id")
        vid = raw.strip()
        if not vid or not vid.startswith(prefix):
            raise SourceError("invalid_id")
        raw_item = vid[len(prefix) :]
        if not SAFE_ITEM_ID_RE.match(raw_item):
            raise SourceError("invalid_id")
        validated.append(vid)
    return validated


def _playlist_revision(pl: dict[str, Any]) -> str:
    """Return a revision fingerprint from Jellyfin playlist metadata, or '' if unavailable."""
    parts: list[str] = []
    for key in ("Etag", "DateLastMediaAdded", "DateCreated"):
        val = pl.get(key)
        if val is not None and str(val).strip():
            parts.append(f"{key}={str(val).strip()}")
    for key in ("ChildCount", "RecursiveItemCount"):
        val = pl.get(key)
        if isinstance(val, int) and not isinstance(val, bool) and val >= 0:
            parts.append(f"{key}={val}")
    return "|".join(parts)


def _refresh_playlist_dto_meta(cached_pl: dict[str, Any], pl_meta: dict[str, Any]) -> dict[str, Any]:
    refreshed: dict[str, Any] = {
        "id": str(cached_pl.get("id") or ""),
        "title": str(pl_meta.get("Name") or cached_pl.get("title") or "Playlist"),
        "videoIds": list(cached_pl.get("videoIds") or []),
        "entryIds": list(cached_pl.get("entryIds") or []),
    }
    for key in ("editable", "canDelete", "readOnly"):
        if key in cached_pl:
            refreshed[key] = cached_pl[key]
    refreshed.update(_extract_playlist_permissions(pl_meta))
    return refreshed


def _build_playlist_dto(
    server_id: str,
    pl_id: str,
    title: str,
    pl_entries: list[dict[str, Any]],
    pl_meta: dict[str, Any] | None = None,
) -> dict[str, Any]:
    vids: list[str] = []
    eids: list[str] = []
    for it in pl_entries:
        if not isinstance(it, dict):
            continue
        iid = str(it.get("Id") or "")
        if not iid:
            continue
        vids.append(f"{server_id}:{iid}")
        eids.append(str(it.get("PlaylistItemId") or ""))
    dto: dict[str, Any] = {
        "id": f"{server_id}:pl:{pl_id}",
        "title": str(title or "Playlist"),
        "videoIds": vids,
        "entryIds": eids,
    }
    if isinstance(pl_meta, dict):
        dto.update(_extract_playlist_permissions(pl_meta))
    return dto


def _first_tag(tags: Any, keys: tuple[str, ...]) -> str:
    if not tags:
        return ""
    for key in keys:
        try:
            val = tags.get(key)
        except Exception:  # noqa: BLE001
            continue
        if val is None:
            continue
        if isinstance(val, (list, tuple)):
            for item in val:
                text = str(getattr(item, "text", item)).strip()
                if text:
                    return text
        else:
            if hasattr(val, "text"):
                txt = val.text
                if isinstance(txt, list) and txt:
                    return str(txt[0]).strip()
                return str(txt).strip()
            text = str(val).strip()
            if text:
                return text
    return ""


def _format_badge(
    ext: str,
    bits: int | None = None,
    sample_rate: int | None = None,
    bitrate: int | None = None,
    codec: str = "",
) -> str:
    label = (codec or ext.lstrip(".")).upper()
    if label in ("MPEG", "MP3", "MP3LAME"):
        label = "MP3"
    elif label in ("AAC", "MP4A", "MP4A.40.2"):
        label = "AAC"
    elif label in ("VORBIS", "OGG"):
        label = "OGG"
    elif label == "ALAC":
        label = "ALAC"
    elif label == "PCM":
        label = "WAV"

    parts = [label] if label else []
    if bits and bits > 0 and label in ("FLAC", "WAV", "ALAC", "AIFF", "AIF", "WV", "APE"):
        parts.append(f"{bits} bits")
    if sample_rate and sample_rate > 0 and label in ("FLAC", "WAV", "ALAC", "AIFF", "AIF", "WV", "APE"):
        khz = sample_rate / 1000.0
        if abs(khz - round(khz)) < 0.05:
            parts.append(f"{int(round(khz))} kHz")
        else:
            parts.append(f"{khz:.1f} kHz")
    elif bitrate and bitrate > 0:
        kbps = int(round(bitrate / 1000.0)) if bitrate > 2000 else int(bitrate)
        if kbps > 0:
            parts.append(f"{kbps} kbps")
    return " · ".join(parts)


def _save_cover_bytes(data: bytes, mime: str, cache_dir: Path) -> str:
    if not data or len(data) > 10 * 1024 * 1024:
        return ""
    ext = ".jpg"
    m = (mime or "").lower()
    if "png" in m or data.startswith(b"\x89PNG"):
        ext = ".png"
    elif "webp" in m or (len(data) > 12 and data[8:12] == b"WEBP"):
        ext = ".webp"
    digest = hashlib.sha1(data).hexdigest()[:20]
    covers_dir = cache_dir / "covers"
    _ensure_private_dir(covers_dir)
    out = covers_dir / f"{digest}{ext}"
    if not out.is_file():
        fd, tmp = tempfile.mkstemp(prefix=".cov-", suffix=ext, dir=str(covers_dir))
        try:
            with os.fdopen(fd, "wb") as fh:
                fh.write(data)
            os.replace(tmp, out)
        finally:
            if os.path.exists(tmp):
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
    return out.resolve().as_uri()


def _find_folder_cover(folder: Path) -> str:
    try:
        entries = {p.name.lower(): p for p in folder.iterdir() if p.is_file()}
    except OSError:
        return ""
    for name in COVER_NAMES:
        hit = entries.get(name)
        if hit is not None:
            return hit.resolve().as_uri()
    return ""


def _extract_embedded_cover(audio: Any, cache_dir: Path) -> str:
    if audio is None:
        return ""
    try:
        # FLAC
        if FLAC and isinstance(audio, FLAC) and audio.pictures:
            pic = audio.pictures[0]
            return _save_cover_bytes(pic.data, getattr(pic, "mime", ""), cache_dir)
        tags = getattr(audio, "tags", None)
        if not tags:
            return ""
        # ID3 APIC (mp3, aiff, wav with id3)
        if hasattr(tags, "getall"):
            apics = tags.getall("APIC")
            if apics:
                return _save_cover_bytes(apics[0].data, getattr(apics[0], "mime", ""), cache_dir)
        # MP4 covr
        if MP4 and isinstance(audio, MP4):
            covr = tags.get("covr")
            if covr:
                item = covr[0]
                mime = "image/png" if getattr(item, "imageformat", None) == 14 else "image/jpeg"
                return _save_cover_bytes(bytes(item), mime, cache_dir)
        # Ogg / Opus metadata_block_picture
        mbp = tags.get("metadata_block_picture")
        if mbp and Picture:
            raw = base64.b64decode(mbp[0])
            pic = Picture(raw)
            return _save_cover_bytes(pic.data, getattr(pic, "mime", ""), cache_dir)
    except Exception:  # noqa: BLE001
        return ""
    return ""


def _cover_gone(uri: str) -> bool:
    return bool(uri) and not os.path.isfile(urllib.parse.unquote(urllib.parse.urlparse(uri).path))


def _with_cover(entry: dict[str, Any], cache_dir: Path) -> dict[str, Any]:
    """The covers live in the cache, which may be emptied while the index stays: read it from the
    song again. One that cannot be read now is tried at the next scan."""
    if mutagen is not None and _cover_gone(entry.get("embeddedCover") or ""):
        try:
            audio = mutagen.File(str(entry.get("path") or ""), easy=False)
        except Exception:  # noqa: BLE001
            return entry
        cover = _extract_embedded_cover(audio, cache_dir)
        if cover:
            entry["embeddedCover"] = cover
    return entry


def _extract_embedded_lyrics(path: Path) -> str:
    if mutagen is None:
        return ""
    try:
        audio = mutagen.File(str(path))
        tags = getattr(audio, "tags", None)
        if not tags:
            return ""
        if hasattr(tags, "getall"):
            uslt = tags.getall("USLT")
            if uslt:
                text = str(getattr(uslt[0], "text", "")).strip()
                if text:
                    return text
        if MP4 and isinstance(audio, MP4):
            lyr = tags.get("\xa9lyr")
            if lyr:
                return str(lyr[0]).strip()
        for key in ("LYRICS", "UNSYNCEDLYRICS", "SYNCEDLYRICS", "lyrics"):
            val = tags.get(key)
            if val:
                if isinstance(val, list) and val:
                    return str(val[0]).strip()
                return str(val).strip()
    except Exception:  # noqa: BLE001
        return ""
    return ""


TTML_TIME_RE = re.compile(r"^(?:(\d+):)?(?:(\d+):)?(\d+(?:\.\d+)?)$")
CUSTOM_LYRICS_MAX = 512 * 1024


def _ttml_time(value: str) -> int | None:
    """TTML clock or offset time ("1:02.5", "00:01:02.500", "62.5s", "62500ms") in ms."""
    v = (value or "").strip()
    if not v:
        return None
    try:
        if v.endswith("ms"):
            return int(round(float(v[:-2])))
        if v.endswith("s") and ":" not in v:
            return int(round(float(v[:-1]) * 1000))
        if v.endswith("m") and ":" not in v:
            return int(round(float(v[:-1]) * 60_000))
        if v.endswith("h") and ":" not in v:
            return int(round(float(v[:-1]) * 3_600_000))
    except ValueError:
        return None
    parts = v.split(":")
    try:
        nums = [float(x) for x in parts]
    except ValueError:
        return None
    total = 0.0
    for n in nums:
        total = total * 60 + n
    return int(round(total * 1000))


def _local_name(tag: Any) -> str:
    return str(tag).rsplit("}", 1)[-1] if isinstance(tag, str) else ""


def _ttml_attr(el: Any, name: str) -> str:
    for key, val in el.attrib.items():
        if _local_name(key) == name:
            return str(val)
    return ""


def parse_ttml(raw: str) -> dict[str, Any]:
    """Apple-style TTML: <p begin end> per line, <span begin end> per word (optional);
    ttm:role="x-bg" spans are background vocals, kept in parentheses."""
    import xml.etree.ElementTree as ET

    text = (raw or "").strip()
    if not text:
        return {"kind": "unavailable", "lyrics": ""}
    # No DTD/entities: a user's TTML never needs them, and refusing them keeps the parser
    # away from entity expansion.
    if "<!DOCTYPE" in text or "<!ENTITY" in text:
        return {"kind": "unavailable", "lyrics": ""}
    try:
        root = ET.fromstring(text)
    except ET.ParseError:
        return {"kind": "unavailable", "lyrics": ""}
    lines: list[dict[str, Any]] = []
    plain: list[str] = []
    for p in root.iter():
        if _local_name(p.tag) != "p":
            continue
        words: list[dict[str, Any]] = []
        pieces: list[str] = []

        def walk(el: Any, background: bool) -> None:
            if el.text:
                pieces.append(el.text)
            for child in el:
                name = _local_name(child.tag)
                if name == "br":
                    pieces.append(" ")
                elif name == "span":
                    bg = background or _ttml_attr(child, "role") == "x-bg"
                    begin = _ttml_time(_ttml_attr(child, "begin"))
                    end = _ttml_time(_ttml_attr(child, "end"))
                    inner = "".join(child.itertext())
                    has_timed_children = any(_ttml_attr(c, "begin") for c in child.iter() if c is not child)
                    if begin is not None and inner.strip() and not has_timed_children:
                        words.append({"startMs": begin, "endMs": end if end is not None else begin,
                                      "text": inner.strip(), "background": bg})
                        pieces.append((" (" + inner.strip() + ") ") if bg and not background else inner)
                    else:
                        wrap = bg and not background
                        if wrap:
                            pieces.append(" (")
                        walk(child, bg)
                        if wrap:
                            pieces.append(") ")
                if child.tail:
                    pieces.append(child.tail)

        walk(p, _ttml_attr(p, "role") == "x-bg")
        line_text = re.sub(r"\s+", " ", "".join(pieces)).replace("( ", "(").replace(" )", ")").strip()
        # Apple's background vocals often carry their own parentheses.
        line_text = line_text.replace("((", "(").replace("))", ")")
        if not line_text:
            continue
        plain.append(line_text)
        begin = _ttml_time(_ttml_attr(p, "begin"))
        end = _ttml_time(_ttml_attr(p, "end"))
        if begin is None and words:
            begin = words[0]["startMs"]
        if end is None and words:
            end = words[-1]["endMs"]
        if begin is None:
            continue
        line: dict[str, Any] = {"startMs": begin, "endMs": end if end and end > begin else begin + 1000,
                                "text": line_text}
        if words:
            line["words"] = words
        lines.append(line)
    if not lines:
        # itunes:timing="None": the words are there, without any times.
        body = "\n".join(plain)
        return {"kind": "plain", "text": body, "lyrics": body, "format": "ttml"} if body \
            else {"kind": "unavailable", "lyrics": ""}
    lines.sort(key=lambda ln: ln["startMs"])
    return {"kind": "synced", "lines": lines, "lyrics": "\n".join(ln["text"] for ln in lines),
            "format": "ttml"}


def parse_lyrics_text(raw: str) -> dict[str, Any]:
    """TTML when the text is XML with a <tt> root, LRC (or plain text) otherwise."""
    body = (raw or "").lstrip("\ufeff").strip()
    if body.startswith("<") and re.search(r"<(?:\w+:)?tt[\s>]", body):
        return parse_ttml(body)
    return parse_lrc(body)


def parse_lrc(raw: str) -> dict[str, Any]:
    raw = (raw or "").strip()
    if not raw:
        return {"kind": "unavailable", "lyrics": ""}
    timed: list[tuple[int, str]] = []
    for line in raw.splitlines():
        m = LRC_LINE_RE.match(line.strip())
        if not m:
            continue
        ts_block, text = m.group(1), m.group(2).strip()
        for tm in LRC_TIME_RE.finditer(ts_block):
            mins = int(tm.group(1))
            secs = int(tm.group(2))
            frac = tm.group(3) or "0"
            if len(frac) == 1:
                ms = int(frac) * 100
            elif len(frac) == 2:
                ms = int(frac) * 10
            else:
                ms = int(frac[:3])
            timed.append((mins * 60_000 + secs * 1_000 + ms, text))
    if timed:
        timed.sort(key=lambda pair: pair[0])
        lines = []
        for idx, (start_ms, text) in enumerate(timed):
            end_ms = timed[idx + 1][0] if idx + 1 < len(timed) else start_ms + 5000
            if end_ms <= start_ms:
                end_ms = start_ms + 1000
            lines.append({"startMs": start_ms, "endMs": end_ms, "text": text})
        return {"kind": "synced", "lines": lines, "lyrics": raw}
    return {"kind": "plain", "text": raw, "lyrics": raw}


def _probe_ffprobe(path: Path) -> dict[str, Any]:
    if not shutil.which("ffprobe"):
        return {}
    try:
        proc = subprocess.run(
            [
                "ffprobe",
                "-v",
                "quiet",
                "-print_format",
                "json",
                "-show_format",
                "-show_streams",
                str(path),
            ],
            capture_output=True,
            text=True,
            timeout=8,
            check=False,
        )
        if proc.returncode != 0:
            return {}
        data = json.loads(proc.stdout or "{}")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return {}
    fmt = data.get("format") or {}
    tags = {str(k).lower(): str(v) for k, v in (fmt.get("tags") or {}).items()}
    audio_stream = next(
        (s for s in (data.get("streams") or []) if s.get("codec_type") == "audio"), {}
    )
    stream_tags = {str(k).lower(): str(v) for k, v in (audio_stream.get("tags") or {}).items()}
    def _ff_tag(*keys: str) -> str:
        for k in keys:
            if tags.get(k):
                return tags[k]
        for k in keys:
            if stream_tags.get(k):
                return stream_tags[k]
        return ""
    duration_exact = 0.0
    duration = 0
    try:
        duration_exact = float(fmt.get("duration") or audio_stream.get("duration") or 0)
        duration = int(round(duration_exact))
    except (TypeError, ValueError):
        duration_exact = 0.0
        duration = 0
    bitrate = None
    try:
        bitrate = int(audio_stream.get("bit_rate") or fmt.get("bit_rate") or 0) or None
    except (TypeError, ValueError):
        bitrate = None
    sample_rate = None
    try:
        sample_rate = int(audio_stream.get("sample_rate") or 0) or None
    except (TypeError, ValueError):
        sample_rate = None
    bits = None
    try:
        bits = int(audio_stream.get("bits_per_raw_sample") or audio_stream.get("bits_per_sample") or 0) or None
    except (TypeError, ValueError):
        bits = None
    return {
        "title": _ff_tag("title"),
        "artist": _ff_tag("artist", "album_artist"),
        "albumArtist": _ff_tag("album_artist", "albumartist"),
        "album": _ff_tag("album"),
        "releaseId": _ff_tag("musicbrainz_albumid", "musicbrainz album id"),
        "discNumber": _parse_index_number(_ff_tag("disc", "discnumber", "tpos")),
        "trackNumber": _parse_index_number(_ff_tag("track", "tracknumber", "trck")),
        "genre": _ff_tag("genre"),
        "year": _parse_year(_ff_tag("date", "year", "originaldate", "tdrc", "tyer")),
        "durationSeconds": duration,
        "durationExact": max(0.0, duration_exact),
        "format": _format_badge(path.suffix, bits, sample_rate, bitrate, str(audio_stream.get("codec_name", ""))),
    }


def _extract_local_metadata(path: Path, cache_dir: Path, extract_embedded_cover: bool) -> dict[str, Any]:
    stem = path.stem
    parent = path.parent
    title = stem
    artist = ""
    album_artist = ""
    album = ""
    release_id = ""
    disc_number = 0
    track_number = 0
    genre = ""
    year = 0
    duration = 0
    duration_exact = 0.0
    fmt_badge = _format_badge(path.suffix)
    embedded_cover = ""
    embedded_cue = ""
    has_title = False
    has_artist = False
    has_album = False

    parsed = False
    if mutagen is not None:
        try:
            audio = mutagen.File(str(path), easy=False)
            if audio is not None:
                parsed = True
                info = getattr(audio, "info", None)
                if info is not None:
                    length = float(getattr(info, "length", 0) or 0)
                    duration_exact = max(0.0, length)
                    duration = int(round(duration_exact))
                    bits = getattr(info, "bits_per_sample", None)
                    sr = getattr(info, "sample_rate", None)
                    br = getattr(info, "bitrate", None)
                    fmt_badge = _format_badge(path.suffix, bits, sr, br)
                tags = getattr(audio, "tags", None)
                if tags:
                    embedded_cue = _first_tag(
                        tags,
                        ("cuesheet", "CUESHEET", "TXXX:CUESHEET", "TXXX:cuesheet"),
                    )
                # Easy view for consistent tag names
                easy_tags = None
                try:
                    easy = mutagen.File(str(path), easy=True)
                    easy_tags = getattr(easy, "tags", None) if easy else None
                except Exception:  # noqa: BLE001
                    easy_tags = None
                src = easy_tags or tags
                t = _first_tag(src, ("title", "TIT2", "\xa9nam"))
                a = _first_tag(src, ("artist", "albumartist", "TPE1", "TPE2", "\xa9ART", "aART"))
                aa = _first_tag(src, ("albumartist", "TPE2", "aART"))
                if not aa and easy_tags and tags:
                    aa = _first_tag(tags, ("TPE2", "aART", "ALBUMARTIST", "albumartist", "album_artist"))
                al = _first_tag(src, ("album", "TALB", "\xa9alb"))
                rid = _first_tag(
                    tags,
                    (
                        "TXXX:MusicBrainz Album Id",
                        "TXXX:MUSICBRAINZ_ALBUMID",
                        "MUSICBRAINZ_ALBUMID",
                        "musicbrainz_albumid",
                        "----:com.apple.iTunes:MusicBrainz Album Id",
                    ),
                )
                if not rid and easy_tags:
                    rid = _first_tag(easy_tags, ("musicbrainz_albumid",))
                disc_raw = _first_tag(src, ("discnumber", "TPOS", "disk"))
                if not disc_raw and easy_tags and tags:
                    disc_raw = _first_tag(tags, ("TPOS", "disk", "DISCNUMBER", "discnumber", "disc"))
                track_raw = _first_tag(src, ("tracknumber", "TRCK", "trkn"))
                if not track_raw and easy_tags and tags:
                    track_raw = _first_tag(tags, ("TRCK", "trkn", "TRACKNUMBER", "tracknumber", "track"))
                g = _first_tag(src, ("genre", "TCON", "\xa9gen"))
                y = _first_tag(src, ("date", "year", "originaldate", "TDRC", "TYER", "TDOR", "TORY", "\xa9day"))
                if not y and easy_tags and tags:
                    y = _first_tag(tags, ("TDRC", "TYER", "TDOR", "TORY", "\xa9day", "DATE", "YEAR", "ORIGINALDATE", "date", "year"))
                if t:
                    title = t
                    has_title = True
                if a:
                    artist = a
                    has_artist = True
                if aa:
                    album_artist = aa
                if al:
                    album = al
                    has_album = True
                if rid:
                    release_id = rid
                if disc_raw:
                    disc_number = _parse_index_number(disc_raw)
                if track_raw:
                    track_number = _parse_index_number(track_raw)
                if g:
                    genre = g
                if y:
                    year = _parse_year(y)
                if extract_embedded_cover:
                    embedded_cover = _extract_embedded_cover(audio, cache_dir)
        except Exception:  # noqa: BLE001
            parsed = False

    if not parsed or (duration == 0 and shutil.which("ffprobe")):
        fp = _probe_ffprobe(path)
        if fp:
            if not artist and fp.get("artist"):
                artist = fp["artist"]
                has_artist = True
            if not album_artist and fp.get("albumArtist"):
                album_artist = fp["albumArtist"]
            if not album and fp.get("album"):
                album = fp["album"]
                has_album = True
            if not release_id and fp.get("releaseId"):
                release_id = fp["releaseId"]
            if disc_number == 0 and fp.get("discNumber"):
                disc_number = _parse_index_number(fp["discNumber"])
            if track_number == 0 and fp.get("trackNumber"):
                track_number = _parse_index_number(fp["trackNumber"])
            if not genre and fp.get("genre"):
                genre = fp["genre"]
            if not year and fp.get("year"):
                year = _parse_year(fp["year"])
            if title == stem and fp.get("title"):
                title = fp["title"]
                has_title = True
            if duration == 0 and fp.get("durationSeconds"):
                duration = fp["durationSeconds"]
            if duration_exact <= 0.0 and fp.get("durationExact"):
                duration_exact = float(fp["durationExact"])
            if fp.get("format"):
                fmt_badge = fp["format"]

    if not artist:
        artist = parent.name or "Desconhecido"
    album_id = _local_album_id(album, album_artist, release_id, str(parent))
    return {
        "title": title,
        "artist": artist,
        "albumArtist": album_artist,
        "album": album,
        "albumId": album_id,
        "discNumber": disc_number,
        "trackNumber": track_number,
        "genre": genre,
        "year": year,
        "durationSeconds": max(0, duration),
        "durationExact": max(0.0, duration_exact if duration_exact > 0.0 else float(duration)),
        "format": fmt_badge,
        "embeddedCover": embedded_cover,
        "embeddedCue": embedded_cue,
        "folder": str(parent),
        "filename": path.name,
        "untagged": not (has_title or has_artist or has_album),
    }


def _unquote_cue(raw: str) -> str:
    text = (raw or "").strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1].replace('\\"', '"')
    return text.strip()


def _read_cue_text(path: Path) -> str:
    try:
        data = path.read_bytes()
    except OSError:
        return ""
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            continue
    return data.decode("utf-8", errors="replace")


def parse_cue_text(raw: str) -> dict[str, Any]:
    """Parse a CUE sheet into album metadata and ordered AUDIO tracks with start/end seconds."""
    album_meta: dict[str, Any] = {
        "title": "",
        "performer": "",
        "genre": "",
        "year": 0,
        "discNumber": 0,
        "releaseId": "",
    }
    raw_tracks: list[dict[str, Any]] = []
    current_file = ""
    current_track: dict[str, Any] | None = None

    for raw_line in (raw or "").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        m_file = _CUE_FILE_RE.match(line)
        if m_file:
            current_file = (m_file.group(1) or m_file.group(2) or "").strip()
            current_track = None
            continue
        m_track = _CUE_TRACK_RE.match(line)
        if m_track:
            current_track = {
                "file": current_file,
                "number": int(m_track.group(1)),
                "mode": m_track.group(2).upper(),
                "title": "",
                "performer": "",
                "genre": "",
                "year": 0,
                "indices": {},
            }
            raw_tracks.append(current_track)
            continue
        m_index = _CUE_INDEX_RE.match(line)
        if m_index and current_track is not None:
            idx_num = int(m_index.group(1))
            mins = int(m_index.group(2))
            secs = int(m_index.group(3))
            frames = int(m_index.group(4))
            current_track["indices"][idx_num] = mins * 60.0 + secs + (frames / 75.0)
            continue
        m_rem = _CUE_REM_RE.match(line)
        if m_rem:
            key = m_rem.group(1).upper()
            val = _unquote_cue(m_rem.group(2))
            if not val:
                continue
            if key == "GENRE":
                if current_track is None:
                    album_meta["genre"] = val
                else:
                    current_track["genre"] = val
            elif key in ("DATE", "YEAR"):
                y = _parse_year(val)
                if y:
                    if current_track is None:
                        album_meta["year"] = y
                    else:
                        current_track["year"] = y
            elif key in ("DISCNUMBER", "DISC") and current_track is None:
                d = _parse_index_number(val)
                if d:
                    album_meta["discNumber"] = d
            elif key == "MUSICBRAINZ_ALBUMID" and current_track is None:
                album_meta["releaseId"] = val
            continue
        upper = line.upper()
        if upper.startswith("TITLE ") or upper.startswith("TITLE\t"):
            val = _unquote_cue(line[5:])
            if current_track is None:
                album_meta["title"] = val
            else:
                current_track["title"] = val
        elif upper.startswith("PERFORMER ") or upper.startswith("PERFORMER\t"):
            val = _unquote_cue(line[9:])
            if current_track is None:
                album_meta["performer"] = val
            else:
                current_track["performer"] = val

    audio_tracks: list[dict[str, Any]] = []
    for tr in raw_tracks:
        if tr["mode"] != "AUDIO":
            continue
        indices = tr["indices"]
        if 1 in indices:
            start = indices[1]
        elif 0 in indices:
            start = indices[0]
        else:
            continue
        audio_tracks.append(
            {
                "file": tr["file"],
                "number": tr["number"],
                "title": tr["title"],
                "performer": tr["performer"],
                "genre": tr["genre"],
                "year": tr["year"],
                "start": start,
                "end": None,
            }
        )

    for i, tr in enumerate(audio_tracks):
        if i + 1 < len(audio_tracks) and audio_tracks[i + 1]["file"] == tr["file"]:
            nxt_start = audio_tracks[i + 1]["start"]
            if nxt_start > tr["start"]:
                tr["end"] = nxt_start

    return {"album": album_meta, "tracks": audio_tracks}


def _resolve_cue_audio_file(
    cue_path: Path,
    raw_filename: str,
    dir_audio: dict[str, Path],
    single_file_cue: bool,
) -> Path | None:
    """Resolve a CUE FILE directive safely within cue_path.parent."""
    if not dir_audio:
        return None
    base_name = (raw_filename or "").replace("\\", "/").rsplit("/", 1)[-1].strip()
    if base_name:
        exact = cue_path.parent / base_name
        if exact.is_file() and exact.suffix.lower() in AUDIO_EXTENSIONS:
            return exact
        ci = dir_audio.get(base_name.lower())
        if ci is not None and ci.is_file():
            return ci
        target_stem = Path(base_name).stem.lower()
        for fname_lower, candidate in dir_audio.items():
            if candidate.stem.lower() == target_stem and candidate.is_file():
                return candidate
    if single_file_cue:
        cue_stem = cue_path.stem.lower()
        for candidate in dir_audio.values():
            if candidate.stem.lower() == cue_stem and candidate.is_file():
                return candidate
        if len(dir_audio) == 1:
            only = next(iter(dir_audio.values()))
            if only.is_file():
                return only
    return None


def _measure_gain(path: str, start: float | None = None, end: float | None = None) -> float | None:
    """EBU R128 pass with ffmpeg. Tagged files answer 0: mpv reads their ReplayGain itself."""
    if mutagen is not None and start is None and end is None:
        try:
            tags = getattr(mutagen.File(path), "tags", None)
            names = " ".join(str(k).lower() for k in (tags.keys() if tags else ()))
            if "replaygain_track_gain" in names or "r128_track_gain" in names:
                return 0.0
        except Exception:  # noqa: BLE001
            pass
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return None
    cmd = ["nice", "-n", "19", ffmpeg, "-hide_banner", "-nostdin", "-threads", "1"]
    if start is not None and start > 0:
        cmd.extend(["-ss", f"{start:.3f}"])
    if end is not None and end > (start or 0.0):
        cmd.extend(["-to", f"{end:.3f}"])
    cmd.extend(["-i", path, "-map", "0:a:0", "-af", "ebur128=peak=sample:framelog=quiet", "-f", "null", "-"])
    try:
        run = subprocess.run(
            cmd,
            capture_output=True, text=True, errors="replace", timeout=180, check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    summary = run.stderr[run.stderr.rfind("Summary:"):]
    loud = re.search(r"\bI:\s*(-?[\d.]+) LUFS", summary)
    peak = re.search(r"\bPeak:\s*(-?[\d.]+) dBFS", summary)
    if run.returncode != 0 or not loud or float(loud[1]) <= -69:
        return None
    gain = -14.0 - float(loud[1])
    if gain > 0:
        gain = min(gain, max(0.0, -float(peak[1])) if peak else 0.0)
    return round(max(-20.0, min(12.0, gain)), 2)


def _parse_m3u(playlist_path: Path, path_to_id: dict[str, str]) -> list[str]:
    ids: list[str] = []
    seen: set[str] = set()
    try:
        content = playlist_path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ids
    base = playlist_path.parent
    for line in content.splitlines():
        entry = line.strip()
        if not entry or entry.startswith("#"):
            continue
        if entry.startswith("file://"):
            entry = urllib.parse.unquote(urllib.parse.urlparse(entry).path)
        candidate = Path(entry)
        if not candidate.is_absolute():
            candidate = base / candidate
        try:
            real = os.path.realpath(str(candidate))
        except OSError:
            continue
        vid = path_to_id.get(real)
        if vid and vid not in seen:
            seen.add(vid)
            ids.append(vid)
    return ids


class SecretStore:
    """Server tokens (never the password), in one 0600 file per server.

    The keyring alone lost them on reboot: a locked, slow or session-only keyring answers
    "nothing here", which read as a refused sign-in. A sign-in made meanwhile went to the file
    while the keyring kept, and later returned, the old token. So the file is what counts and
    a token only the keyring has is copied to it on the first read.
    II_MUSIC_NO_KEYRING_FALLBACK=1 keeps tokens in the keyring only.
    """

    def __init__(self, state_dir: Path):
        self._dir = state_dir / "secrets"

    def _use_keyring(self) -> bool:
        if os.environ.get("II_MUSIC_SOURCES_CRED_BACKEND") == "file":
            return False
        if not os.environ.get("DBUS_SESSION_BUS_ADDRESS", "").strip():
            return False
        return bool(shutil.which("secret-tool"))

    @staticmethod
    def _keyring_only() -> bool:
        return os.environ.get("II_MUSIC_NO_KEYRING_FALLBACK") == "1"

    def _file(self, server_id: str) -> Path:
        if not SAFE_SERVER_ID_RE.match(server_id):
            raise SourceError("invalid_server")
        return self._dir / f"{server_id}.json"

    @staticmethod
    def _secret_tool(action: str, server_id: str, *options: str, payload: str | None = None) -> str | None:
        """The command's output, or None when it failed."""
        try:
            proc = subprocess.run(
                ["secret-tool", action, *options,
                 "application", "ii-music", "type", "jellyfin", "server", server_id],
                input=payload, text=True, capture_output=True, timeout=3, check=False,
            )
        except (OSError, subprocess.TimeoutExpired):
            return None
        return proc.stdout if proc.returncode == 0 else None

    @staticmethod
    def _parse(data: Any) -> tuple[str, str] | None:
        if not isinstance(data, dict):
            return None
        tok = str(data.get("token") or "")
        uid = str(data.get("userId") or "")
        return (tok, uid) if tok and uid else None

    def save(self, server_id: str, token: str, user_id: str) -> None:
        path = self._file(server_id)
        data = {"token": token, "userId": user_id}
        if not self._keyring_only():
            _write_json_atomic(path, data, private=True)
            return
        if not self._use_keyring() or self._secret_tool(
            "store", server_id, f"--label=ii Music - server ({server_id})", payload=json.dumps(data)
        ) is None:
            raise SourceError("keyring_unavailable")

    def read(self, server_id: str) -> tuple[str, str] | None:
        if not SAFE_SERVER_ID_RE.match(server_id):
            return None
        if not self._keyring_only():
            creds = self._parse(_read_json(self._file(server_id), None))
            if creds:
                return creds
        if not self._use_keyring():
            return None
        try:
            creds = self._parse(json.loads(self._secret_tool("lookup", server_id) or "null"))
        except ValueError:
            return None
        if creds and not self._keyring_only():
            try:
                self.save(server_id, *creds)
            except OSError:
                pass
        return creds

    def delete(self, server_id: str) -> None:
        if not SAFE_SERVER_ID_RE.match(server_id):
            return
        if self._use_keyring():
            self._secret_tool("clear", server_id)
        try:
            self._file(server_id).unlink(missing_ok=True)
        except OSError:
            pass


class JellyfinClient:
    def __init__(self, device_id: str):
        self._device_id = device_id

    def _auth_header(self, token: str | None = None) -> str:
        base = (
            f'MediaBrowser Client="ii Music", Device="Linux", '
            f'DeviceId="{self._device_id}", Version="1.0.0"'
        )
        if token:
            base += f', Token="{token}"'
        return base

    def request(
        self,
        base_url: str,
        path: str,
        method: str = "GET",
        body: Any = None,
        token: str | None = None,
        timeout: float = 10.0,
    ) -> Any:
        safe_base = _normalize_url(base_url)
        url = safe_base + path
        headers = {
            "Accept": "application/json",
            "Authorization": self._auth_header(token),
            "User-Agent": "ii-Music/1.0",
        }
        if token:
            headers["X-Emby-Token"] = token
        raw_body = None
        if body is not None:
            headers["Content-Type"] = "application/json"
            raw_body = json.dumps(body).encode("utf-8")
        req = urllib.request.Request(url, data=raw_body, headers=headers, method=method)
        try:
            with _NO_REDIRECT_OPENER.open(req, timeout=timeout) as resp:
                data = resp.read()
                if not data:
                    return {}
                return json.loads(data.decode("utf-8"))
        except urllib.error.HTTPError as exc:
            code = exc.code
            exc.close()
            if code in (401, 403):
                raise SourceError("auth_failed") from None
            if code == 404:
                raise SourceError("not_found") from None
            raise SourceError("server_error") from None
        except TimeoutError:
            raise SourceError("server_offline", reason="timeout") from None
        except urllib.error.URLError as exc:
            err_reason = exc.reason
            if isinstance(err_reason, TimeoutError) or (
                isinstance(err_reason, str) and "timed out" in err_reason.lower()
            ):
                raise SourceError("server_offline", reason="timeout") from None
            raise SourceError("server_offline", reason="network_error") from None
        except OSError:
            raise SourceError("server_offline", reason="network_error") from None
        except ValueError:
            raise SourceError("server_error") from None

    def _paged_items(
        self,
        base_url: str,
        path: str,
        base_params: dict[str, str],
        token: str,
        page_size: int = JELLYFIN_PAGE_SIZE,
        timeout: float = 15.0,
        max_pages: int = JELLYFIN_MAX_PAGES,
    ) -> list[dict[str, Any]]:
        collected: list[dict[str, Any]] = []
        seen_keys: set[str] = set()
        start_index = 0
        limit = max(1, page_size)
        for _ in range(max_pages):
            params = dict(base_params)
            params["StartIndex"] = str(start_index)
            params["Limit"] = str(limit)
            q = urllib.parse.urlencode(params)
            resp = self.request(base_url, f"{path}?{q}", token=token, timeout=timeout)
            if not isinstance(resp, dict):
                break
            page = resp.get("Items")
            if not isinstance(page, list) or not page:
                break
            page_keys = [
                str(it.get("PlaylistItemId") or it.get("Id") or "")
                for it in page
                if isinstance(it, dict)
            ]
            non_empty_keys = [k for k in page_keys if k]
            # Guard against servers that ignore StartIndex and repeat the same page
            if non_empty_keys and not any(k not in seen_keys for k in non_empty_keys):
                break
            seen_keys.update(non_empty_keys)
            collected.extend(page)
            total_raw = resp.get("TotalRecordCount")
            total: int | None = None
            if isinstance(total_raw, int) and not isinstance(total_raw, bool) and total_raw >= 0:
                total = total_raw
            start_index += len(page)
            if total is not None:
                if start_index >= total:
                    break
            elif len(page) < limit:
                break
        return collected

    def probe(self, raw_url: str) -> dict[str, Any]:
        url = _normalize_url(raw_url)
        data = self.request(url, "/System/Info/Public", timeout=8.0)
        return {
            "name": str(data.get("ServerName") or urllib.parse.urlparse(url).hostname or "Jellyfin"),
            "version": str(data.get("Version") or ""),
        }

    def quick_initiate(self, raw_url: str) -> dict[str, str]:
        url = _normalize_url(raw_url)
        data = self.request(url, "/QuickConnect/Initiate", method="POST", body={}, timeout=8.0)
        code = str(data.get("Code") or "")
        secret = str(data.get("Secret") or "")
        if not code or not secret:
            raise SourceError("quick_unavailable")
        return {"code": code, "secret": secret}

    def login_password(self, raw_url: str, username: str, password: str) -> dict[str, Any]:
        url = _normalize_url(raw_url)
        data = self.request(
            url,
            "/Users/AuthenticateByName",
            method="POST",
            body={"Username": username, "Pw": password},
            timeout=10.0,
        )
        return self._finish_auth(url, data)

    def login_quick(self, raw_url: str, secret: str) -> dict[str, Any]:
        url = _normalize_url(raw_url)
        data = self.request(
            url,
            "/Users/AuthenticateWithQuickConnect",
            method="POST",
            body={"Secret": secret},
            timeout=10.0,
        )
        return self._finish_auth(url, data)

    def _finish_auth(self, url: str, data: dict[str, Any]) -> dict[str, Any]:
        token = str(data.get("AccessToken") or "")
        user = data.get("User") or {}
        user_id = str(user.get("Id") or "")
        username = str(user.get("Name") or "")
        if not token or not user_id:
            raise SourceError("auth_failed")
        probe = self.probe(url)
        libs = self.libraries(url, user_id, token)
        return {
            "url": url,
            "name": probe["name"],
            "version": probe["version"],
            "username": username,
            "userId": user_id,
            "token": token,
            "libraries": libs,
        }

    def libraries(self, base_url: str, user_id: str, token: str) -> list[dict[str, Any]]:
        data = self.request(base_url, f"/Users/{urllib.parse.quote(user_id)}/Views", token=token)
        items = data.get("Items") or []
        music_libs = [
            {"id": str(i.get("Id")), "name": str(i.get("Name") or "Música")}
            for i in items
            if str(i.get("CollectionType") or "").lower() == "music" and i.get("Id")
        ]
        if music_libs:
            return music_libs
        return [
            {"id": str(i.get("Id")), "name": str(i.get("Name") or "Biblioteca")}
            for i in items
            if i.get("Id")
        ]

    def _map_track(self, server_id: str, base_url: str, item: dict[str, Any]) -> dict[str, Any]:
        raw_id = str(item.get("Id") or "")
        artists = item.get("Artists") or []
        artist = (
            ", ".join(str(a) for a in artists if a)
            or str(item.get("AlbumArtist") or "")
            or "Desconhecido"
        )
        duration_ticks = item.get("RunTimeTicks") or 0
        try:
            duration = int(round(float(duration_ticks) / 10_000_000.0))
        except (TypeError, ValueError):
            duration = 0
        thumb = ""
        image_tags = item.get("ImageTags") or {}
        if image_tags.get("Primary"):
            thumb = f"{base_url.rstrip('/')}/Items/{raw_id}/Images/Primary?maxWidth=512"
        elif item.get("AlbumId") and item.get("AlbumPrimaryImageTag"):
            thumb = f"{base_url.rstrip('/')}/Items/{item['AlbumId']}/Images/Primary?maxWidth=512"
        fmt_badge = ""
        filename = ""
        folder = ""
        media_path = str(item.get("Path") or "")
        if media_path:
            folder = os.path.dirname(media_path)
            filename = os.path.basename(media_path)
        sources = item.get("MediaSources") or []
        if sources:
            src0 = sources[0]
            if not filename and src0.get("Path"):
                folder = os.path.dirname(str(src0["Path"]))
                filename = os.path.basename(str(src0["Path"]))
            streams = src0.get("MediaStreams") or []
            audio_s = next((s for s in streams if s.get("Type") == "Audio"), {})
            codec = str(audio_s.get("Codec") or src0.get("Container") or "")
            bits = audio_s.get("BitDepth")
            sr = audio_s.get("SampleRate")
            br = audio_s.get("BitRate") or src0.get("Bitrate")
            fmt_badge = _format_badge(codec, bits, sr, br, codec)
        genres = item.get("Genres") or []
        user_data = item.get("UserData") or {}
        raw_album_id = str(item.get("AlbumId") or "").strip()
        album_id = f"{server_id}:album:{raw_album_id}" if raw_album_id else ""
        album_artist = str(item.get("AlbumArtist") or "").strip()
        return {
            "videoId": f"{server_id}:{raw_id}",
            "title": str(item.get("Name") or filename or "Sem título"),
            "artist": artist,
            "albumArtist": album_artist,
            "album": str(item.get("Album") or ""),
            "albumId": album_id,
            "discNumber": _parse_index_number(item.get("ParentIndexNumber")),
            "trackNumber": _parse_index_number(item.get("IndexNumber")),
            "durationSeconds": max(0, duration),
            "thumbnail": thumb,
            "folder": folder,
            "filename": filename,
            "format": fmt_badge,
            "genre": str(genres[0]) if genres else "",
            "added": _parse_iso_ts(item.get("DateCreated")),
            "playCount": int(user_data.get("PlayCount") or 0),
            "liked": bool(user_data.get("IsFavorite")),
        }

    def playlist_dto(
        self,
        server_id: str,
        base_url: str,
        user_id: str,
        token: str,
        playlist_id: str,
        pl_meta: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        raw_pl = playlist_id.removeprefix(f"{server_id}:pl:").removeprefix(f"{server_id}:")
        if not raw_pl:
            raise SourceError("invalid_request")
        pl_entries = self._paged_items(
            base_url,
            f"/Playlists/{urllib.parse.quote(raw_pl)}/Items",
            {"UserId": user_id},
            token=token,
            page_size=500,
            timeout=10.0,
        )
        title = str((pl_meta or {}).get("Name") or (pl_meta or {}).get("title") or "Playlist")
        return _build_playlist_dto(server_id, raw_pl, title, pl_entries, pl_meta)

    def catalog(
        self,
        server_id: str,
        base_url: str,
        user_id: str,
        token: str,
        enabled_libs: list[str] | None = None,
        previous_playlists: list[dict[str, Any]] | None = None,
        previous_playlist_meta: dict[str, dict[str, Any]] | None = None,
        previous_history: list[str] | None = None,
        force: bool = False,
        playlist_ttl: float = JELLYFIN_PLAYLIST_TTL_SECONDS,
        playlist_meta_out: dict[str, dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        uid = urllib.parse.quote(user_id)
        now_ts = int(time.time())
        items_by_id: dict[str, dict[str, Any]] = {}
        if enabled_libs is not None:
            parent_ids = [str(lib) for lib in enabled_libs if lib]
            for pid in parent_ids:
                page_items = self._paged_items(
                    base_url,
                    f"/Users/{uid}/Items",
                    {
                        "IncludeItemTypes": "Audio",
                        "Recursive": "true",
                        "ParentId": pid,
                        "Fields": JELLYFIN_TRACK_FIELDS,
                        "EnableUserData": "true",
                    },
                    token=token,
                    timeout=15.0,
                )
                for raw in page_items:
                    rid = str(raw.get("Id") or "")
                    if rid:
                        items_by_id[rid] = raw
        else:
            page_items = self._paged_items(
                base_url,
                f"/Users/{uid}/Items",
                {
                    "IncludeItemTypes": "Audio",
                    "Recursive": "true",
                    "Fields": JELLYFIN_TRACK_FIELDS,
                    "EnableUserData": "true",
                },
                token=token,
                timeout=15.0,
            )
            for raw in page_items:
                rid = str(raw.get("Id") or "")
                if rid:
                    items_by_id[rid] = raw

        tracks = [self._map_track(server_id, base_url, raw) for raw in items_by_id.values()]

        # Playlists (revision/TTL reuse + fault-tolerant per playlist)
        prev_by_id = {
            str(p.get("id")): p
            for p in (previous_playlists or [])
            if isinstance(p, dict) and p.get("id")
        }
        prev_meta_by_id = (
            previous_playlist_meta if isinstance(previous_playlist_meta, dict) else {}
        )
        next_meta_by_id: dict[str, dict[str, Any]] = {}
        playlists: list[dict[str, Any]] = []
        partial = False
        try:
            pl_base_params = {
                "IncludeItemTypes": "Playlist",
                "Recursive": "true",
                "Fields": JELLYFIN_PLAYLIST_FIELDS,
            }
            try:
                pl_items = self._paged_items(
                    base_url,
                    f"/Users/{uid}/Items",
                    pl_base_params,
                    token=token,
                    page_size=200,
                    timeout=10.0,
                )
            except SourceError as exc:
                if exc.code != "server_error":
                    raise
                pl_items = self._paged_items(
                    base_url,
                    f"/Users/{uid}/Items",
                    {
                        "IncludeItemTypes": "Playlist",
                        "Recursive": "true",
                    },
                    token=token,
                    page_size=200,
                    timeout=10.0,
                )
            for pl in pl_items:
                pl_id = str(pl.get("Id") or "")
                if not pl_id:
                    continue
                full_id = f"{server_id}:pl:{pl_id}"
                rev = _playlist_revision(pl)
                cached_pl = prev_by_id.get(full_id)
                cached_meta = (
                    prev_meta_by_id.get(full_id)
                    if isinstance(prev_meta_by_id.get(full_id), dict)
                    else {}
                )
                cached_rev = str(cached_meta.get("revision") or "")
                cached_fetched_at = cached_meta.get("fetchedAt")
                has_valid_cached = (
                    cached_pl is not None
                    and not cached_pl.get("stale")
                    and isinstance(cached_pl.get("videoIds"), list)
                    and isinstance(cached_pl.get("entryIds"), list)
                )
                within_ttl = (
                    isinstance(cached_fetched_at, (int, float))
                    and not isinstance(cached_fetched_at, bool)
                    and 0 <= (now_ts - float(cached_fetched_at)) < playlist_ttl
                )
                # Never cache permanently: TTL always bounds reuse (even with Etag/weak metadata).
                can_reuse = (
                    not force
                    and has_valid_cached
                    and within_ttl
                    and (
                        (bool(rev) and bool(cached_rev) and rev == cached_rev)
                        or not rev
                    )
                )
                if can_reuse and cached_pl is not None:
                    playlists.append(_refresh_playlist_dto_meta(cached_pl, pl))
                    next_meta_by_id[full_id] = {
                        "revision": rev or cached_rev,
                        "fetchedAt": cached_fetched_at,
                    }
                    continue
                try:
                    dto = self.playlist_dto(server_id, base_url, user_id, token, pl_id, pl_meta=pl)
                    playlists.append(dto)
                    next_meta_by_id[full_id] = {
                        "revision": rev,
                        "fetchedAt": now_ts,
                    }
                except SourceError:
                    partial = True
                    if cached_pl is not None:
                        fallback = dict(cached_pl)
                        fallback["stale"] = True
                        playlists.append(fallback)
        except SourceError:
            partial = True
            for cached_id, cached_pl in prev_by_id.items():
                fallback = dict(cached_pl)
                fallback["stale"] = True
                playlists.append(fallback)
                if isinstance(prev_meta_by_id.get(cached_id), dict):
                    next_meta_by_id[cached_id] = dict(prev_meta_by_id[cached_id])

        if playlist_meta_out is not None:
            playlist_meta_out.clear()
            playlist_meta_out.update(next_meta_by_id)

        # History
        history: list[str] = []
        try:
            hq = urllib.parse.urlencode(
                {
                    "IncludeItemTypes": "Audio",
                    "Recursive": "true",
                    "IsPlayed": "true",
                    "SortBy": "DatePlayed",
                    "SortOrder": "Descending",
                    "Limit": "100",
                }
            )
            h_resp = self.request(base_url, f"/Users/{uid}/Items?{hq}", token=token, timeout=10.0)
            history = [
                f"{server_id}:{it['Id']}"
                for it in (h_resp.get("Items") or [])
                if it.get("Id")
            ]
        except SourceError:
            partial = True
            if isinstance(previous_history, list):
                history = [str(v) for v in previous_history]

        result: dict[str, Any] = {"tracks": tracks, "playlists": playlists, "history": history}
        if partial:
            result["partial"] = True
        return result

    def set_favorite(
        self, base_url: str, user_id: str, token: str, item_id: str, enabled: bool
    ) -> None:
        method = "POST" if enabled else "DELETE"
        self.request(
            base_url,
            f"/Users/{urllib.parse.quote(user_id)}/FavoriteItems/{urllib.parse.quote(item_id)}",
            method=method,
            token=token,
        )

    def lyrics(self, base_url: str, token: str, item_id: str) -> dict[str, Any]:
        try:
            data = self.request(
                base_url, f"/Audio/{urllib.parse.quote(item_id)}/Lyrics", token=token, timeout=8.0
            )
        except SourceError:
            return {"kind": "unavailable", "lyrics": ""}
        raw_lines = data.get("Lyrics") or []
        if not raw_lines:
            return {"kind": "unavailable", "lyrics": ""}
        has_time = any(isinstance(line.get("Start"), (int, float)) for line in raw_lines)
        if has_time:
            lines = []
            lrc_parts = []
            for idx, line in enumerate(raw_lines):
                text = str(line.get("Text") or "")
                start_ticks = line.get("Start") or 0
                start_ms = int(round(float(start_ticks) / 10_000.0))
                next_ticks = (
                    raw_lines[idx + 1].get("Start")
                    if idx + 1 < len(raw_lines)
                    else None
                )
                end_ms = (
                    int(round(float(next_ticks) / 10_000.0))
                    if isinstance(next_ticks, (int, float))
                    else start_ms + 5000
                )
                if end_ms <= start_ms:
                    end_ms = start_ms + 1000
                lines.append({"startMs": start_ms, "endMs": end_ms, "text": text})
                mm = start_ms // 60_000
                ss = (start_ms % 60_000) // 1000
                cs = (start_ms % 1000) // 10
                lrc_parts.append(f"[{mm:02d}:{ss:02d}.{cs:02d}]{text}")
            return {"kind": "synced", "lines": lines, "lyrics": "\n".join(lrc_parts)}
        plain = "\n".join(str(line.get("Text") or "") for line in raw_lines).strip()
        # Jellyfin does not know TTML: it hands the XML over as untimed lines.
        return parse_lyrics_text(plain)

    def related(
        self,
        server_id: str,
        base_url: str,
        user_id: str,
        token: str,
        item_id: str,
        instant_mix: bool = False,
    ) -> list[dict[str, Any]]:
        q = urllib.parse.urlencode(
            {
                "UserId": user_id,
                "Limit": "20",
                "Fields": JELLYFIN_TRACK_FIELDS,
                "EnableUserData": "true",
            }
        )
        quoted_id = urllib.parse.quote(item_id)
        if instant_mix:
            try:
                data = self.request(
                    base_url,
                    f"/Songs/{quoted_id}/InstantMix?{q}",
                    token=token,
                    timeout=8.0,
                )
                items = data.get("Items") or []
                if items:
                    return [self._map_track(server_id, base_url, raw) for raw in items]
            except SourceError:
                pass
        try:
            data = self.request(
                base_url,
                f"/Items/{quoted_id}/Similar?{q}",
                token=token,
                timeout=8.0,
            )
            return [self._map_track(server_id, base_url, raw) for raw in (data.get("Items") or [])]
        except SourceError:
            return []

    def playlist_action(
        self,
        base_url: str,
        user_id: str,
        token: str,
        server_id: str,
        action: str,
        title: str,
        playlist_id: str,
        video_id: str,
        entry_id: str = "",
        video_ids: list[str] | None = None,
    ) -> dict[str, Any]:
        raw_pl = playlist_id.removeprefix(f"{server_id}:pl:").removeprefix(f"{server_id}:")
        raw_item = video_id.removeprefix(f"{server_id}:")
        raw_entry = (entry_id or "").strip()
        if action == "create":
            if not title.strip():
                raise SourceError("invalid_title")
            body: dict[str, Any] = {
                "Name": title.strip(),
                "UserId": user_id,
                "MediaType": "Audio",
            }
            if video_ids is not None:
                validated_vids = _validate_playlist_video_ids(server_id, video_ids)
                if validated_vids:
                    body["Ids"] = [v[len(server_id) + 1 :] for v in validated_vids]
            elif raw_item and SAFE_ITEM_ID_RE.match(raw_item):
                body["Ids"] = [raw_item]
            resp = self.request(base_url, "/Playlists", method="POST", body=body, token=token)
            created_id = str(resp.get("Id") or "") if isinstance(resp, dict) else ""
            return {"playlistId": f"{server_id}:pl:{created_id}" if created_id else ""}
        elif action == "add":
            if not raw_pl or not raw_item:
                raise SourceError("invalid_request")
            q = urllib.parse.urlencode({"Ids": raw_item, "UserId": user_id})
            self.request(
                base_url,
                f"/Playlists/{urllib.parse.quote(raw_pl)}/Items?{q}",
                method="POST",
                body={},
                token=token,
            )
            return {"playlistId": f"{server_id}:pl:{raw_pl}"}
        elif action == "remove":
            if not raw_pl:
                raise SourceError("invalid_request")
            if raw_entry:
                if not SAFE_ITEM_ID_RE.match(raw_entry):
                    raise SourceError("invalid_request")
            elif not raw_item:
                raise SourceError("invalid_request")
            items = self._paged_items(
                base_url,
                f"/Playlists/{urllib.parse.quote(raw_pl)}/Items",
                {"UserId": user_id},
                token=token,
                page_size=500,
                timeout=10.0,
            )
            if raw_entry:
                match = next(
                    (
                        it
                        for it in items
                        if isinstance(it, dict)
                        and str(it.get("PlaylistItemId") or "") == raw_entry
                        and (not raw_item or str(it.get("Id") or "") == raw_item)
                    ),
                    None,
                )
                if match is None:
                    raise SourceError("not_found")
                target_entry = raw_entry
            else:
                matches = [
                    str(it.get("PlaylistItemId") or "")
                    for it in items
                    if isinstance(it, dict) and str(it.get("Id") or "") == raw_item
                ]
                if len(matches) > 1:
                    raise SourceError("ambiguous_remove")
                if not matches:
                    return {"playlistId": f"{server_id}:pl:{raw_pl}"}
                target_entry = matches[0]
                if not target_entry or not SAFE_ITEM_ID_RE.match(target_entry):
                    raise SourceError("entry_id_required")
            dq = urllib.parse.urlencode({"EntryIds": target_entry})
            self.request(
                base_url,
                f"/Playlists/{urllib.parse.quote(raw_pl)}/Items?{dq}",
                method="DELETE",
                token=token,
            )
            return {"playlistId": f"{server_id}:pl:{raw_pl}"}
        elif action == "delete":
            if not raw_pl:
                raise SourceError("invalid_request")
            self.request(
                base_url, f"/Items/{urllib.parse.quote(raw_pl)}", method="DELETE", token=token
            )
            return {"deletedPlaylistId": f"{server_id}:pl:{raw_pl}"}
        else:
            raise SourceError("invalid_action")

    def stream_headers(self, token: str) -> dict[str, str]:
        return {"X-Emby-Token": token}

    def stream_url(self, base_url: str, item_id: str, quality: str, token: str = "") -> str:
        rid = urllib.parse.quote(item_id)
        if quality == "320":
            return (
                f"{base_url.rstrip('/')}/Audio/{rid}/universal"
                f"?maxStreamingBitrate=320000&audioCodec=mp3&container=mp3"
                f"&transcodingContainer=mp3&transcodingProtocol=http&DeviceId={self._device_id}"
            )
        if quality == "128":
            return (
                f"{base_url.rstrip('/')}/Audio/{rid}/universal"
                f"?maxStreamingBitrate=128000&audioCodec=mp3&container=mp3"
                f"&transcodingContainer=mp3&transcodingProtocol=http&DeviceId={self._device_id}"
            )
        return f"{base_url.rstrip('/')}/Audio/{rid}/stream?static=true"

    def report_playback(
        self,
        base_url: str,
        token: str,
        item_id: str,
        event: str,
        position_sec: float = 0.0,
        paused: bool = False,
        quality: str = "original",
    ) -> None:
        endpoint = {
            "start": "/Sessions/Playing",
            "progress": "/Sessions/Playing/Progress",
            "stop": "/Sessions/Playing/Stopped",
        }.get(event)
        if not endpoint:
            return
        body = {
            "ItemId": item_id,
            "PositionTicks": int(max(0.0, position_sec) * 10_000_000),
            "IsPaused": bool(paused),
            "PlayMethod": "Transcode" if quality in ("320", "128") else "DirectStream",
        }
        try:
            self.request(base_url, endpoint, method="POST", body=body, token=token, timeout=5.0)
        except SourceError:
            pass


class SourcesManager:
    def __init__(
        self,
        state_dir: Path | None = None,
        cache_dir: Path | None = None,
        watch_daemon: bool = False,
        watch_interval: float = 5.0,
        progress_interval: float = 0.25,
        on_event: Any = None,
    ):
        self.state_dir = state_dir or _state_dir()
        self.cache_dir = cache_dir or _cache_dir()
        _ensure_private_dir(self.state_dir)
        _ensure_private_dir(self.cache_dir)
        self._loudness: dict[str, Any] | None = None  # vid -> [mtime_ns, gain dB]
        self._measuring: set[str] = set()
        self._lock = threading.RLock()
        self._config_path = self.state_dir / "config.json"
        self._index_path = self.state_dir / "local_index.json"
        self._local_state_path = self.state_dir / "local_state.json"
        self.secrets = SecretStore(self.state_dir)
        self.scanning = False
        self._scan_running = False
        self._scan_rescan_requested = False
        self._scan_thread: threading.Thread | None = None
        self._last_scan_total = 0
        self._watch_interval = max(0.05, float(watch_interval))
        self._progress_interval = max(0.0, float(progress_interval))
        self._on_event = on_event
        self._config = self._load_config()
        self._index: dict[str, dict[str, Any]] = self._load_index()
        self._local_state: dict[str, Any] = self._load_local_state()
        # Files opened from a file manager that are in no library folder: playable, kept so the
        # saved queue still plays after a restart, and never listed in the library.
        self._opened_path = self.state_dir / "opened_files.json"
        raw_opened = _read_json(self._opened_path, {})
        self._opened: dict[str, dict[str, Any]] = {
            k: v
            for k, v in (raw_opened.items() if isinstance(raw_opened, dict) else ())
            if isinstance(v, dict) and v.get("path") and v.get("videoId") == k
        }
        self.jf = JellyfinClient(self._config["deviceId"])
        self.subsonic = SubsonicClient(
            SourceError, _NO_REDIRECT_OPENER, _normalize_url, _format_badge,
            lambda data, mime: _save_cover_bytes(data, mime, self.cache_dir), self.cache_dir,
            lambda: self._emit_event(event="sourcesUpdated"),
        )
        self._watch_stop = threading.Event()
        self._last_snapshot: dict[str, str] = {}
        self._watch_thread: threading.Thread | None = None
        if watch_daemon:
            self._watch_thread = threading.Thread(target=self._watch_loop, daemon=True)
            self._watch_thread.start()

    def close(self) -> None:
        self.subsonic.close()
        self._watch_stop.set()
        current = threading.current_thread()
        if self._watch_thread is not None and self._watch_thread is not current:
            self._watch_thread.join(timeout=1.0)
        scan_thread = self._scan_thread
        if scan_thread is not None and scan_thread is not current:
            scan_thread.join(timeout=1.0)

    def has_folders(self) -> bool:
        with self._lock:
            return bool(self._config["folders"])

    def _emit_event(self, **payload: Any) -> None:
        if self._on_event is not None:
            self._on_event(**payload)

    def _load_config(self) -> dict[str, Any]:
        raw = _read_json(self._config_path, {})
        if not isinstance(raw, dict):
            raw = {}
        settings = dict(DEFAULT_SETTINGS)
        if isinstance(raw.get("settings"), dict):
            for k, v in raw["settings"].items():
                if k in DEFAULT_SETTINGS:
                    settings[k] = v
        if settings.get("quality") not in VALID_QUALITIES:
            settings["quality"] = "original"
        device_id = str(raw.get("deviceId") or uuid.uuid4().hex)
        folders = raw.get("folders") if isinstance(raw.get("folders"), list) else []
        servers = raw.get("servers") if isinstance(raw.get("servers"), list) else []
        cfg = {
            "deviceId": device_id,
            "folders": [str(f) for f in folders if isinstance(f, str) and f.strip()],
            "servers": [s for s in servers if isinstance(s, dict) and s.get("id")],
            "settings": settings,
        }
        if not self._config_path.is_file():
            _write_json_atomic(self._config_path, cfg, private=True)
        return cfg

    def _save_config(self) -> None:
        # Ensure no secret field is ever persisted in config.json
        clean_servers = []
        for s in self._config["servers"]:
            clean_servers.append(
                {
                    "type": "subsonic" if s.get("type") == "subsonic" else "jellyfin",
                    "id": s["id"],
                    "name": s.get("name", ""),
                    "url": s.get("url", ""),
                    "username": s.get("username", ""),
                    "offline": bool(s.get("offline", False)),
                    "libraries": s.get("libraries", []),
                    "enabledLibraries": s.get("enabledLibraries"),
                }
            )
        payload = {
            "deviceId": self._config["deviceId"],
            "folders": list(self._config["folders"]),
            "servers": clean_servers,
            "settings": dict(self._config["settings"]),
        }
        _write_json_atomic(self._config_path, payload, private=True)

    def _load_index(self) -> dict[str, dict[str, Any]]:
        raw = _read_json(self._index_path, {})
        if not isinstance(raw, dict):
            return {}
        return {k: v for k, v in raw.items() if isinstance(k, str) and isinstance(v, dict)}

    def _save_index(self) -> None:
        _write_json_atomic(self._index_path, self._index, private=True)

    def _load_local_state(self) -> dict[str, Any]:
        raw = _read_json(self._local_state_path, {})
        if not isinstance(raw, dict):
            raw = {}
        return {
            "liked": [str(x) for x in (raw.get("liked") or [])],
            "playCounts": {str(k): int(v) for k, v in (raw.get("playCounts") or {}).items()},
            "history": [str(x) for x in (raw.get("history") or [])][:500],
            "playlists": [
                p for p in (raw.get("playlists") or []) if isinstance(p, dict) and p.get("id")
            ],
        }

    def _save_local_state(self) -> None:
        _write_json_atomic(self._local_state_path, self._local_state, private=True)

    def _server_cache_path(self, server_id: str) -> Path:
        return self.state_dir / f"cache_{server_id}.json"

    def _find_server(self, server_id: str) -> dict[str, Any]:
        for s in self._config["servers"]:
            if s.get("id") == server_id:
                return s
        raise SourceError("server_not_found")

    def _client(self, server: dict[str, Any]) -> Any:
        return self.subsonic if server.get("type") == "subsonic" else self.jf

    def _is_under_folder(self, file_path: str, folder: str) -> bool:
        try:
            fp = os.path.realpath(file_path)
            fd = os.path.realpath(folder)
            return os.path.commonpath([fp, fd]) == fd
        except (ValueError, OSError):
            return False

    def _visible_local_entries(self) -> list[dict[str, Any]]:
        skip_short = bool(self._config["settings"].get("skipShort", False))
        entries = []
        for item in self._index.values():
            if skip_short and 0 < int(item.get("durationSeconds") or 0) < 30:
                continue
            entries.append(item)
        return entries

    def sources(self) -> dict[str, Any]:
        with self._lock:
            visible = self._visible_local_entries()
            folders_out = []
            for f in self._config["folders"]:
                offline = not os.path.isdir(f)
                count = sum(1 for item in visible if self._is_under_folder(item.get("path", ""), f))
                folders_out.append({"path": f, "count": count, "offline": offline})
            servers_out = []
            for s in self._config["servers"]:
                enabled_set = set(s["enabledLibraries"]) if isinstance(s.get("enabledLibraries"), list) else None
                libs_out = []
                for lib in s.get("libraries") or []:
                    lid = str(lib.get("id") or "")
                    libs_out.append(
                        {
                            "id": lid,
                            "name": str(lib.get("name") or ""),
                            "enabled": True if enabled_set is None else (lid in enabled_set),
                        }
                    )
                servers_out.append(
                    {
                        "id": s["id"],
                        "type": "subsonic" if s.get("type") == "subsonic" else "jellyfin",
                        "name": s.get("name", ""),
                        "url": s.get("url", ""),
                        "username": s.get("username", ""),
                        "offline": bool(s.get("offline", False)),
                        "libraries": libs_out,
                    }
                )
            return {
                "folders": folders_out,
                "servers": servers_out,
                "settings": dict(self._config["settings"]),
                "scanning": bool(self.scanning),
            }

    def _commit_partial(self, entries: dict[str, dict[str, Any]]) -> None:
        if not entries:
            return
        with self._lock:
            current_folders = list(self._config["folders"])
            for vid, item in entries.items():
                if any(self._is_under_folder(item.get("path", ""), f) for f in current_folders):
                    self._index[vid] = item

    def _commit_final(
        self,
        scanned_folders: list[str],
        new_index: dict[str, dict[str, Any]],
        pre_snapshot: dict[str, str],
    ) -> None:
        with self._lock:
            current_folders = list(self._config["folders"])
            scanned_set = set(scanned_folders)
            # Keep tracks belonging to folders added while this scan was in flight.
            merged: dict[str, dict[str, Any]] = {}
            new_folders = [f for f in current_folders if f not in scanned_set]
            if new_folders:
                for vid, item in self._index.items():
                    if any(self._is_under_folder(item.get("path", ""), f) for f in new_folders):
                        merged[vid] = item
            # Only commit scanned tracks that still belong to currently configured folders
            # so removed folders are never resurrected.
            for vid, item in new_index.items():
                if any(self._is_under_folder(item.get("path", ""), f) for f in current_folders):
                    merged[vid] = item
            self._index = merged
            self._save_index()
            # Keep snapshot from before scanning so edits made mid-scan are caught by the watcher.
            updated_snap: dict[str, str] = {}
            for f in current_folders:
                if f in pre_snapshot:
                    updated_snap[f] = pre_snapshot[f]
            self._last_snapshot = updated_snap

    def schedule_scan(self) -> dict[str, Any]:
        """Start a background local scan, or coalesce onto the in-flight scan."""
        with self._lock:
            if self._scan_running:
                self._scan_rescan_requested = True
                self.scanning = True
                return self.sources()
            self._scan_running = True
            self._scan_rescan_requested = False
            self.scanning = True
            thread = threading.Thread(
                target=self._background_scan_loop,
                name="ii-local-scan",
                daemon=True,
            )
            self._scan_thread = thread
            thread.start()
            return self.sources()

    def _background_scan_loop(self) -> None:
        while True:
            if self._watch_stop.is_set():
                with self._lock:
                    self._scan_running = False
                    self.scanning = False
                    self._scan_rescan_requested = False
                    self._scan_thread = None
                return
            with self._lock:
                self._scan_rescan_requested = False
                self.scanning = True
            try:
                self.scan_local(emit_progress=True, _background=True)
            except Exception:  # noqa: BLE001
                pass
            with self._lock:
                rescan = self._scan_rescan_requested and not self._watch_stop.is_set()
                total = self._last_scan_total
                if not rescan:
                    self._scan_running = False
                    self.scanning = False
                    self._scan_thread = None
            if rescan:
                self._emit_event(event="sourcesUpdated")
                continue
            self._emit_event(
                event="sourceScanProgress",
                scanning=False,
                current=total,
                total=total,
            )
            self._emit_event(event="sourcesUpdated")
            return

    def _build_cue_entries(
        self,
        parsed_cue: dict[str, Any],
        track_audio_pairs: list[tuple[dict[str, Any], Path, str, os.stat_result]],
        *,
        cue_real: str,
        cue_stem: str,
        cue_mtime: float,
        cue_size: int,
        cue_embedded: bool,
        folder_cover: str,
        old_index: dict[str, dict[str, Any]],
        now_ts: int,
        audio_meta_cache: dict[str, dict[str, Any]],
    ) -> dict[str, dict[str, Any]]:
        entries: dict[str, dict[str, Any]] = {}
        album_meta = parsed_cue.get("album") or {}
        cue_key = cue_real if cue_real else f"embedded:{track_audio_pairs[0][2]}"
        for tr, audio_path, audio_real, audio_st in track_audio_pairs:
            meta = audio_meta_cache.get(audio_real)
            if meta is None:
                meta = _extract_local_metadata(audio_path, self.cache_dir, extract_embedded_cover=True)
                audio_meta_cache[audio_real] = meta

            album_title = (
                (album_meta.get("title") or "").strip()
                or (meta.get("album") or "").strip()
                or cue_stem
                or audio_path.stem
            )
            album_artist = (
                (album_meta.get("performer") or "").strip()
                or (meta.get("albumArtist") or "").strip()
            )
            track_artist = (
                (tr.get("performer") or "").strip()
                or album_artist
                or (meta.get("artist") or "").strip()
                or audio_path.parent.name
                or "Desconhecido"
            )
            if not album_artist:
                album_artist = track_artist
            track_num = int(tr.get("number") or 0)
            track_title = (tr.get("title") or "").strip() or f"Track {track_num:02d}"
            genre = (tr.get("genre") or "").strip() or (album_meta.get("genre") or "").strip() or (meta.get("genre") or "")
            year = int(tr.get("year") or 0) or int(album_meta.get("year") or 0) or int(meta.get("year") or 0)
            disc_number = int(album_meta.get("discNumber") or 0) or int(meta.get("discNumber") or 0)
            release_id = (album_meta.get("releaseId") or "").strip()
            album_id = _local_album_id(album_title, album_artist, release_id, str(audio_path.parent))

            start = max(0.0, float(tr.get("start") or 0.0))
            raw_end = tr.get("end")
            end: float | None = float(raw_end) if raw_end is not None else None
            file_dur = float(meta.get("durationExact") or meta.get("durationSeconds") or 0.0)
            if end is not None:
                dur_sec = max(0, int(round(max(0.0, end - start))))
            elif file_dur > start:
                dur_sec = max(0, int(round(file_dur - start)))
            else:
                dur_sec = 0

            vid = _local_cue_id(cue_key, track_num, audio_real)
            cached = old_index.get(vid)
            entries[vid] = {
                "videoId": vid,
                "path": audio_real,
                "mtime": audio_st.st_mtime,
                "size": audio_st.st_size,
                "cuePath": cue_real,
                "cueMtime": cue_mtime,
                "cueSize": cue_size,
                "cueEmbedded": cue_embedded,
                "cueStart": round(start, 6),
                "cueEnd": round(end, 6) if end is not None else None,
                "title": track_title,
                "artist": track_artist,
                "albumArtist": album_artist,
                "album": album_title,
                "albumId": album_id,
                "discNumber": disc_number,
                "trackNumber": track_num,
                "genre": genre,
                "year": year,
                "durationSeconds": dur_sec,
                "format": meta.get("format", ""),
                "embeddedCover": meta.get("embeddedCover", ""),
                "folderCover": folder_cover,
                "folder": str(audio_path.parent),
                "filename": audio_path.name,
                "untagged": False,
                "added": cached.get("added", now_ts) if cached else now_ts,
            }
        return entries

    def scan_local(self, emit_progress: bool = False, _background: bool = False) -> dict[str, Any]:
        with self._lock:
            self.scanning = True
            folders = list(self._config["folders"])
            use_covers = bool(self._config["settings"].get("covers", True))
            old_index = dict(self._index)
        new_index: dict[str, dict[str, Any]] = {}
        total = 0
        try:
            pre_snapshot = self._folder_snapshot_for(folders)
            now_ts = int(time.time())
            cue_candidates: list[tuple[Path, str, dict[str, Path]]] = []
            audio_candidates: list[tuple[Path, str]] = []
            seen_real: set[str] = set()
            seen_cues: set[str] = set()
            for folder in folders:
                if not os.path.isdir(folder):
                    # Keep offline folder tracks cached so nothing is lost when unmounted
                    for vid, item in old_index.items():
                        if self._is_under_folder(item.get("path", ""), folder):
                            new_index[vid] = item
                    continue
                for root, dirs, files in os.walk(folder):
                    dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                    folder_cover = _find_folder_cover(Path(root)) if use_covers else ""
                    dir_audio: dict[str, Path] = {}
                    dir_cues: list[Path] = []
                    for fname in sorted(files):
                        if fname.startswith("."):
                            continue
                        p = Path(root) / fname
                        ext = p.suffix.lower()
                        if ext in AUDIO_EXTENSIONS:
                            dir_audio[fname.lower()] = p
                        elif ext in CUE_EXTENSIONS:
                            dir_cues.append(p)
                    for cp in dir_cues:
                        try:
                            cue_real = os.path.realpath(str(cp))
                        except OSError:
                            continue
                        if cue_real in seen_cues:
                            continue
                        seen_cues.add(cue_real)
                        cue_candidates.append((cp, folder_cover, dir_audio))
                    for p in dir_audio.values():
                        try:
                            real = os.path.realpath(str(p))
                        except OSError:
                            continue
                        if real in seen_real:
                            continue
                        seen_real.add(real)
                        audio_candidates.append((p, folder_cover))

            cached_by_cue: dict[str, list[dict[str, Any]]] = {}
            cached_by_embedded: dict[str, list[dict[str, Any]]] = {}
            for item in old_index.values():
                cp = item.get("cuePath")
                if cp:
                    cached_by_cue.setdefault(str(cp), []).append(item)
                elif item.get("cueEmbedded") is True and item.get("path"):
                    cached_by_embedded.setdefault(str(item["path"]), []).append(item)

            total = len(cue_candidates) + len(audio_candidates)
            with self._lock:
                self._last_scan_total = total
            if emit_progress:
                self._emit_event(
                    event="sourceScanProgress",
                    scanning=True,
                    current=0,
                    total=total,
                )
            last_emit = time.monotonic()
            pending_partial: dict[str, dict[str, Any]] = {}
            current = 0
            covered_audio_real: set[str] = set()
            audio_meta_cache: dict[str, dict[str, Any]] = {}

            for cp, folder_cover, dir_audio in cue_candidates:
                current += 1
                try:
                    cue_st = cp.stat()
                    cue_real = os.path.realpath(str(cp))
                except OSError:
                    continue

                cached_tracks = cached_by_cue.get(cue_real)
                if cached_tracks:
                    cache_ok = True
                    reused: dict[str, dict[str, Any]] = {}
                    for ct in cached_tracks:
                        if (
                            ct.get("cueMtime") != cue_st.st_mtime
                            or ct.get("cueSize") != cue_st.st_size
                            or "cueStart" not in ct
                            or "cueEnd" not in ct
                            or "albumId" not in ct
                        ):
                            cache_ok = False
                            break
                        ap = ct.get("path") or ""
                        try:
                            ast = os.stat(ap)
                        except OSError:
                            cache_ok = False
                            break
                        if ct.get("mtime") != ast.st_mtime or ct.get("size") != ast.st_size:
                            cache_ok = False
                            break
                        entry = _with_cover(dict(ct), self.cache_dir)
                        entry["folderCover"] = folder_cover
                        reused[entry["videoId"]] = entry
                    if cache_ok and reused:
                        for vid, entry in reused.items():
                            new_index[vid] = entry
                            pending_partial[vid] = entry
                            covered_audio_real.add(entry["path"])
                        if emit_progress:
                            now_mono = time.monotonic()
                            if now_mono - last_emit >= self._progress_interval:
                                self._commit_partial(pending_partial)
                                pending_partial.clear()
                                last_emit = now_mono
                                self._emit_event(
                                    event="sourceScanProgress",
                                    scanning=True,
                                    current=current,
                                    total=total,
                                )
                        continue

                parsed_cue = parse_cue_text(_read_cue_text(cp))
                cue_tracks = parsed_cue.get("tracks") or []
                if not cue_tracks:
                    continue
                unique_files = {t.get("file") or "" for t in cue_tracks}
                single_file_cue = len(unique_files) <= 1
                resolved_pairs: list[tuple[dict[str, Any], Path, str, os.stat_result]] = []
                file_cache: dict[str, tuple[Path, str, os.stat_result] | None] = {}
                for tr in cue_tracks:
                    raw_f = str(tr.get("file") or "")
                    if raw_f not in file_cache:
                        ap = _resolve_cue_audio_file(cp, raw_f, dir_audio, single_file_cue)
                        if ap is not None:
                            try:
                                file_cache[raw_f] = (ap, os.path.realpath(str(ap)), ap.stat())
                            except OSError:
                                file_cache[raw_f] = None
                        else:
                            file_cache[raw_f] = None
                    resolved = file_cache[raw_f]
                    if resolved is not None:
                        resolved_pairs.append((tr, resolved[0], resolved[1], resolved[2]))

                if resolved_pairs:
                    built = self._build_cue_entries(
                        parsed_cue,
                        resolved_pairs,
                        cue_real=cue_real,
                        cue_stem=cp.stem,
                        cue_mtime=cue_st.st_mtime,
                        cue_size=cue_st.st_size,
                        cue_embedded=False,
                        folder_cover=folder_cover,
                        old_index=old_index,
                        now_ts=now_ts,
                        audio_meta_cache=audio_meta_cache,
                    )
                    for vid, entry in built.items():
                        new_index[vid] = entry
                        pending_partial[vid] = entry
                        covered_audio_real.add(entry["path"])

                if emit_progress:
                    now_mono = time.monotonic()
                    if now_mono - last_emit >= self._progress_interval:
                        self._commit_partial(pending_partial)
                        pending_partial.clear()
                        last_emit = now_mono
                        self._emit_event(
                            event="sourceScanProgress",
                            scanning=True,
                            current=current,
                            total=total,
                        )

            for p, folder_cover in audio_candidates:
                current += 1
                try:
                    st = p.stat()
                    real = os.path.realpath(str(p))
                except OSError:
                    continue
                if real in covered_audio_real:
                    continue

                emb_cached = cached_by_embedded.get(real)
                if emb_cached and all(
                    ct.get("mtime") == st.st_mtime
                    and ct.get("size") == st.st_size
                    and "cueStart" in ct
                    and "cueEnd" in ct
                    for ct in emb_cached
                ):
                    for ct in emb_cached:
                        entry = _with_cover(dict(ct), self.cache_dir)
                        entry["folderCover"] = folder_cover
                        new_index[entry["videoId"]] = entry
                        pending_partial[entry["videoId"]] = entry
                    if emit_progress:
                        now_mono = time.monotonic()
                        if now_mono - last_emit >= self._progress_interval:
                            self._commit_partial(pending_partial)
                            pending_partial.clear()
                            last_emit = now_mono
                            self._emit_event(
                                event="sourceScanProgress",
                                scanning=True,
                                current=current,
                                total=total,
                            )
                    continue

                vid = _local_id(real)
                cached = old_index.get(vid)
                if (
                    cached
                    and cached.get("mtime") == st.st_mtime
                    and cached.get("size") == st.st_size
                    and cached.get("path") == real
                    and "year" in cached
                    and "untagged" in cached
                    and "albumId" in cached
                    and "albumArtist" in cached
                    and "discNumber" in cached
                    and "trackNumber" in cached
                    and "cueEmbedded" in cached
                ):
                    entry = _with_cover(dict(cached), self.cache_dir)
                    entry["folderCover"] = folder_cover
                    new_index[vid] = entry
                    pending_partial[vid] = entry
                else:
                    meta = _extract_local_metadata(p, self.cache_dir, extract_embedded_cover=True)
                    emb_cue_raw = meta.get("embeddedCue") or ""
                    emb_parsed = parse_cue_text(emb_cue_raw) if emb_cue_raw else None
                    emb_tracks = (emb_parsed.get("tracks") or []) if emb_parsed else []
                    if emb_parsed and len(emb_tracks) >= 2:
                        audio_meta_cache[real] = meta
                        built = self._build_cue_entries(
                            emb_parsed,
                            [(tr, p, real, st) for tr in emb_tracks],
                            cue_real="",
                            cue_stem=p.stem,
                            cue_mtime=0.0,
                            cue_size=0,
                            cue_embedded=True,
                            folder_cover=folder_cover,
                            old_index=old_index,
                            now_ts=now_ts,
                            audio_meta_cache=audio_meta_cache,
                        )
                        for cvid, centry in built.items():
                            new_index[cvid] = centry
                            pending_partial[cvid] = centry
                    else:
                        entry = {
                            "videoId": vid,
                            "path": real,
                            "mtime": st.st_mtime,
                            "size": st.st_size,
                            "cueEmbedded": False,
                            "title": meta["title"],
                            "artist": meta["artist"],
                            "albumArtist": meta.get("albumArtist", ""),
                            "album": meta["album"],
                            "albumId": meta.get("albumId", ""),
                            "discNumber": int(meta.get("discNumber") or 0),
                            "trackNumber": int(meta.get("trackNumber") or 0),
                            "genre": meta["genre"],
                            "year": int(meta.get("year") or 0),
                            "durationSeconds": meta["durationSeconds"],
                            "format": meta["format"],
                            "embeddedCover": meta["embeddedCover"],
                            "folderCover": folder_cover,
                            "folder": str(p.parent),
                            "filename": p.name,
                            "untagged": bool(meta.get("untagged", False)),
                            "added": cached.get("added", now_ts) if cached else now_ts,
                        }
                        new_index[vid] = entry
                        pending_partial[vid] = entry

                if emit_progress:
                    now_mono = time.monotonic()
                    if now_mono - last_emit >= self._progress_interval:
                        self._commit_partial(pending_partial)
                        pending_partial.clear()
                        last_emit = now_mono
                        self._emit_event(
                            event="sourceScanProgress",
                            scanning=True,
                            current=current,
                            total=total,
                        )

            self._commit_final(folders, new_index, pre_snapshot)
        finally:
            if not _background:
                with self._lock:
                    if not self._scan_running:
                        self.scanning = False
        if emit_progress and not _background:
            self._emit_event(
                event="sourceScanProgress",
                scanning=False,
                current=total,
                total=total,
            )
            self._emit_event(event="sourcesUpdated")
        return self.sources()

    def _folder_snapshot_for(self, folders: list[str]) -> dict[str, str]:
        snap: dict[str, str] = {}
        for folder in folders:
            if not os.path.isdir(folder):
                snap[folder] = "offline"
                continue
            h = hashlib.sha1()
            try:
                for root, dirs, files in os.walk(folder):
                    dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                    rel_root = os.path.relpath(root, folder)
                    try:
                        rst = os.stat(root)
                        h.update(f"D:{rel_root}:{rst.st_mtime_ns}\0".encode("utf-8", "surrogateescape"))
                    except OSError:
                        continue
                    for fname in sorted(files):
                        if fname.startswith("."):
                            continue
                        ext = os.path.splitext(fname)[1].lower()
                        lname = fname.lower()
                        if (
                            ext not in AUDIO_EXTENSIONS
                            and ext not in PLAYLIST_EXTENSIONS
                            and ext not in CUE_EXTENSIONS
                            and lname not in COVER_NAMES
                        ):
                            continue
                        p = os.path.join(root, fname)
                        try:
                            fst = os.stat(p)
                        except OSError:
                            continue
                        rel_file = os.path.relpath(p, folder)
                        h.update(
                            f"F:{rel_file}:{fst.st_size}:{fst.st_mtime_ns}\0".encode(
                                "utf-8", "surrogateescape"
                            )
                        )
                snap[folder] = h.hexdigest()
            except OSError:
                snap[folder] = "offline"
        return snap

    def _folder_snapshot(self) -> dict[str, str]:
        with self._lock:
            folders = list(self._config["folders"])
        return self._folder_snapshot_for(folders)

    def _watch_loop(self) -> None:
        while not self._watch_stop.wait(self._watch_interval):
            with self._lock:
                if not self._config["settings"].get("watch", True):
                    continue
                if not self._config["folders"]:
                    continue
                if self._scan_running or self.scanning:
                    continue
                folders = list(self._config["folders"])
                prev = dict(self._last_snapshot)
            curr = self._folder_snapshot_for(folders)
            if curr != prev:
                self.schedule_scan()

    def add_folder(self, raw_path: str, *, async_scan: bool = False) -> dict[str, Any]:
        path = (raw_path or "").strip()
        if not path:
            raise SourceError("invalid_path")
        expanded = os.path.abspath(os.path.expanduser(path))
        if not os.path.isdir(expanded):
            raise SourceError("folder_not_found")
        with self._lock:
            if expanded not in self._config["folders"]:
                self._config["folders"].append(expanded)
                self._save_config()
        if async_scan:
            return self.schedule_scan()
        return self.scan_local()

    def remove_folder(self, raw_path: str) -> dict[str, Any]:
        path = (raw_path or "").strip()
        if not path:
            return self.sources()
        expanded = os.path.abspath(os.path.expanduser(path))
        with self._lock:
            removed = [
                f
                for f in self._config["folders"]
                if f == path or os.path.abspath(os.path.expanduser(f)) == expanded
            ]
            self._config["folders"] = [
                f
                for f in self._config["folders"]
                if f != path and os.path.abspath(os.path.expanduser(f)) != expanded
            ]
            for f in removed:
                self._last_snapshot.pop(f, None)
            # Drop tracks no longer belonging to any configured folder
            kept = {
                vid: item
                for vid, item in self._index.items()
                if any(self._is_under_folder(item.get("path", ""), f) for f in self._config["folders"])
            }
            self._index = kept
            self._save_config()
            self._save_index()
        return self.sources()

    def update_settings(self, changes: dict[str, Any], *, async_scan: bool = False) -> dict[str, Any]:
        if not isinstance(changes, dict):
            raise SourceError("invalid_request")
        rescan = False
        with self._lock:
            settings = self._config["settings"]
            for key in ("watch", "lyrics", "covers", "skipShort", "report"):
                if key in changes:
                    if not isinstance(changes[key], bool):
                        raise SourceError("invalid_request")
                    if key == "covers" and settings.get("covers") != changes[key]:
                        rescan = True
                    settings[key] = changes[key]
            if "quality" in changes:
                q = str(changes["quality"])
                if q not in VALID_QUALITIES:
                    raise SourceError("invalid_request")
                settings["quality"] = q
            # Optional per-server enabled library IDs: { serverLibraries: { "jf-...": ["lib1", ...] } }
            srv_libs = changes.get("serverLibraries")
            if isinstance(srv_libs, dict):
                for sid, ids in srv_libs.items():
                    if not isinstance(ids, list):
                        continue
                    next_libs = [str(x) for x in ids]
                    for s in self._config["servers"]:
                        if s.get("id") == sid:
                            if s.get("enabledLibraries") != next_libs:
                                s["enabledLibraries"] = next_libs
                                cache_file = self._server_cache_path(str(sid))
                                if cache_file.exists():
                                    try:
                                        cache_file.unlink()
                                    except OSError:
                                        pass
            self._save_config()
        if rescan:
            if async_scan:
                return self.schedule_scan()
            return self.scan_local()
        return self.sources()

    def probe(self, url: str) -> dict[str, Any]:
        """Says what answers at the address: Jellyfin first, then anything that speaks Subsonic."""
        try:
            found = self.jf.probe(url)
            if found["version"]:
                return {**found, "type": "jellyfin"}
            first = SourceError("not_found")
        except SourceError as exc:
            if exc.code == "invalid_url" or exc.reason == "timeout":
                raise
            first = exc
        try:
            return self.subsonic.probe(url)
        except SourceError:
            raise first from None

    def quick(self, url: str) -> dict[str, str]:
        return self.jf.quick_initiate(url)

    def login(self, req: dict[str, Any]) -> dict[str, Any]:
        url = str(req.get("url") or "").strip()
        quick_secret = str(req.get("quickSecret") or "").strip()
        username = str(req.get("username") or "").strip()
        password = str(req.get("password") or "")
        if not url:
            raise SourceError("invalid_url")
        if quick_secret:
            auth = self.jf.login_quick(url, quick_secret)
        elif username:
            kind = str(req.get("type") or "") or self.probe(url).get("type")
            auth = (self.subsonic if kind == "subsonic" else self.jf).login_password(url, username, password)
        else:
            raise SourceError("invalid_credentials")
        sid = _server_id(auth["url"])
        prev_creds = self.secrets.read(sid)
        self.secrets.save(sid, auth["token"], auth["userId"])
        with self._lock:
            existing = next((s for s in self._config["servers"] if s.get("id") == sid), None)
            same_account = (
                existing is not None
                and (
                    (prev_creds is not None and prev_creds[1] == auth["userId"])
                    or (prev_creds is None and existing.get("username") == auth["username"])
                )
            )
            if existing and not same_account:
                cache_file = self._server_cache_path(sid)
                if cache_file.exists():
                    try:
                        cache_file.unlink()
                    except OSError:
                        pass
            record = {
                "id": sid,
                "type": auth.get("type") or "jellyfin",
                "name": auth["name"],
                "url": auth["url"],
                "username": auth["username"],
                "offline": False,
                "libraries": auth["libraries"],
                "enabledLibraries": existing.get("enabledLibraries") if same_account else None,
            }
            if existing:
                idx = self._config["servers"].index(existing)
                self._config["servers"][idx] = record
            else:
                self._config["servers"].append(record)
            self._save_config()
        return self.sources()

    def remove_server(self, server_id: str) -> dict[str, Any]:
        sid = (server_id or "").strip()
        if not sid:
            raise SourceError("invalid_request")
        with self._lock:
            # Validate serverId exists in config before touching secrets or cache paths.
            self._find_server(sid)
            self._config["servers"] = [s for s in self._config["servers"] if s.get("id") != sid]
            self._save_config()
        self.secrets.delete(sid)
        cache_file = self._server_cache_path(sid)
        if cache_file.exists():
            try:
                cache_file.unlink()
            except OSError:
                pass
        return self.sources()

    def reconnect_server(self, server_id: str) -> dict[str, Any]:
        sid = (server_id or "").strip()
        with self._lock:
            server = self._find_server(sid)
            url = server["url"]
        creds = self.secrets.read(sid)
        if not creds:
            with self._lock:
                server["offline"] = True
                self._save_config()
            raise SourceError("auth_failed")
        token, user_id = creds
        try:
            libs = self._client(server).libraries(url, user_id, token)
            with self._lock:
                server["offline"] = False
                server["libraries"] = libs
                self._save_config()
        except SourceError:
            with self._lock:
                server["offline"] = True
                self._save_config()
            raise
        return self.sources()

    def _local_item(self, vid: str) -> dict[str, Any] | None:
        return self._index.get(vid) or self._opened.get(vid)

    def open_files(self, raw_paths: Any) -> dict[str, Any]:
        """Tracks for files opened from outside the app, in the order given. What is not a
        readable audio file is left out."""
        items: list[dict[str, Any]] = []
        opened: dict[str, dict[str, Any]] = {}
        for raw in (raw_paths if isinstance(raw_paths, list) else [])[:OPENED_FILES_MAX]:
            path = Path(str(raw))
            try:
                if not path.is_absolute() or not path.is_file() or not os.access(path, os.R_OK):
                    continue
                real = os.path.realpath(path)
                st = os.stat(real)
            except (OSError, ValueError):
                continue
            vid = _local_id(real)
            with self._lock:
                known = self._local_item(vid)
                use_covers = bool(self._config["settings"].get("covers", True))
            if known and known.get("mtime") == st.st_mtime and known.get("size") == st.st_size:
                known = _with_cover(dict(known), self.cache_dir)
                items.append(known)
                if vid in self._opened:
                    opened[vid] = known
                continue
            meta = _extract_local_metadata(path, self.cache_dir, extract_embedded_cover=True)
            # By content for names without a known extension.
            if path.suffix.lower() not in AUDIO_EXTENSIONS and not meta["durationSeconds"]:
                continue
            entry = {k: v for k, v in meta.items() if k not in ("embeddedCue", "durationExact")}
            entry.update(
                videoId=vid,
                path=real,
                mtime=st.st_mtime,
                size=st.st_size,
                folderCover=_find_folder_cover(path.parent) if use_covers else "",
                added=int(time.time()),
            )
            items.append(entry)
            opened[vid] = entry
        with self._lock:
            if opened:
                kept = {k: v for k, v in self._opened.items() if k not in opened}
                kept.update(opened)
                self._opened = dict(list(kept.items())[-OPENED_FILES_MAX:])
                _write_json_atomic(self._opened_path, self._opened, private=True)
            return {"tracks": [self._local_track_dto(item) for item in items]}

    def _local_track_dto(self, item: dict[str, Any]) -> dict[str, Any]:
        vid = item["videoId"]
        use_covers = bool(self._config["settings"].get("covers", True))
        embedded = item.get("embeddedCover") or ""
        if _cover_gone(embedded):
            embedded = ""       # the scan brings it back, and the page sees it change
        thumb = embedded or (item.get("folderCover") if use_covers else "") or ""
        liked_set = set(self._local_state["liked"])
        play_counts = self._local_state["playCounts"]
        album = str(item.get("album", "") or "")
        album_artist = str(item.get("albumArtist", "") or "")
        album_id = str(item.get("albumId", "") or "")
        if not album_id and album:
            album_id = _local_album_id(album, album_artist, "", str(item.get("folder", "")))
        return {
            "videoId": vid,
            "title": item.get("title", ""),
            "artist": item.get("artist", ""),
            "albumArtist": album_artist,
            "album": album,
            "albumId": album_id,
            "discNumber": int(item.get("discNumber") or 0),
            "trackNumber": int(item.get("trackNumber") or 0),
            "durationSeconds": int(item.get("durationSeconds") or 0),
            "thumbnail": thumb,
            "folder": item.get("folder", ""),
            "filename": item.get("filename", ""),
            "format": item.get("format", ""),
            "genre": item.get("genre", ""),
            "year": int(item.get("year") or 0),
            "added": int(item.get("added") or 0),
            "playCount": int(play_counts.get(vid, 0)),
            "liked": vid in liked_set,
            "untagged": bool(item.get("untagged", False)),
        }

    def _local_playlist_dto(self, p: dict[str, Any]) -> dict[str, Any]:
        vids = [str(v) for v in (p.get("videoIds") or [])]
        raw_eids = p.get("entryIds")
        if isinstance(raw_eids, list) and len(raw_eids) == len(vids):
            eids = [str(e) for e in raw_eids]
        else:
            eids = [f"{p['id']}:{idx}" for idx in range(len(vids))]
        return {
            "id": p["id"],
            "title": p.get("title", "Playlist"),
            "videoIds": vids,
            "entryIds": eids,
            "editable": True,
            "canDelete": True,
            "readOnly": False,
        }

    def _update_server_cache_playlist(
        self,
        server_id: str,
        account_key: str,
        libs_key: list[str] | None,
        playlist: dict[str, Any] | None = None,
        deleted_playlist_id: str = "",
        invalidate_playlist_id: str = "",
    ) -> None:
        cache_file = self._server_cache_path(server_id)
        cached = _read_json(cache_file, None)
        if (
            not isinstance(cached, dict)
            or cached.get("_account") != account_key
            or cached.get("_libs") != libs_key
        ):
            return
        pls = [p for p in (cached.get("playlists") or []) if isinstance(p, dict)]
        pl_meta = (
            dict(cached.get("_playlistMeta"))
            if isinstance(cached.get("_playlistMeta"), dict)
            else {}
        )
        if deleted_playlist_id:
            pls = [p for p in pls if p.get("id") != deleted_playlist_id]
            pl_meta.pop(deleted_playlist_id, None)
        elif playlist and playlist.get("id"):
            pid = str(playlist["id"])
            idx = next((i for i, p in enumerate(pls) if p.get("id") == pid), -1)
            if idx >= 0:
                pls[idx] = playlist
            else:
                pls.append(playlist)
            # Invalidate revision/TTL for the mutated playlist so the next catalog reload re-checks it.
            pl_meta.pop(pid, None)
        if invalidate_playlist_id:
            pl_meta.pop(invalidate_playlist_id, None)
        cached["playlists"] = pls
        cached["_playlistMeta"] = pl_meta
        _write_json_atomic(cache_file, cached, private=True)

    def catalog(self, source: str, force: bool = False) -> dict[str, Any]:
        src = (source or "").strip()
        if src == "local":
            with self._lock:
                visible = self._visible_local_entries()
                tracks = [self._local_track_dto(item) for item in visible]
                path_to_id = {item["path"]: item["videoId"] for item in visible if item.get("path")}
                playlists = [self._local_playlist_dto(p) for p in self._local_state["playlists"]]
                # Discover .m3u/.m3u8 playlists in configured folders
                seen_m3u: set[str] = set()
                for folder in self._config["folders"]:
                    if not os.path.isdir(folder):
                        continue
                    for root, dirs, files in os.walk(folder):
                        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                        for fname in sorted(files):
                            p = Path(root) / fname
                            if p.suffix.lower() not in PLAYLIST_EXTENSIONS:
                                continue
                            real = os.path.realpath(str(p))
                            if real in seen_m3u:
                                continue
                            seen_m3u.add(real)
                            vids = _parse_m3u(p, path_to_id)
                            if vids:
                                pid = "m3u:" + hashlib.sha1(real.encode("utf-8")).hexdigest()[:12]
                                playlists.append(
                                    {
                                        "id": pid,
                                        "title": p.stem,
                                        "videoIds": vids,
                                        "entryIds": [f"{pid}:{idx}" for idx in range(len(vids))],
                                        "editable": False,
                                        "canDelete": False,
                                        "readOnly": True,
                                    }
                                )
                history = [v for v in self._local_state["history"] if v in self._index]
            return {"tracks": tracks, "playlists": playlists, "history": history}

        # Jellyfin or OpenSubsonic server
        with self._lock:
            server = self._find_server(src)
            url = server["url"]
            enabled_libs = server.get("enabledLibraries")
            libs_key = sorted(str(x) for x in enabled_libs) if isinstance(enabled_libs, list) else None
        creds = self.secrets.read(src)
        cache_file = self._server_cache_path(src)
        if not creds:
            with self._lock:
                server["offline"] = True
                self._save_config()
            return {
                "tracks": [],
                "playlists": [],
                "history": [],
                "offline": True,
                "offlineReason": "auth_failed",
                "cachedAt": 0,
            }
        token, user_id = creds
        account_key = _account_cache_key(src, user_id)
        cached = _read_json(cache_file, None)
        valid_cache = (
            isinstance(cached, dict)
            and cached.get("_account") == account_key
            and cached.get("_libs") == libs_key
        )
        previous_playlists = cached.get("playlists") if valid_cache else None
        previous_playlist_meta = (
            cached.get("_playlistMeta")
            if valid_cache and isinstance(cached.get("_playlistMeta"), dict)
            else None
        )
        previous_history = (
            cached.get("history")
            if valid_cache and isinstance(cached.get("history"), list)
            else None
        )
        next_playlist_meta: dict[str, dict[str, Any]] = {}
        try:
            data = self._client(server).catalog(
                src,
                url,
                user_id,
                token,
                enabled_libs,
                previous_playlists=previous_playlists,
                previous_playlist_meta=previous_playlist_meta,
                previous_history=previous_history,
                force=bool(force),
                playlist_meta_out=next_playlist_meta,
            )
            cached_at = int(time.time())
            _write_json_atomic(
                cache_file,
                {
                    **data,
                    "_account": account_key,
                    "_libs": libs_key,
                    "_cachedAt": cached_at,
                    "_playlistMeta": next_playlist_meta,
                },
                private=True,
            )
            with self._lock:
                server["offline"] = False
                self._save_config()
            return {**data, "offline": False, "cachedAt": cached_at}
        except SourceError as exc:
            reason = _offline_reason(exc)
            with self._lock:
                server["offline"] = True
                self._save_config()
            if valid_cache and isinstance(cached, dict):
                raw_cached_at = cached.get("_cachedAt")
                if isinstance(raw_cached_at, (int, float)) and not isinstance(raw_cached_at, bool) and raw_cached_at > 0:
                    cached_at = int(raw_cached_at)
                else:
                    try:
                        cached_at = int(cache_file.stat().st_mtime)
                    except OSError:
                        cached_at = 0
                fallback: dict[str, Any] = {
                    "tracks": cached.get("tracks") or [],
                    "playlists": cached.get("playlists") or [],
                    "history": cached.get("history") or [],
                    "offline": True,
                    "offlineReason": reason,
                    "cachedAt": cached_at,
                }
                if cached.get("partial"):
                    fallback["partial"] = True
                return fallback
            raise

    def playlist_mutation(self, req: dict[str, Any]) -> dict[str, Any]:
        src = str(req.get("source") or "").strip()
        action = str(req.get("action") or "").strip()
        title = str(req.get("title") or "").strip()
        playlist_id = str(req.get("playlistId") or "").strip()
        video_id = str(req.get("videoId") or "").strip()
        entry_id = str(req.get("entryId") or "").strip()
        has_video_ids = "videoIds" in req and req.get("videoIds") is not None
        raw_video_ids = req.get("videoIds") if has_video_ids else None
        if src == "local":
            updated_pl: dict[str, Any] | None = None
            deleted_id = ""
            rollback_create = False
            with self._lock:
                pls = self._local_state["playlists"]
                if action == "create":
                    if not title:
                        raise SourceError("invalid_title")
                    if has_video_ids:
                        vids = _validate_playlist_video_ids(src, raw_video_ids)
                    else:
                        vids = [video_id] if video_id else []
                    pid = "pl:" + uuid.uuid4().hex[:12]
                    eids: list[str] = []
                    used_eids: set[str] = set()
                    for _ in vids:
                        eid = uuid.uuid4().hex[:12]
                        while eid in used_eids:
                            eid = uuid.uuid4().hex[:12]
                        used_eids.add(eid)
                        eids.append(eid)
                    pl_obj = {"id": pid, "title": title, "videoIds": vids, "entryIds": eids}
                    pls.append(pl_obj)
                    rollback_create = True
                    updated_pl = self._local_playlist_dto(pl_obj)
                elif action == "add":
                    pl = next((p for p in pls if p.get("id") == playlist_id), None)
                    if not pl or not video_id:
                        raise SourceError("not_found")
                    if not isinstance(pl.get("entryIds"), list) or len(pl["entryIds"]) != len(pl["videoIds"]):
                        pl["entryIds"] = [f"{pl['id']}:{idx}" for idx in range(len(pl["videoIds"]))]
                    if video_id not in pl["videoIds"]:
                        pl["videoIds"].append(video_id)
                        pl["entryIds"].append(uuid.uuid4().hex[:12])
                    updated_pl = self._local_playlist_dto(pl)
                elif action == "remove":
                    pl = next((p for p in pls if p.get("id") == playlist_id), None)
                    if not pl:
                        raise SourceError("not_found")
                    vids = [str(v) for v in (pl.get("videoIds") or [])]
                    raw_eids = pl.get("entryIds")
                    eids = (
                        [str(e) for e in raw_eids]
                        if isinstance(raw_eids, list) and len(raw_eids) == len(vids)
                        else [f"{pl['id']}:{idx}" for idx in range(len(vids))]
                    )
                    if entry_id:
                        idx = next(
                            (
                                i
                                for i, (v, e) in enumerate(zip(vids, eids))
                                if e == entry_id and (not video_id or v == video_id)
                            ),
                            -1,
                        )
                        if idx < 0:
                            raise SourceError("not_found")
                        vids.pop(idx)
                        eids.pop(idx)
                    else:
                        pairs = [(v, e) for v, e in zip(vids, eids) if v != video_id]
                        vids = [v for v, _ in pairs]
                        eids = [e for _, e in pairs]
                    pl["videoIds"] = vids
                    pl["entryIds"] = eids
                    updated_pl = self._local_playlist_dto(pl)
                elif action == "delete":
                    before = len(pls)
                    self._local_state["playlists"] = [p for p in pls if p.get("id") != playlist_id]
                    if len(self._local_state["playlists"]) == before:
                        raise SourceError("not_found")
                    deleted_id = playlist_id
                else:
                    raise SourceError("invalid_action")
                try:
                    self._save_local_state()
                except Exception:
                    if rollback_create and pls:
                        pls.pop()
                    raise
            out = self.sources()
            out["saved"] = True
            if updated_pl is not None:
                out["playlistId"] = updated_pl["id"]
                out["playlist"] = updated_pl
            if deleted_id:
                out["deletedPlaylistId"] = deleted_id
            return out

        with self._lock:
            server = self._find_server(src)
            url = server["url"]
            enabled_libs = server.get("enabledLibraries")
            libs_key = sorted(str(x) for x in enabled_libs) if isinstance(enabled_libs, list) else None
        validated_video_ids: list[str] | None = None
        if action == "create" and has_video_ids:
            validated_video_ids = _validate_playlist_video_ids(src, raw_video_ids)
        creds = self.secrets.read(src)
        if not creds:
            raise SourceError("auth_failed")
        token, user_id = creds
        account_key = _account_cache_key(src, user_id)
        mut_res = self._client(server).playlist_action(
            url,
            user_id,
            token,
            src,
            action,
            title,
            playlist_id,
            video_id,
            entry_id=entry_id,
            video_ids=validated_video_ids,
        )
        out = self.sources()
        out["saved"] = True
        if action == "delete":
            deleted_id = str(mut_res.get("deletedPlaylistId") or playlist_id)
            out["deletedPlaylistId"] = deleted_id
            self._update_server_cache_playlist(src, account_key, libs_key, deleted_playlist_id=deleted_id)
            return out

        target_pl_id = str(mut_res.get("playlistId") or playlist_id)
        if not target_pl_id:
            out["refreshPending"] = True
            return out

        out["playlistId"] = target_pl_id
        prev_meta: dict[str, Any] = {}
        cached = _read_json(self._server_cache_path(src), None)
        if isinstance(cached, dict) and cached.get("_account") == account_key:
            existing = next(
                (p for p in (cached.get("playlists") or []) if isinstance(p, dict) and p.get("id") == target_pl_id),
                None,
            )
            if existing:
                prev_meta = dict(existing)
        if title and action == "create":
            prev_meta["title"] = title
        try:
            refreshed = self._client(server).playlist_dto(src, url, user_id, token, target_pl_id, pl_meta=prev_meta or None)
            if action != "create" and prev_meta:
                for key in ("editable", "canDelete", "readOnly"):
                    if key not in refreshed and key in prev_meta:
                        refreshed[key] = prev_meta[key]
            out["playlist"] = refreshed
            self._update_server_cache_playlist(src, account_key, libs_key, playlist=refreshed)
        except SourceError:
            out["refreshPending"] = True
            self._update_server_cache_playlist(src, account_key, libs_key, invalidate_playlist_id=target_pl_id)
        return out

    def set_like(self, video_id: str, enabled: bool) -> dict[str, Any]:
        vid = (video_id or "").strip()
        if vid.startswith("local:"):
            with self._lock:
                liked = self._local_state["liked"]
                if enabled and vid not in liked:
                    liked.append(vid)
                elif not enabled and vid in liked:
                    liked.remove(vid)
                self._save_local_state()
            return {"videoId": vid, "liked": bool(enabled)}
        if vid.startswith("jf-") and ":" in vid:
            sid, item_id = vid.split(":", 1)
            with self._lock:
                server = self._find_server(sid)
                url = server["url"]
            creds = self.secrets.read(sid)
            if not creds:
                raise SourceError("auth_failed")
            token, user_id = creds
            self._client(server).set_favorite(url, user_id, token, item_id, bool(enabled))
            return {"videoId": vid, "liked": bool(enabled)}
        raise SourceError("invalid_id")

    def _custom_lyrics_path(self, video_id: str) -> Path:
        digest = hashlib.sha256(video_id.encode("utf-8")).hexdigest()[:32]
        return self.state_dir / "lyrics" / (digest + ".txt")

    def _custom_lyrics(self, video_id: str) -> dict[str, Any] | None:
        path = self._custom_lyrics_path(video_id)
        try:
            raw = path.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            return None
        parsed = parse_lyrics_text(raw)
        if parsed.get("kind") == "unavailable":
            return None
        parsed["custom"] = True
        return parsed

    def set_custom_lyrics(self, req: dict[str, Any]) -> dict[str, Any]:
        """Hand-added lyrics for one local/server track: text, or a .ttml/.lrc/.txt file
        path. Empty text removes them. Stored in the app's state, never next to the music."""
        vid = str(req.get("videoId") or "").strip()
        if not (vid.startswith("local:") or vid.startswith("jf-")):
            raise SourceError("invalid_id")
        path = str(req.get("path") or "").strip()
        if path:
            src = Path(path).expanduser()
            try:
                if not src.is_file() or src.stat().st_size > CUSTOM_LYRICS_MAX:
                    raise SourceError("invalid_lyrics")
                text = src.read_text(encoding="utf-8", errors="replace")
            except OSError:
                raise SourceError("invalid_lyrics")
        else:
            text = str(req.get("text") or "")
        target = self._custom_lyrics_path(vid)
        if not text.strip():
            try:
                target.unlink()
            except FileNotFoundError:
                pass
            return {"videoId": vid, "removed": True}
        if len(text.encode("utf-8")) > CUSTOM_LYRICS_MAX:
            raise SourceError("invalid_lyrics")
        parsed = parse_lyrics_text(text)
        if parsed.get("kind") == "unavailable":
            raise SourceError("invalid_lyrics")
        _ensure_private_dir(target.parent)
        fd, tmp_name = tempfile.mkstemp(prefix=".tmp-", suffix=".txt", dir=str(target.parent))
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(text)
            os.replace(tmp_name, target)
        finally:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
        parsed["custom"] = True
        return parsed

    def lyrics(self, video_id: str) -> dict[str, Any]:
        vid = (video_id or "").strip()
        if vid.startswith("local:") or vid.startswith("jf-"):
            custom = self._custom_lyrics(vid)
            if custom:
                return custom
        if vid.startswith("local:"):
            with self._lock:
                if not self._config["settings"].get("lyrics", True):
                    return {"kind": "unavailable", "lyrics": ""}
                item = self._local_item(vid)
            if not item or not item.get("path"):
                return {"kind": "unavailable", "lyrics": ""}
            p = Path(item["path"])
            if item.get("cuePath") or item.get("cueEmbedded"):
                # Do not load album-wide sidecar/embedded lyrics for individual CUE tracks;
                # only look for track-specific sidecar files matching track number / title.
                track_num = int(item.get("trackNumber") or 0)
                title = (item.get("title") or "").strip()
                stems: list[str] = []
                if track_num > 0 and title:
                    stems.append(f"{track_num:02d} - {title}")
                    stems.append(f"{track_num:02d}. {title}")
                if title:
                    stems.append(title)
                for stem in stems:
                    for suffix in (".ttml", ".lrc"):
                        sidecar = p.parent / f"{stem}{suffix}"
                        if not sidecar.is_file():
                            continue
                        try:
                            parsed = parse_lyrics_text(sidecar.read_text(encoding="utf-8", errors="ignore"))
                        except OSError:
                            continue
                        if parsed.get("kind") != "unavailable":
                            return parsed
                return {"kind": "unavailable", "lyrics": ""}
            # By content, not by extension: tags and .lrc files can hold TTML too.
            for suffix in (".ttml", ".lrc"):
                sidecar = p.with_suffix(suffix)
                if not sidecar.is_file():
                    continue
                try:
                    parsed = parse_lyrics_text(sidecar.read_text(encoding="utf-8", errors="ignore"))
                except OSError:
                    continue
                if parsed.get("kind") != "unavailable":
                    return parsed
            return parse_lyrics_text(_extract_embedded_lyrics(p))
        if vid.startswith("jf-") and ":" in vid:
            sid, item_id = vid.split(":", 1)
            with self._lock:
                server = self._find_server(sid)
                url = server["url"]
            creds = self.secrets.read(sid)
            if not creds:
                return {"kind": "unavailable", "lyrics": ""}
            token, _ = creds
            return self._client(server).lyrics(url, token, item_id)
        return {"kind": "unavailable", "lyrics": ""}

    def related(self, video_id: str, instant_mix: bool = False) -> dict[str, Any]:
        vid = (video_id or "").strip()
        if vid.startswith("local:"):
            with self._lock:
                target = self._local_item(vid)
                if not target:
                    return {"tracks": []}
                artist = (target.get("artist") or "").lower()
                album = (target.get("album") or "").lower()
                genre = (target.get("genre") or "").lower()
                scored: list[tuple[int, dict[str, Any]]] = []
                for item in self._visible_local_entries():
                    if item["videoId"] == vid:
                        continue
                    score = 0
                    if album and (item.get("album") or "").lower() == album:
                        score += 3
                    if artist and (item.get("artist") or "").lower() == artist:
                        score += 2
                    if genre and (item.get("genre") or "").lower() == genre:
                        score += 1
                    if score > 0:
                        scored.append((score, item))
                scored.sort(key=lambda pair: -pair[0])
                tracks = [self._local_track_dto(item) for _, item in scored[:20]]
            return {"tracks": tracks}
        if vid.startswith("jf-") and ":" in vid:
            sid, item_id = vid.split(":", 1)
            with self._lock:
                server = self._find_server(sid)
                url = server["url"]
            creds = self.secrets.read(sid)
            if not creds:
                return {"tracks": []}
            token, user_id = creds
            return {"tracks": self._client(server).related(sid, url, user_id, token, item_id, instant_mix=instant_mix)}
        return {"tracks": []}

    def _measured_gain(
        self,
        vid: str,
        path: str,
        measure: bool,
        start: float | None = None,
        end: float | None = None,
    ) -> float:
        """dB to reach -14 LUFS for a file without ReplayGain tags; 0 until it was measured."""
        try:
            stamp = os.stat(path).st_mtime_ns
        except OSError:
            return 0.0
        with self._lock:
            if self._loudness is None:
                self._loudness = _read_json(_state_dir() / "loudness.json", {})
            known = self._loudness.get(vid)
            if isinstance(known, list) and len(known) == 2 and known[0] == stamp:
                return float(known[1])
            if not measure or vid in self._measuring:
                return 0.0
            self._measuring.add(vid)

        def work() -> None:
            gain = _measure_gain(path, start=start, end=end)
            with self._lock:
                self._measuring.discard(vid)
                if gain is None:
                    return
                self._loudness[vid] = [stamp, gain]
                _write_json_atomic(_state_dir() / "loudness.json", self._loudness)

        threading.Thread(target=work, name="ii-loudness", daemon=True).start()
        return 0.0

    def resolve_play(self, video_id: str, measure: bool = False) -> dict[str, Any]:
        vid = (video_id or "").strip()
        if vid.startswith("local:"):
            with self._lock:
                item = self._local_item(vid)
                if not item or not item.get("path") or not os.path.isfile(item["path"]):
                    raise SourceError("file_not_found")
                dto = self._local_track_dto(item)
                cue_start = item.get("cueStart")
                cue_end = item.get("cueEnd")
                res: dict[str, Any] = {
                    "gainDb": self._measured_gain(vid, item["path"], measure, start=cue_start, end=cue_end),
                    "url": item["path"],
                    "isLocal": True,
                    "videoId": vid,
                    "title": dto["title"],
                    "artist": dto["artist"],
                    "album": dto["album"],
                    "albumId": dto["albumId"],
                    "cover": dto["thumbnail"],
                    "durationSeconds": dto["durationSeconds"],
                    "format": dto["format"],
                    "liked": dto["liked"],
                    "headers": {},
                    "report": False,
                }
                if cue_start is not None:
                    res["startSeconds"] = float(cue_start)
                if cue_end is not None:
                    res["endSeconds"] = float(cue_end)
                return res
        if vid.startswith("jf-") and ":" in vid:
            sid, item_id = vid.split(":", 1)
            if not SAFE_ITEM_ID_RE.match(item_id):
                raise SourceError("invalid_id")
            with self._lock:
                server = self._find_server(sid)
                url = server["url"]
                quality = str(self._config["settings"].get("quality") or "original")
                report = bool(self._config["settings"].get("report", True))
            creds = self.secrets.read(sid)
            if not creds:
                raise SourceError("auth_failed")
            token, user_id = creds
            account_key = _account_cache_key(sid, user_id)
            cached = _read_json(self._server_cache_path(sid), {})
            cached_tracks = (
                cached.get("tracks") or []
                if isinstance(cached, dict) and cached.get("_account") == account_key
                else []
            )
            track_meta = next(
                (t for t in cached_tracks if t.get("videoId") == vid), {}
            )
            client = self._client(server)
            stream = client.stream_url(url, item_id, quality, token)
            return {
                "url": stream,
                "isLocal": False,
                "videoId": vid,
                "serverId": sid,
                "itemId": item_id,
                "title": track_meta.get("title", ""),
                "artist": track_meta.get("artist", ""),
                "album": track_meta.get("album", ""),
                "cover": track_meta.get("thumbnail", ""),
                "durationSeconds": int(track_meta.get("durationSeconds") or 0),
                "format": track_meta.get("format", ""),
                "liked": bool(track_meta.get("liked", False)),
                "headers": client.stream_headers(token),
                "report": report,
            }
        raise SourceError("invalid_id")

    def report_playback(self, req: dict[str, Any]) -> dict[str, Any]:
        vid = str(req.get("videoId") or "").strip()
        event = str(req.get("event") or "").strip()
        pos = float(req.get("position") or 0.0)
        paused = bool(req.get("paused", False))
        if vid.startswith("local:"):
            with self._lock:
                if vid not in self._index:
                    return {"ok": False}
                if event in ("start", "loaded", "recent"):
                    hist = [h for h in self._local_state["history"] if h != vid]
                    hist.insert(0, vid)
                    self._local_state["history"] = hist[:500]
                    self._save_local_state()
                    return {"ok": True}
                if event in ("played", "scrobble", "count"):
                    self._local_state["playCounts"][vid] = int(self._local_state["playCounts"].get(vid, 0)) + 1
                    hist = [h for h in self._local_state["history"] if h != vid]
                    hist.insert(0, vid)
                    self._local_state["history"] = hist[:500]
                    self._save_local_state()
                    return {"ok": True}
                return {"ok": False}
        if not (vid.startswith("jf-") and ":" in vid):
            return {"ok": False}
        sid, item_id = vid.split(":", 1)
        with self._lock:
            if not self._config["settings"].get("report", True):
                return {"ok": False}
            quality = str(self._config["settings"].get("quality") or "original")
            try:
                server = self._find_server(sid)
                url = server["url"]
            except SourceError:
                return {"ok": False}
        creds = self.secrets.read(sid)
        if not creds:
            return {"ok": False}
        token, _ = creds
        self._client(server).report_playback(url, token, item_id, event, pos, paused, quality=quality)
        return {"ok": True}

    def handle(self, req: dict[str, Any], *, async_scan: bool = False) -> Any:
        op = req.get("op")
        if op == "sources":
            return self.sources()
        if op == "sourceAddFolder":
            return self.add_folder(str(req.get("path") or ""), async_scan=async_scan)
        if op == "sourceRemoveFolder":
            return self.remove_folder(str(req.get("path") or ""))
        if op == "sourceScan":
            return self.schedule_scan() if async_scan else self.scan_local()
        if op == "sourceSettings":
            return self.update_settings(req.get("settings") or {}, async_scan=async_scan)
        if op == "sourceProbe":
            return self.probe(str(req.get("url") or ""))
        if op == "sourceQuick":
            return self.quick(str(req.get("url") or ""))
        if op == "sourceLogin":
            return self.login(req)
        if op == "sourceRemoveServer":
            return self.remove_server(str(req.get("serverId") or ""))
        if op == "sourceReconnect":
            return self.reconnect_server(str(req.get("serverId") or ""))
        # Not an op of its own: the Kotlin bridge forwards only the ones it knows, and passes
        # their arguments along as they are.
        if op == "sourceCatalog" and req.get("source") == "files":
            return self.open_files(req.get("paths"))
        if op == "sourceCatalog":
            return self.catalog(str(req.get("source") or ""), force=bool(req.get("force", False)))
        if op == "sourcePlaylist":
            return self.playlist_mutation(req)
        if op == "sourceLyrics":
            return self.lyrics(str(req.get("videoId") or ""))
        if op == "sourceLyricsSet":
            return self.set_custom_lyrics(req)
        if op == "sourceRelated":
            return self.related(str(req.get("videoId") or ""), instant_mix=bool(req.get("instantMix", False)))
        if op == "_sourceLike":
            return self.set_like(str(req.get("videoId") or ""), bool(req.get("enabled")))
        if op == "_sourceResolvePlay":
            return self.resolve_play(str(req.get("videoId") or ""), req.get("measure") is True)
        if op == "_sourceReport":
            return self.report_playback(req)
        raise SourceError("unknown_op")


def serve() -> None:
    mgr = SourcesManager(watch_daemon=True, on_event=emit)
    if mgr.has_folders():
        mgr.schedule_scan()
    try:
        for line in sys.stdin:
            req_id = None
            try:
                req = json.loads(line)
                if not isinstance(req, dict) or not isinstance(req.get("op"), str):
                    raise ValueError
                req_id = req.get("id")
            except (TypeError, ValueError):
                emit(id=None, error="invalid_request")
                continue
            try:
                result = mgr.handle(req, async_scan=True)
            except SourceError as exc:
                emit(id=req_id, error=exc.code)
            except Exception:  # noqa: BLE001
                emit(id=req_id, error="request_failed")
            else:
                emit(id=req_id, result=result)
    finally:
        mgr.close()


if __name__ == "__main__":
    serve()
