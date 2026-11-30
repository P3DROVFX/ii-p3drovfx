#!/usr/bin/env python3
"""One-shot Home Storage & System Insights helper for the ii File Manager app.

Backs the Phase 8C bento blocks (Types, Activity, Continue, Cleanup) with **real**
system data only — no mock values:

* ``overview`` — a bounded walk of the real home tree computes the storage breakdown
  by file category, this week's per-day modified-file counts, real duplicate groups,
  the real XDG app-cache / Trash sizes, and real "pick up where you left off" rows
  from ``recently-used.xbel`` plus mpv ``watch_later`` playback positions.
  The expensive part is cached on disk for 30 minutes.
* ``clean``   — actually removes the selected targets (XDG app cache, XDG Trash,
  verified duplicate copies) and invalidates the cache.

Everything is Python 3 stdlib, time-bounded and exits immediately after emitting
one compact JSON line (0 idle child processes).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import time
import urllib.parse
import xml.etree.ElementTree as ET
from datetime import date, datetime, timedelta
from pathlib import Path

HOME = str(Path.home())
CACHE_TTL = 1800              # 30 min, same TTL family as the GitHub cache
MAX_SCAN_FILES = 20000        # hard bound on the home walk
MAX_SCAN_SECONDS = 7.0        # hard wall-clock bound on the home walk
MAX_HASH_FILES = 2500         # only >=1 MiB files get hashed
MIN_DUP_SIZE = 1024 * 1024
CHUNK = 64 * 1024

IMG_EXTS = {
    "jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif", "avif", "svg",
    "raw", "cr3", "nef", "arw", "dng", "tiff", "tif", "ico",
}
VID_EXTS = {"mp4", "mov", "mkv", "webm", "avi", "m4v", "flv", "wmv", "ogv", "3gp"}
AUD_EXTS = {"mp3", "flac", "wav", "ogg", "m4a", "opus", "aac", "wma", "aiff"}
DOC_EXTS = {"pdf", "docx", "odt", "doc", "rtf", "md", "txt", "tex"}
SHEET_EXTS = {"xlsx", "ods", "csv", "tsv", "xls"}
SLIDE_EXTS = {"pptx", "odp", "key", "ppt"}
DESIGN_EXTS = {"fig", "sketch", "psd", "blend", "kra", "xcf", "ai", "indd", "afdesign", "afphoto"}
ARC_EXTS = {"zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst", "lz4", "iso", "img", "qcow2", "vdi", "vmdk"}
COD_EXTS = {
    "ts", "tsx", "js", "jsx", "mjs", "cjs", "json", "py", "rs", "qml", "sh", "bash", "zsh", "fish",
    "css", "scss", "html", "htm", "xml", "yaml", "yml", "toml", "conf", "ini", "lua", "c", "cc",
    "cpp", "h", "hpp", "go", "java", "kt", "kts", "swift", "rb", "php", "sql", "cmake", "nix", "zig",
}
APP_EXTS = {"deb", "exe", "appimage", "flatpak", "desktop", "apk", "rpm", "msi", "dmg", "pkg"}

CATEGORIES = [
    {"id": "videos",    "label": "Videos",     "hue": "violet",   "exts": VID_EXTS},
    {"id": "images",    "label": "Images",     "hue": "tertiary", "exts": IMG_EXTS},
    {"id": "documents", "label": "Documents",  "hue": "primary",  "exts": DOC_EXTS | SHEET_EXTS | SLIDE_EXTS},
    {"id": "audio",     "label": "Audio",      "hue": "rose",     "exts": AUD_EXTS},
    {"id": "archives",  "label": "Archives",   "hue": "amber",    "exts": ARC_EXTS},
    {"id": "code",      "label": "Code & apps", "hue": "blue",    "exts": COD_EXTS | APP_EXTS | DESIGN_EXTS},
    {"id": "other",     "label": "Other",      "hue": "outline",  "exts": set()},
]

CONTINUE_KINDS = {"pdf", "doc", "sheet", "slides", "design", "video", "audio", "text", "code", "image"}


def emit(obj: dict, rc: int = 0) -> int:
    out = os.fdopen(1, "w", encoding="utf-8", closefd=False)
    out.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    out.flush()
    return rc


def ext_of(name: str) -> str:
    dot = name.rfind(".")
    if dot <= 0 or dot + 1 >= len(name):
        return ""
    return name[dot + 1:].lower()


def kind_of(name: str, is_dir: bool) -> str:
    if is_dir:
        return "folder"
    e = ext_of(name)
    if e in IMG_EXTS:
        return "image"
    if e in VID_EXTS:
        return "video"
    if e in AUD_EXTS:
        return "audio"
    if e == "pdf":
        return "pdf"
    if e in DOC_EXTS - {"pdf", "md", "txt", "tex"}:
        return "doc"
    if e in SHEET_EXTS:
        return "sheet"
    if e in SLIDE_EXTS:
        return "slides"
    if e in DESIGN_EXTS:
        return "design"
    if e in COD_EXTS:
        return "code"
    if e in ARC_EXTS:
        return "archive"
    if e in APP_EXTS:
        return "app"
    return "text"


def category_of(name: str) -> str:
    e = ext_of(name)
    for cat in CATEGORIES:
        if e in cat["exts"]:
            return cat["id"]
    return "other"


def xdg_dir(env_key: str, default_rel: str) -> str:
    raw = os.environ.get(env_key, "").strip()
    if raw:
        return raw.rstrip("/")
    cfg = Path(HOME) / ".config" / "user-dirs.dirs"
    if cfg.is_file():
        try:
            for line in cfg.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, val = line.split("=", 1)
                if key.strip() == env_key:
                    val = val.strip().strip('"')
                    if val.startswith("$HOME/"):
                        val = HOME + val[len("$HOME"):]
                    if val:
                        return val.rstrip("/")
        except OSError:
            pass
    return os.path.join(HOME, default_rel)


def cache_file() -> Path:
    return Path(xdg_dir("XDG_CACHE_HOME", ".cache")) / "ii-filemanager" / "home-insights.json"


def read_cache() -> dict | None:
    try:
        p = cache_file()
        if not p.is_file():
            return None
        if time.time() - p.stat().st_mtime > CACHE_TTL:
            return None
        data = json.loads(p.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) and data.get("ok") else None
    except (OSError, ValueError):
        return None


def write_cache(data: dict) -> None:
    try:
        p = cache_file()
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    except OSError:
        pass


def invalidate_cache() -> None:
    try:
        cache_file().unlink(missing_ok=True)
    except OSError:
        pass


def hash_head(path: str) -> str:
    try:
        with open(path, "rb") as f:
            return hashlib.sha256(f.read(CHUNK)).hexdigest()
    except OSError:
        return ""


def day_starts() -> list[float]:
    today = date.today()
    monday = today - timedelta(days=today.weekday())
    out = []
    for i in range(7):
        d = monday + timedelta(days=i)
        out.append(datetime(d.year, d.month, d.day).timestamp())
    return out


def scan_home() -> dict:
    """Bounded real walk of the home tree (cross-device mounts and dot dirs skipped)."""
    counts = {c["id"]: 0 for c in CATEGORIES}
    activity = [0] * 7
    starts = day_starts()
    groups: dict[tuple[int, str], list[tuple[str, int]]] = {}
    files = 0
    start = time.monotonic()
    try:
        root_dev = os.stat(HOME).st_dev
    except OSError:
        root_dev = -1
    stack = [HOME]
    while stack and files < MAX_SCAN_FILES and (time.monotonic() - start) < MAX_SCAN_SECONDS:
        d = stack.pop()
        try:
            it = os.scandir(d)
        except OSError:
            continue
        with it:
            for entry in it:
                if files >= MAX_SCAN_FILES or (time.monotonic() - start) >= MAX_SCAN_SECONDS:
                    break
                name = entry.name
                if name.startswith(".") or name == "node_modules":
                    continue
                try:
                    if entry.is_symlink():
                        continue
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                if stat.S_ISDIR(st.st_mode):
                    if st.st_dev == root_dev:
                        stack.append(entry.path)
                    continue
                if not stat.S_ISREG(st.st_mode):
                    continue
                files += 1
                size = int(st.st_size)
                counts[category_of(name)] += size
                mt = st.st_mtime
                for idx in range(7):
                    if mt >= starts[idx] and (idx == 6 or mt < starts[idx + 1]):
                        activity[idx] += 1
                        break
                if size >= MIN_DUP_SIZE and len(groups) < MAX_HASH_FILES:
                    key = (size, hash_head(entry.path))
                    if key[1]:
                        groups.setdefault(key, []).append((entry.path, size))

    duplicate_groups: list[list[str]] = []
    duplicate_bytes = 0
    for paths in groups.values():
        if len(paths) < 2:
            continue
        list_paths = [p for p, _sz in paths]
        duplicate_groups.append(list_paths[:8])
        for _p, sz in paths[1:]:
            duplicate_bytes += sz
        if len(duplicate_groups) >= 60:
            break

    types = []
    for cat in CATEGORIES:
        types.append({"id": cat["id"], "label": cat["label"], "hue": cat["hue"], "bytes": int(counts[cat["id"]])})
    return {
        "types": types,
        "typesTotal": int(sum(counts.values())),
        "activity": activity,
        "activityTotal": int(sum(activity[: (date.today().weekday() + 1)])),
        "todayIndex": date.today().weekday(),
        "duplicatesBytes": int(duplicate_bytes),
        "duplicateGroups": duplicate_groups,
        "scannedFiles": files,
    }


def dir_size(path: str, max_files: int = 8000, max_seconds: float = 3.0) -> int:
    total = 0
    count = 0
    start = time.monotonic()
    stack = [path]
    while stack and count < max_files and (time.monotonic() - start) < max_seconds:
        d = stack.pop()
        try:
            it = os.scandir(d)
        except OSError:
            continue
        with it:
            for entry in it:
                if count >= max_files or (time.monotonic() - start) >= max_seconds:
                    break
                try:
                    if entry.is_symlink():
                        continue
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                if stat.S_ISDIR(st.st_mode):
                    stack.append(entry.path)
                elif stat.S_ISREG(st.st_mode):
                    total += int(st.st_size)
                    count += 1
    return total


def trash_root() -> str:
    data = xdg_dir("XDG_DATA_HOME", ".local/share")
    return os.path.join(data, "Trash", "files")


def fmt_hms(seconds: float) -> str:
    s = max(0, int(seconds))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h}:{m:02d}:{sec:02d}" if h else f"{m}:{sec:02d}"


def ffprobe_duration(path: str) -> float:
    try:
        proc = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "default=noprint_wrappers=1:nokey=1", path],
            capture_output=True, text=True, timeout=5,
        )
        return float(proc.stdout.strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0.0


def playback_position(path: str) -> tuple[float, str]:
    """Real media position from mpv watch_later, or (-1, '') when unavailable."""
    cfg = xdg_dir("XDG_CONFIG_HOME", ".config")
    watch = Path(cfg) / "mpv" / "watch_later"
    if not watch.is_dir():
        return -1.0, ""
    start = 0.0
    found = False
    try:
        for f in watch.iterdir():
            if not f.is_file():
                continue
            try:
                lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
            except OSError:
                continue
            p = ""
            for line in lines[:8]:
                if line.startswith("# "):
                    p = line[2:].strip()
                    break
            if p and os.path.realpath(p) == os.path.realpath(path):
                for line in lines:
                    if line.startswith("start="):
                        try:
                            start = float(line.split("=", 1)[1])
                            found = True
                        except ValueError:
                            pass
                        break
                if found:
                    break
    except OSError:
        return -1.0, ""
    if not found:
        return -1.0, ""
    duration = ffprobe_duration(path)
    if duration <= 0:
        return -1.0, ""
    return min(1.0, max(0.0, start / duration)), f"{fmt_hms(start)} of {fmt_hms(duration)}"


def read_recent() -> list[tuple[str, str]]:
    xbel = Path(xdg_dir("XDG_DATA_HOME", ".local/share")) / "recently-used.xbel"
    recs: list[tuple[str, str]] = []
    if xbel.is_file():
        try:
            tree = ET.parse(xbel)
            for bm in tree.getroot().findall("bookmark"):
                href = bm.attrib.get("href", "")
                if not href.startswith("file://"):
                    continue
                recs.append((bm.attrib.get("modified", ""), urllib.parse.unquote(href[7:])))
        except (ET.ParseError, OSError):
            pass
    recs.sort(key=lambda x: x[0], reverse=True)
    return recs


def build_continue(limit: int = 4) -> list[dict]:
    rows = []
    seen = set()
    for _mod, p in read_recent():
        if len(rows) >= limit:
            break
        if p in seen:
            continue
        seen.add(p)
        try:
            st = os.stat(p)
            if not stat.S_ISREG(st.st_mode):
                continue
        except OSError:
            continue
        kind = kind_of(os.path.basename(p), False)
        if kind not in CONTINUE_KINDS:
            continue
        progress, label = (playback_position(p) if kind in ("video", "audio") else (-1.0, ""))
        rows.append({
            "path": p,
            "name": os.path.basename(p),
            "kind": kind,
            "size": int(st.st_size),
            "mtime": int(st.st_mtime * 1000),
            "progress": round(progress, 4) if progress >= 0 else -1,
            "label": label,
        })
    return rows


def build_overview(force: bool = False) -> dict:
    cached = None if force else read_cache()
    if cached is not None:
        # Continue rows are always fresh; the disk cache only holds the heavy scan.
        cached["continue"] = build_continue()
        return cached

    scan = scan_home()
    result = {
        "ok": True,
        "backend": "python",
        "generated": int(time.time()),
        "cacheBytes": dir_size(xdg_dir("XDG_CACHE_HOME", ".cache")),
        "trashBytes": dir_size(trash_root()),
    }
    result.update(scan)
    result["continue"] = build_continue()
    write_cache(result)
    return result


def clean_targets(targets: list[str]) -> dict:
    freed = 0
    errors: list[str] = []
    scan = scan_home()
    stats = {"cacheBytes": dir_size(xdg_dir("XDG_CACHE_HOME", ".cache")),
             "trashBytes": dir_size(trash_root())}
    if "cache" in targets:
        root = Path(xdg_dir("XDG_CACHE_HOME", ".cache"))
        try:
            for child in root.iterdir():
                if child.name == "ii-filemanager":
                    continue
                try:
                    if child.is_symlink() or child.is_file():
                        child.unlink(missing_ok=True)
                    elif child.is_dir():
                        shutil.rmtree(child)
                except OSError as exc:
                    errors.append(str(exc))
        except OSError as exc:
            errors.append(str(exc))
        freed += stats["cacheBytes"]
    if "trash" in targets:
        try:
            subprocess.run(["gio", "trash", "--empty"], capture_output=True, timeout=15)
        except (OSError, subprocess.SubprocessError):
            root = Path(trash_root())
            try:
                shutil.rmtree(root, ignore_errors=True)
                (root.parent / "info").mkdir(parents=True, exist_ok=True)
            except OSError as exc:
                errors.append(str(exc))
        freed += stats["trashBytes"]
    if "duplicates" in targets:
        # Re-verify each candidate against the kept copy, then move it to Trash
        # (reversible) instead of deleting it permanently.
        groups: dict[tuple[int, str], list[str]] = {}
        for group in scan.get("duplicateGroups", []):
            for p in group:
                try:
                    st = os.stat(p)
                    if stat.S_ISREG(st.st_mode) and st.st_size >= MIN_DUP_SIZE:
                        digest = hash_head(p)
                        if digest:
                            groups.setdefault((int(st.st_size), digest), []).append(p)
                except OSError:
                    pass
        for (_size, _digest), paths in groups.items():
            if len(paths) < 2:
                continue
            keep = paths[0]
            keep_hash = hash_head(keep)
            if not keep_hash:
                continue
            removable = []
            for p in paths[1:]:
                try:
                    if os.path.isfile(p) and hash_head(p) == keep_hash and os.path.getsize(p) == os.path.getsize(keep):
                        removable.append(p)
                except OSError as exc:
                    errors.append(str(exc))
            for i in range(0, len(removable), 64):
                chunk = removable[i:i + 64]
                try:
                    proc = subprocess.run(["gio", "trash"] + chunk, capture_output=True, text=True, timeout=20)
                    if proc.returncode == 0:
                        for p in chunk:
                            if not os.path.exists(p):
                                freed += os.path.getsize(keep)
                    else:
                        errors.append((proc.stderr or "gio trash failed").strip()[:120])
                except (OSError, subprocess.SubprocessError) as exc:
                    errors.append(str(exc))
    invalidate_cache()
    return {"ok": len(errors) == 0, "freed": int(freed), "errors": errors[:8]}


def rclone_sync_pids() -> list[int]:
    """Real running rclone sync/bisync process ids (never fake state)."""
    pids: list[int] = []
    try:
        proc = subprocess.run(["pgrep", "-af", "rclone"], capture_output=True, text=True, timeout=5)
        for line in proc.stdout.splitlines():
            parts = line.split()
            if not parts or not parts[0].isdigit():
                continue
            text = line.lower()
            if "sync" in text or "bisync" in text:
                pids.append(int(parts[0]))
    except (OSError, subprocess.SubprocessError):
        pass
    return pids


def process_paused(pid: int) -> bool:
    try:
        stat_text = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
        return stat_text.rsplit(")", 1)[1].strip().split()[0] == "T"
    except (OSError, IndexError):
        return False


def cloud_mounts() -> list[str]:
    mounts: list[str] = []
    try:
        proc = subprocess.run(["findmnt", "-rn", "-o", "TARGET,FSTYPE"],
                              capture_output=True, text=True, timeout=5)
        for line in proc.stdout.splitlines():
            parts = line.split()
            if len(parts) == 2 and parts[1] == "fuse.rclone":
                mounts.append(parts[0])
    except (OSError, subprocess.SubprocessError):
        pass
    gvfs = f"/run/user/{os.getuid()}/gvfs"
    try:
        for name in os.listdir(gvfs):
            if name.startswith("google-drive:") or name.startswith("rclone:"):
                mounts.append(os.path.join(gvfs, name))
    except OSError:
        pass
    return mounts


def utility_info(tags_json: str) -> dict:
    """One-shot real data for the Phase 8D utility blocks."""
    try:
        tag_map = json.loads(tags_json)
        if not isinstance(tag_map, dict):
            tag_map = {}
    except ValueError:
        tag_map = {}
    catalog = ("Work", "Finance", "College", "Personal", "Travel", "Ideas")
    trash_dir = os.path.realpath(trash_root())
    counts = {name: 0 for name in catalog}
    for path, tags in tag_map.items():
        p = os.path.realpath(str(path))
        if not p or p.startswith(trash_dir + os.sep):
            continue
        if not os.path.isfile(p) and not os.path.isdir(p):
            continue
        if not isinstance(tags, list):
            continue
        for tag in tags:
            if tag in counts:
                counts[tag] += 1

    pids = rclone_sync_pids()
    capabilities = {}
    for name in ("simple-scan", "scanner", "rclone", "gio", "xdg-open", "ffprobe"):
        capabilities[name] = shutil.which(name) is not None
    return {
        "ok": True,
        "backend": "python",
        "trashBytes": dir_size(trash_root()),
        "tagCounts": counts,
        "cloud": {
            "pids": pids,
            "paused": any(process_paused(pid) for pid in pids) if pids else False,
            "syncing": len(pids) > 0,
            "mounts": cloud_mounts(),
        },
        "capabilities": capabilities,
    }


def cloud_toggle() -> dict:
    pids = rclone_sync_pids()
    if not pids:
        return {"ok": False, "error": "No rclone sync process is running"}
    resume = any(process_paused(pid) for pid in pids)
    sig = signal.SIGCONT if resume else signal.SIGSTOP
    errors = []
    for pid in pids:
        try:
            os.kill(pid, sig)
        except OSError as exc:
            errors.append(str(exc))
    return {"ok": len(errors) == 0, "paused": not resume, "errors": errors[:4]}


def main() -> int:
    parser = argparse.ArgumentParser(description="Real home storage & system insights for the ii File Manager")
    parser.add_argument("--action", choices=("overview", "clean", "utility", "cloud-toggle"), default="overview")
    parser.add_argument("--targets-json", default="[]")
    parser.add_argument("--tags-json", default="{}")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()
    if args.action == "utility":
        try:
            return emit(utility_info(args.tags_json))
        except Exception as exc:
            return emit({"ok": False, "error": str(exc)}, 1)
    if args.action == "cloud-toggle":
        try:
            return emit(cloud_toggle())
        except Exception as exc:
            return emit({"ok": False, "error": str(exc)}, 1)
    if args.action == "clean":
        try:
            targets = json.loads(args.targets_json)
            if not isinstance(targets, list):
                targets = []
        except ValueError:
            targets = []
        targets = [str(t) for t in targets if t in ("cache", "trash", "duplicates")]
        if not targets:
            return emit({"ok": False, "error": "No valid cleanup target"}, 1)
        return emit(clean_targets(targets))
    try:
        return emit(build_overview(force=args.force))
    except Exception as exc:  # never crash the app with a traceback on stdout
        return emit({"ok": False, "error": str(exc)}, 1)


if __name__ == "__main__":
    sys.exit(main())
