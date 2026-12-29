"""Persistent JSON storage, Export/Import, and idempotent v1 -> v2 migration for Music Mixer playlists.

Saves each mixed playlist atomically to:
  ~/.local/share/ii-p3drovfx/music-mix/playlists/<playlistId>.json
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import time
from pathlib import Path
from typing import Any

from mix_presets import TRANSITION_SCHEMA_VERSION, migrate_transition

DATA_ROOT = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share")) / "ii-p3drovfx" / "music-mix"
PLAYLISTS_DIR = DATA_ROOT / "playlists"
SCHEMA_VERSION = TRANSITION_SCHEMA_VERSION

_SAFE_ID_RE = re.compile(r"[^A-Za-z0-9._-]+")


def safe_playlist_filename(playlist_id: str) -> str:
    cleaned = _SAFE_ID_RE.sub("_", str(playlist_id or "default")).strip("._")
    if ":folder:" in str(playlist_id):
        # Paths are long and in any alphabet: cut and cleaned, two folders would share a file.
        return cleaned[:80] + "-" + hashlib.sha1(str(playlist_id).encode("utf-8", "surrogatepass")).hexdigest()[:16] + ".json"
    return (cleaned[:120] or "default") + ".json"


def default_playlist_state(playlist_id: str) -> dict[str, Any]:
    return {
        "version": SCHEMA_VERSION,
        "schema_version": SCHEMA_VERSION,
        "playlistId": str(playlist_id),
        "mixEnabled": False,
        "mixOff": False,
        "orderByHand": False,
        "autoOrder": False,
        "customOrder": [],
        "originalOrder": [],
        "transitions": [],
        "updatedAt": 0.0,
    }


def sanitize_transition(raw: Any) -> dict[str, Any] | None:
    """Validate and migrate any v1 or v2 transition to canonical schema_version=2 (idempotent)."""
    return migrate_transition(raw)


def sanitize_playlist_state(playlist_id: str, raw: Any) -> dict[str, Any]:
    base = default_playlist_state(playlist_id)
    if not isinstance(raw, dict):
        return base
    base["mixEnabled"] = bool(raw.get("mixEnabled", False))
    base["mixOff"] = bool(raw.get("mixOff", False)) and not base["mixEnabled"]
    base["orderByHand"] = bool(raw.get("orderByHand", False))
    base["autoOrder"] = bool(raw.get("autoOrder", False)) and not base["orderByHand"]
    for key in ("customOrder", "originalOrder"):
        vals = raw.get(key)
        if isinstance(vals, list):
            clean: list[str] = []
            for v in vals:
                s = str(v or "").strip()
                if s:
                    clean.append(s)
            base[key] = clean
    raw_tr = raw.get("transitions")
    if isinstance(raw_tr, list):
        dedup: dict[str, dict[str, Any]] = {}
        for item in raw_tr:
            st = sanitize_transition(item)
            if st:
                dedup[f"{st['from_track_id']}->{st['to_track_id']}"] = st
        base["transitions"] = list(dedup.values())
    base["updatedAt"] = float(raw.get("updatedAt") or time.time())
    return base


class PlaylistMixStore:
    """Atomic JSON persistence for playlist Mix states + Export/Import."""

    def __init__(self, playlists_dir: Path | None = None):
        self.playlists_dir = Path(playlists_dir) if playlists_dir else PLAYLISTS_DIR
        self.playlists_dir.mkdir(parents=True, exist_ok=True)

    def path_for(self, playlist_id: str) -> Path:
        return self.playlists_dir / safe_playlist_filename(playlist_id)

    def load(self, playlist_id: str) -> dict[str, Any]:
        p = self.path_for(playlist_id)
        if not p.is_file():
            return default_playlist_state(playlist_id)
        try:
            raw = json.loads(p.read_text(encoding="utf-8"))
            return sanitize_playlist_state(playlist_id, raw)
        except Exception:
            return default_playlist_state(playlist_id)

    def save(self, playlist_id: str, state: dict[str, Any]) -> dict[str, Any]:
        clean = sanitize_playlist_state(playlist_id, state)
        clean["updatedAt"] = round(time.time(), 3)
        target = self.path_for(playlist_id)
        tmp = target.with_suffix(f".{os.getpid()}.tmp")
        tmp.write_text(json.dumps(clean, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, target)
        return clean

    def list_all(self) -> dict[str, dict[str, Any]]:
        out: dict[str, dict[str, Any]] = {}
        if not self.playlists_dir.is_dir():
            return out
        for f in self.playlists_dir.glob("*.json"):
            try:
                raw = json.loads(f.read_text(encoding="utf-8"))
                pid = str(raw.get("playlistId") or f.stem)
                out[pid] = {
                    "playlistId": pid,
                    "mixEnabled": bool(raw.get("mixEnabled", False)),
                    "transitionCount": len(raw.get("transitions") or []),
                    "hasCustomOrder": len(raw.get("customOrder") or []) > 0,
                }
            except Exception:
                continue
        return out

    def export_json(
        self,
        playlist_id: str,
        title: str = "",
        target_path: str | None = None,
        target_dir: str | None = None,
    ) -> dict[str, Any]:
        state = self.load(playlist_id)
        payload = dict(state)
        payload["exportedAt"] = round(time.time(), 3)
        payload["playlistTitle"] = title or playlist_id
        payload["format"] = "ii-p3drovfx-music-mix-v2"

        if target_path:
            dest = Path(target_path).expanduser()
        else:
            folder = Path(target_dir).expanduser() if target_dir else (Path.home() / "Downloads")
            if not folder.exists():
                folder = self.playlists_dir.parent / "exports"
            folder.mkdir(parents=True, exist_ok=True)
            slug = _SAFE_ID_RE.sub("-", (title or playlist_id).strip()).strip("-")[:60] or "playlist"
            dest = folder / f"ii-mix-{slug}.json"

        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_suffix(f".{os.getpid()}.tmp")
        tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, dest)
        return {"ok": True, "path": str(dest), "transitionCount": len(state["transitions"])}

    def import_json(self, playlist_id: str, source_path: str) -> dict[str, Any]:
        src = Path(source_path).expanduser()
        if not src.is_file():
            raise FileNotFoundError(f"import_file_not_found:{src}")
        raw = json.loads(src.read_text(encoding="utf-8"))
        if not isinstance(raw, dict) or ("transitions" not in raw and "customOrder" not in raw):
            raise ValueError("invalid_mix_json_schema")
        merged = sanitize_playlist_state(playlist_id, raw)
        merged["mixEnabled"] = True
        saved = self.save(playlist_id, merged)
        return {"ok": True, "state": saved}


class LyricsOffsetStore:
    """Persistent per-videoId lyrics timing offset (-8.0s .. +8.0s) in JSON."""

    def __init__(self, file_path: Path | None = None):
        self.file_path = Path(file_path) if file_path else (DATA_ROOT / "lyrics_offsets.json")
        self.file_path.parent.mkdir(parents=True, exist_ok=True)
        self._data: dict[str, float] = self._load_disk()

    def _load_disk(self) -> dict[str, float]:
        if not self.file_path.is_file():
            return {}
        try:
            raw = json.loads(self.file_path.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                return {}
            out: dict[str, float] = {}
            for k, v in raw.items():
                try:
                    val = round(max(-8.0, min(8.0, float(v))), 3)
                    if abs(val) >= 0.005:
                        out[str(k)] = val
                except (TypeError, ValueError):
                    continue
            return out
        except Exception:
            return {}

    def _save_disk(self) -> None:
        tmp = self.file_path.with_suffix(f".{os.getpid()}.tmp")
        tmp.write_text(json.dumps(self._data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, self.file_path)

    def get_all(self) -> dict[str, float]:
        return dict(self._data)

    def set(self, video_id: str, offset_sec: float) -> dict[str, Any]:
        vid = str(video_id or "").strip()
        if not vid:
            raise ValueError("missing_video_id")
        val = round(max(-8.0, min(8.0, float(offset_sec))), 3)
        if abs(val) < 0.005:
            self._data.pop(vid, None)
            val = 0.0
        else:
            self._data[vid] = val
        self._save_disk()
        return {"videoId": vid, "offsetSec": val}
