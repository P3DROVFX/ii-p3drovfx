#!/usr/bin/env python3
"""The desktop's icon pack as file paths, for the file manager.

Prints {theme, title, folder, folders: {path: icon}, extensions: {ext: icon}, names, kinds}.
Only names the pack (or a parent of it) really has are listed.
"""
from __future__ import annotations

import configparser
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
DATA_HOME = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
DATA_DIRS = [Path(d) for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if d]
ICON_BASES = [HOME / ".icons", DATA_HOME / "icons", *(d / "icons" for d in DATA_DIRS)]
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "ii-filemanager/icon-pack"
# Large enough to stay sharp in a tile, and past the monochrome sizes many packs draw at 16-24.
WANTED_SIZE = 96

KINDS = {
    "image": ["image-x-generic"], "video": ["video-x-generic"], "audio": ["audio-x-generic"],
    "pdf": ["application-pdf"], "doc": ["x-office-document"], "sheet": ["x-office-spreadsheet"],
    "slides": ["x-office-presentation"], "code": ["text-x-script", "text-x-source"],
    "archive": ["package-x-generic", "application-x-archive", "application-zip"],
    "app": ["application-x-executable"], "design": ["image-x-generic"],
    "iso": ["application-x-cd-image", "media-optical"], "markdown": ["text-markdown", "text-x-markdown"],
    "font": ["font-x-generic"], "ebook": ["application-epub+zip"],
    "calendar": ["text-calendar", "x-office-calendar"], "contact": ["text-vcard", "x-office-address-book"],
    "database": ["application-x-sqlite3", "application-vnd.sqlite3"], "log": ["text-x-log"],
    "key": ["application-pgp-keys", "application-x-x509-ca-cert"], "subtitle": ["application-x-subrip"],
    "vector": ["image-svg+xml", "image-x-generic"], "rom": ["application-x-rom"], "text": [],
}
FOLDERS = {
    "DESKTOP": ["user-desktop", "folder-desktop"], "DOWNLOAD": ["folder-download", "folder-downloads"],
    "DOCUMENTS": ["folder-documents"], "MUSIC": ["folder-music"],
    "PICTURES": ["folder-pictures", "folder-images"], "VIDEOS": ["folder-videos", "folder-video"],
    "TEMPLATES": ["folder-templates"], "PUBLICSHARE": ["folder-publicshare", "folder-public"],
}


def current_theme() -> str:
    """gsettings is the copy the shell's pack picker writes first; the others are for desktops without it."""
    try:
        name = subprocess.run(["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"],
                              capture_output=True, text=True, timeout=3).stdout.strip().strip("'")
        if name:
            return name
    except (OSError, subprocess.TimeoutExpired):
        pass
    try:
        icons = json.loads((CONFIG / "illogical-impulse/config.json").read_text())["appearance"]
        name = "DynamicTheme" if icons.get("icons", {}).get("enableThemed") else icons.get("iconTheme")
        if name:
            return str(name)
    except (OSError, ValueError, KeyError, AttributeError):
        pass
    match = re.search(r"^\[Icons\][^\[]*?^Theme=(.+)$", read(CONFIG / "kdeglobals"), re.M | re.S)
    return match[1].strip() if match else "hicolor"


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def theme_index(name: str) -> configparser.SectionProxy | None:
    for base in ICON_BASES:
        parser = configparser.RawConfigParser(strict=False)
        try:
            parser.read_string(read(base / name / "index.theme"))
            return parser["Icon Theme"]
        except (configparser.Error, KeyError):
            continue
    return None


def split(value: str | None) -> list[str]:
    return [part.strip() for part in (value or "").split(",") if part.strip()]


def theme_icons(name: str) -> dict[str, str]:
    """name -> file, for the pack's file-type and folder icons."""
    index = theme_index(name)
    if index is None:
        return {}
    subdirs = dict.fromkeys(split(index.get("Directories")) + split(index.get("ScaledDirectories")))
    best: dict[str, tuple[int, str]] = {}
    for base in ICON_BASES:
        for sub in subdirs:
            if not re.search(r"mime|places|devices", sub, re.I) or "symbolic" in sub.lower():
                continue
            size = re.search(r"(\d+)", sub)
            pixels = 1000 if "scalable" in sub else int(size[1]) if size else WANTED_SIZE
            try:
                files = sorted(os.scandir(base / name / sub), key=lambda e: e.name)
            except OSError:
                continue
            for entry in files:
                stem, ext = os.path.splitext(entry.name)
                if ext not in (".svg", ".png") or not os.path.exists(entry.path):
                    continue
                # Closest to the wanted size from above; then the largest below it.
                score = pixels if pixels < WANTED_SIZE else 100000 - pixels
                if stem not in best or score > best[stem][0]:
                    best[stem] = (score, entry.path)
    return {stem: path for stem, (_, path) in best.items()}


def icon_chain(name: str) -> dict[str, str]:
    """Every icon of the pack and its parents, the pack's own first."""
    icons: dict[str, str] = {}
    queue, seen = [name], set()
    while queue:
        theme = queue.pop(0)
        if theme in seen:
            continue
        seen.add(theme)
        for stem, path in theme_icons(theme).items():
            icons.setdefault(stem, path)
        index = theme_index(theme)
        queue += split(index.get("Inherits")) if index is not None else []
        if not queue and "hicolor" not in seen:
            queue.append("hicolor")
    return icons


def mime_tables() -> tuple[list[tuple[int, str, str]], dict[str, str], dict[str, list[str]]]:
    globs, generic, parents = [], {}, {}
    for base in [DATA_HOME, *DATA_DIRS]:
        mime = base / "mime"
        for line in read(mime / "globs2").splitlines():
            parts = line.split(":")
            if len(parts) >= 3 and parts[0].isdigit():
                globs.append((int(parts[0]), parts[1], parts[2]))
        for line in read(mime / "generic-icons").splitlines():
            kind, _, icon = line.partition(":")
            generic.setdefault(kind, icon)
        for line in read(mime / "subclasses").splitlines():
            child, _, parent = line.partition(" ")
            parents.setdefault(child, []).append(parent)
    return globs, generic, parents


def user_folders() -> dict[str, str]:
    dirs = {key: HOME / name for key, name in (("DESKTOP", "Desktop"), ("DOWNLOAD", "Downloads"), ("DOCUMENTS", "Documents"),
            ("MUSIC", "Music"), ("PICTURES", "Pictures"), ("VIDEOS", "Videos"), ("TEMPLATES", "Templates"), ("PUBLICSHARE", "Public"))}
    for key, value in re.findall(r'^XDG_(\w+)_DIR="(.*)"', read(CONFIG / "user-dirs.dirs"), re.M):
        dirs[key] = Path(value.replace("$HOME", str(HOME)))
    return {key: str(path) for key, path in dirs.items() if path != HOME}


def drawable(path: str) -> str:
    """QtSvg paints masks and clip paths (all over Adwaita) as black boxes: those become a PNG."""
    if not path.endswith(".svg") or not re.search(r"<(mask|clipPath)\b", read(Path(path))):
        return path
    try:
        key = hashlib.sha1(f"{os.path.realpath(path)}:{os.stat(path).st_mtime_ns}".encode()).hexdigest()
        png = CACHE / f"{key}.png"
        if not png.exists():
            CACHE.mkdir(parents=True, exist_ok=True)
            part = png.with_suffix(f".{os.getpid()}.part")
            subprocess.run(["rsvg-convert", "-w", "256", "-h", "256", "-a", "-o", str(part), path],
                           check=True, capture_output=True, timeout=10)
            part.replace(png)
        return str(png)
    except (OSError, subprocess.SubprocessError):
        return path


def resolve(theme: str) -> dict:
    icons = icon_chain(theme)

    def first(names: list[str]) -> str:
        return next((icons[name] for name in names if name in icons), "")

    globs, generic, parents = mime_tables()
    text = first(["text-x-generic", "text-plain", "unknown"])

    def mime_icon(mime: str) -> str:
        # The type itself, then what it is a kind of; the generic icon only after those.
        chain = [mime]
        for item in chain:
            chain += [parent for parent in parents.get(item, []) if parent not in chain]
        chain = [m for m in chain if m not in ("text/plain", "application/octet-stream")] or chain
        names = [m.replace("/", "-") for m in chain]
        names[1:1] = [generic[mime]] if mime in generic else []
        names += [generic[m] for m in chain if m in generic] + [mime.split("/")[0] + "-x-generic"]
        return first(names)

    extensions: dict[str, str] = {}
    names: dict[str, str] = {}
    for _, mime, glob in sorted(globs, key=lambda g: -g[0]):
        if re.fullmatch(r"\*\.[^*?\[]+", glob):
            table, key = extensions, glob[2:].lower()
        elif not re.search(r"[*?\[]", glob):
            table, key = names, glob.lower()
        else:
            continue
        if key not in table and (icon := mime_icon(mime)):
            table[key] = icon

    folder = first(["folder", "inode-directory"])
    folders = {path: icon for key, path in user_folders().items() if (icon := first(FOLDERS.get(key, [])))}
    folders[str(HOME)] = first(["user-home", "folder-home"]) or folder
    kinds = {kind: first(wanted) or text for kind, wanted in KINDS.items()}
    if shutil.which("rsvg-convert"):
        used = sorted({folder, *(p for table in (folders, extensions, names, kinds) for p in table.values())} - {""})
        with ThreadPoolExecutor(4) as pool:
            ready = dict(zip(used, pool.map(drawable, used)))
        folder = ready.get(folder, "")
        folders, extensions, names, kinds = (
            {key: ready.get(path, "") for key, path in table.items()} for table in (folders, extensions, names, kinds))
    index = theme_index(theme)
    return {
        "theme": theme,
        "title": (index.get("Name") if index is not None else "") or theme,
        "folder": folder,
        "folders": folders,
        "extensions": extensions,
        "names": names,
        "kinds": kinds,
    }


if __name__ == "__main__":
    json.dump(resolve(sys.argv[1] if len(sys.argv) > 1 else current_theme()), sys.stdout, ensure_ascii=False)
