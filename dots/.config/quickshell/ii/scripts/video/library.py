#!/usr/bin/env python3
"""Video library helper for ii Video.

Reuses scan_gallery.py for cache directory, file naming, extension sets, and XDG dir resolution.
All paths are passed via argv or stdin, never through a shell string.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import quote

GALLERY_DIR = str(Path(__file__).resolve().parent.parent / "gallery")
if GALLERY_DIR not in sys.path:
    sys.path.insert(0, GALLERY_DIR)

import scan_gallery  # noqa: E402

OWN_CACHE_RE = re.compile(r"^[0-9a-f]{40}\.jpg(\.meta)?$")
STALE_PART_RE = re.compile(r"^[0-9a-f]{40}\.jpg\.\d+\.part\.jpg(\.c\.jpg)?$")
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


def _read_video_meta(thumb_path: str) -> tuple[int, int, int, bool]:
    """Duration, width, height, and whether the thumbnail is a cover that came with the video."""
    try:
        parts = Path(thumb_path + ".meta").read_text(encoding="utf-8").strip().split(",")
        return int(parts[0]), int(parts[1]), int(parts[2]), parts[3:] == ["cover"]
    except (OSError, ValueError, IndexError):
        return 0, 0, 0, False


def _title(stem: str) -> str:
    """Same rule as titleFromStem in VideoUtils.js."""
    text = stem.replace("_", " ")
    if " " not in text.strip():
        if "." in text:
            text = re.sub(r"(?<!\d)\.|\.(?!\d)", " ", text)
        else:
            text = text.replace("-", " ")
    return " ".join(text.split())


def _make_item(full_path: str, name: str, st, folder: str, cdir: str) -> dict:
    dot = name.rfind(".")
    stem = name[:dot] if dot > 0 else name
    title = _title(stem) or name
    tp = _thumb_path(full_path, st.st_mtime, cdir)
    thumb = tp if os.path.isfile(tp) else ""
    dur, w, h, cover = _read_video_meta(tp)
    return {
        "path": full_path,
        "title": title,
        "folder": folder,
        "mtime": int(st.st_mtime * 1000),
        "size": int(st.st_size),
        "dur": dur,
        "w": w,
        "h": h,
        "cover": cover,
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
    folder_covers = {}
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
                        if ext in COVER_EXTS and name[:dot].lower() in FOLDER_COVERS:
                            folder_covers.setdefault(dirpath, entry.path)
                            continue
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
            "folderCovers": folder_covers,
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


def _thumb_path(path: str, mtime: float, cdir: str) -> str:
    # Not the Gallery's key: its thumbnails are the frame at second 1, often black, and know no covers.
    key = hashlib.sha1(f"ii-video-1:{path}:{int(mtime)}".encode("utf-8", "surrogateescape")).hexdigest()
    return os.path.join(cdir, f"{key}.jpg")


def _probe_video(path: str) -> tuple[float, int, int, list[dict]]:
    """Duration, picture size and the embedded covers of a video."""
    try:
        probe = subprocess.run(
            [
                "ffprobe", "-v", "error", "-select_streams", "v",
                "-show_entries", "stream=index,width,height:stream_disposition=attached_pic"
                                 ":stream_tags=filename:format=duration,probe_score",
                "-of", "json", path,
            ],
            capture_output=True, text=True, timeout=10,
        )
        data = json.loads(probe.stdout or "{}")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return 0.0, 0, 0, []
    fmt = data.get("format") or {}
    if int(fmt.get("probe_score") or 0) <= 25:
        return 0.0, 0, 0, []  # A guess: damaged videos are taken for hours of AC-3 sound.
    dur, w, h, covers = 0.0, 0, 0, []
    for stream in data.get("streams") or []:
        sw, sh = int(stream.get("width") or 0), int(stream.get("height") or 0)
        if (stream.get("disposition") or {}).get("attached_pic"):
            name = str((stream.get("tags") or {}).get("filename") or "").lower()
            covers.append({"index": stream["index"], "w": sw, "h": sh, "small": name.startswith("small_")})
        elif not w:
            w, h = sw, sh
    try:
        dur = max(0.0, float(fmt.get("duration") or 0))
    except ValueError:
        pass
    # Landscape covers fit the tiles best; "small_" ones are copies of another.
    covers.sort(key=lambda c: (c["small"], c["w"] < c["h"], -c["w"]))
    return dur, w, h, covers


def _run_ffmpeg(args: list[str], tmp_path: str) -> bytes | None:
    try:
        res = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", *args], capture_output=True, timeout=12)
    except (OSError, subprocess.TimeoutExpired):
        return None
    ok = res.returncode == 0 and os.path.isfile(tmp_path) and os.path.getsize(tmp_path) > 0
    return res.stdout if ok else None


def _save_cover(path: str, stream: str, w: int, h: int, tmp_path: str) -> bool:
    """A poster is shown whole over a blurred copy of itself: cropped to 16:9 it loses its title and faces."""
    if h > 0 and w / h >= 1.3:
        graph = f"[{stream}]scale=480:-2"
    else:
        graph = (f"[{stream}]split[a][b];[a]scale=480:270:force_original_aspect_ratio=increase,crop=480:270,"
                 "boxblur=18:2,eq=brightness=-0.10[bg];[b]scale=480:270:force_original_aspect_ratio=decrease[fg];"
                 "[bg][fg]overlay=(W-w)/2:(H-h)/2")
    only = ["-discard:v", "all", f"-discard:{stream[2:]}", "default"]  # the film itself is not decoded
    # Without -t the filters wait for a second picture and read the whole video.
    return _run_ffmpeg([*only, "-t", "0.1", "-i", path, "-filter_complex", graph, "-frames:v", "1", "-q:v", "3", tmp_path], tmp_path) is not None


def _sidecar_cover(path: str) -> str:
    stem = os.path.splitext(path)[0]
    for suffix in ("-thumb", "", "-poster", "-fanart"):
        for ext in COVER_EXTS:
            if os.path.isfile(stem + suffix + ext):
                return stem + suffix + ext
    return ""


def _frame_quality(gray: bytes) -> tuple[float, bool]:
    """Score of a tiny grey copy of a frame, and whether it shows something: not black, not a plain card."""
    if not gray:
        return 0.0, False
    mean = sum(gray) / len(gray)
    spread = (sum((g - mean) ** 2 for g in gray) / len(gray)) ** 0.5
    return spread + min(mean, 110) * 0.3, mean >= 34 and spread >= 16


def _save_frame(path: str, dur: float, tmp_path: str) -> bool:
    best = -1.0
    candidate = f"{tmp_path}.c.jpg"
    try:
        for share in (0.2, 0.35, 0.5, 0.1, 0.65) if dur > 0 else (0.0,):
            # Long videos: the nearest keyframe alone, instead of decoding up to an exact moment.
            quick = ["-skip_frame", "nokey", "-noaccurate_seek"] if dur >= 60 else []
            gray = _run_ffmpeg(
                [
                    "-threads", "1", *quick, "-ss", f"{dur * share:.3f}", "-i", path,
                    "-filter_complex", "[0:v:0]split[a][b];[a]scale=480:-2[big];[b]scale=32:18,format=gray[small]",
                    "-map", "[big]", "-frames:v", "1", "-q:v", "4", candidate,
                    "-map", "[small]", "-frames:v", "1", "-f", "rawvideo", "pipe:1",
                ], candidate)
            if gray is None:
                if best < 0:
                    break  # Unreadable here: other moments of the same file rarely do better, and each costs seconds.
                continue
            score, good = _frame_quality(gray)
            if score > best:
                best = score
                os.replace(candidate, tmp_path)
            if good:
                break
    finally:
        if os.path.isfile(candidate):
            os.remove(candidate)
    return best >= 0


def _make_video_thumb(path: str, cdir: str) -> dict:
    failed = {"ok": False, "path": path, "thumb": "", "dur": 0, "w": 0, "h": 0}
    try:
        st = os.stat(path)
    except OSError:
        return failed
    out_path = _thumb_path(path, st.st_mtime, cdir)
    dur, w, h, made = _read_video_meta(out_path)
    if not os.path.isfile(out_path):
        dur_f, w, h, covers = _probe_video(path)
        dur = int(round(dur_f))
        tmp_path = f"{out_path}.{os.getpid()}.part.jpg"
        try:
            sidecar = _sidecar_cover(path)
            made = bool(sidecar) and _save_cover(sidecar, "0:v:0", *_image_size(sidecar), tmp_path)
            for cover in covers:
                made = made or _save_cover(path, f"0:{cover['index']}", cover["w"], cover["h"], tmp_path)
            if made or _save_frame(path, dur_f, tmp_path):
                os.replace(tmp_path, out_path)
            meta_tmp = f"{out_path}.{os.getpid()}.meta.tmp"
            Path(meta_tmp).write_text(f"{dur},{w},{h}{',cover' if made else ''}\n", encoding="utf-8")
            os.replace(meta_tmp, out_path + ".meta")
        except OSError:
            pass
        finally:
            if os.path.isfile(tmp_path):
                os.remove(tmp_path)
    ok = os.path.isfile(out_path)
    return {"ok": ok, "path": path, "thumb": out_path if ok else "", "dur": dur, "w": w, "h": h, "cover": made}


def _image_size(path: str) -> tuple[int, int]:
    return scan_gallery.quick_image_size(path, os.path.splitext(path)[1].lower())


def _iter_nul_paths(stream):
    buf = b""
    while True:
        chunk = stream.read1(4096)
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
    """Paths come in while the app keeps stdin open; each result goes out as soon as it is ready."""
    cdir = args.out_dir or cache_dir()
    os.makedirs(cdir, exist_ok=True)
    os.nice(5)
    lock = threading.Lock()

    def work(raw: str) -> None:
        path = scan_gallery.expand_path(raw)
        try:
            result = _make_video_thumb(path, cdir)
        except Exception:
            result = {"ok": False, "path": path, "thumb": "", "dur": 0, "w": 0, "h": 0}
        with lock:
            print(json.dumps(result, ensure_ascii=False, separators=(",", ":")), flush=True)

    with ThreadPoolExecutor(max_workers=max(2, min(4, (os.cpu_count() or 4) // 2))) as pool:
        for raw in _iter_nul_paths(sys.stdin.buffer):
            pool.submit(work, raw)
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
                    # Left behind when the app closed in the middle of a thumbnail.
                    if STALE_PART_RE.match(entry.name) and time.time() - entry.stat().st_mtime > 3600:
                        os.unlink(entry.path)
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


COVER_EXTS = (".jpg", ".jpeg", ".png", ".webp")
FOLDER_COVERS = ("folder", "cover", "poster")
PICK_MODES = {
    "file": "Select video",
    "files": "Select videos",
    "folder": "Select folder",
    "playlist": "Select playlist",
    "subtitle": "Select subtitle",
    "audio": "Select audio track",
}
PORTAL_PICKER = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "portal_pick.py")


def _pick_dialog(mode: str, title: str, start: str = "") -> int:
    if not (start and os.path.isdir(start)):
        start = _default_videos_dir(scan_gallery.load_xdg_user_dirs())
    if not os.path.isdir(start):
        start = os.path.expanduser("~")
    filters = {
        "file": [("Videos", ["*" + e for e in sorted(scan_gallery.VIDEO_EXTS)])],
        "playlist": [("Playlists", ["*.m3u", "*.m3u8"])],
        "subtitle": [("Subtitles", SUBTITLE_EXTS)],
        "audio": [("Audio", AUDIO_EXTS)],
    }
    filters["files"] = filters["file"]
    chosen = filters.get(mode, [])

    # The portal answers with the file manager the user chose for the whole system.
    cmd = [sys.executable, PORTAL_PICKER, "--title", title, "--folder", start]
    if mode == "folder":
        cmd.append("--directory")
    elif mode == "files":
        cmd.append("--multiple")
    for name, globs in chosen:
        cmd += ["--filter", f"{name}|{';'.join(globs)}"]
    if chosen:
        cmd += ["--filter", "All files|*"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode == 0:
        sys.stdout.write(res.stdout)
        return 0
    # 1 is "cancelled", but also what Python returns when PyGObject is missing.
    if res.returncode == 1 and "Traceback" not in res.stderr:
        return 1

    if shutil.which("kdialog"):
        if mode == "folder":
            cmd = ["kdialog", "--getexistingdirectory", start]
        else:
            cmd = ["kdialog", "--getopenfilename"]
            if mode == "files":
                cmd += ["--multiple", "--separate-output"]
            cmd.append(start)
            if chosen:
                cmd.append("\n".join(f"{' '.join(globs)}|{name}" for name, globs in chosen + [("All files", ["*"])]))
        cmd += ["--title", title]
    elif shutil.which("zenity"):
        cmd = ["zenity", "--file-selection", f"--title={title}", f"--filename={start}/"]
        if mode == "folder":
            cmd.append("--directory")
        elif mode == "files":
            cmd += ["--multiple", "--separator=\n"]
        if chosen:
            cmd += [f"--file-filter={name} | {' '.join(globs)}" for name, globs in chosen + [("All files", ["*"])]]
    else:
        return 1
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode == 0 and res.stdout.strip():
        sys.stdout.write(res.stdout)
        return 0
    return 1


def _sink_icon(name: str, form_factor: str) -> str:
    if name.startswith("bluez_") or form_factor in ("headphone", "headset"):
        return "headphones"
    if "hdmi" in name.lower() or "DisplayPort" in name:
        return "tv"
    return "graphic_eq" if name == "easyeffects_sink" else "speaker"


def cmd_audio_outputs(_args) -> int:
    """The sound server's outputs, named as the shell's mixer names them, and whether they are plugged in."""
    def pactl(*args):
        res = subprocess.run(["pactl", *args], capture_output=True, text=True, timeout=5,
                             env={**os.environ, "LC_ALL": "C.UTF-8"})
        return res.stdout if res.returncode == 0 else ""

    out = []
    try:
        default = pactl("get-default-sink").strip()
        for sink in json.loads(pactl("-f", "json", "list", "sinks") or "[]"):
            props = sink.get("properties") or {}
            port = next((p for p in sink.get("ports") or [] if p.get("name") == sink.get("active_port")), {})
            name = sink.get("name", "")
            description = sink.get("description") or name
            out.append({
                "name": name,
                "label": props.get("node.nick") or description,
                "description": description,
                "icon": _sink_icon(name, props.get("device.form_factor") or props.get("device.form-factor") or ""),
                "plugged": port.get("availability") != "not available",
                "isDefault": name == default,
            })
    except (OSError, ValueError, subprocess.TimeoutExpired):
        out = []
    print(json.dumps(out))
    return 0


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

    for mode, default_title in PICK_MODES.items():
        p = sub.add_parser(f"pick-{mode}")
        p.add_argument("--title", default=default_title)
        p.add_argument("--start", default="")

    sub.add_parser("audio-outputs")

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
    if args.cmd.startswith("pick-"):
        return _pick_dialog(args.cmd[len("pick-"):], args.title, args.start)
    if args.cmd == "audio-outputs":
        return cmd_audio_outputs(args)
    if args.cmd == "trash":
        return cmd_trash(args)
    if args.cmd == "reveal":
        return cmd_reveal(args)
    return 1


if __name__ == "__main__":
    sys.exit(main())
