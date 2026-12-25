#!/usr/bin/env python3
"""Video library helper for ii Video.

Reuses scan_gallery.py for cache directory, file naming, extension sets, and XDG dir resolution.
All paths are passed via argv or stdin, never through a shell string.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
import unicodedata
from pathlib import Path
from urllib.parse import quote

GALLERY_DIR = str(Path(__file__).resolve().parent.parent / "gallery")
if GALLERY_DIR not in sys.path:
    sys.path.insert(0, GALLERY_DIR)

import scan_gallery  # noqa: E402

OWN_CACHE_RE = re.compile(r"^[0-9a-f]{40}\.jpg(\.meta)?$")
PRUNE_STAMP_NAME = ".ii-video-prune-stamp"
SUBTITLE_EXTS = ("*.srt", "*.ass", "*.ssa", "*.vtt", "*.sub", "*.idx", "*.sup")
AUDIO_EXTS = ("*.mka", "*.mp3", "*.flac", "*.wav", "*.ogg", "*.opus", "*.m4a", "*.aac", "*.ac3", "*.dts", "*.eac3")
NAT_TOKEN_RE = re.compile(r"(\d+)|(\D+)")


def cache_dir() -> str:
    d = os.path.join(
        os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
        "quickshell", "gallery_thumbs",
    )
    os.makedirs(d, exist_ok=True)
    return d


def _norm_text(s: str) -> str:
    nfd = unicodedata.normalize("NFD", str(s or ""))
    return "".join(ch for ch in nfd if unicodedata.category(ch) != "Mn").lower()


def natural_sort_key(s: str):
    normed = _norm_text(s)
    key = []
    for m in NAT_TOKEN_RE.finditer(normed):
        if m.group(1) is not None:
            raw = m.group(1)
            key.append((0, int(raw), len(raw)))
        else:
            key.append((1, m.group(2), 0))
    return key


def _default_videos_dir(xdg_dirs: dict) -> str:
    v = xdg_dirs.get("XDG_VIDEOS_DIR", "")
    if v and os.path.isdir(v):
        return v
    return scan_gallery.expand_path("~/Videos")


def _resolve_folders(folders_json: str, xdg_dirs: dict) -> list[str]:
    raw_list = []
    if folders_json:
        try:
            parsed = json.loads(folders_json)
            if isinstance(parsed, list):
                raw_list = parsed
        except Exception:
            pass
    if not raw_list:
        raw_list = [_default_videos_dir(xdg_dirs)]
    out = []
    seen = set()
    for item in raw_list:
        raw = item.get("path", "") if isinstance(item, dict) else str(item)
        raw = raw.strip()
        if not raw:
            continue
        resolved = scan_gallery.resolve_folder_path(raw, xdg_dirs)
        if resolved not in seen:
            seen.add(resolved)
            out.append(resolved)
    return out


def _read_video_meta(thumb_path: str) -> tuple[int, int, int]:
    meta_path = thumb_path + ".meta"
    if not os.path.isfile(meta_path):
        return 0, 0, 0
    try:
        parts = Path(meta_path).read_text(encoding="utf-8").strip().split(",")
        if len(parts) >= 3:
            return int(parts[0]), int(parts[1]), int(parts[2])
    except Exception:
        pass
    return 0, 0, 0


def _make_item(full_path: str, name: str, st, folder: str, cdir: str) -> dict:
    dot = name.rfind(".")
    stem = name[:dot] if dot > 0 else name
    title = stem.replace("_", " ").replace("-", " ").strip() or name
    tp = scan_gallery.media_thumb_path(full_path, st.st_mtime, cdir)
    thumb = tp if os.path.isfile(tp) else ""
    dur, w, h = _read_video_meta(tp)
    return {
        "path": full_path,
        "title": title,
        "folder": folder,
        "mtime": int(st.st_mtime * 1000),
        "size": int(st.st_size),
        "dur": dur,
        "w": w,
        "h": h,
        "thumb": thumb,
    }


def _collect_dir_mtimes(roots: list[str]) -> dict[str, int]:
    mtimes: dict[str, int] = {}
    for root in roots:
        if not os.path.isdir(root):
            continue
        try:
            mtimes[root] = int(os.stat(root).st_mtime * 1000)
        except OSError:
            continue
        stack = [root]
        visited = set()
        while stack:
            dirpath = stack.pop()
            real = os.path.realpath(dirpath)
            if real in visited:
                continue
            visited.add(real)
            try:
                with os.scandir(dirpath) as it:
                    for entry in it:
                        if entry.name.startswith(".") or entry.name in scan_gallery.SKIP_DIRS:
                            continue
                        try:
                            if entry.is_dir(follow_symlinks=True):
                                if any(os.path.exists(os.path.join(entry.path, m)) for m in scan_gallery.REPO_OR_THEME_MARKERS):
                                    continue
                                mtimes[entry.path] = int(entry.stat(follow_symlinks=True).st_mtime * 1000)
                                stack.append(entry.path)
                        except OSError:
                            continue
            except OSError:
                continue
    return mtimes


def cmd_scan(args) -> int:
    xdg_dirs = scan_gallery.load_xdg_user_dirs()
    roots = _resolve_folders(args.folders_json, xdg_dirs)
    current_mtimes = _collect_dir_mtimes(roots)

    if args.check_mtimes:
        try:
            prev = json.loads(args.check_mtimes)
            if isinstance(prev, dict) and prev == current_mtimes:
                print(json.dumps({"unchanged": True, "folderMtimes": current_mtimes}))
                return 0
        except Exception:
            pass

    cdir = cache_dir()
    items = []
    seen_paths = set()
    max_items = max(1, min(5000, int(args.max_items or 5000)))

    for abs_root in roots:
        if not os.path.isdir(abs_root):
            continue
        stack = [abs_root]
        visited = set()
        while stack:
            dirpath = stack.pop()
            real = os.path.realpath(dirpath)
            if real in visited:
                continue
            visited.add(real)
            if dirpath != abs_root:
                if any(os.path.exists(os.path.join(dirpath, m)) for m in scan_gallery.REPO_OR_THEME_MARKERS):
                    continue
            try:
                with os.scandir(dirpath) as it:
                    for entry in it:
                        name = entry.name
                        if name.startswith("."):
                            continue
                        try:
                            if entry.is_dir(follow_symlinks=True):
                                if name not in scan_gallery.SKIP_DIRS:
                                    stack.append(entry.path)
                                continue
                            if not entry.is_file(follow_symlinks=True):
                                continue
                        except OSError:
                            continue
                        dot = name.rfind(".")
                        if dot <= 0:
                            continue
                        ext = name[dot:].lower()
                        if ext not in scan_gallery.VIDEO_EXTS:
                            continue
                        full_path = entry.path
                        if full_path in seen_paths:
                            continue
                        try:
                            st = entry.stat(follow_symlinks=True)
                        except OSError:
                            continue
                        if st.st_size <= 0:
                            continue
                        seen_paths.add(full_path)
                        items.append(_make_item(full_path, name, st, dirpath, cdir))
            except OSError:
                continue

    items.sort(key=lambda x: x["mtime"], reverse=True)
    total_count = len(items)
    truncated = total_count > max_items
    if truncated:
        items = items[:max_items]

    if args.format == "ndjson":
        for it in items:
            print(json.dumps(it, ensure_ascii=False, separators=(",", ":")))
    else:
        print(json.dumps({
            "items": items,
            "folders": roots,
            "folderMtimes": current_mtimes,
            "totalCount": total_count,
            "truncated": truncated,
        }, ensure_ascii=False, separators=(",", ":")))
    return 0


def _expand_dir(dirpath: str, cdir: str, remaining: int) -> list[dict]:
    """Expand one directory to videos in natural order.

    Only recurse into subfolders if the directory itself has no video files.
    """
    direct = []
    try:
        with os.scandir(dirpath) as it:
            for entry in it:
                name = entry.name
                if name.startswith("."):
                    continue
                try:
                    if not entry.is_file(follow_symlinks=True):
                        continue
                except OSError:
                    continue
                dot = name.rfind(".")
                if dot <= 0 or name[dot:].lower() not in scan_gallery.VIDEO_EXTS:
                    continue
                try:
                    st = entry.stat(follow_symlinks=True)
                except OSError:
                    continue
                if st.st_size <= 0:
                    continue
                direct.append(_make_item(entry.path, name, st, dirpath, cdir))
    except OSError:
        return []

    if direct:
        direct.sort(key=lambda x: natural_sort_key(os.path.basename(x["path"])))
        return direct[:remaining]

    nested = []
    stack = [dirpath]
    visited = set()
    while stack and len(nested) < remaining * 2:
        cur = stack.pop()
        real = os.path.realpath(cur)
        if real in visited:
            continue
        visited.add(real)
        if cur != dirpath and any(os.path.exists(os.path.join(cur, m)) for m in scan_gallery.REPO_OR_THEME_MARKERS):
            continue
        try:
            with os.scandir(cur) as it:
                for entry in it:
                    name = entry.name
                    if name.startswith("."):
                        continue
                    try:
                        if entry.is_dir(follow_symlinks=True):
                            if name not in scan_gallery.SKIP_DIRS:
                                stack.append(entry.path)
                            continue
                        if not entry.is_file(follow_symlinks=True):
                            continue
                    except OSError:
                        continue
                    dot = name.rfind(".")
                    if dot <= 0 or name[dot:].lower() not in scan_gallery.VIDEO_EXTS:
                        continue
                    try:
                        st = entry.stat(follow_symlinks=True)
                    except OSError:
                        continue
                    if st.st_size <= 0:
                        continue
                    nested.append(_make_item(entry.path, name, st, cur, cdir))
        except OSError:
            continue

    nested.sort(key=lambda x: natural_sort_key(os.path.relpath(x["path"], dirpath)))
    return nested[:remaining]


def cmd_expand(args) -> int:
    cdir = cache_dir()
    max_items = max(1, min(5000, int(args.max_items or 500)))
    items = []
    seen = set()
    had_dirs = False
    empty_dirs = []
    url_re = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*://")

    for raw in args.paths:
        if len(items) >= max_items:
            break
        s = str(raw or "").strip()
        if not s:
            continue
        if url_re.match(s) and not s.startswith("file://"):
            if s not in seen:
                seen.add(s)
                items.append({"path": s})
            continue
        p = scan_gallery.expand_path(s)
        if os.path.isdir(p):
            had_dirs = True
            expanded = _expand_dir(p, cdir, max_items - len(items))
            if not expanded:
                empty_dirs.append(p)
            else:
                for it in expanded:
                    if it["path"] not in seen:
                        seen.add(it["path"])
                        items.append(it)
        elif os.path.exists(p):
            if p not in seen:
                seen.add(p)
                try:
                    st = os.stat(p)
                    items.append(_make_item(p, os.path.basename(p), st, os.path.dirname(p), cdir))
                except OSError:
                    items.append({"path": p})

    print(json.dumps({
        "ok": True,
        "items": items[:max_items],
        "hadDirs": had_dirs,
        "emptyDirs": empty_dirs,
    }, ensure_ascii=False, separators=(",", ":")))
    return 0


def cmd_siblings(args) -> int:
    target = scan_gallery.expand_path(args.path)
    parent = target if os.path.isdir(target) else os.path.dirname(target)
    if not parent or not os.path.isdir(parent):
        print(json.dumps({"ok": False, "items": []}))
        return 1

    cdir = cache_dir()
    items = []
    try:
        with os.scandir(parent) as it:
            for entry in it:
                name = entry.name
                if name.startswith(".") and entry.path != target:
                    continue
                try:
                    if not entry.is_file(follow_symlinks=True):
                        continue
                except OSError:
                    continue
                dot = name.rfind(".")
                if dot <= 0:
                    continue
                ext = name[dot:].lower()
                if ext not in scan_gallery.VIDEO_EXTS:
                    continue
                try:
                    st = entry.stat(follow_symlinks=True)
                except OSError:
                    continue
                if st.st_size <= 0 and entry.path != target:
                    continue
                items.append(_make_item(entry.path, name, st, parent, cdir))
    except OSError:
        print(json.dumps({"ok": False, "items": []}))
        return 1

    items.sort(key=lambda x: natural_sort_key(os.path.basename(x["path"])))
    print(json.dumps({"ok": True, "dir": parent, "items": items}, ensure_ascii=False, separators=(",", ":")))
    return 0


def _probe_video(path: str) -> tuple[float, int, int]:
    dur = 0.0
    w = 0
    h = 0
    if not shutil.which("ffprobe"):
        return dur, w, h
    try:
        probe = subprocess.run(
            [
                "ffprobe", "-v", "error",
                "-select_streams", "v:0",
                "-show_entries", "stream=width,height:format=duration",
                "-of", "json", path,
            ],
            capture_output=True, text=True, timeout=8,
        )
        if probe.returncode == 0 and probe.stdout:
            data = json.loads(probe.stdout)
            streams = data.get("streams") or []
            if streams:
                w = int(streams[0].get("width") or 0)
                h = int(streams[0].get("height") or 0)
            fmt = data.get("format") or {}
            if fmt.get("duration"):
                dur = max(0.0, float(fmt["duration"]))
    except Exception:
        pass
    return dur, w, h


def _make_video_thumb(path: str, cdir: str) -> dict:
    if not os.path.isfile(path):
        return {"ok": False, "path": path, "thumb": "", "dur": 0, "w": 0, "h": 0}
    try:
        st = os.stat(path)
    except OSError:
        return {"ok": False, "path": path, "thumb": "", "dur": 0, "w": 0, "h": 0}

    out_path = scan_gallery.video_thumb_path(path, st.st_mtime, cdir)
    dur_i, w, h = _read_video_meta(out_path)
    dur_f = float(dur_i)

    need_probe = (dur_i == 0 and w == 0 and h == 0)
    if need_probe or not os.path.isfile(out_path):
        pdur, pw, ph = _probe_video(path)
        if pdur > 0 or pw > 0 or ph > 0:
            dur_f, w, h = pdur, pw, ph
            dur_i = max(0, int(round(dur_f)))

    if not os.path.isfile(out_path) and shutil.which("ffmpeg"):
        # Frame at 10% capped at 60 s instead of second 1 to avoid black intro frames.
        seek_sec = min(60.0, dur_f * 0.1) if dur_f > 0 else 1.0
        tmp_path = f"{out_path}.{os.getpid()}.part.jpg"
        try:
            res = subprocess.run(
                [
                    "ffmpeg", "-y", "-ss", f"{seek_sec:.3f}", "-i", path,
                    "-vframes", "1", "-vf", "scale=480:-2:force_original_aspect_ratio=decrease",
                    "-q:v", "4", tmp_path,
                ],
                capture_output=True, timeout=12,
            )
            if res.returncode == 0 and os.path.isfile(tmp_path) and os.path.getsize(tmp_path) > 0:
                os.replace(tmp_path, out_path)
            elif os.path.isfile(tmp_path):
                os.remove(tmp_path)
        except Exception:
            if os.path.isfile(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass

    if dur_i > 0 or w > 0 or h > 0:
        try:
            meta_tmp = f"{out_path}.{os.getpid()}.meta.tmp"
            with open(meta_tmp, "w", encoding="utf-8") as mf:
                mf.write(f"{dur_i},{w},{h}\n")
            os.replace(meta_tmp, out_path + ".meta")
        except OSError:
            pass

    ok = os.path.isfile(out_path)
    return {
        "ok": ok,
        "path": path,
        "thumb": out_path if ok else "",
        "dur": dur_i,
        "w": w,
        "h": h,
    }


def _iter_nul_paths(stream):
    buf = b""
    while True:
        chunk = stream.read(4096)
        if not chunk:
            break
        buf += chunk
        while True:
            idx = buf.find(b"\0")
            if idx < 0:
                break
            item = buf[:idx]
            buf = buf[idx + 1:]
            if item:
                yield item.decode("utf-8", "surrogateescape")
    if buf:
        yield buf.decode("utf-8", "surrogateescape")


def cmd_thumbs(args) -> int:
    cdir = args.out_dir or cache_dir()
    os.makedirs(cdir, exist_ok=True)
    for raw in _iter_nul_paths(sys.stdin.buffer):
        p = scan_gallery.expand_path(raw)
        result = _make_video_thumb(p, cdir)
        sys.stdout.write(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n")
        sys.stdout.flush()
    return 0


def cmd_prune(args) -> int:
    cdir = args.cache_dir or cache_dir()
    cap_bytes = max(0, int(float(args.max_mb) * 1024 * 1024))
    older_than = float(getattr(args, "if_older_than_sec", 0) or 0)
    if not os.path.isdir(cdir):
        print(json.dumps({"ok": True, "removed": 0, "freedBytes": 0, "remainingBytes": 0}))
        return 0

    stamp_path = os.path.join(cdir, PRUNE_STAMP_NAME)
    if older_than > 0 and os.path.isfile(stamp_path):
        try:
            age = time.time() - os.path.getmtime(stamp_path)
            if age < older_than:
                print(json.dumps({"ok": True, "skipped": True, "removed": 0, "freedBytes": 0, "remainingBytes": 0}))
                return 0
        except OSError:
            pass

    entries = []
    total = 0
    try:
        with os.scandir(cdir) as it:
            for entry in it:
                if not OWN_CACHE_RE.match(entry.name):
                    continue
                try:
                    if not entry.is_file(follow_symlinks=False):
                        continue
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                entries.append((st.st_mtime, st.st_size, entry.path))
                total += st.st_size
    except OSError:
        return 1

    entries.sort(key=lambda x: x[0])
    removed = 0
    freed = 0
    for _, size, fpath in entries:
        if total <= cap_bytes:
            break
        try:
            os.unlink(fpath)
            total -= size
            freed += size
            removed += 1
        except OSError:
            continue

    try:
        Path(stamp_path).touch()
    except OSError:
        pass

    print(json.dumps({
        "ok": True,
        "removed": removed,
        "freedBytes": freed,
        "remainingBytes": total,
    }))
    return 0


def _pick_dialog(mode: str, title: str) -> int:
    home = os.path.expanduser("~")
    if shutil.which("kdialog"):
        if mode == "folder":
            cmd = ["kdialog", "--getexistingdirectory", home, "--title", title]
        elif mode == "files":
            cmd = ["kdialog", "--getopenfilename", "--multiple", "--separate-output", home, "--title", title]
        elif mode == "subtitle":
            filt = " ".join(SUBTITLE_EXTS)
            cmd = ["kdialog", "--getopenfilename", home, f"{filt}|Subtitles", "--title", title]
        elif mode == "audio":
            filt = " ".join(AUDIO_EXTS)
            cmd = ["kdialog", "--getopenfilename", home, f"{filt}|Audio", "--title", title]
        else:
            cmd = ["kdialog", "--getopenfilename", home, "--title", title]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode == 0 and res.stdout.strip():
            sys.stdout.write(res.stdout)
            return 0
        return 1

    if shutil.which("zenity"):
        cmd = ["zenity", "--file-selection", f"--title={title}", f"--filename={home}/"]
        if mode == "folder":
            cmd.append("--directory")
        elif mode == "files":
            cmd.extend(["--multiple", "--separator=\n"])
        elif mode == "subtitle":
            cmd.append(f"--file-filter=Subtitles | {' '.join(SUBTITLE_EXTS)}")
        elif mode == "audio":
            cmd.append(f"--file-filter=Audio | {' '.join(AUDIO_EXTS)}")
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode == 0 and res.stdout.strip():
            sys.stdout.write(res.stdout)
            return 0
        return 1

    return 1


def cmd_trash(args) -> int:
    path = scan_gallery.expand_path(args.path)
    if not os.path.exists(path):
        print(json.dumps({"ok": False, "error": "not_found"}))
        return 1
    if shutil.which("gio"):
        res = subprocess.run(["gio", "trash", path], capture_output=True, text=True)
        if res.returncode == 0:
            print(json.dumps({"ok": True, "path": path}))
            return 0
    if shutil.which("trash-put"):
        res = subprocess.run(["trash-put", path], capture_output=True, text=True)
        if res.returncode == 0:
            print(json.dumps({"ok": True, "path": path}))
            return 0
    print(json.dumps({"ok": False, "error": "trash_failed"}))
    return 1


def cmd_reveal(args) -> int:
    path = scan_gallery.expand_path(args.path)
    if not os.path.exists(path):
        print(json.dumps({"ok": False, "error": "not_found"}))
        return 1
    file_uri = "file://" + quote(path, safe="/")
    if shutil.which("gdbus"):
        res = subprocess.run(
            [
                "gdbus", "call", "--session",
                "--dest", "org.freedesktop.FileManager1",
                "--object-path", "/org/freedesktop/FileManager1",
                "--method", "org.freedesktop.FileManager1.ShowItems",
                f"['{file_uri}']", "",
            ],
            capture_output=True, text=True, timeout=5,
        )
        if res.returncode == 0:
            print(json.dumps({"ok": True, "method": "dbus"}))
            return 0
    parent = path if os.path.isdir(path) else os.path.dirname(path)
    if shutil.which("xdg-open"):
        subprocess.Popen(["xdg-open", parent], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "method": "xdg-open"}))
        return 0
    print(json.dumps({"ok": False, "error": "reveal_failed"}))
    return 1


def main() -> int:
    parser = argparse.ArgumentParser(description="ii Video library helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_scan = sub.add_parser("scan")
    p_scan.add_argument("--folders-json", default="")
    p_scan.add_argument("--max-items", type=int, default=5000)
    p_scan.add_argument("--format", choices=("json", "ndjson"), default="json")
    p_scan.add_argument("--check-mtimes", default="")

    p_sib = sub.add_parser("siblings")
    p_sib.add_argument("--path", required=True)

    p_exp = sub.add_parser("expand")
    p_exp.add_argument("--max-items", type=int, default=500)
    p_exp.add_argument("paths", nargs="+")

    p_thumbs = sub.add_parser("thumbs")
    p_thumbs.add_argument("--out-dir", default="")

    p_prune = sub.add_parser("prune")
    p_prune.add_argument("--max-mb", type=float, default=200.0)
    p_prune.add_argument("--cache-dir", default="")
    p_prune.add_argument("--if-older-than-sec", type=float, default=0.0)

    for name, default_title in (
        ("pick-file", "Select video"),
        ("pick-files", "Select videos"),
        ("pick-folder", "Select folder"),
        ("pick-subtitle", "Select subtitle"),
        ("pick-audio", "Select audio track"),
    ):
        p = sub.add_parser(name)
        p.add_argument("--title", default=default_title)

    p_trash = sub.add_parser("trash")
    p_trash.add_argument("--path", required=True)

    p_reveal = sub.add_parser("reveal")
    p_reveal.add_argument("--path", required=True)

    args = parser.parse_args()
    if args.cmd == "scan":
        return cmd_scan(args)
    if args.cmd == "siblings":
        return cmd_siblings(args)
    if args.cmd == "expand":
        return cmd_expand(args)
    if args.cmd == "thumbs":
        return cmd_thumbs(args)
    if args.cmd == "prune":
        return cmd_prune(args)
    if args.cmd == "pick-file":
        return _pick_dialog("file", args.title)
    if args.cmd == "pick-files":
        return _pick_dialog("files", args.title)
    if args.cmd == "pick-folder":
        return _pick_dialog("folder", args.title)
    if args.cmd == "pick-subtitle":
        return _pick_dialog("subtitle", args.title)
    if args.cmd == "pick-audio":
        return _pick_dialog("audio", args.title)
    if args.cmd == "trash":
        return cmd_trash(args)
    if args.cmd == "reveal":
        return cmd_reveal(args)
    return 1


if __name__ == "__main__":
    sys.exit(main())
