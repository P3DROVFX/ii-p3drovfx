#!/usr/bin/env python3
"""List downloaded music folders and media files inside ii Music's download directory.

Pure standard library helper returning JSON on stdout. Guards against path traversal
so --subfolder can never escape --path.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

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
VIDEO_EXTENSIONS = {".mp4", ".mkv", ".webm"}
MEDIA_EXTENSIONS = AUDIO_EXTENSIONS | VIDEO_EXTENSIONS

_NUM_RE = re.compile(r"^(\d{1,4})\s*-\s*(.+)$")
_NATURAL_RE = re.compile(r"(\d+)")


def _natural_key(name: str) -> list[tuple[int, int | str]]:
    parts = _NATURAL_RE.split(name.lower())
    key: list[tuple[int, int | str]] = []
    for part in parts:
        if not part:
            continue
        if part.isdigit():
            key.append((0, int(part)))
        else:
            key.append((1, part))
    return key


def _parse_filename(stem: str) -> tuple[int, str, str]:
    track_no = 0
    rest = stem.strip()
    m = _NUM_RE.match(rest)
    if m:
        track_no = int(m.group(1))
        rest = m.group(2).strip()
    if " - " in rest:
        artist, title = rest.split(" - ", 1)
        return track_no, artist.strip(), title.strip() or rest
    return track_no, "", rest or stem


def _folder_stats(folder_path: str) -> tuple[int, int, int, float]:
    track_count = 0
    video_count = 0
    total_bytes = 0
    latest_mtime = 0.0
    try:
        latest_mtime = os.stat(folder_path).st_mtime
    except OSError:
        pass
    for dirpath, dirnames, filenames in os.walk(folder_path, followlinks=False):
        dirnames[:] = [d for d in dirnames if not d.startswith(".")]
        for fname in filenames:
            if fname.startswith("."):
                continue
            ext = os.path.splitext(fname)[1].lower()
            if ext not in MEDIA_EXTENSIONS:
                continue
            fpath = os.path.join(dirpath, fname)
            try:
                st = os.stat(fpath)
            except OSError:
                continue
            track_count += 1
            if ext in VIDEO_EXTENSIONS:
                video_count += 1
            total_bytes += st.st_size
            if st.st_mtime > latest_mtime:
                latest_mtime = st.st_mtime
    return track_count, video_count, total_bytes, latest_mtime


def _resolve_dir(root_arg: str, sub_arg: str) -> tuple[str, str, str, str] | None:
    root_real = os.path.realpath(os.path.expanduser(root_arg))
    sub_clean = sub_arg.strip().replace("\\", "/").lstrip("/")
    if not sub_clean or sub_clean == ".":
        return root_real, root_real, "", ""
    # Reject explicit parent references before joining as well as after realpath.
    if any(part == ".." for part in sub_clean.split("/")):
        return None
    joined = os.path.join(root_real, sub_clean)
    current_real = os.path.realpath(joined)
    try:
        if os.path.commonpath([root_real, current_real]) != root_real:
            return None
    except ValueError:
        return None
    rel = os.path.relpath(current_real, root_real)
    rel = "" if rel == "." else rel.replace("\\", "/")
    parent = os.path.dirname(rel).replace("\\", "/") if rel else ""
    if parent == ".":
        parent = ""
    return root_real, current_real, rel, parent


def main() -> int:
    parser = argparse.ArgumentParser(description="List downloaded music files and folders.")
    parser.add_argument("--path", default=str(Path.home() / "Music" / "ii-music"))
    parser.add_argument("--subfolder", default="")
    args = parser.parse_args()

    resolved = _resolve_dir(args.path, args.subfolder)
    if resolved is None:
        print(json.dumps({"ok": False, "error": "invalid_path"}))
        return 2
    root_real, current_real, rel_sub, parent_sub = resolved

    if not os.path.isdir(current_real):
        print(json.dumps({
            "ok": True,
            "exists": False,
            "root": root_real,
            "currentDir": current_real,
            "subfolder": rel_sub,
            "parentSubfolder": parent_sub,
            "folders": [],
            "files": [],
            "totalTracks": 0,
            "totalBytes": 0,
        }))
        return 0

    folders: list[dict[str, object]] = []
    files: list[dict[str, object]] = []
    total_tracks = 0
    total_bytes = 0

    try:
        entries = list(os.scandir(current_real))
    except OSError as exc:
        print(json.dumps({"ok": False, "error": "read_failed", "detail": str(exc)}))
        return 1

    for entry in entries:
        if entry.name.startswith("."):
            continue
        try:
            is_dir = entry.is_dir(follow_symlinks=False)
            is_file = entry.is_file(follow_symlinks=False)
        except OSError:
            continue
        if is_dir:
            track_count, video_count, folder_bytes, mtime = _folder_stats(entry.path)
            rel_child = f"{rel_sub}/{entry.name}" if rel_sub else entry.name
            folders.append({
                "name": entry.name,
                "relPath": rel_child,
                "path": entry.path,
                "trackCount": track_count,
                "videoCount": video_count,
                "totalBytes": folder_bytes,
                "mtime": mtime,
            })
            total_tracks += track_count
            total_bytes += folder_bytes
        elif is_file:
            stem, ext = os.path.splitext(entry.name)
            ext_low = ext.lower()
            if ext_low not in MEDIA_EXTENSIONS:
                continue
            try:
                st = entry.stat(follow_symlinks=False)
            except OSError:
                continue
            track_no, artist, title = _parse_filename(stem)
            files.append({
                "name": entry.name,
                "path": entry.path,
                "ext": ext_low.lstrip("."),
                "size": st.st_size,
                "mtime": st.st_mtime,
                "isVideo": ext_low in VIDEO_EXTENSIONS,
                "title": title,
                "artist": artist,
                "trackNumber": track_no,
            })
            total_tracks += 1
            total_bytes += st.st_size

    folders.sort(key=lambda item: _natural_key(str(item["name"])))
    files.sort(key=lambda item: _natural_key(str(item["name"])))

    print(json.dumps({
        "ok": True,
        "exists": True,
        "root": root_real,
        "currentDir": current_real,
        "subfolder": rel_sub,
        "parentSubfolder": parent_sub,
        "folders": folders,
        "files": files,
        "totalTracks": total_tracks,
        "totalBytes": total_bytes,
    }))
    return 0


if __name__ == "__main__":
    sys.exit(main())
