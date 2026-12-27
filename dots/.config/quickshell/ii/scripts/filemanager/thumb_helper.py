#!/usr/bin/env python3
"""Fast disk thumbnail generator for the standalone ii File Manager app.

Mirrors the Gallery app's thumbnail strategy:
- Reuses `scripts/gallery/gallery_helper thumbs-batch` (multi-threaded C++/Qt6 QImageReader)
  for ultra-fast image downscaling when available, with Pillow/ffmpeg fallback.
- Uses `ffmpegthumbnailer` (or `ffmpeg` fallback) for video frame extraction.
- Uses `ffmpeg` for the cover art embedded in audio files; an empty cache file marks
  the ones without a cover, so they are not opened again on every visit.
- Caches 320px JPEGs in `~/.cache/quickshell/fm_thumbs/<sha1>.jpg` keyed by
  `v1:<path>:<mtime_sec>` so repeated folder visits are instant (<1 ms) and
  QML never decodes full-res 24MP images into RAM.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import shutil
import signal
import subprocess
import sys
from pathlib import Path


def cache_dir() -> Path:
    xdg = os.environ.get("XDG_CACHE_HOME") or os.path.join(str(Path.home()), ".cache")
    d = Path(xdg) / "quickshell" / "fm_thumbs"
    d.mkdir(parents=True, exist_ok=True)
    return d


def thumb_key(path: str, mtime_sec: int) -> str:
    h = hashlib.sha1(f"v1:{path}:{mtime_sec}".encode("utf-8", "surrogateescape")).hexdigest()
    return h


def gallery_thumb_path(path: str, mtime_sec: int) -> Path:
    xdg = os.environ.get("XDG_CACHE_HOME") or os.path.join(str(Path.home()), ".cache")
    h = hashlib.sha1(f"v2:{path}:{mtime_sec}".encode("utf-8", "surrogateescape")).hexdigest()
    return Path(xdg) / "quickshell" / "gallery_thumbs" / f"{h}.jpg"


def make_image_thumb_py(src: str, dst: Path, size: int) -> bool:
    try:
        from PIL import Image, ImageOps  # type: ignore
        with Image.open(src) as im:
            im = ImageOps.exif_transpose(im)
            im.thumbnail((size, size), Image.Resampling.BILINEAR)
            if im.mode not in ("RGB", "L"):
                im = im.convert("RGB")
            tmp = dst.with_suffix(".tmp.jpg")
            im.save(tmp, format="JPEG", quality=82, optimize=False)
            tmp.replace(dst)
            return True
    except Exception:
        pass
    if shutil.which("ffmpeg"):
        tmp = dst.with_suffix(".tmp.jpg")
        try:
            r = subprocess.run(
                ["ffmpeg", "-v", "error", "-y", "-i", src, "-vf", f"scale={size}:{size}:force_original_aspect_ratio=decrease", "-q:v", "5", "-frames:v", "1", str(tmp)],
                capture_output=True, timeout=6,
            )
            if r.returncode == 0 and tmp.is_file() and tmp.stat().st_size > 0:
                tmp.replace(dst)
                return True
        except Exception:
            pass
        tmp.unlink(missing_ok=True)
    return False


def make_video_thumb(src: str, dst: Path, size: int) -> bool:
    tmp = dst.with_suffix(".tmp.jpg")
    if shutil.which("ffmpegthumbnailer"):
        try:
            r = subprocess.run(
                ["ffmpegthumbnailer", "-i", src, "-o", str(tmp), "-s", str(size), "-q", "7"],
                capture_output=True, timeout=6,
            )
            if r.returncode == 0 and tmp.is_file() and tmp.stat().st_size > 0:
                tmp.replace(dst)
                return True
        except Exception:
            pass
        tmp.unlink(missing_ok=True)
    if shutil.which("ffmpeg"):
        try:
            r = subprocess.run(
                ["ffmpeg", "-v", "error", "-y", "-ss", "00:00:01", "-i", src, "-vf", f"scale={size}:{size}:force_original_aspect_ratio=decrease", "-q:v", "5", "-frames:v", "1", str(tmp)],
                capture_output=True, timeout=8,
            )
            if r.returncode == 0 and tmp.is_file() and tmp.stat().st_size > 0:
                tmp.replace(dst)
                return True
        except Exception:
            pass
        tmp.unlink(missing_ok=True)
    return False


def make_audio_cover(src: str, dst: Path, size: int) -> bool:
    tmp = dst.with_suffix(".tmp.jpg")
    try:
        r = subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", src, "-map", "0:v:0", "-vf", f"scale={size}:{size}:force_original_aspect_ratio=increase:force_divisible_by=2,crop={size}:{size}", "-q:v", "4", "-frames:v", "1", str(tmp)],
            capture_output=True, timeout=8,
        )
        if r.returncode == 0 and tmp.is_file() and tmp.stat().st_size > 0:
            tmp.replace(dst)
            return True
        if b"matches no streams" in r.stderr:
            dst.touch()
    except Exception:
        pass
    tmp.unlink(missing_ok=True)
    return False


def main() -> int:
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("--items-json", default="[]")
    ap.add_argument("--size", type=int, default=320)
    args, _ = ap.parse_known_args()

    # Stopped when its folder is left: the decoders it started must not go on downloading.
    try:
        os.setpgid(0, 0)
        signal.signal(signal.SIGTERM, lambda *_: os.killpg(0, signal.SIGKILL))
    except OSError:
        pass

    try:
        items = json.loads(args.items_json or "[]")
    except Exception:
        items = []

    cdir = cache_dir()
    size = max(128, min(512, args.size))
    result: dict[str, str] = {}
    todo_images: list[tuple[str, Path]] = []
    todo_videos: list[tuple[str, Path]] = []
    todo_audio: list[tuple[str, Path]] = []

    for it in items:
        p = str(it.get("path") or "")
        k = str(it.get("kind") or "")
        if not p or k not in ("image", "video", "audio"):
            continue
        # Sent for files behind a network, where asking again is a round trip each.
        mtime_sec = int(it.get("mtime") or 0)
        if mtime_sec <= 0:
            try:
                mtime_sec = int(os.stat(p).st_mtime)
            except OSError:
                continue

        # 1. Check fm_thumbs cache first
        dst = cdir / f"{thumb_key(p, mtime_sec)}.jpg"
        if dst.is_file() and dst.stat().st_size > 0:
            result[p] = str(dst)
            continue

        if k == "audio":
            if not dst.is_file():
                todo_audio.append((p, dst))
            continue

        # 2. Reuse Gallery's existing disk thumbnail cache if already generated!
        g_dst = gallery_thumb_path(p, mtime_sec)
        if g_dst.is_file() and g_dst.stat().st_size > 0:
            result[p] = str(g_dst)
            continue

        if k == "image":
            todo_images.append((p, dst))
        else:
            todo_videos.append((p, dst))

    # Fast path for images: reuse compiled C++ gallery_helper if present
    gallery_bin = Path(__file__).resolve().parent.parent / "gallery" / "gallery_helper"
    if todo_images and gallery_bin.is_file() and os.access(gallery_bin, os.X_OK):
        try:
            img_paths = [p for p, _ in todo_images]
            g_dir = gallery_thumb_path("/x", 0).parent
            g_dir.mkdir(parents=True, exist_ok=True)
            r = subprocess.run(
                [str(gallery_bin), "thumbs-batch", "--paths-json", json.dumps(img_paths),
                 "--out-dir", str(g_dir), "--size", str(size)],
                capture_output=True, text=True, timeout=15,
            )
            if r.returncode == 0 and r.stdout.strip():
                parsed = json.loads(r.stdout.strip())
                thumbs_map = parsed.get("thumbs") if isinstance(parsed, dict) else None
                if isinstance(thumbs_map, dict):
                    remaining = []
                    for p, dst in todo_images:
                        hit = thumbs_map.get(p)
                        if hit and os.path.isfile(hit):
                            result[p] = hit
                        else:
                            remaining.append((p, dst))
                    todo_images = remaining
        except Exception:
            pass

    # Fallback thread pool for remaining images + videos + audio covers (bounded to 4 workers)
    if todo_images or todo_videos or todo_audio:
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            futs = {}
            for p, dst in todo_images:
                futs[ex.submit(make_image_thumb_py, p, dst, size)] = (p, dst)
            for p, dst in todo_videos:
                futs[ex.submit(make_video_thumb, p, dst, size)] = (p, dst)
            for p, dst in todo_audio:
                futs[ex.submit(make_audio_cover, p, dst, size)] = (p, dst)
            for fut in concurrent.futures.as_completed(futs):
                p, dst = futs[fut]
                try:
                    if fut.result():
                        result[p] = str(dst)
                except Exception:
                    pass

    sys.stdout.write(json.dumps({"ok": True, "thumbs": result}, ensure_ascii=False, separators=(",", ":")) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
