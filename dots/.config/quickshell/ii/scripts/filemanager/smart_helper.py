#!/usr/bin/env python3
"""
Real Smart Folder query backend for Expressive File Manager (Phase 13B).
Fast BFS `os.scandir` search across $HOME (for 'everywhere') or any user-chosen
folder, with optional subfolder recursion (`recursive`), custom extensions, and
accurate condition evaluation (name, ext, type, size MB, age days, tag, origin).
Zero fake data; outputs JSON matching fs_helper's item schema for FolderView.
"""

from collections import deque
import json
import os
import sys
import time
from pathlib import Path

SKIP_DIRS = {
    ".git", "node_modules", "__pycache__", ".cache", ".venv", "venv",
    "target", "build", "dist", ".Trash-1000", "Trash", ".npm", ".cargo",
    ".rustup", ".gradle", ".m2", ".mozilla", ".thunderbird", ".nv",
    "__MACOSX", ".local", ".config", ".var", ".steam", ".wine",
    "cliphist", "clipboard",
}

TYPE_MAP = {
    "PDF": {"pdf"},
    "Image": {"image", "vector"},
    "Video": {"video"},
    "Audio": {"audio"},
    "Document": {"pdf", "doc", "sheet", "slides", "text", "markdown"},
    "Archive": {"archive"},
    "Code": {"code"},
    "Application": {"app"},
    "Disk image": {"iso"},
    "Game ROM": {"rom"},
    "Folder": {"folder"},
}

EXT_KIND = {
    # image
    "png": "image", "jpg": "image", "jpeg": "image", "jfif": "image", "webp": "image",
    "gif": "image", "bmp": "image", "avif": "image", "heic": "image", "heif": "image",
    "jxl": "image", "tiff": "image", "tif": "image", "ico": "image", "icns": "image",
    "raw": "image", "cr2": "image", "nef": "image", "arw": "image", "dng": "image",
    "psd": "image", "xcf": "image", "tga": "image", "dds": "image",
    "svg": "vector", "eps": "vector", "ai": "vector",
    # video
    "mp4": "video", "mkv": "video", "webm": "video", "mov": "video", "avi": "video",
    "m4v": "video", "flv": "video", "wmv": "video", "ts": "video", "ogv": "video",
    # audio
    "mp3": "audio", "flac": "audio", "ogg": "audio", "opus": "audio", "wav": "audio",
    "m4a": "audio", "aac": "audio", "wma": "audio", "aiff": "audio",
    # docs
    "pdf": "pdf",
    "doc": "doc", "docx": "doc", "odt": "doc", "rtf": "doc", "epub": "doc",
    "xls": "sheet", "xlsx": "sheet", "ods": "sheet", "csv": "sheet", "tsv": "sheet",
    "ppt": "slides", "pptx": "slides", "odp": "slides",
    "md": "markdown", "mdx": "markdown",
    "txt": "text", "log": "text",
    # archive
    "zip": "archive", "tar": "archive", "gz": "archive", "xz": "archive", "zst": "archive",
    "bz2": "archive", "7z": "archive", "rar": "archive", "tgz": "archive", "lz4": "archive", "tbz2": "archive", "txz": "archive", "tzst": "archive",
    # code
    "py": "code", "js": "code", "ts": "code", "tsx": "code", "jsx": "code", "qml": "code",
    "cpp": "code", "cc": "code", "c": "code", "h": "code", "hpp": "code", "rs": "code",
    "go": "code", "lua": "code", "sh": "code", "bash": "code", "zsh": "code", "json": "code",
    "yaml": "code", "yml": "code", "toml": "code", "html": "code", "css": "code", "scss": "code",
    "java": "code", "kt": "code", "swift": "code", "rb": "code", "php": "code", "sql": "code",
    # app / iso / rom
    "appimage": "app", "deb": "app", "rpm": "app", "flatpak": "app", "exe": "app", "apk": "app", "msi": "app",
    "iso": "iso", "img": "iso", "dmg": "iso",
    "nsp": "rom", "xci": "rom", "nsz": "rom", "rvz": "rom", "gcm": "rom", "wbfs": "rom",
    "chd": "rom", "cso": "rom", "gba": "rom", "gb": "rom", "gbc": "rom", "sfc": "rom",
    "smc": "rom", "z64": "rom", "n64": "rom", "nds": "rom", "3ds": "rom", "cia": "rom",
}


def kind_of(name: str, is_dir: bool) -> str:
    if is_dir:
        return "folder"
    low = name.lower()
    if "." not in low:
        return "text"
    ext = low.rsplit(".", 1)[-1]
    return EXT_KIND.get(ext, "text")


def everywhere_roots(show_hidden: bool) -> list[str]:
    """Scan all real user folders in $HOME (Downloads, Documents, Pictures, Videos, Games, Projects, etc.)."""
    home = Path.home()
    preferred = [
        "Downloads", "Documents", "Pictures", "Videos", "Music", "Desktop", "Projects",
    ]
    seen = set()
    out: list[str] = []
    for name in preferred:
        p = home / name
        if p.is_dir() and not p.is_symlink():
            s = str(p)
            seen.add(s)
            out.append(s)
    try:
        with os.scandir(str(home)) as it:
            for entry in it:
                if entry.name in SKIP_DIRS:
                    continue
                if not show_hidden and entry.name.startswith("."):
                    continue
                try:
                    if entry.is_dir(follow_symlinks=False):
                        if entry.path not in seen:
                            seen.add(entry.path)
                            out.append(entry.path)
                except OSError:
                    continue
    except OSError:
        pass
    return out or [str(home)]


def resolve_scope(raw_scope: str) -> str:
    s = (raw_scope or "everywhere").strip()
    if s.startswith("file://"):
        s = s[7:]
    if not s or s.lower() == "everywhere":
        return "everywhere"
    s = os.path.expanduser(s)
    if os.path.isdir(s):
        return os.path.abspath(s)
    # Try common named aliases (e.g. "downloads" -> ~/Downloads)
    alias = Path.home() / s.capitalize()
    if alias.is_dir():
        return str(alias)
    return "everywhere"


def match_cond(item: dict, cond: dict, now_ms: float, tags_map: dict, phone_dirs: tuple[str, ...]) -> bool:
    field = str(cond.get("field", "")).lower()
    op = str(cond.get("op", "")).lower()
    val = str(cond.get("value", "")).strip()
    vlow = val.lower()

    if field == "name":
        if not vlow:
            return True
        n = item["name"].lower()
        if op == "starts with":
            return n.startswith(vlow)
        if op == "ends with":
            return n.endswith(vlow)
        if op == "does not contain":
            return vlow not in n
        return vlow in n

    if field == "ext":
        if not vlow:
            return True
        wanted = {p.strip().lstrip(".") for p in vlow.replace(";", ",").split(",") if p.strip()}
        if not wanted:
            return True
        hit = item.get("ext", "").lower() in wanted
        return (not hit) if op == "is not" else hit

    if field == "type":
        kinds = TYPE_MAP.get(val, set())
        hit = item["kind"] in kinds
        return (not hit) if op == "is not" else hit

    if field == "size":
        try:
            limit_mb = float(val or 0)
        except ValueError:
            limit_mb = 0.0
        mb = item["size"] / (1024.0 * 1024.0)
        return (mb < limit_mb) if op == "smaller than" else (mb >= limit_mb)

    if field == "age":
        try:
            limit_days = float(val or 0)
        except ValueError:
            limit_days = 0.0
        days = max(0.0, (now_ms - item["mtimeMs"]) / 86400000.0)
        return (days > limit_days) if op == "older than" else (days <= limit_days)

    if field == "tag":
        if not vlow:
            return True
        path_tags = tags_map.get(item["path"], [])
        hit = any(str(t).lower() == vlow for t in path_tags)
        return (not hit) if op == "does not have" else hit

    if field == "origin":
        p = item["path"]
        return any(p.startswith(d) for d in phone_dirs)

    return True


def main() -> int:
    try:
        payload = json.loads(sys.stdin.read() or "{}")
    except Exception as exc:
        print(json.dumps({"ok": False, "error": f"Invalid JSON: {exc}", "items": []}))
        return 0

    raw_scope = str(payload.get("scope", "everywhere") or "everywhere")
    scope = resolve_scope(raw_scope)
    conds = payload.get("conds") or []
    tags_map = payload.get("fileTags") or {}
    show_hidden = bool(payload.get("showHidden", False))
    recursive = bool(payload.get("recursive", True))
    max_results = min(max(int(payload.get("limit", 500)), 20), 2000)
    max_depth = 0 if not recursive else min(max(int(payload.get("maxDepth", 7)), 1), 10)
    deadline = time.monotonic() + 7.5

    roots = everywhere_roots(show_hidden) if scope == "everywhere" else [scope]

    home = str(Path.home())
    phone_dirs = tuple(
        d for d in (
            os.path.join(home, "Downloads", "Received"),
            os.path.join(home, "Pictures", "Phone"),
            os.path.join(home, ".cache", "ii-filemanager", "phone"),
            f"/run/user/{os.getuid()}/gvfs",
        )
        if os.path.exists(d)
    )

    want_folders = any(
        c.get("field") == "type" and c.get("value") == "Folder" and c.get("op") != "is not"
        for c in conds
    )
    include_subfolders_as_items = bool(payload.get("includeFolders", False)) or want_folders

    now_ms = time.time() * 1000.0
    results: list[dict] = []
    seen: set[str] = set()
    scanned = 0
    truncated = False

    # Breadth-first queue across all roots so top-level folders (Downloads, Videos, Games, etc.)
    # are completely scanned before descending deep into nested project trees.
    queue: deque[tuple[str, int]] = deque((r, 0) for r in roots)

    while queue:
        if time.monotonic() > deadline or len(results) >= max_results or scanned >= 150000:
            truncated = True
            break

        dirpath, depth = queue.popleft()
        try:
            with os.scandir(dirpath) as it:
                for entry in it:
                    name = entry.name
                    if not show_hidden and name.startswith("."):
                        continue
                    try:
                        is_dir = entry.is_dir(follow_symlinks=False)
                    except OSError:
                        continue

                    if is_dir:
                        if name in SKIP_DIRS:
                            continue
                        if depth < max_depth:
                            queue.append((entry.path, depth + 1))
                        if include_subfolders_as_items:
                            try:
                                st = entry.stat(follow_symlinks=False)
                            except OSError:
                                continue
                            item = {
                                "name": name,
                                "path": entry.path,
                                "parent": dirpath,
                                "isDir": True,
                                "kind": "folder",
                                "size": 0,
                                "mtimeMs": int(st.st_mtime * 1000),
                                "ext": "",
                                "childCount": 0,
                                "previews": [],
                            }
                            if entry.path not in seen and all(
                                match_cond(item, c, now_ms, tags_map, phone_dirs) for c in conds
                            ):
                                seen.add(entry.path)
                                results.append(item)
                                if len(results) >= max_results:
                                    truncated = True
                                    break
                        continue

                    scanned += 1
                    if scanned > 150000 or time.monotonic() > deadline:
                        truncated = True
                        break

                    full = entry.path
                    if full in seen:
                        continue
                    try:
                        st = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue

                    ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
                    item = {
                        "name": name,
                        "path": full,
                        "parent": dirpath,
                        "isDir": False,
                        "kind": kind_of(name, False),
                        "size": int(st.st_size),
                        "mtimeMs": int(st.st_mtime * 1000),
                        "ext": ext,
                    }
                    if all(match_cond(item, c, now_ms, tags_map, phone_dirs) for c in conds):
                        seen.add(full)
                        results.append(item)
                        if len(results) >= max_results:
                            truncated = True
                            break
        except OSError:
            continue

    # Sort size-filtered queries largest-first, others newest-first
    is_size_query = any(c.get("field") == "size" for c in conds) and not any(c.get("field") == "age" for c in conds)
    if is_size_query:
        results.sort(key=lambda x: x["size"], reverse=True)
    else:
        results.sort(key=lambda x: x["mtimeMs"], reverse=True)

    print(json.dumps({
        "ok": True,
        "scope": scope,
        "recursive": recursive,
        "count": len(results),
        "scanned": scanned,
        "truncated": truncated,
        "items": results,
    }))
    return 0


if __name__ == "__main__":
    sys.exit(main())
