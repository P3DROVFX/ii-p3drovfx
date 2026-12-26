#!/usr/bin/env python3
"""ii Music as the default player for audio files, and its desktop entry.

Usage: default_music.py status | enable | disable | install

enable   writes ii-music.desktop, makes it the default for every audio type below and
         remembers what was the default before
disable  gives each type back to that player; types changed elsewhere meanwhile are kept
install  only writes the entry, so ii Music shows in "Open with" and other launchers
"""
from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys

BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE.parent / "video"))
import default_player as xdg  # noqa: E402

DESKTOP_ID = "ii-music.desktop"
TEMPLATE = BASE / DESKTOP_ID
MIMES = [
    "audio/mpeg",
    "audio/mp3",
    "audio/x-mp3",
    "audio/flac",
    "audio/x-flac",
    "audio/ogg",
    "audio/vorbis",
    "audio/x-vorbis+ogg",
    "audio/x-flac+ogg",
    "audio/opus",
    "audio/x-opus+ogg",
    "audio/mp4",
    "audio/m4a",
    "audio/x-m4a",
    "audio/aac",
    "audio/x-aac",
    "audio/wav",
    "audio/x-wav",
    "audio/vnd.wave",
    "audio/x-ms-wma",
    "audio/aiff",
    "audio/x-aiff",
    "audio/x-wavpack",
    "audio/x-ape",
    "audio/x-matroska",
]
# What Settings -> Hyprland -> Default apps sets for music.
CHECK_MIMES = ("audio/mpeg", "audio/ogg", "audio/flac")


def state_file() -> Path:
    return xdg.state_dir() / "music-default.json"


def entry_path() -> Path:
    return xdg.apps_dir() / DESKTOP_ID


def write_entry(mimes: tuple[str, ...] | list[str] = MIMES) -> None:
    lines = []
    for line in TEMPLATE.read_text(encoding="utf-8").splitlines():
        if line.startswith("Exec="):
            line = xdg.desktop_exec(BASE / "open_in_music.sh", "%F")
        elif line.startswith("Icon="):
            line = f"Icon={xdg.app_icon('music', 'ii-music')}"
        elif line.startswith("MimeType="):
            continue
        lines.append(line)
    if mimes:
        lines.append(f"MimeType={';'.join(mimes)};")
    xdg.atomic_write(entry_path(), "\n".join(lines) + "\n")
    xdg.update_desktop_database()
    icon = xdg.xdg_data_home() / "icons/hicolor/scalable/apps/ii-music.svg"
    if not icon.exists():
        subprocess.run(
            [sys.executable, str(BASE.parent / "apps/render_app_icons.py"), "--app", "music", "--force"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )


def status() -> dict:
    tables = xdg.load_mime_lookup_tables()
    resolved = [xdg.query_default(mime, tables) for mime in CHECK_MIMES]
    return {
        "ok": True,
        "isDefault": all(handler == DESKTOP_ID for handler in resolved),
        "current": resolved[0],
        "installed": entry_path().is_file(),
    }


def enable() -> dict:
    # Before the entry is written: from then on it may answer for types without a default.
    tables = xdg.load_mime_lookup_tables()
    previous = dict(xdg.load_json_dict(state_file()).get("previous") or {})
    for mime in MIMES:
        current = xdg.query_default(mime, tables)
        if current and current != DESKTOP_ID:
            previous[mime] = current
    xdg.atomic_write(state_file(), json.dumps({"previous": previous}, indent=2, sort_keys=True) + "\n")
    write_entry()
    xdg.update_mimeapps_defaults({mime: DESKTOP_ID for mime in MIMES})
    return status()


def disable() -> dict:
    previous = xdg.load_json_dict(state_file()).get("previous") or {}
    tables = xdg.load_mime_lookup_tables()
    updates: dict[str, str | None] = {}
    for mime in MIMES:
        if xdg.query_default(mime, tables) != DESKTOP_ID:
            continue
        handler = previous.get(mime, "")
        updates[mime] = handler if handler and xdg.desktop_file_path(handler) else None
    if updates:
        xdg.update_mimeapps_defaults(updates, strip_id=DESKTOP_ID)
    # A type nobody else opens would still come here just for being listed in the entry.
    tables = xdg.load_mime_lookup_tables()
    if any(xdg.query_default(mime, tables) == DESKTOP_ID for mime in updates):
        write_entry([])
    return status()


def install() -> dict:
    write_entry()
    return status()


def main(argv: list[str]) -> int:
    commands = {"status": status, "enable": enable, "disable": disable, "install": install}
    name = argv[1] if len(argv) > 1 else "status"
    try:
        if name not in commands:
            raise ValueError(f"Unknown command: {name}")
        result = commands[name]()
    except Exception as exc:  # noqa: BLE001
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
