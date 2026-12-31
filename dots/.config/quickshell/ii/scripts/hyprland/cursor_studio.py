#!/usr/bin/env python3
"""Build Linux XCursor and Hyprcursor themes from images or Windows cursors.

Supports:
  - Static images (PNG, JPG, WebP, BMP, TIFF, SVG via ImageMagick/rsvg-convert)
  - Animated images (GIF, animated WebP)
  - Windows cursors (.cur, .ani) with embedded hotspots & animation delays
  - Windows cursor packs (.zip archives or folders, with Install.inf parsing)

All .cur/.ani decoding and XCursor binary encoding use the Python standard
library so Windows conversion works even without win2xcur installed. Image
resizing, background removal, outlines, and shadows use Pillow (already in the
shell's Python environment), and Hyprcursor .hlc compilation uses
hyprcursor-util when available.
"""

from __future__ import annotations

import argparse
from collections import deque
from dataclasses import dataclass
from html.parser import HTMLParser
import io
import ipaddress
import json
import math
import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
from urllib.parse import parse_qs, unquote, urlencode, urljoin, urlparse, urlunparse
import urllib.request
import zipfile

try:
    from PIL import Image, ImageChops, ImageColor, ImageFilter, ImageSequence
    HAVE_PILLOW = True
except ImportError:
    Image = None  # type: ignore[assignment]
    HAVE_PILLOW = False

try:
    import numpy as np
    HAVE_NUMPY = True
except ImportError:
    np = None  # type: ignore[assignment]
    HAVE_NUMPY = False

SCRIPT_DIR = Path(__file__).resolve().parent
ALIASES_FILE = SCRIPT_DIR / "cursor_aliases.json"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tif", ".tiff", ".gif", ".svg"}
WIN_EXTS = {".cur", ".ani"}
SUPPORTED_EXTS = IMAGE_EXTS | WIN_EXTS
ARCHIVE_EXTS = {".zip", ".tar", ".tgz", ".gz", ".xz", ".bz2"}
PACK_MANIFEST_NAME = "cursor-pack.json"
PACK_FORMAT_ID = "ii-cursor-pack"

XCUR_MAGIC = b"Xcur"
XCUR_HEADER_SIZE = 16
XCUR_VERSION = 0x10000
XCUR_CHUNK_IMAGE = 0xFFFD0002
XCUR_IMAGE_HEADER_SIZE = 36

DEFAULT_SIZES = [16, 24, 32, 48, 64, 96, 128]
MAX_ZIP_FILES = 512
MAX_ZIP_BYTES = 128 * 1024 * 1024
MAX_DOWNLOAD_BYTES = 50 * 1024 * 1024
MAX_HTML_BYTES = 2 * 1024 * 1024
MAX_PAGE_ASSETS = 32
MAX_REDIRECTS = 5
FETCH_TIMEOUT_SECONDS = 25
MAX_CURSOR_SIDE = 1024
THEME_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\- ]{0,63}$")
PREVIEW_TTL_SECONDS = 24 * 3600
BROWSER_UA = "Mozilla/5.0 (X11; Linux x86_64) ii-cursor-studio/1.0"


@dataclass
class CursorFrame:
    image: "Image.Image"  # RGBA
    hotspot_x: int
    hotspot_y: int
    delay_ms: int = 50


def load_aliases() -> dict:
    return json.loads(ALIASES_FILE.read_text(encoding="utf-8"))


def require_pillow() -> None:
    if not HAVE_PILLOW:
        raise RuntimeError("Pillow is required to process cursor images. Install pillow or run via the shell venv.")


def icons_dir() -> Path:
    data_home = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share"))
    return data_home / "icons"


def user_icon_roots() -> list[Path]:
    return [icons_dir().resolve(), (Path.home() / ".icons").resolve()]


def sanitize_theme_name(raw: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._\-]+", "-", str(raw or "").strip()).strip("-._")
    if not cleaned:
        return "CustomCursor"
    return cleaned[:48]


def validate_theme_name(raw: str) -> str:
    name = str(raw or "").strip()
    if not name or "/" in name or "\\" in name or name in {".", ".."} or name.startswith("."):
        raise ValueError(f"Invalid theme name: {raw!r}")
    if not THEME_NAME_RE.match(name):
        raise ValueError(f"Theme name may only contain letters, digits, spaces, '.', '_', and '-': {raw!r}")
    return name


def preview_cache_dir() -> Path:
    cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    out = cache_home / "quickshell" / "cursor-studio-previews"
    out.mkdir(parents=True, exist_ok=True)
    cutoff = time.time() - PREVIEW_TTL_SECONDS
    for child in out.iterdir():
        try:
            if child.name.startswith("session-") and child.is_dir() and child.stat().st_mtime < cutoff:
                shutil.rmtree(child, ignore_errors=True)
            elif child.name.startswith("live-") and child.is_file() and child.stat().st_mtime < cutoff:
                child.unlink(missing_ok=True)
        except OSError:
            continue
    return out


# ---------------------------------------------------------------------------
# Pure-Python Windows .cur / .ani decoder
# ---------------------------------------------------------------------------

def _decode_dib_to_rgba(blob: bytes) -> "Image.Image":
    """Decode a Windows BITMAPINFOHEADER DIB (as embedded in .ico/.cur) to RGBA."""
    require_pillow()
    if len(blob) < 40:
        raise ValueError("Truncated DIB header")
    header_size, width, height_raw, planes, bpp, compression = struct.unpack_from("<IiiHHI", blob, 0)
    if header_size < 40 or planes != 1:
        raise ValueError(f"Unsupported DIB header (size={header_size}, planes={planes})")
    if compression != 0 and compression != 3:
        raise ValueError(f"Unsupported DIB compression: {compression}")

    # ICO/CUR DIB height is doubled to include the 1-bit AND mask.
    top_down = height_raw < 0
    full_h = abs(height_raw)
    height = full_h // 2 if full_h >= 2 else full_h
    if width <= 0 or height <= 0 or width > MAX_CURSOR_SIDE or height > MAX_CURSOR_SIDE:
        raise ValueError(f"Invalid DIB dimensions: {width}x{height}")

    colors_used = struct.unpack_from("<I", blob, 32)[0]
    if bpp <= 8 and colors_used == 0:
        colors_used = 1 << bpp
    palette_off = header_size
    if compression == 3 and bpp in (16, 32):
        # Skip bitfield masks if present outside header.
        palette_bytes = 12 if header_size == 40 else 0
    else:
        palette_bytes = colors_used * 4 if bpp <= 8 else 0

    palette: list[tuple[int, int, int]] = []
    if bpp <= 8:
        for i in range(colors_used):
            off = palette_off + i * 4
            if off + 4 > len(blob):
                raise ValueError("Truncated DIB palette")
            b, g, r, _ = blob[off:off + 4]
            palette.append((r, g, b))

    xor_off = palette_off + palette_bytes
    xor_stride = ((width * bpp + 31) // 32) * 4
    and_off = xor_off + xor_stride * height
    and_stride = ((width + 31) // 32) * 4
    has_and = (and_off + and_stride * height) <= len(blob)

    rgba = bytearray(width * height * 4)
    any_nonzero_alpha = False

    for row in range(height):
        src_y = row if top_down else (height - 1 - row)
        row_off = xor_off + src_y * xor_stride
        and_row_off = and_off + src_y * and_stride
        for x in range(width):
            if bpp == 32:
                px = row_off + x * 4
                if px + 4 > len(blob):
                    raise ValueError("Truncated 32-bit DIB pixel data")
                b, g, r, a = blob[px:px + 4]
                if a:
                    any_nonzero_alpha = True
            elif bpp == 24:
                px = row_off + x * 3
                if px + 3 > len(blob):
                    raise ValueError("Truncated 24-bit DIB pixel data")
                b, g, r = blob[px:px + 3]
                a = 255
            elif bpp == 8:
                px = row_off + x
                if px >= len(blob):
                    raise ValueError("Truncated 8-bit DIB pixel data")
                r, g, b = palette[blob[px]]
                a = 255
            elif bpp == 4:
                px = row_off + (x // 2)
                if px >= len(blob):
                    raise ValueError("Truncated 4-bit DIB pixel data")
                idx = (blob[px] >> 4) if (x % 2 == 0) else (blob[px] & 0x0F)
                r, g, b = palette[idx]
                a = 255
            elif bpp == 1:
                px = row_off + (x // 8)
                if px >= len(blob):
                    raise ValueError("Truncated 1-bit DIB pixel data")
                bit = (blob[px] >> (7 - (x % 8))) & 1
                r, g, b = palette[bit] if bit < len(palette) else (bit * 255, bit * 255, bit * 255)
                a = 255
            else:
                raise ValueError(f"Unsupported DIB bit depth: {bpp}")

            dst = (row * width + x) * 4
            rgba[dst:dst + 4] = bytes((r, g, b, a))

    # Apply the 1-bit AND mask for legacy cursors (and 32-bit cursors with all-zero alpha).
    if has_and and (bpp < 32 or not any_nonzero_alpha):
        for row in range(height):
            src_y = row if top_down else (height - 1 - row)
            and_row_off = and_off + src_y * and_stride
            for x in range(width):
                mask_bit = (blob[and_row_off + (x // 8)] >> (7 - (x % 8))) & 1
                dst = (row * width + x) * 4
                if bpp == 32 and not any_nonzero_alpha:
                    rgba[dst + 3] = 0 if mask_bit else 255
                elif mask_bit:
                    rgba[dst + 3] = 0

    return Image.frombytes("RGBA", (width, height), bytes(rgba))


def parse_cur_bytes(blob: bytes, pick_largest: bool = True) -> list[CursorFrame]:
    """Parse a Windows .cur or .ico binary and return decoded frame(s) with hotspot."""
    require_pillow()
    if len(blob) < 6:
        raise ValueError("File too small to be a .cur/.ico cursor")
    reserved, kind, count = struct.unpack_from("<HHH", blob, 0)
    if reserved != 0 or kind not in (1, 2) or count == 0:
        raise ValueError("Invalid .cur/.ico header")

    entries = []
    for i in range(count):
        off = 6 + i * 16
        if off + 16 > len(blob):
            raise ValueError("Truncated .cur directory entry")
        w_byte, h_byte, _colors, _res, hx, hy, size, data_off = struct.unpack_from("<BBBBHHII", blob, off)
        if data_off + size > len(blob):
            raise ValueError("Truncated .cur image payload")
        payload = blob[data_off:data_off + size]
        if payload.startswith(b"\x89PNG\r\n\x1a\n"):
            img = Image.open(io.BytesIO(payload)).convert("RGBA")
        else:
            img = _decode_dib_to_rgba(payload)
        # Keep hotspot only when kind == 2 (.cur); .ico stores plane/bpp there.
        hot_x = min(max(0, hx), max(0, img.width - 1)) if kind == 2 else 0
        hot_y = min(max(0, hy), max(0, img.height - 1)) if kind == 2 else 0
        entries.append(CursorFrame(image=img, hotspot_x=hot_x, hotspot_y=hot_y, delay_ms=50))

    if pick_largest:
        entries.sort(key=lambda f: f.image.width * f.image.height, reverse=True)
        return [entries[0]]
    return entries


def parse_cur_variants(blob: bytes) -> list[CursorFrame]:
    """Return all size variants embedded in a .cur file, sorted largest first."""
    variants = parse_cur_bytes(blob, pick_largest=False)
    variants.sort(key=lambda f: f.image.width * f.image.height, reverse=True)
    return variants


def parse_ani_bytes(blob: bytes) -> list[CursorFrame]:
    """Parse a Windows RIFF/ACON animated cursor (.ani)."""
    require_pillow()
    if len(blob) < 12 or blob[:4] != b"RIFF" or blob[8:12] != b"ACON":
        raise ValueError("Not a valid RIFF/ACON .ani file")

    pos = 12
    riff_end = min(len(blob), 8 + struct.unpack_from("<I", blob, 4)[0])
    default_jiffies = 6  # ~100ms
    rates: list[int] = []
    seq: list[int] = []
    raw_frames: list[CursorFrame] = []

    while pos + 8 <= riff_end:
        chunk_id = blob[pos:pos + 4]
        chunk_size = struct.unpack_from("<I", blob, pos + 4)[0]
        data_start = pos + 8
        data_end = min(riff_end, data_start + chunk_size)
        data = blob[data_start:data_end]

        if chunk_id == b"anih" and len(data) >= 36:
            # cbSize, nFrames, nSteps, cx, cy, cBitCount, cPlanes, iDispRate, bfAttributes
            fields = struct.unpack_from("<9I", data, 0)
            if fields[7] > 0:
                default_jiffies = fields[7]
        elif chunk_id == b"rate" and len(data) >= 4:
            count = len(data) // 4
            rates = list(struct.unpack_from(f"<{count}I", data, 0))
        elif chunk_id == b"seq " and len(data) >= 4:
            count = len(data) // 4
            seq = list(struct.unpack_from(f"<{count}I", data, 0))
        elif chunk_id == b"LIST" and len(data) >= 4 and data[:4] == b"fram":
            sub = 4
            while sub + 8 <= len(data):
                sid = data[sub:sub + 4]
                ssize = struct.unpack_from("<I", data, sub + 4)[0]
                sstart = sub + 8
                send = min(len(data), sstart + ssize)
                if sid == b"icon":
                    cur_frames = parse_cur_bytes(data[sstart:send], pick_largest=True)
                    raw_frames.append(cur_frames[0])
                sub = sstart + ssize + (ssize & 1)

        pos = data_start + chunk_size + (chunk_size & 1)

    if not raw_frames:
        raise ValueError("ANI file contains no cursor frames")

    indices = seq if seq else list(range(len(raw_frames)))
    out: list[CursorFrame] = []
    for step_i, frame_idx in enumerate(indices):
        if not (0 <= frame_idx < len(raw_frames)):
            continue
        base = raw_frames[frame_idx]
        jiffies = rates[step_i] if step_i < len(rates) and rates[step_i] > 0 else default_jiffies
        delay_ms = max(16, int(round(jiffies * 1000.0 / 60.0)))
        out.append(CursorFrame(image=base.image.copy(), hotspot_x=base.hotspot_x, hotspot_y=base.hotspot_y, delay_ms=delay_ms))

    if not out:
        raise ValueError("ANI sequence resolved to zero frames")
    return out


# ---------------------------------------------------------------------------
# Image decoding & transforms
# ---------------------------------------------------------------------------

def _rasterize_svg(path: Path, size: int) -> "Image.Image":
    require_pillow()
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tmp:
        tmp_png = Path(tmp.name)
    try:
        if shutil.which("rsvg-convert"):
            cmd = ["rsvg-convert", "-w", str(size), "-h", str(size), "--keep-aspect-ratio", "-o", str(tmp_png), str(path)]
        elif shutil.which("magick"):
            cmd = ["magick", "-background", "none", "-density", "384", str(path), "-resize", f"{size}x{size}", str(tmp_png)]
        elif shutil.which("convert"):
            cmd = ["convert", "-background", "none", "-density", "384", str(path), "-resize", f"{size}x{size}", str(tmp_png)]
        else:
            raise RuntimeError("SVG input requires ImageMagick (magick) or librsvg (rsvg-convert).")
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        return Image.open(tmp_png).convert("RGBA")
    finally:
        tmp_png.unlink(missing_ok=True)


def load_source_frames(path: Path, max_target_size: int = 128) -> tuple[list[CursorFrame], str]:
    """Load any supported image, GIF, SVG, .cur, or .ani file into CursorFrames."""
    require_pillow()
    ext = path.suffix.lower()
    if ext == ".cur":
        frames = parse_cur_bytes(path.read_bytes(), pick_largest=True)
        return frames, "cur"
    if ext == ".ani":
        frames = parse_ani_bytes(path.read_bytes())
        return frames, "ani"
    if ext == ".svg":
        img = _rasterize_svg(path, max(256, max_target_size * 2))
        return [CursorFrame(image=img, hotspot_x=0, hotspot_y=0, delay_ms=50)], "svg"
    if ext in IMAGE_EXTS:
        with Image.open(path) as pil_img:
            frames: list[CursorFrame] = []
            is_animated = getattr(pil_img, "is_animated", False) and getattr(pil_img, "n_frames", 1) > 1
            if is_animated:
                for frame in ImageSequence.Iterator(pil_img):
                    duration = int(frame.info.get("duration") or pil_img.info.get("duration") or 80)
                    frames.append(CursorFrame(image=frame.convert("RGBA").copy(), hotspot_x=0, hotspot_y=0, delay_ms=max(16, duration)))
                return frames, ext.lstrip(".")
            return [CursorFrame(image=pil_img.convert("RGBA").copy(), hotspot_x=0, hotspot_y=0, delay_ms=50)], ext.lstrip(".")
    raise ValueError(f"Unsupported file type: {path.name}")


def _color_distance(a: tuple[int, int, int], b: tuple[int, int, int]) -> float:
    dr = a[0] - b[0]
    dg = a[1] - b[1]
    db = a[2] - b[2]
    return (dr * dr + dg * dg + db * db) ** 0.5


def _detect_border_color(img: "Image.Image") -> tuple[int, int, int] | None:
    """Pick the dominant opaque color along the image border."""
    w, h = img.size
    px = img.load()
    counts: dict[tuple[int, int, int], int] = {}
    step = max(1, (w + h) // 64)
    samples = []
    for x in range(0, w, step):
        samples.append((x, 0))
        samples.append((x, h - 1))
    for y in range(0, h, step):
        samples.append((0, y))
        samples.append((w - 1, y))
    for x, y in samples:
        r, g, b, a = px[x, y]
        if a < 128:
            continue
        bucket = ((r // 8) * 8, (g // 8) * 8, (b // 8) * 8)
        counts[bucket] = counts.get(bucket, 0) + 1
    if not counts:
        return None
    best = max(counts, key=counts.get)
    # Average actual corner/border pixels close to the winning bucket.
    rs = gs = bs = n = 0
    for x, y in samples:
        r, g, b, a = px[x, y]
        if a >= 128 and _color_distance((r, g, b), best) <= 24:
            rs += r
            gs += g
            bs += b
            n += 1
    if n == 0:
        return best
    return (rs // n, gs // n, bs // n)


def remove_background(
    img: "Image.Image",
    mode: str,
    tolerance: float = 28.0,
    key_color: str | None = None,
) -> "Image.Image":
    """Remove solid/near-solid background using edge flood-fill or global color key."""
    if mode in ("", "none"):
        return img
    rgba = img.convert("RGBA").copy()
    w, h = rgba.size
    if w == 0 or h == 0:
        return rgba

    if key_color:
        rgb = ImageColor.getrgb(key_color)[:3]
    else:
        rgb = _detect_border_color(rgba)
    if rgb is None:
        return rgba

    # Map tolerance [0..100] -> Euclidean RGB distance [0..220].
    max_dist = max(4.0, float(tolerance) * 2.2)
    feather = max(6.0, max_dist * 0.25)

    if mode == "color-key":
        if HAVE_NUMPY:
            arr = np.array(rgba, dtype=np.float32)
            ref = np.array(rgb, dtype=np.float32)
            dist = np.linalg.norm(arr[:, :, :3] - ref, axis=2)
            alpha = arr[:, :, 3]
            kill = dist <= max_dist
            soft = (~kill) & (dist <= max_dist + feather)
            alpha[kill] = 0
            alpha[soft] = alpha[soft] * ((dist[soft] - max_dist) / feather)
            arr[:, :, 3] = np.clip(alpha, 0, 255)
            return Image.fromarray(arr.astype(np.uint8), "RGBA")
        px = rgba.load()
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                d = _color_distance((r, g, b), rgb)
                if d <= max_dist:
                    px[x, y] = (r, g, b, 0)
                elif d <= max_dist + feather:
                    px[x, y] = (r, g, b, int(a * (d - max_dist) / feather))
        return rgba

    if mode == "edge-flood":
        px = rgba.load()
        visited = bytearray(w * h)
        queue: deque[tuple[int, int]] = deque()

        def enqueue_if_bg(cx: int, cy: int) -> None:
            idx = cy * w + cx
            if visited[idx]:
                return
            r, g, b, a = px[cx, cy]
            if a == 0 or _color_distance((r, g, b), rgb) <= max_dist:
                visited[idx] = 1
                queue.append((cx, cy))

        for x in range(w):
            enqueue_if_bg(x, 0)
            enqueue_if_bg(x, h - 1)
        for y in range(h):
            enqueue_if_bg(0, y)
            enqueue_if_bg(w - 1, y)

        while queue:
            cx, cy = queue.popleft()
            r, g, b, a = px[cx, cy]
            if a > 0:
                px[cx, cy] = (r, g, b, 0)
            if cx > 0:
                enqueue_if_bg(cx - 1, cy)
            if cx + 1 < w:
                enqueue_if_bg(cx + 1, cy)
            if cy > 0:
                enqueue_if_bg(cx, cy - 1)
            if cy + 1 < h:
                enqueue_if_bg(cx, cy + 1)

        # Gently feather opaque edge pixels adjacent to removed background.
        for y in range(h):
            for x in range(w):
                if visited[y * w + x]:
                    continue
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                touches_bg = (
                    (x > 0 and visited[y * w + (x - 1)])
                    or (x + 1 < w and visited[y * w + (x + 1)])
                    or (y > 0 and visited[(y - 1) * w + x])
                    or (y + 1 < h and visited[(y + 1) * w + x])
                )
                if touches_bg:
                    d = _color_distance((r, g, b), rgb)
                    if d <= max_dist + feather:
                        px[x, y] = (r, g, b, int(a * (d - max_dist) / feather))
        return rgba

    raise ValueError(f"Unknown bgRemove mode: {mode}")


def _apply_outline(img: "Image.Image", width_px: int, color_str: str) -> "Image.Image":
    if width_px <= 0:
        return img
    color = ImageColor.getrgb(color_str)[:3]
    pad = width_px + 2
    canvas = Image.new("RGBA", (img.width + pad * 2, img.height + pad * 2), (0, 0, 0, 0))
    canvas.paste(img, (pad, pad), img)
    alpha = canvas.split()[3]
    # MaxFilter needs an odd kernel size >= 3.
    kernel = max(3, width_px * 2 + 1)
    dilated = alpha.filter(ImageFilter.MaxFilter(kernel))
    outline_layer = Image.new("RGBA", canvas.size, (*color, 255))
    outline_layer.putalpha(dilated)
    outline_layer.alpha_composite(canvas)
    return outline_layer


def _apply_shadow(img: "Image.Image", opacity: float = 0.45, offset_x: int = 2, offset_y: int = 3, blur: float = 2.0) -> "Image.Image":
    pad = max(4, int(round(blur * 3)) + max(abs(offset_x), abs(offset_y)))
    canvas = Image.new("RGBA", (img.width + pad * 2, img.height + pad * 2), (0, 0, 0, 0))
    alpha = img.split()[3].point(lambda v: int(v * max(0.0, min(1.0, opacity))))
    shadow_src = Image.new("RGBA", img.size, (0, 0, 0, 0))
    shadow_src.putalpha(alpha)
    canvas.paste(shadow_src, (pad + offset_x, pad + offset_y), shadow_src)
    blurred = canvas.filter(ImageFilter.GaussianBlur(radius=blur))
    fg = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    fg.paste(img, (pad, pad), img)
    blurred.alpha_composite(fg)
    return blurred


def prepare_canvas_frames(
    frames: list[CursorFrame],
    hotspot_norm: tuple[float, float] | None,
    *,
    bg_remove: str = "none",
    bg_tolerance: float = 28.0,
    bg_color: str | None = None,
    trim_alpha: bool = False,
    padding_pct: float = 0.0,
    rotate_deg: float = 0.0,
    flip_x: bool = False,
    outline_width: int = 0,
    outline_color: str = "#FFFFFF",
    shadow: bool = False,
    delay_override_ms: int = 0,
    scaling: str = "bilinear",
) -> tuple[list["Image.Image"], float, float, list[int]]:
    """Transform source frames consistently and return (rgba_frames, hx_norm, hy_norm, delays_ms)."""
    require_pillow()
    processed: list["Image.Image"] = []
    delays: list[int] = []
    resample = Image.Resampling.NEAREST if scaling == "nearest" else Image.Resampling.BICUBIC

    # Initial hotspot in normalized coordinates from frame 0 when keeping embedded coords.
    f0 = frames[0]
    if hotspot_norm is None:
        hx = f0.hotspot_x / max(1, f0.image.width - 1) if f0.image.width > 1 else 0.0
        hy = f0.hotspot_y / max(1, f0.image.height - 1) if f0.image.height > 1 else 0.0
    else:
        hx, hy = float(hotspot_norm[0]), float(hotspot_norm[1])
    hx = max(0.0, min(1.0, hx))
    hy = max(0.0, min(1.0, hy))

    # First pass: background removal, flip, rotate (keep identical frame sizes).
    orig_w, orig_h = f0.image.size
    for frame in frames:
        img = remove_background(frame.image, bg_remove, bg_tolerance, bg_color)
        if flip_x:
            img = img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        if abs(rotate_deg) > 0.01:
            img = img.rotate(-rotate_deg, resample=resample, expand=True)
        processed.append(img)
        delays.append(max(16, int(delay_override_ms)) if delay_override_ms > 0 else max(16, int(frame.delay_ms)))

    if flip_x:
        hx = 1.0 - hx

    if abs(rotate_deg) > 0.01 and processed:
        # Match PIL.Image.rotate(-rotate_deg, expand=True) clockwise rotation in screen coords.
        rad = math.radians(rotate_deg)
        cos_a, sin_a = math.cos(rad), math.sin(rad)
        px_x = hx * max(1, orig_w - 1) - (orig_w - 1) / 2.0
        px_y = hy * max(1, orig_h - 1) - (orig_h - 1) / 2.0
        rx = px_x * cos_a - px_y * sin_a
        ry = px_x * sin_a + px_y * cos_a
        rw, rh = processed[0].size
        hx = max(0.0, min(1.0, (rx + (rw - 1) / 2.0) / max(1, rw - 1)))
        hy = max(0.0, min(1.0, (ry + (rh - 1) / 2.0) / max(1, rh - 1)))

    # Compute a unified trim bbox across all animation frames so animations never jitter.
    if trim_alpha:
        union_bbox = None
        for img in processed:
            bbox = img.split()[3].getbbox()
            if bbox is None:
                continue
            if union_bbox is None:
                union_bbox = list(bbox)
            else:
                union_bbox[0] = min(union_bbox[0], bbox[0])
                union_bbox[1] = min(union_bbox[1], bbox[1])
                union_bbox[2] = max(union_bbox[2], bbox[2])
                union_bbox[3] = max(union_bbox[3], bbox[3])
        if union_bbox is not None:
            src_w, src_h = processed[0].size
            l, t, r, b = union_bbox
            if r > l and b > t:
                px_x = hx * max(1, src_w - 1)
                px_y = hy * max(1, src_h - 1)
                hx = max(0.0, min(1.0, (px_x - l) / max(1, (r - l) - 1)))
                hy = max(0.0, min(1.0, (px_y - t) / max(1, (b - t) - 1)))
                processed = [img.crop((l, t, r, b)) for img in processed]

    # Square-letterbox + padding so cursor aspect ratio never distorts.
    def letterbox(img: "Image.Image", pad_frac: float) -> tuple["Image.Image", float, float]:
        side = max(img.width, img.height, 1)
        pad_px = int(round(side * max(0.0, min(0.4, pad_frac))))
        canvas_side = side + pad_px * 2
        off_x = (canvas_side - img.width) // 2
        off_y = (canvas_side - img.height) // 2
        canvas = Image.new("RGBA", (canvas_side, canvas_side), (0, 0, 0, 0))
        canvas.paste(img, (off_x, off_y), img)
        new_hx = (off_x + hx * max(1, img.width - 1)) / max(1, canvas_side - 1)
        new_hy = (off_y + hy * max(1, img.height - 1)) / max(1, canvas_side - 1)
        return canvas, new_hx, new_hy

    pad_frac = max(0.0, float(padding_pct) / 100.0)
    out_frames: list["Image.Image"] = []
    final_hx, final_hy = hx, hy
    for idx, img in enumerate(processed):
        canvas, chx, chy = letterbox(img, pad_frac)
        if idx == 0:
            final_hx, final_hy = chx, chy
        if outline_width > 0:
            before_side = canvas.width
            canvas = _apply_outline(canvas, outline_width, outline_color)
            if idx == 0 and canvas.width > before_side:
                delta = (canvas.width - before_side) / 2.0
                final_hx = (delta + final_hx * max(1, before_side - 1)) / max(1, canvas.width - 1)
                final_hy = (delta + final_hy * max(1, before_side - 1)) / max(1, canvas.height - 1)
        if shadow:
            before_side = canvas.width
            canvas = _apply_shadow(canvas, opacity=0.45, offset_x=max(1, before_side // 28), offset_y=max(2, before_side // 22), blur=max(1.2, before_side / 36.0))
            if idx == 0 and canvas.width > before_side:
                delta = (canvas.width - before_side) / 2.0
                final_hx = (delta + final_hx * max(1, before_side - 1)) / max(1, canvas.width - 1)
                final_hy = (delta + final_hy * max(1, before_side - 1)) / max(1, canvas.height - 1)
        out_frames.append(canvas)

    return out_frames, max(0.0, min(1.0, final_hx)), max(0.0, min(1.0, final_hy)), delays


def render_size(img: "Image.Image", size: int, scaling: str = "bilinear") -> "Image.Image":
    if img.size == (size, size):
        return img
    resample = Image.Resampling.NEAREST if scaling == "nearest" else Image.Resampling.LANCZOS
    return img.resize((size, size), resample)


# ---------------------------------------------------------------------------
# XCursor binary writer (matches win2xcur.writer.to_x11)
# ---------------------------------------------------------------------------

def _premultiply_bgra(img: "Image.Image") -> bytes:
    rgba = img.convert("RGBA").tobytes()
    if HAVE_NUMPY:
        arr = np.frombuffer(rgba, dtype=np.uint8).reshape((-1, 4)).astype(np.uint16)
        a = arr[:, 3:4]
        out = np.empty_like(arr)
        out[:, 0] = (arr[:, 2] * a[:, 0] + 127) // 255  # B
        out[:, 1] = (arr[:, 1] * a[:, 0] + 127) // 255  # G
        out[:, 2] = (arr[:, 0] * a[:, 0] + 127) // 255  # R
        out[:, 3] = arr[:, 3]                           # A
        return out.astype(np.uint8).tobytes()
    out = bytearray(len(rgba))
    for i in range(0, len(rgba), 4):
        r, g, b, a = rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]
        if a == 0:
            out[i] = out[i + 1] = out[i + 2] = out[i + 3] = 0
        elif a == 255:
            out[i], out[i + 1], out[i + 2], out[i + 3] = b, g, r, 255
        else:
            out[i] = (b * a + 127) // 255
            out[i + 1] = (g * a + 127) // 255
            out[i + 2] = (r * a + 127) // 255
            out[i + 3] = a
    return bytes(out)


def encode_xcursor(
    frames: list["Image.Image"],
    hx_norm: float,
    hy_norm: float,
    delays_ms: list[int],
    sizes: list[int],
    scaling: str = "bilinear",
) -> bytes:
    """Encode multi-size (and optionally animated) frames into an XCursor binary."""
    chunks: list[tuple[int, int, bytes]] = []
    unique_sizes = sorted({max(8, min(MAX_CURSOR_SIDE, int(s))) for s in sizes})
    for size in unique_sizes:
        hx = min(size - 1, max(0, int(round(hx_norm * (size - 1)))))
        hy = min(size - 1, max(0, int(round(hy_norm * (size - 1)))))
        for idx, frame in enumerate(frames):
            resized = render_size(frame, size, scaling)
            delay = max(1, int(delays_ms[idx])) if idx < len(delays_ms) else 50
            hdr = struct.pack(
                "<IIIIIIIII",
                XCUR_IMAGE_HEADER_SIZE,
                XCUR_CHUNK_IMAGE,
                size,
                1,
                resized.width,
                resized.height,
                hx,
                hy,
                delay,
            )
            chunks.append((XCUR_CHUNK_IMAGE, size, hdr + _premultiply_bgra(resized)))

    file_hdr = struct.pack("<4sIII", XCUR_MAGIC, XCUR_HEADER_SIZE, XCUR_VERSION, len(chunks))
    offset = XCUR_HEADER_SIZE + len(chunks) * 12
    toc = []
    for kind, subtype, payload in chunks:
        toc.append(struct.pack("<III", kind, subtype, offset))
        offset += len(payload)
    return b"".join([file_hdr, *toc, *(c[2] for c in chunks)])


# ---------------------------------------------------------------------------
# Windows Install.inf parsing & safe zip extraction
# ---------------------------------------------------------------------------

def _read_text_auto(path: Path) -> str:
    raw = path.read_bytes()
    for enc in ("utf-8-sig", "utf-16", "utf-16-le", "cp1252", "latin-1"):
        try:
            text = raw.decode(enc)
            if "\x00" not in text:
                return text
        except UnicodeDecodeError:
            continue
    return raw.decode("latin-1", errors="replace")


def parse_windows_inf(inf_path: Path, aliases_data: dict) -> dict[str, Path]:
    """Parse Install.inf and map Linux role IDs -> resolved cursor file paths."""
    text = _read_text_auto(inf_path)
    base_dir = inf_path.parent
    sections: dict[str, list[str]] = {}
    current = ""
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith(";"):
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            current = stripped[1:-1].strip().lower()
            sections.setdefault(current, [])
            continue
        if not stripped and current != "scheme.cur":
            continue
        sections.setdefault(current, []).append(stripped)

    strings: dict[str, str] = {}
    for line in sections.get("strings", []):
        if "=" not in line:
            continue
        k, v = line.split("=", 1)
        strings[k.strip().lower()] = v.strip().strip('"').strip("'")

    def expand(value: str) -> str:
        return re.sub(r"%([^%]+)%", lambda m: strings.get(m.group(1).lower(), m.group(0)), value).strip().strip('"')

    # Build case-insensitive file lookup inside base_dir.
    files_by_name: dict[str, Path] = {}
    for p in base_dir.rglob("*"):
        if p.is_file() and p.suffix.lower() in WIN_EXTS:
            files_by_name[p.name.lower()] = p
            files_by_name[str(p.relative_to(base_dir)).replace("\\", "/").lower()] = p

    slots = aliases_data.get("infSlots", [])
    mapping: dict[str, Path] = {}

    def resolve_entry(entry: str) -> Path | None:
        cleaned = entry.replace("\\", "/").strip("/")
        if not cleaned:
            return None
        return files_by_name.get(cleaned.lower()) or files_by_name.get(Path(cleaned).name.lower())

    # 1. Prefer AddReg Control Panel\Cursors\Schemes comma-separated slot list.
    ordered_files: list[str] = []
    for lines in sections.values():
        for line in lines:
            if "control panel\\cursors\\schemes" not in line.lower():
                continue
            quoted = re.findall(r'"([^"]*)"', line)
            if quoted:
                expanded = expand(quoted[-1])
                if "," in expanded:
                    ordered_files = [expand(part) for part in expanded.split(",")]
                    break
        if ordered_files:
            break

    # 2. Fall back to [Scheme.Cur] keeping blank slots aligned.
    if not ordered_files and "scheme.cur" in sections:
        raw_lines = list(sections["scheme.cur"])
        while raw_lines and not raw_lines[-1]:
            raw_lines.pop()
        ordered_files = [expand(line.split(";", 1)[0]) if line else "" for line in raw_lines]

    for idx, entry in enumerate(ordered_files):
        if idx >= len(slots):
            break
        candidate = resolve_entry(entry)
        if candidate is not None:
            mapping[slots[idx]] = candidate

    # 3. Supplement any unmapped roles using standard [Strings] keys (e.g. pointer = "Normal.cur").
    role_by_key = {
        "pointer": "default", "arrow": "default", "normal": "default",
        "help": "help", "work": "progress", "working": "progress", "appstarting": "progress",
        "busy": "wait", "wait": "wait", "cross": "crosshair", "crosshair": "crosshair",
        "text": "text", "ibeam": "text", "handwriting": "pencil", "nwpen": "pencil",
        "unavailiable": "not-allowed", "unavailable": "not-allowed", "no": "not-allowed",
        "vert": "ns-resize", "sizens": "ns-resize", "horz": "ew-resize", "sizewe": "ew-resize",
        "dgn1": "nwse-resize", "sizenwse": "nwse-resize", "dgn2": "nesw-resize", "sizenesw": "nesw-resize",
        "move": "move", "sizeall": "move", "alternate": "up-arrow", "uparrow": "up-arrow",
        "link": "pointer", "hand": "pointer", "pin": "pin", "person": "person",
    }
    for k, v in strings.items():
        role = role_by_key.get(k)
        if not role or role in mapping:
            continue
        candidate = resolve_entry(Path(v.replace("\\", "/")).name)
        if candidate is not None:
            mapping[role] = candidate

    return mapping


def guess_role_from_name(name: str, aliases_data: dict) -> tuple[str, str]:
    stem = Path(name).stem.lower()
    # Explicit double-dash role tags (e.g. Sweezy's "...-Hand-Cursor--cursor--Brand.cur")
    # must win over words inside the pack title itself (like "Hand" or "Arrow").
    if re.search(r"--(cursor|normal|arrow)(?:--|$)", stem):
        return "default", "filename"
    if re.search(r"--(pointer|link|hand)(?:--|$)", stem):
        return "pointer", "filename"
    for rule in aliases_data.get("filenamePatterns", []):
        if re.search(rule["pattern"], stem):
            return rule["role"], "filename"
    return "skip", "unknown"


def safe_extract_zip(zip_path: Path, dest: Path) -> Path:
    dest_resolved = dest.resolve()
    total_bytes = 0
    with zipfile.ZipFile(zip_path, "r") as zf:
        infos = zf.infolist()
        if len(infos) > MAX_ZIP_FILES:
            raise ValueError(f"Zip archive has too many files ({len(infos)} > {MAX_ZIP_FILES})")
        for info in infos:
            target = (dest_resolved / info.filename).resolve()
            if dest_resolved not in target.parents and target != dest_resolved:
                raise ValueError(f"Unsafe zip entry path blocked: {info.filename}")
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            total_bytes += info.file_size
            if total_bytes > MAX_ZIP_BYTES:
                raise ValueError("Zip archive exceeds maximum allowed extracted size")
            target.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(info, "r") as src, open(target, "wb") as out:
                shutil.copyfileobj(src, out)
    return dest_resolved


def safe_extract_tar(tar_path: Path, dest: Path) -> Path:
    """Safely extract tar/tar.gz/tar.xz/tar.bz2 archives while keeping internal symlinks."""
    dest_resolved = dest.resolve()
    total_bytes = 0
    count = 0
    symlinks: list[tuple[Path, str]] = []
    with tarfile.open(tar_path, "r:*") as tf:
        for member in tf.getmembers():
            count += 1
            if count > MAX_ZIP_FILES:
                raise ValueError(f"Archive has too many entries ({count} > {MAX_ZIP_FILES})")
            if member.name.startswith("/") or member.name.startswith("\\"):
                raise ValueError(f"Unsafe archive entry path blocked: {member.name}")
            target = (dest_resolved / member.name).resolve()
            if dest_resolved not in target.parents and target != dest_resolved:
                raise ValueError(f"Unsafe archive entry path blocked: {member.name}")
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.issym():
                if os.path.isabs(member.linkname):
                    raise ValueError(f"Absolute symlink blocked in archive: {member.name} -> {member.linkname}")
                link_resolved = (target.parent / member.linkname).resolve()
                if dest_resolved not in link_resolved.parents and link_resolved != dest_resolved:
                    raise ValueError(f"Escaping symlink blocked in archive: {member.name} -> {member.linkname}")
                symlinks.append((target, member.linkname))
            elif member.isfile():
                total_bytes += member.size
                if total_bytes > MAX_ZIP_BYTES:
                    raise ValueError("Archive exceeds maximum allowed extracted size")
                src = tf.extractfile(member)
                if src is None:
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                with src, open(target, "wb") as out:
                    shutil.copyfileobj(src, out)
            # Ignore device nodes, FIFOs, and hardlinks for safety.
    for target, linkname in symlinks:
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.is_symlink() or target.exists():
            target.unlink()
        os.symlink(linkname, target)
    return dest_resolved


def _is_archive_path(p: Path) -> bool:
    name = p.name.lower()
    return (
        name.endswith(".zip")
        or name.endswith(".tar")
        or name.endswith(".tar.gz")
        or name.endswith(".tgz")
        or name.endswith(".tar.xz")
        or name.endswith(".txz")
        or name.endswith(".tar.bz2")
        or name.endswith(".tbz2")
    )


def _extract_archive(archive_path: Path, dest: Path) -> Path:
    dest.mkdir(parents=True, exist_ok=True)
    if zipfile.is_zipfile(archive_path):
        return safe_extract_zip(archive_path, dest)
    if tarfile.is_tarfile(archive_path):
        return safe_extract_tar(archive_path, dest)
    raise ValueError(f"Unsupported or corrupted archive: {archive_path.name}")


def _validate_public_url(url: str) -> str:
    parsed = urlparse(url.strip())
    if parsed.scheme not in ("http", "https"):
        raise ValueError("Only http:// and https:// links are allowed.")
    host = parsed.hostname
    if not host:
        raise ValueError("Invalid URL: missing hostname.")
    if host.lower() in {"localhost", "localhost.localdomain"}:
        raise ValueError("Refusing to fetch from localhost.")
    try:
        infos = socket.getaddrinfo(host, parsed.port or (443 if parsed.scheme == "https" else 80), proto=socket.IPPROTO_TCP)
    except socket.gaierror as exc:
        raise ValueError(f"Could not resolve host {host!r}: {exc}") from exc
    if not infos:
        raise ValueError(f"Could not resolve host {host!r}")
    for info in infos:
        ip = ipaddress.ip_address(info[4][0])
        if (
            ip.is_private
            or ip.is_loopback
            or ip.is_link_local
            or ip.is_multicast
            or ip.is_reserved
            or ip.is_unspecified
        ):
            raise ValueError(f"Refusing to connect to non-public address ({ip}).")
    return url.strip()


PLING_HOSTS = {
    "pling.com", "www.pling.com",
    "gnome-look.org", "www.gnome-look.org",
    "store.kde.org", "www.store.kde.org",
    "opendesktop.org", "www.opendesktop.org",
    "xfce-look.org", "www.xfce-look.org",
    "cinnamon-look.org", "www.cinnamon-look.org",
    "mate-look.org", "www.mate-look.org",
}

_ARCHIVE_URL_RE = re.compile(r"\.(?:zip|tar\.gz|tgz|tar\.xz|txz|tar\.bz2|tbz2|tar)(?:$|[?#])", re.IGNORECASE)
_CURSOR_FILE_URL_RE = re.compile(r"\.(?:cur|ani)(?:$|[?#])", re.IGNORECASE)
_IMAGE_URL_RE = re.compile(r"\.(?:png|webp|svg|gif|jpe?g|bmp)(?:$|[?#])", re.IGNORECASE)
_CSS_CURSOR_URL_RE = re.compile(r"cursor\s*:[^;{}\"']*url\(\s*['\"]?([^'\")]+)['\"]?\s*\)", re.IGNORECASE)
_INLINE_CURSOR_RE = re.compile(r"(?:https?://|/)[^\s'\"<>\\]+?\.(?:cur|ani)(?:\?[^\s'\"<>\\]*)?", re.IGNORECASE)
_CURSOR_HINT_RE = re.compile(
    r"(?:cursor|pointer|arrow|hand|normal|link|busy|wait|hourglass|cross|ibeam|text|resize|move|fleur|select|preview)",
    re.IGNORECASE,
)
_CHROME_IMAGE_RE = re.compile(
    r"(?:favicon|apple[-_]?touch|mask[-_]?icon|og[-_]?image|twitter[-_]?image|icon[-_]?\d+|manifest|logo|avatar|profile|sprite|banner|sponsor|advert|ads?[/_.\-]|social|share|badge|flag|emoji|pixel|tracking|analytics|gravatar|placeholder)",
    re.IGNORECASE,
)


def normalize_cursor_url(raw_url: str) -> str:
    """Convert common hosting/cursor web URLs to direct downloadable URLs."""
    url = str(raw_url or "").strip()
    parsed = urlparse(url)
    host = (parsed.hostname or "").lower()
    parts = [p for p in parsed.path.split("/") if p]

    # GitHub blob -> raw, repo root -> zipball.
    if host == "github.com":
        if len(parts) >= 5 and parts[2] == "blob":
            owner, repo, _blob, ref = parts[:4]
            rest = "/".join(parts[4:])
            return f"https://raw.githubusercontent.com/{owner}/{repo}/{ref}/{rest}"
        if len(parts) == 2:
            owner, repo = parts[0], parts[1].removesuffix(".git")
            return f"https://github.com/{owner}/{repo}/archive/HEAD.zip"

    # GitLab blob -> raw, repo root -> zip archive.
    if host == "gitlab.com":
        if "/-/blob/" in parsed.path:
            raw_path = parsed.path.replace("/-/blob/", "/-/raw/", 1)
            return urlunparse(parsed._replace(path=raw_path))
        if len(parts) >= 2 and "/-/" not in parsed.path and not parsed.path.endswith((".zip", ".tar.gz", ".tar.xz")):
            repo = parts[-1].removesuffix(".git")
            return f"https://gitlab.com/{'/'.join(parts)}/-/archive/HEAD/{repo}-HEAD.zip"

    # Codeberg / Gitea blob -> raw, repo root -> zip archive.
    if host == "codeberg.org":
        if "/src/branch/" in parsed.path:
            raw_path = parsed.path.replace("/src/branch/", "/raw/branch/", 1)
            return urlunparse(parsed._replace(path=raw_path))
        if len(parts) == 2:
            owner, repo = parts[0], parts[1].removesuffix(".git")
            return f"https://codeberg.org/{owner}/{repo}/archive/HEAD.zip"

    # Google Drive share link -> direct download.
    if host in {"drive.google.com", "docs.google.com"}:
        m = re.search(r"/file/d/([A-Za-z0-9_\-]+)", parsed.path)
        file_id = m.group(1) if m else (parse_qs(parsed.query).get("id") or [""])[0]
        if file_id and re.match(r"^[A-Za-z0-9_\-]+$", file_id):
            return f"https://drive.usercontent.google.com/download?id={file_id}&export=download&confirm=t"

    # Dropbox share link -> force dl=1.
    if host in {"dropbox.com", "www.dropbox.com"}:
        qs = parse_qs(parsed.query, keep_blank_values=True)
        qs["dl"] = ["1"]
        return urlunparse(parsed._replace(query=urlencode(qs, doseq=True)))

    # rw-designer.com single cursor detail page -> direct download endpoint.
    if host in {"rw-designer.com", "www.rw-designer.com"}:
        m = re.match(r"^/cursor-detail/(\d+)$", parsed.path)
        if m:
            return f"https://www.rw-designer.com/cursor-download.php?id={m.group(1)}"

    return url


def _resolve_pling_urls(raw_url: str) -> tuple[list[str], str]:
    """Query Pling/GNOME-Look/KDE Store public OCS API for direct archive links."""
    parsed = urlparse(raw_url.strip())
    host = (parsed.hostname or "").lower()
    if host not in PLING_HOSTS:
        return [], ""
    m = re.search(r"/p/(\d+)", parsed.path)
    if not m:
        return [], ""
    content_id = m.group(1)
    api_url = f"https://api.pling.com/ocs/v1/content/data/{content_id}?format=json"
    _validate_public_url(api_url)
    req = urllib.request.Request(api_url, headers={"User-Agent": BROWSER_UA, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            payload = json.loads(resp.read().decode("utf-8", errors="replace"))
    except Exception:
        return [], ""

    items = ((payload.get("ocs") or {}).get("data") or {}).get("content")
    if isinstance(items, dict):
        items = [items]
    if not isinstance(items, list) or not items:
        return [], ""
    item = items[0] if isinstance(items[0], dict) else {}
    title = str(item.get("name") or "")
    links: list[str] = []
    for k in sorted(item.keys()):
        if not k.startswith("downloadlink"):
            continue
        link = str(item.get(k) or "").strip()
        if link.startswith(("http://", "https://")):
            links.append(link)
    # Prefer archive links first.
    links.sort(key=lambda u: 0 if _ARCHIVE_URL_RE.search(u) else 1)
    return links, title


class _CursorPageParser(HTMLParser):
    """Collect candidate cursor archives, .cur/.ani files, CSS cursor URLs, and images from HTML."""

    def __init__(self, base_url: str) -> None:
        super().__init__()
        self.base_url = base_url
        self.archives: list[str] = []
        self.cursor_files: list[str] = []
        self.css_cursors: list[str] = []
        self.images: list[tuple[int, str]] = []  # (priority score, url)
        self.title = ""
        self._in_title = False
        self._in_style = False
        self._in_script = False

    def _abs(self, raw: str) -> str:
        val = (raw or "").strip()
        if not val or val.startswith(("data:", "javascript:", "mailto:", "blob:", "#")):
            return ""
        full = urljoin(self.base_url, val)
        if not full.startswith(("http://", "https://")):
            return ""
        return full

    def _add_unique(self, bucket: list[str], url: str) -> None:
        if url and url not in bucket:
            bucket.append(url)

    def _classify_link(self, raw_url: str, hint: str = "", explicit_download: bool = False) -> None:
        full = self._abs(raw_url)
        if not full:
            return
        low = full.lower()
        # Ignore downloads pointing to a different /cursor/<slug>/ page (related cursors sidebar).
        base_slug = re.match(r"^(/cursor/[^/]+/)", urlparse(self.base_url).path.lower())
        cand_slug = re.match(r"^(/cursor/[^/]+/)", urlparse(low).path)
        if base_slug and cand_slug and cand_slug.group(1) != base_slug.group(1):
            if urlparse(low).netloc == urlparse(self.base_url.lower()).netloc:
                return
        if _ARCHIVE_URL_RE.search(low) or re.search(r"/downloads/(?:complete|full|windows|all|cursor)[-_]?pack/?$", urlparse(low).path):
            self._add_unique(self.archives, full)
            return
        if re.search(r"/downloads/(?:roblox|cursor[-_]image|pointer[-_]image)", urlparse(low).path):
            return
        if re.search(r"/downloads/(?:windows[-_]?)?(?:cursor|pointer)/?$", urlparse(low).path):
            self._add_unique(self.cursor_files, full)
            return
        if "cursor-download.php" in low or ("download" in low and ("cursor" in low or explicit_download)):
            if re.search(r"[?&](?:id|file|dl|download)=", low) or explicit_download:
                # Only treat as pack archive if URL hints at a pack/zip/archive; otherwise collect as cursor file.
                if re.search(r"(?:pack|bundle|archive|set|all)", low):
                    self._add_unique(self.archives, full)
                else:
                    self._add_unique(self.cursor_files, full)
                return
        if _CURSOR_FILE_URL_RE.search(low) or "cursor-extern.php" in low:
            self._add_unique(self.cursor_files, full)
            return
        if _IMAGE_URL_RE.search(low):
            self._add_image(full, hint)

    def _add_image(self, full: str, hint: str = "") -> None:
        if _CHROME_IMAGE_RE.search(full):
            return
        if any(u == full for _, u in self.images):
            return
        score = 0
        if _CURSOR_HINT_RE.search(full):
            score += 4
        if _CURSOR_HINT_RE.search(hint):
            score += 3
        if full.lower().endswith((".png", ".svg", ".webp", ".gif")):
            score += 2
        if "cursor-view/" in full.lower() or "/cursors/" in full.lower():
            score += 5
        self.images.append((score, full))

    def _extract_css(self, css_text: str) -> None:
        for match in _CSS_CURSOR_URL_RE.findall(css_text):
            full = self._abs(match)
            if not full:
                continue
            if _CURSOR_FILE_URL_RE.search(full) or "cursor-extern.php" in full.lower():
                self._add_unique(self.cursor_files, full)
            else:
                self._add_unique(self.css_cursors, full)

    def handle_starttag(self, tag: str, attrs_list: list[tuple[str, str | None]]) -> None:
        attrs = {k.lower(): (v or "") for k, v in attrs_list}
        t = tag.lower()
        if t == "title":
            self._in_title = True
        elif t == "style":
            self._in_style = True
        elif t == "script":
            self._in_script = True

        if "style" in attrs:
            self._extract_css(attrs["style"])

        if t == "a":
            href = attrs.get("href", "")
            hint = f"{attrs.get('title', '')} {attrs.get('aria-label', '')} {attrs.get('id', '')} {attrs.get('class', '')}"
            is_dl = "download" in attrs or attrs.get("id", "").lower() == "downloadbutton"
            self._classify_link(href, hint=hint, explicit_download=is_dl)
            for data_key in ("data-download-url", "data-download", "data-href", "data-url"):
                if attrs.get(data_key):
                    self._classify_link(attrs[data_key], hint=hint, explicit_download=True)
        elif t == "link":
            href = attrs.get("href", "")
            low_href = href.lower()
            if _ARCHIVE_URL_RE.search(low_href) or _CURSOR_FILE_URL_RE.search(low_href) or "cursor-extern.php" in low_href or "cursor-download.php" in low_href:
                self._classify_link(href)
        elif t == "source":
            self._classify_link(attrs.get("href") or attrs.get("src", ""))
        elif t == "img":
            hint = f"{attrs.get('alt', '')} {attrs.get('title', '')} {attrs.get('class', '')}"
            for src_key in ("src", "data-src", "data-original"):
                if attrs.get(src_key):
                    self._classify_link(attrs[src_key], hint=hint)
            srcset = attrs.get("srcset", "")
            if srcset:
                first = srcset.split(",")[0].strip().split()[0]
                self._classify_link(first, hint=hint)

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t == "title":
            self._in_title = False
        elif t == "style":
            self._in_style = False
        elif t == "script":
            self._in_script = False

    def handle_data(self, data: str) -> None:
        if self._in_title and not self.title:
            self.title = re.sub(r"\s+", " ", data).strip()
        elif self._in_style:
            self._extract_css(data)
        elif self._in_script:
            for m in _INLINE_CURSOR_RE.findall(data):
                full = self._abs(m)
                if full:
                    self._add_unique(self.cursor_files, full)


def extract_cursor_candidates(html: str, base_url: str) -> tuple[str, list[str], str]:
    """Extract highest-priority cursor download candidates from an HTML page.

    Returns (tier, urls, page_title) where tier is one of:
    'archive' | 'cursor-files' | 'css-cursors' | 'images' | 'none'.
    """
    parser = _CursorPageParser(base_url)
    parser.feed(html)
    parser.close()

    if parser.archives:
        base_host = (urlparse(base_url).hostname or "").lower()
        def _archive_rank(u: str) -> tuple[int, int]:
            lu = u.lower()
            is_real_ext = 0 if _ARCHIVE_URL_RE.search(lu) else 1
            same_host = 0 if (urlparse(lu).hostname or "").lower() == base_host else 1
            if "complete-pack" in lu or "full-pack" in lu:
                return (0, same_host)
            return (is_real_ext + 1, same_host)
        ranked_archives = sorted(parser.archives, key=_archive_rank)
        return "archive", ranked_archives[:8], parser.title
    if parser.cursor_files:
        return "cursor-files", parser.cursor_files[:MAX_PAGE_ASSETS], parser.title
    if parser.css_cursors:
        return "css-cursors", parser.css_cursors[:MAX_PAGE_ASSETS], parser.title
    if parser.images:
        ranked = sorted(parser.images, key=lambda pair: pair[0], reverse=True)
        # Keep only cursor-hinted images if any exist; otherwise take top non-chrome images.
        hinted = [u for score, u in ranked if score >= 4]
        picked = hinted if hinted else [u for _score, u in ranked]
        return "images", picked[:MAX_PAGE_ASSETS], parser.title
    return "none", [], parser.title


class _SafeRedirectHandler(urllib.request.HTTPRedirectHandler):
    def __init__(self) -> None:
        super().__init__()
        self.redirects = 0

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        self.redirects += 1
        if self.redirects > MAX_REDIRECTS:
            raise ValueError("Too many redirects while fetching URL.")
        _validate_public_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _guess_extension_from_magic(head: bytes, content_type: str, fallback_name: str) -> str:
    if head.startswith(b"PK\x03\x04"):
        return ".zip"
    if head.startswith(b"\x1f\x8b"):
        return ".tar.gz"
    if head.startswith(b"\xfd7zXZ\x00"):
        return ".tar.xz"
    if head.startswith(b"BZh"):
        return ".tar.bz2"
    if head.startswith(b"RIFF") and len(head) >= 12:
        if head[8:12] == b"ACON":
            return ".ani"
        if head[8:12] == b"WEBP":
            return ".webp"
    if head.startswith(b"\x00\x00\x02\x00"):
        return ".cur"
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if head.startswith(b"GIF87a") or head.startswith(b"GIF89a"):
        return ".gif"
    if head.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if head.startswith(b"BM"):
        return ".bmp"
    snippet = head[:256].lstrip().lower()
    if snippet.startswith(b"<svg") or (snippet.startswith(b"<?xml") and b"<svg" in snippet):
        return ".svg"
    ct = (content_type or "").lower()
    if "html" in ct:
        return ""
    if "zip" in ct:
        return ".zip"
    if "gzip" in ct:
        return ".tar.gz"
    if "svg" in ct:
        return ".svg"
    if "png" in ct:
        return ".png"
    if "webp" in ct:
        return ".webp"
    if "gif" in ct:
        return ".gif"
    if "jpeg" in ct:
        return ".jpg"
    suffix = Path(fallback_name).suffix.lower()
    if fallback_name.lower().endswith(".tar.gz"):
        return ".tar.gz"
    if fallback_name.lower().endswith(".tar.xz"):
        return ".tar.xz"
    if suffix in SUPPORTED_EXTS or suffix in ARCHIVE_EXTS:
        return suffix
    return ""


def _looks_like_html(head: bytes, content_type: str) -> bool:
    if "text/html" in (content_type or "").lower() or "application/xhtml" in (content_type or "").lower():
        return True
    snippet = head[:256].lstrip().lower()
    return snippet.startswith((b"<!doctype html", b"<html", b"<head", b"<body"))


def _unique_dest(dest_dir: Path, stem: str, ext: str) -> Path:
    base = re.sub(r"[^A-Za-z0-9._\-]+", "-", str(stem or "").strip()).strip("-._")[:120] or "download"
    candidate = dest_dir / f"{base}{ext}"
    idx = 2
    while candidate.exists():
        candidate = dest_dir / f"{base}-{idx}{ext}"
        idx += 1
    return candidate


def _open_url_response(url: str, referer: str = ""):
    _validate_public_url(url)
    opener = urllib.request.build_opener(_SafeRedirectHandler())
    headers = {"User-Agent": BROWSER_UA, "Accept": "*/*"}
    if referer:
        headers["Referer"] = referer
    req = urllib.request.Request(url, headers=headers)
    return opener.open(req, timeout=FETCH_TIMEOUT_SECONDS)


def _save_stream_to_file(resp, head: bytes, final_url: str, dest_dir: Path, content_type: str) -> Path:
    cd = resp.headers.get("Content-Disposition") or ""
    cd_match = re.search(r'filename\*?=(?:UTF-8\'\')?"?([^";]+)"?', cd, re.IGNORECASE)
    url_name = Path(unquote(urlparse(final_url).path)).name
    raw_name = unquote(cd_match.group(1)).strip() if cd_match else (url_name or "download")
    raw_name = Path(raw_name.replace("\\", "/")).name or "download"

    ext = _guess_extension_from_magic(head, content_type, raw_name)
    if not ext:
        raise ValueError(f"Unsupported downloaded file type for {raw_name!r}.")

    stem = raw_name
    for known in (".tar.gz", ".tar.xz", ".tar.bz2", ".zip", ".tgz", ".txz", ".tbz2", ".cur", ".ani", ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".bmp"):
        if stem.lower().endswith(known):
            stem = stem[: -len(known)]
            break
    out_path = _unique_dest(dest_dir, stem, ext)

    total = len(head)
    with open(out_path, "wb") as out:
        out.write(head)
        while True:
            chunk = resp.read(65536)
            if not chunk:
                break
            total += len(chunk)
            if total > MAX_DOWNLOAD_BYTES:
                out.close()
                out_path.unlink(missing_ok=True)
                raise ValueError(f"Download exceeded {MAX_DOWNLOAD_BYTES // (1024 * 1024)} MB limit.")
            out.write(chunk)
    return out_path


def fetch_url_to_file(raw_url: str, dest_dir: Path, referer: str = "") -> Path:
    url = _validate_public_url(normalize_cursor_url(raw_url))
    dest_dir.mkdir(parents=True, exist_ok=True)
    with _open_url_response(url, referer=referer) as resp:
        final_url = resp.geturl() or url
        _validate_public_url(final_url)
        content_len = resp.headers.get("Content-Length")
        if content_len and content_len.isdigit() and int(content_len) > MAX_DOWNLOAD_BYTES:
            raise ValueError(f"File is too large ({int(content_len) // (1024 * 1024)} MB > {MAX_DOWNLOAD_BYTES // (1024 * 1024)} MB limit).")
        head = resp.read(512)
        if not head:
            raise ValueError("Downloaded file is empty.")
        return _save_stream_to_file(resp, head, final_url, dest_dir, resp.headers.get("Content-Type") or "")


_HEX_COLOR_RE = re.compile(r"^#[0-9a-fA-F]{3,8}$")
_SWEEZY_NET_STROKE = 'stroke="#111" stroke-width="1.6" stroke-linejoin="round" stroke-linecap="round"'
_SWEEZY_NET_ARROW_D = "M4 2.5V25l5.6-5.2 3.8 8.4 3.8-1.6-3.7-8.2H21Z"


def _sweezy_net_emblem(key: str, c0: str, c1: str) -> str | None:
    S = _SWEEZY_NET_STROKE
    if key == "star":
        return f'<polygon points="16,3 19.8,11.5 29,12.3 22,18.4 24.2,27.5 16,22.7 7.8,27.5 10,18.4 3,12.3 12.2,11.5" fill="{c0}" {S}/><circle cx="13" cy="15" r="1.3" fill="#111"/><circle cx="19" cy="15" r="1.3" fill="#111"/><path d="M14.5 18q1.5 1.2 3 0" fill="none" {S}/>'
    if key == "heart":
        return f'<path d="M16 28C6 21 3 15 3 10.5 3 6.5 6 4 9.5 4c3 0 5.1 1.8 6.5 4 1.4-2.2 3.5-4 6.5-4C26 4 29 6.5 29 10.5 29 15 26 21 16 28Z" fill="{c0}" {S}/><rect x="7" y="8" width="3" height="3" fill="#fff"/><rect x="10" y="7" width="2" height="2" fill="#fff"/>'
    if key == "paw":
        return f'<ellipse cx="16" cy="21.5" rx="7.5" ry="6.2" fill="{c0}" {S}/><circle cx="7.5" cy="13" r="3.2" fill="{c0}" {S}/><circle cx="12.6" cy="7.6" r="3.2" fill="{c0}" {S}/><circle cx="19.4" cy="7.6" r="3.2" fill="{c0}" {S}/><circle cx="24.5" cy="13" r="3.2" fill="{c0}" {S}/><ellipse cx="16" cy="22" rx="4" ry="3" fill="{c1}"/>'
    if key == "ghost":
        return f'<path d="M7 28V14C7 8 11 4 16 4s9 4 9 10v14l-3-2.5-3 2.5-3-2.5-3 2.5-3-2.5Z" fill="{c1}" {S}/><circle cx="12.5" cy="14" r="1.9" fill="#111"/><circle cx="19.5" cy="14" r="1.9" fill="#111"/><ellipse cx="16" cy="19.5" rx="1.8" ry="1.3" fill="{c0}" stroke="#111" stroke-width="1"/>'
    if key == "flame":
        return f'<path d="M16 3c2 6 9 9 9 17 0 5.5-4 9-9 9s-9-3.5-9-9c0-5 3-7 4-11 2 3 3 4 4 4 0-4 0-7 1-10Z" fill="{c0}" {S}/><path d="M16 15c1.5 3 5 4.5 5 8.5 0 2.6-2.2 4.5-5 4.5s-5-1.9-5-4.5c0-2.5 2-3.5 2.5-5.5 1 1 1.6 1.5 2.5 1.5V15Z" fill="{c1}"/>'
    if key == "bolt":
        return f'<polygon points="19,2 6,18 14.5,18 12,30 26,12 17.5,12" fill="{c0}" {S}/><polygon points="17,7 11,15.5 15,15.5" fill="#fff" opacity=".7"/>'
    if key == "rocket":
        return f'<path d="M12 21 16 30 20 21Z" fill="#FFD23F" {S}/><path d="M10 15 4.5 22.5H10.5ZM22 15l5.5 7.5h-6Z" fill="{c1}" {S}/><path d="M16 2c5 4 7 10 6 19H10C9 12 11 6 16 2Z" fill="{c0}" {S}/><circle cx="16" cy="11.5" r="3.2" fill="#fff" {S}/>'
    if key == "strawberry":
        return f'<path d="M16 29C9 25 5 18 6 13c1-4 5-5 10-4 5-1 9 0 10 4 1 5-3 12-10 16Z" fill="{c0}" {S}/><path d="M9.5 10 12.5 4.5 16 8.5 19.5 4.5 22.5 10Z" fill="#2DC653" {S}/><g fill="{c1}"><circle cx="11" cy="15" r="1"/><circle cx="16" cy="14" r="1"/><circle cx="21" cy="15" r="1"/><circle cx="13" cy="20" r="1"/><circle cx="19" cy="20" r="1"/><circle cx="16" cy="24.5" r="1"/></g>'
    if key == "sakura":
        petals = "".join(
            f'<path transform="rotate({a} 16 16)" d="M16 16C12 13 11.5 6.5 14 3.5l2 2 2-2c2.5 3 2 9.5-2 12.5Z" fill="{c0}" {S}/>'
            for a in range(0, 360, 72)
        )
        return petals + f'<circle cx="16" cy="16" r="3" fill="{c1}" {S}/>'
    if key == "pizza":
        return f'<path d="M3.5 7C11 2.5 21 2.5 28.5 7L16 30Z" fill="#FFD166" {S}/><path d="M3.5 7C11 2.5 21 2.5 28.5 7l-1.6 3C20 6.2 12 6.2 5.1 10Z" fill="{c0}" {S}/><circle cx="12" cy="13" r="2.4" fill="{c1}" {S}/><circle cx="19.5" cy="14" r="2.2" fill="{c1}" {S}/><circle cx="16" cy="21" r="2" fill="{c1}" {S}/>'
    if key == "planet":
        return f'<circle cx="16" cy="16" r="8.5" fill="{c0}" {S}/><ellipse cx="16" cy="16" rx="14" ry="4.2" transform="rotate(-20 16 16)" fill="none" stroke="#111" stroke-width="4"/><ellipse cx="16" cy="16" rx="14" ry="4.2" transform="rotate(-20 16 16)" fill="none" stroke="{c1}" stroke-width="2"/><path d="M11 12a6 6 0 0 1 4-3" stroke="#fff" stroke-width="1.6" fill="none" stroke-linecap="round"/>'
    if key == "crown":
        return f'<path d="M4 24 6 9l6 7 4-10 4 10 6-7 2 15Z" fill="{c0}" {S}/><rect x="4" y="24" width="24" height="4" rx="1" fill="{c1}" {S}/><circle cx="16" cy="19" r="2" fill="#FF4D6D" {S}/>'
    if key == "moon":
        return f'<path d="M21 3.5a12 12 0 1 0 7.5 19A10 10 0 0 1 21 3.5Z" fill="{c0}" {S}/><circle cx="11" cy="13" r="1.6" fill="{c1}"/><circle cx="14" cy="21" r="2.2" fill="{c1}"/><circle cx="8.5" cy="19" r="1" fill="{c1}"/>'
    if key == "mushroom":
        return f'<path d="M12 16h8v10.5c0 1.8-8 1.8-8 0Z" fill="#FFF1E6" {S}/><path d="M3.5 17C3.5 9 9.5 4 16 4s12.5 5 12.5 13Z" fill="{c0}" {S}/><circle cx="10" cy="11" r="2" fill="{c1}"/><circle cx="17" cy="8.5" r="1.8" fill="{c1}"/><circle cx="22.5" cy="13" r="2.2" fill="{c1}"/>'
    if key == "gem":
        return f'<polygon points="8,4 24,4 30,12 16,29 2,12" fill="{c0}" {S}/><polygon points="2,12 30,12 16,29" fill="{c1}" {S}/><path d="M8 4 12 12 16 4 20 12 24 4" fill="none" {S}/>'
    if key == "leaf":
        return f'<path d="M5 27C5 14 13 5 28 4c-1 15-10 23-23 23Z" fill="{c0}" {S}/><path d="M5 27 21 11M12 20h6M15 17v-5" fill="none" {S}/>'
    if key == "cat":
        return f'<path d="M6 13 7.5 3l6 5q2.5-.8 5 0l6-5L26 13c2 9-3 15-10 15S4 22 6 13Z" fill="{c0}" {S}/><path d="M9 7.5 9.6 11 12 9ZM23 7.5 22.4 11 20 9Z" fill="{c1}"/><circle cx="11.5" cy="17" r="1.6" fill="#111"/><circle cx="20.5" cy="17" r="1.6" fill="#111"/><path d="M14.5 20.5q1.5 1.3 3 0M2.5 17.5l5 1M2.5 21l5-.5M29.5 17.5l-5 1M29.5 21l-5-.5" fill="none" {S}/><ellipse cx="9" cy="21" rx="1.7" ry="1" fill="#FF8FC7"/><ellipse cx="23" cy="21" rx="1.7" ry="1" fill="#FF8FC7"/>'
    if key == "note":
        return f'<path d="M11.5 24V7.5L26 4v16.5" fill="none" stroke="#111" stroke-width="2.6" stroke-linejoin="round"/><path d="M11.5 10.5 26 7" stroke="#111" stroke-width="2.6"/><ellipse cx="8" cy="24.5" rx="4" ry="3.3" fill="{c0}" {S}/><ellipse cx="22.5" cy="21" rx="4" ry="3.3" fill="{c1}" {S}/>'
    if key == "flake":
        arms = "".join(
            f'<g transform="rotate({a} 16 16)"><path d="M16 3v26M12 6.5l4 3.5 4-3.5M12 25.5l4-3.5 4 3.5"/></g>'
            for a in range(0, 180, 60)
        )
        return f'<g stroke="#111" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round" fill="none">{arms}</g><g stroke="{c0}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" fill="none">{arms}</g><circle cx="16" cy="16" r="3" fill="{c1}" {S}/>'
    if key == "gift":
        return f'<rect x="5" y="14" width="22" height="14" rx="1.5" fill="{c0}" {S}/><rect x="3" y="9.5" width="26" height="5" rx="1.5" fill="{c0}" {S}/><rect x="14" y="9.5" width="4" height="18.5" fill="{c1}" {S}/><path d="M16 9.5C13 4 8.5 4.5 9 7.5s5 2 7 2Zm0 0c3-5.5 7.5-5 7-2s-5 2-7 2Z" fill="{c1}" {S}/>'
    if key == "window":
        return f'<rect x="3" y="5" width="26" height="22" rx="2" fill="{c1}" {S}/><path d="M3 7a2 2 0 0 1 2-2h22a2 2 0 0 1 2 2v4H3Z" fill="{c0}" {S}/><rect x="22" y="7" width="4" height="2.4" fill="#fff" stroke="#111" stroke-width="1"/><path d="M7 16h12M7 20h8" {S}/><rect x="19" y="18" width="6" height="5" fill="{c0}" stroke="#111" stroke-width="1.2"/>'
    if key == "coin":
        return f'<circle cx="16" cy="16" r="12.5" fill="{c0}" {S}/><circle cx="16" cy="16" r="9" fill="none" stroke="{c1}" stroke-width="2"/><polygon points="16,9.5 17.9,13.8 22.5,14.2 19,17.2 20.1,21.7 16,19.3 11.9,21.7 13,17.2 9.5,14.2 14.1,13.8" fill="#fff" {S}/>'
    if key == "slime":
        return f'<path d="M3.5 27C3.5 16 9 6 16 6s12.5 10 12.5 21Z" fill="{c0}" {S}/><path d="M8.5 16q1.5-5 5-6.5" stroke="{c1}" stroke-width="2.4" fill="none" stroke-linecap="round"/><rect x="11" y="16" width="3" height="4" fill="#111"/><rect x="18" y="16" width="3" height="4" fill="#111"/><path d="M14 23h4" {S}/>'
    if key == "mug":
        return f'<path d="M11 7q-1.5-2 0-4M16 7q-1.5-2 0-4M21 7q-1.5-2 0-4" fill="none" {S}/><path d="M23 13h2.5a3.5 3.5 0 0 1 0 7H23" fill="none" stroke="#111" stroke-width="2.4"/><path d="M6 10h17v13a5 5 0 0 1-5 5h-7a5 5 0 0 1-5-5Z" fill="{c1}" {S}/><path d="M6 10h17v3H6Z" fill="{c0}" {S}/><path d="M12.5 19.5c-2-1.6-1-3.6.8-2.6.4.2.7.5.7.5s.3-.3.7-.5c1.8-1 2.8 1 .8 2.6l-1.5 1.2Z" fill="#FF4D6D"/>'
    return None


def _resolve_sweezycursors_net(html_text: str, original_url: str, dest_dir: Path) -> tuple[list[Path], str, str] | None:
    """Safely render a sweezycursors.net/#cursor-<id> pack from its static metadata (zero JS eval)."""
    frag = urlparse(original_url).fragment.strip()
    m_frag = re.match(r"^cursor-([a-z0-9\-]+)$", frag, re.IGNORECASE)
    if not m_frag:
        return None
    target_id = m_frag.group(1).lower()
    m_pack = re.search(
        r"\{id:'" + re.escape(target_id) + r"',n:'([^']+)',[^}]*?e:'([a-z]+)',c:\['(#[0-9a-fA-F]{3,8})','(#[0-9a-fA-F]{3,8})'\]",
        html_text,
    )
    if not m_pack:
        return None
    title, emb_key, c0, c1 = m_pack.group(1), m_pack.group(2), m_pack.group(3), m_pack.group(4)
    if not (_HEX_COLOR_RE.match(c0) and _HEX_COLOR_RE.match(c1)):
        return None
    emb_svg = _sweezy_net_emblem(emb_key, c0, c1)
    if not emb_svg:
        return None
    safe_id = re.sub(r"[^a-z0-9\-]+", "-", target_id)
    grad_id = f"g-{safe_id}"
    arrow_svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 32 32">'
        f'<defs><linearGradient id="{grad_id}" x1="0" y1="0" x2="1" y2="1">'
        f'<stop offset="0" stop-color="{c0}"/><stop offset="1" stop-color="{c1}"/></linearGradient></defs>'
        f'<path d="{_SWEEZY_NET_ARROW_D}" fill="url(#{grad_id})" stroke="#111" stroke-width="1.7" stroke-linejoin="round"/>'
        f'<g transform="translate(16.5 16.5) scale(.46)">{emb_svg}</g></svg>'
    )
    pointer_svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 32 32">{emb_svg}</svg>'
    )
    cursor_path = _unique_dest(dest_dir, f"{safe_id}--cursor", ".svg")
    pointer_path = _unique_dest(dest_dir, f"{safe_id}--pointer", ".svg")
    cursor_path.write_text(arrow_svg, encoding="utf-8")
    pointer_path.write_text(pointer_svg, encoding="utf-8")
    return [cursor_path, pointer_path], sanitize_theme_name(title), "Rendered vector SVGs from sweezycursors.net"


def fetch_cursor_sources(raw_url: str, dest_dir: Path) -> tuple[list[Path], str, str]:
    """Fetch a direct cursor/archive URL OR resolve any HTML cursor webpage into local files.

    Returns (downloaded_paths, label_hint, source_note).
    """
    dest_dir.mkdir(parents=True, exist_ok=True)
    original_url = str(raw_url or "").strip()
    host = (urlparse(original_url).hostname or "").lower()

    # 1. Pling / GNOME-Look / KDE Store OCS API resolution.
    pling_links, pling_title = _resolve_pling_urls(original_url)
    for link in pling_links:
        try:
            saved = fetch_url_to_file(link, dest_dir, referer=original_url)
            return [saved], pling_title or saved.stem, f"Resolved archive from {host}"
        except Exception:
            continue

    # 2. Fetch normalized URL directly (with original page as Referer for detail endpoints).
    target_url = _validate_public_url(normalize_cursor_url(original_url))
    referer = original_url if target_url != original_url else ""
    with _open_url_response(target_url, referer=referer) as resp:
        final_url = resp.geturl() or target_url
        _validate_public_url(final_url)
        content_type = resp.headers.get("Content-Type") or ""
        head = resp.read(512)
        if not head:
            raise ValueError("Response from link was empty.")

        if not _looks_like_html(head, content_type):
            saved = _save_stream_to_file(resp, head, final_url, dest_dir, content_type)
            return [saved], saved.stem, f"Downloaded directly from {urlparse(final_url).hostname or 'link'}"

        # 3. HTML webpage: parse for archives, .cur/.ani links, CSS cursor URLs, or cursor images.
        chunks = [head]
        total = len(head)
        while total < MAX_HTML_BYTES:
            chunk = resp.read(65536)
            if not chunk:
                break
            chunks.append(chunk)
            total += len(chunk)
        html_text = b"".join(chunks).decode("utf-8", errors="replace")

    page_host = urlparse(final_url).hostname or host or "page"
    if page_host.lower() in {"sweezycursors.net", "www.sweezycursors.net"}:
        sweezy = _resolve_sweezycursors_net(html_text, original_url, dest_dir)
        if sweezy is not None:
            return sweezy

    tier, candidates, page_title = extract_cursor_candidates(html_text, final_url)
    clean_title = re.sub(r"\s*[-|–—]\s*(?:RealWorld|Cursors-4U|Sweezy|Custom Cursor|GNOME-Look|KDE Store).*$", "", page_title, flags=re.IGNORECASE).strip()

    if tier == "none" or not candidates:
        page_host_l = page_host.lower()
        if page_host_l in {"sweezycursors.net", "www.sweezycursors.net"}:
            raise ValueError(
                "Open a specific cursor on sweezycursors.net (e.g. #cursor-sakura-breeze) so it can be rendered, "
                "or download the .zip/.cur in your browser and use Import pack."
            )
        if urlparse(original_url).fragment:
            raise ValueError(
                f"No downloadable cursor files found on {page_host}. "
                "This link uses a client-side JavaScript view (#...) — download the .zip or .cur in your browser and use Import pack."
            )
        raise ValueError(
            f"No downloadable cursor files found on {page_host}. "
            "The site may require logging in or a browser download button — download the file manually and use Import pack."
        )

    if tier == "archive":
        last_err: Exception | None = None
        for url in candidates:
            try:
                saved = fetch_url_to_file(url, dest_dir, referer=final_url)
                return [saved], clean_title or saved.stem, f"Resolved archive from {page_host}"
            except Exception as exc:
                last_err = exc
        raise ValueError(f"Found download link(s) on {page_host}, but none could be fetched: {last_err}")

    downloaded: list[Path] = []
    for url in candidates[:MAX_PAGE_ASSETS]:
        try:
            saved = fetch_url_to_file(url, dest_dir, referer=final_url)
            downloaded.append(saved)
        except Exception:
            continue
    if not downloaded:
        raise ValueError(f"Found {len(candidates)} cursor link(s) on {page_host}, but none could be downloaded.")
    label = f"Resolved {len(downloaded)} {tier.replace('-', ' ')} from {page_host}"
    return downloaded, clean_title or downloaded[0].stem, label


def _find_linux_theme_dir(root: Path) -> Path | None:
    """Detect a prebuilt Linux cursor theme directory (index.theme + cursors/ or hyprcursors/)."""
    candidates = [root] + sorted(p for p in root.rglob("*") if p.is_dir())
    for d in candidates:
        if (d / "cursors").is_dir() or (d / "hyprcursors").is_dir():
            if (d / "index.theme").is_file() or (d / "cursor.theme").is_file() or (d / "manifest.hl").is_file():
                return d
    return None


def _read_theme_title(theme_dir: Path) -> str:
    for meta in (theme_dir / "cursor.theme", theme_dir / "index.theme"):
        if not meta.is_file():
            continue
        for line in _read_text_auto(meta).splitlines():
            m = re.match(r"^\s*Name\s*=\s*(.+)$", line)
            if m:
                return m.group(1).strip()
    return theme_dir.name


def parse_cursor_pack(manifest_path: Path, aliases_data: dict) -> dict:
    """Load and validate a portable cursor-pack.json manifest and its bundled assets."""
    pack_root = manifest_path.parent.resolve()
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or data.get("format") not in (PACK_FORMAT_ID, None):
        raise ValueError("Invalid cursor-pack.json format.")
    roles_by_id = {r["id"]: r for r in aliases_data["roles"]}
    resolved_items = []
    for idx, entry in enumerate(data.get("items") or []):
        if not isinstance(entry, dict):
            continue
        role = str(entry.get("role") or "skip")
        if role != "skip" and role not in roles_by_id:
            continue
        rel = str(entry.get("asset") or "").strip().replace("\\", "/")
        if not rel or rel.startswith("/"):
            continue
        asset_path = (pack_root / rel).resolve()
        if pack_root not in asset_path.parents or not asset_path.is_file():
            raise ValueError(f"Pack asset path escapes archive or is missing: {rel}")
        resolved_items.append({
            "role": role,
            "path": asset_path,
            "hotspotX": float(entry.get("hotspotX", 0.0)),
            "hotspotY": float(entry.get("hotspotY", 0.0)),
            "keepHotspot": bool(entry.get("keepHotspot", asset_path.suffix.lower() in WIN_EXTS)),
            "rotateDeg": int(entry.get("rotateDeg", 0)) % 360,
        })
    if not resolved_items:
        raise ValueError("cursor-pack.json contains no usable cursor assets.")
    return {"manifest": data, "items": resolved_items, "root": pack_root}


# ---------------------------------------------------------------------------
# Subcommands
# ---------------------------------------------------------------------------

def cmd_capabilities(_args: argparse.Namespace) -> dict:
    return {
        "pillow": HAVE_PILLOW,
        "numpy": HAVE_NUMPY,
        "hyprcursorUtil": shutil.which("hyprcursor-util") is not None,
        "xcursorgen": shutil.which("xcursorgen") is not None,
        "magick": shutil.which("magick") is not None or shutil.which("convert") is not None,
        "rsvgConvert": shutil.which("rsvg-convert") is not None,
        "win2xcur": shutil.which("win2xcur") is not None,
        "iconsDir": str(icons_dir()),
    }


def _collect_inputs(paths: list[str], tmp_extract: Path) -> tuple[list[Path], list[Path], list[Path], list[Path], str]:
    files: list[Path] = []
    infs: list[Path] = []
    packs: list[Path] = []
    linux_themes: list[Path] = []
    suggested_name = "CustomCursor"

    def scan_dir(root: Path) -> None:
        theme = _find_linux_theme_dir(root)
        if theme is not None:
            linux_themes.append(theme)
        for child in sorted(root.rglob("*")):
            if not child.is_file():
                continue
            low = child.name.lower()
            if low == PACK_MANIFEST_NAME:
                packs.append(child)
            elif child.suffix.lower() == ".inf":
                infs.append(child)
            elif child.suffix.lower() in SUPPORTED_EXTS:
                # Skip preview PNGs inside an already-detected theme's hyprcursors.
                if theme is not None and (theme in child.parents):
                    continue
                files.append(child)

    for raw in paths:
        p = Path(raw).expanduser().resolve()
        if not p.exists():
            raise FileNotFoundError(f"Path not found: {p}")
        if p.is_dir():
            suggested_name = sanitize_theme_name(p.name)
            scan_dir(p)
        elif _is_archive_path(p):
            stem = p.name
            for suf in (".tar.gz", ".tar.xz", ".tar.bz2", ".zip", ".tgz", ".txz", ".tbz2", ".tar"):
                if stem.lower().endswith(suf):
                    stem = stem[: -len(suf)]
                    break
            suggested_name = sanitize_theme_name(stem)
            sub = tmp_extract / sanitize_theme_name(stem)
            _extract_archive(p, sub)
            scan_dir(sub)
        elif p.name.lower() == PACK_MANIFEST_NAME:
            suggested_name = sanitize_theme_name(p.parent.name)
            packs.append(p)
        elif p.suffix.lower() == ".inf":
            suggested_name = sanitize_theme_name(p.parent.name)
            infs.append(p)
            for child in sorted(p.parent.rglob("*")):
                if child.is_file() and child.suffix.lower() in WIN_EXTS:
                    files.append(child)
        elif p.suffix.lower() in SUPPORTED_EXTS:
            if len(paths) == 1:
                suggested_name = sanitize_theme_name(p.stem)
            files.append(p)
        else:
            raise ValueError(f"Unsupported file format: {p.name}")

    # Deduplicate while preserving order, preferring .cur/.ani over same-stem image companions
    # (e.g. Sweezy complete packs include both foo--cursor.cur and foo--cursor.png).
    seen: set[Path] = set()
    unique_files = []
    for f in files:
        if f not in seen:
            seen.add(f)
            unique_files.append(f)
    win_stems = {(f.parent.resolve(), f.stem.lower()) for f in unique_files if f.suffix.lower() in WIN_EXTS}
    if win_stems:
        unique_files = [
            f for f in unique_files
            if f.suffix.lower() in WIN_EXTS or (f.parent.resolve(), f.stem.lower()) not in win_stems
        ]
    return unique_files, infs, packs, linux_themes, suggested_name


def _inspect_resolved_paths(paths: list[str], source_url: str = "", label_hint: str = "") -> dict:
    require_pillow()
    aliases_data = load_aliases()
    # Keep extracted files under cache so preview paths and subsequent build() can read them.
    session_dir = preview_cache_dir() / f"session-{os.getpid()}-{int.from_bytes(os.urandom(3), 'big'):06x}"
    session_dir.mkdir(parents=True, exist_ok=True)

    files, infs, packs, linux_themes, suggested_name = _collect_inputs(paths, session_dir)
    if label_hint and suggested_name in ("", "CustomCursor", "download"):
        suggested_name = sanitize_theme_name(label_hint)

    # 1. Portable cursor-pack.json archive (created & shared from Cursor Studio).
    if packs:
        pack = parse_cursor_pack(packs[0], aliases_data)
        manifest = pack["manifest"]
        pack_name = sanitize_theme_name(str(manifest.get("name") or suggested_name))
        items = []
        for idx, entry in enumerate(pack["items"]):
            f = entry["path"]
            frames, fmt = load_source_frames(f, max_target_size=128)
            f0 = frames[0]
            preview_path = session_dir / f"preview-{idx}.png"
            f0.image.save(preview_path, "PNG")
            items.append({
                "id": f"item-{idx}",
                "name": f.name,
                "path": str(f),
                "format": fmt,
                "role": entry["role"],
                "confidence": "pack",
                "width": f0.image.width,
                "height": f0.image.height,
                "frames": len(frames),
                "delayMs": f0.delay_ms,
                "hotspotX": round(entry["hotspotX"], 4),
                "hotspotY": round(entry["hotspotY"], 4),
                "keepHotspot": entry["keepHotspot"],
                "rotateDeg": int(entry.get("rotateDeg", 0)) % 360,
                "previewPng": str(preview_path),
            })
        role_ids = {it["role"] for it in items if it["role"] != "skip"}
        detected = "two" if (manifest.get("kind") == "two" or (len(items) <= 2 and role_ids <= {"default", "pointer"})) else "pack"
        return {
            "ok": True,
            "suggestedName": pack_name,
            "sourceKind": "cursor-pack",
            "detectedMode": detected,
            "sourceUrl": source_url,
            "sessionDir": str(session_dir),
            "infFound": False,
            "packMeta": {
                "title": str(manifest.get("title") or pack_name),
                "author": str(manifest.get("author") or ""),
                "comment": str(manifest.get("comment") or ""),
                "inherits": str(manifest.get("inherits") or "Bibata-Modern-Classic"),
                "sizes": manifest.get("sizes") or DEFAULT_SIZES,
                "scaling": str(manifest.get("scaling") or "bilinear"),
                "bgRemove": str(manifest.get("bgRemove") or "none"),
                "bgTolerance": float(manifest.get("bgTolerance", 28.0)),
                "trimAlpha": bool(manifest.get("trimAlpha", False)),
                "paddingPct": float(manifest.get("paddingPct", 0.0)),
                "shadow": bool(manifest.get("shadow", False)),
                "outlineEnabled": bool(manifest.get("outlineEnabled", False)),
                "outlineColor": str(manifest.get("outlineColor") or "#FFFFFF"),
                "rotateDeg": int(manifest.get("rotateDeg", 0)),
                "flipX": bool(manifest.get("flipX", False)),
                "twoImageExtraPointerAliases": bool(manifest.get("twoImageExtraPointerAliases", True)),
            },
            "items": items,
        }

    # 2. Prebuilt Linux cursor theme archive (index.theme + cursors/ or hyprcursors/).
    if linux_themes and not files:
        theme_dir = linux_themes[0]
        title = _read_theme_title(theme_dir)
        theme_name = sanitize_theme_name(theme_dir.name if theme_dir.name not in ("", "work") else title)
        has_xcur = (theme_dir / "cursors").is_dir()
        has_hypr = (theme_dir / "hyprcursors").is_dir()
        shape_count = len(list((theme_dir / "cursors").iterdir())) if has_xcur else 0
        return {
            "ok": True,
            "suggestedName": theme_name,
            "title": title,
            "sourceKind": "linux-theme",
            "detectedMode": "linux-theme",
            "linuxThemeDir": str(theme_dir),
            "hasXcursor": has_xcur,
            "hasHyprcursor": has_hypr,
            "shapeCount": shape_count,
            "sourceUrl": source_url,
            "sessionDir": str(session_dir),
            "infFound": False,
            "items": [],
        }

    if not files:
        raise ValueError("No supported cursor or image files found.")

    inf_map: dict[str, Path] = {}
    for inf in infs:
        parsed = parse_windows_inf(inf, aliases_data)
        if parsed:
            inf_map = parsed
            break
    role_by_path = {path.resolve(): role for role, path in inf_map.items()}

    items = []
    used_roles: set[str] = set()
    for idx, f in enumerate(files):
        frames, fmt = load_source_frames(f, max_target_size=128)
        f0 = frames[0]
        hx_norm = f0.hotspot_x / max(1, f0.image.width - 1) if f0.image.width > 1 else 0.0
        hy_norm = f0.hotspot_y / max(1, f0.image.height - 1) if f0.image.height > 1 else 0.0

        preview_path = session_dir / f"preview-{idx}.png"
        f0.image.save(preview_path, "PNG")

        if f.resolve() in role_by_path:
            role, confidence = role_by_path[f.resolve()], "inf"
        else:
            role, confidence = guess_role_from_name(f.name, aliases_data)
            if role in used_roles:
                role, confidence = "skip", "duplicate"
        if role != "skip":
            used_roles.add(role)

        items.append({
            "id": f"item-{idx}",
            "name": f.name,
            "path": str(f),
            "format": fmt,
            "role": role,
            "confidence": confidence,
            "width": f0.image.width,
            "height": f0.image.height,
            "frames": len(frames),
            "delayMs": f0.delay_ms,
            "hotspotX": round(hx_norm, 4),
            "hotspotY": round(hy_norm, 4),
            "keepHotspot": fmt in ("cur", "ani"),
            "previewPng": str(preview_path),
        })

    # Smart auto-decision: 1 or 2 files -> "two" (normal + hover/link).
    if len(items) == 1:
        if items[0]["role"] == "skip":
            items[0]["role"] = "default"
            items[0]["confidence"] = "single"
        detected_mode = "two"
    elif len(items) == 2:
        roles = [it["role"] for it in items]
        if set(roles) <= {"default", "pointer", "skip"}:
            # Ensure both slots map cleanly even for unnamed pairs (e.g. img1.png + img2.png).
            if roles[0] == "default" and roles[1] == "skip":
                items[1]["role"] = "pointer"
                items[1]["confidence"] = "pair"
            elif roles[1] == "default" and roles[0] == "skip":
                items[0]["role"] = "pointer"
                items[0]["confidence"] = "pair"
            elif roles[0] == "pointer" and roles[1] == "skip":
                items[1]["role"] = "default"
                items[1]["confidence"] = "pair"
            elif roles[1] == "pointer" and roles[0] == "skip":
                items[0]["role"] = "default"
                items[0]["confidence"] = "pair"
            elif roles[0] == "skip" and roles[1] == "skip":
                items[0]["role"] = "default"
                items[0]["confidence"] = "pair"
                items[1]["role"] = "pointer"
                items[1]["confidence"] = "pair"
            detected_mode = "two"
        else:
            detected_mode = "pack"
    else:
        detected_mode = "pack"

    has_win = any(it["format"] in ("cur", "ani") for it in items)
    return {
        "ok": True,
        "suggestedName": suggested_name,
        "sourceKind": "winpack" if (has_win or len(items) > 2) else ("winfile" if has_win else "image"),
        "detectedMode": detected_mode,
        "sourceUrl": source_url,
        "sessionDir": str(session_dir),
        "infFound": bool(inf_map),
        "items": items,
    }


def cmd_inspect(args: argparse.Namespace) -> dict:
    return _inspect_resolved_paths(args.paths)


def cmd_fetch(args: argparse.Namespace) -> dict:
    session_dir = preview_cache_dir() / f"session-dl-{os.getpid()}-{int.from_bytes(os.urandom(3), 'big'):06x}"
    session_dir.mkdir(parents=True, exist_ok=True)
    try:
        downloaded, label_hint, source_note = fetch_cursor_sources(args.url, session_dir)
        result = _inspect_resolved_paths([str(p) for p in downloaded], source_url=args.url, label_hint=label_hint)
        if (urlparse(args.url.strip()).hostname or "").lower() in {"sweezycursors.net", "www.sweezycursors.net"}:
            for item in result.get("items") or []:
                if item.get("format") == "svg":
                    if item.get("role") == "pointer":
                        item["hotspotX"] = 0.375
                        item["hotspotY"] = 0.1875
                    else:
                        item["hotspotX"] = 0.125
                        item["hotspotY"] = 0.09375
        result["sourceNote"] = source_note
        return result
    except Exception:
        shutil.rmtree(session_dir, ignore_errors=True)
        raise


def _write_hyprcursor_theme(
    stage_dir: Path,
    theme_name: str,
    comment: str,
    hypr_entries: list[dict],
) -> bool:
    """Compile Hyprcursor .hlc archives via hyprcursor-util if available."""
    util = shutil.which("hyprcursor-util")
    if not util or not hypr_entries:
        return False

    with tempfile.TemporaryDirectory(prefix="ii-hyprcur-") as tmp:
        tmp_path = Path(tmp)
        work = tmp_path / "work"
        work_cursors = work / "hyprcursors"
        work_cursors.mkdir(parents=True)
        (work / "manifest.hl").write_text(
            f"name = {theme_name}\n"
            f"description = {comment or 'Custom cursor theme'}\n"
            f"version = 0.1\n"
            f"cursors_directory = hyprcursors\n",
            encoding="utf-8",
        )

        for entry in hypr_entries:
            shape_dir = work_cursors / entry["canonical"]
            shape_dir.mkdir(parents=True, exist_ok=True)
            lines = [
                f"resize_algorithm = {'nearest' if entry['scaling'] == 'nearest' else 'bilinear'}",
                f"hotspot_x = {entry['hx_norm']:.4f}",
                f"hotspot_y = {entry['hy_norm']:.4f}",
            ]
            for ov in entry["overrides"]:
                lines.append(f"define_override = {ov}")

            svg_path: Path | None = entry.get("svg_path")
            if svg_path is not None:
                dest_svg = shape_dir / "shape.svg"
                shutil.copy2(svg_path, dest_svg)
                lines.append(f"define_size = {max(entry['sizes'])}, shape.svg")
            else:
                frames: list["Image.Image"] = entry["frames"]
                delays: list[int] = entry["delays"]
                for size in entry["sizes"]:
                    for fi, frame in enumerate(frames):
                        fname = f"{size}-{fi}.png"
                        render_size(frame, size, entry["scaling"]).save(shape_dir / fname, "PNG")
                        if len(frames) > 1:
                            lines.append(f"define_size = {size}, {fname}, {delays[fi]}")
                        else:
                            lines.append(f"define_size = {size}, {fname}")
            (shape_dir / "meta.hl").write_text("\n".join(lines) + "\n", encoding="utf-8")

        out_dir = tmp_path / "compiled"
        out_dir.mkdir(parents=True)
        res = subprocess.run(
            [util, "--create", str(work), "-o", str(out_dir)],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise RuntimeError(f"hyprcursor-util failed: {(res.stderr or res.stdout).strip()}")

        # hyprcursor-util creates compiled/theme_<name>/ containing manifest.hl and hyprcursors/.
        compiled_root = out_dir
        for candidate in out_dir.iterdir():
            if candidate.is_dir() and (candidate / "hyprcursors").is_dir():
                compiled_root = candidate
                break
        if not (compiled_root / "hyprcursors").is_dir():
            raise RuntimeError("hyprcursor-util produced no hyprcursors directory")

        shutil.copy2(compiled_root / "manifest.hl", stage_dir / "manifest.hl")
        shutil.copytree(compiled_root / "hyprcursors", stage_dir / "hyprcursors")
    return True


def build_from_spec(spec: dict, target_root: Path | None = None) -> dict:
    """Build and atomically install a cursor theme from a JSON spec dict."""
    require_pillow()
    aliases_data = load_aliases()
    roles_by_id = {r["id"]: r for r in aliases_data["roles"]}

    theme_name = validate_theme_name(spec.get("name", ""))
    display_name = str(spec.get("title") or theme_name).strip()
    comment = str(spec.get("comment") or "Custom cursor theme created with Cursor Studio").strip()
    inherits = str(spec.get("inherits") or "Bibata-Modern-Classic").strip()
    if inherits == theme_name or "/" in inherits or inherits.startswith("."):
        inherits = "core"
    sizes = sorted({max(8, min(MAX_CURSOR_SIDE, int(s))) for s in (spec.get("sizes") or DEFAULT_SIZES)})
    scaling = "nearest" if spec.get("scaling") == "nearest" else "bilinear"
    formats = set(spec.get("formats") or ["xcursor", "hyprcursor"])
    overwrite = bool(spec.get("overwrite", True))
    two_image_extra = bool(spec.get("twoImageExtraPointerAliases", False))
    global_shadow = bool(spec.get("shadow", False))
    global_outline = int(spec.get("outlineWidth", 0) or 0)
    global_outline_color = str(spec.get("outlineColor") or "#FFFFFF")
    global_bg_remove = str(spec.get("bgRemove") or "none")
    global_bg_tolerance = float(spec.get("bgTolerance", 28.0))
    global_bg_color = spec.get("bgColor") or None
    global_trim = bool(spec.get("trimAlpha", False))
    global_padding = float(spec.get("paddingPct", 0.0))

    raw_items = spec.get("items") or []
    active_items = [it for it in raw_items if it.get("role") and it.get("role") != "skip" and it.get("path")]
    if not active_items:
        raise ValueError("Add at least one image or cursor file before building.")

    dest_root = (target_root or icons_dir()).expanduser().resolve()
    dest_root.mkdir(parents=True, exist_ok=True)
    final_dir = dest_root / theme_name
    if final_dir.exists() and not overwrite:
        raise FileExistsError(f"Theme {theme_name!r} already exists. Enable overwrite or pick another name.")

    stage_dir = Path(tempfile.mkdtemp(prefix=f".{sanitize_theme_name(theme_name)}-", dir=str(dest_root)))
    os.chmod(stage_dir, 0o755)
    cursors_dir = stage_dir / "cursors"
    aliases_created = 0
    shapes_built = 0
    hypr_entries: list[dict] = []
    hypr_built = False

    try:
        if "xcursor" in formats:
            cursors_dir.mkdir(parents=True, exist_ok=True)

        written_names: set[str] = set()
        for item in active_items:
            role_id = str(item["role"])
            role_info = roles_by_id.get(role_id)
            if role_info is None:
                raise ValueError(f"Unknown cursor role: {role_id}")

            src_path = Path(str(item["path"])).expanduser().resolve()
            if not src_path.is_file():
                raise FileNotFoundError(f"Source file not found: {src_path}")

            frames, fmt = load_source_frames(src_path, max_target_size=max(sizes))
            keep_embedded = bool(item.get("keepHotspot", fmt in ("cur", "ani")))
            hotspot_norm = None
            if not keep_embedded:
                hx = float(item.get("hotspotX", role_info["defaultHotspot"][0]))
                hy = float(item.get("hotspotY", role_info["defaultHotspot"][1]))
                hotspot_norm = (hx, hy)

            bg_mode = str(item.get("bgRemove", global_bg_remove))
            if fmt in ("cur", "ani") and "bgRemove" not in item:
                bg_mode = "none"

            rgba_frames, final_hx, final_hy, delays = prepare_canvas_frames(
                frames,
                hotspot_norm,
                bg_remove=bg_mode,
                bg_tolerance=float(item.get("bgTolerance", global_bg_tolerance)),
                bg_color=item.get("bgColor", global_bg_color),
                trim_alpha=bool(item.get("trimAlpha", global_trim if fmt not in ("cur", "ani") else False)),
                padding_pct=float(item.get("paddingPct", global_padding if fmt not in ("cur", "ani") else 0.0)),
                rotate_deg=float(item.get("rotateDeg", 0.0)),
                flip_x=bool(item.get("flipX", False)),
                outline_width=int(item.get("outlineWidth", global_outline if fmt not in ("cur", "ani") else 0) or 0),
                outline_color=str(item.get("outlineColor", global_outline_color)),
                shadow=bool(item.get("shadow", global_shadow)),
                delay_override_ms=int(item.get("delayMs", 0) or 0),
                scaling=scaling,
            )

            canonical = role_info["canonical"]
            overrides = list(role_info.get("aliases", []))
            if role_id == "pointer" and two_image_extra:
                for extra in aliases_data.get("twoImageExtraPointerAliases", []):
                    if extra not in overrides:
                        overrides.append(extra)

            if "xcursor" in formats:
                binary = encode_xcursor(rgba_frames, final_hx, final_hy, delays, sizes, scaling)
                out_file = cursors_dir / canonical
                if out_file.is_symlink() or out_file.exists():
                    out_file.unlink()
                out_file.write_bytes(binary)
                written_names.add(canonical)
                shapes_built += 1

                for alias in overrides:
                    if alias == canonical or alias in written_names:
                        continue
                    link_path = cursors_dir / alias
                    if link_path.is_symlink() or link_path.exists():
                        link_path.unlink()
                    os.symlink(canonical, link_path)
                    written_names.add(alias)
                    aliases_created += 1

            # Preserve raw SVG only when no raster edits were requested.
            can_preserve_svg = (
                fmt == "svg"
                and not item.get("shadow", global_shadow)
                and int(item.get("outlineWidth", global_outline) or 0) == 0
                and bg_mode == "none"
                and not bool(item.get("trimAlpha", global_trim))
                and abs(float(item.get("rotateDeg", 0.0))) < 0.01
                and not bool(item.get("flipX", False))
            )
            hypr_entries.append({
                "canonical": canonical,
                "overrides": overrides,
                "hx_norm": final_hx,
                "hy_norm": final_hy,
                "frames": rgba_frames,
                "delays": delays,
                "sizes": sizes,
                "scaling": scaling,
                "svg_path": src_path if can_preserve_svg else None,
            })

        theme_ini = (
            f"[Icon Theme]\n"
            f"Name={display_name}\n"
            f"Comment={comment}\n"
            f"Inherits={inherits}\n"
        )
        (stage_dir / "index.theme").write_text(theme_ini, encoding="utf-8")
        (stage_dir / "cursor.theme").write_text(theme_ini, encoding="utf-8")

        if "hyprcursor" in formats and shutil.which("hyprcursor-util"):
            hypr_built = _write_hyprcursor_theme(stage_dir, display_name, comment, hypr_entries)

        # Atomic swap via backup directory on same filesystem.
        backup_dir = None
        if final_dir.exists():
            backup_dir = dest_root / f".{sanitize_theme_name(theme_name)}-bak-{os.getpid()}"
            if backup_dir.exists():
                shutil.rmtree(backup_dir)
            final_dir.rename(backup_dir)
        try:
            stage_dir.rename(final_dir)
        except Exception:
            if backup_dir and backup_dir.exists():
                backup_dir.rename(final_dir)
            raise
        if backup_dir and backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
    except Exception:
        if stage_dir.exists():
            shutil.rmtree(stage_dir, ignore_errors=True)
        raise

    return {
        "ok": True,
        "theme": theme_name,
        "title": display_name,
        "dir": str(final_dir),
        "xcursor": "xcursor" in formats,
        "hyprcursor": hypr_built,
        "shapesBuilt": shapes_built,
        "aliasesCreated": aliases_created,
        "sizes": sizes,
    }


def _parse_hotspot(raw: str | None) -> tuple[float, float] | None:
    if not raw:
        return None
    parts = [p.strip() for p in raw.split(",")]
    if len(parts) != 2:
        raise ValueError("Hotspot must be 'x,y' normalized between 0.0 and 1.0")
    return (float(parts[0]), float(parts[1]))


def cmd_build(args: argparse.Namespace) -> dict:
    raw = sys.stdin.read() if args.spec == "-" else Path(args.spec).read_text(encoding="utf-8")
    spec = json.loads(raw)
    target = Path(args.out_dir) if args.out_dir else None
    return build_from_spec(spec, target_root=target)


def cmd_two_images(args: argparse.Namespace) -> dict:
    sizes = [int(s.strip()) for s in args.sizes.split(",") if s.strip()]
    items = []
    nh = _parse_hotspot(args.normal_hotspot) or (0.0, 0.0)
    items.append({
        "role": "default",
        "path": args.normal,
        "keepHotspot": False,
        "hotspotX": nh[0],
        "hotspotY": nh[1],
    })
    if args.pointer:
        ph = _parse_hotspot(args.pointer_hotspot) or (0.25, 0.05)
        items.append({
            "role": "pointer",
            "path": args.pointer,
            "keepHotspot": False,
            "hotspotX": ph[0],
            "hotspotY": ph[1],
        })
    spec = {
        "name": args.name,
        "inherits": args.inherits,
        "sizes": sizes,
        "scaling": args.scaling,
        "formats": ["xcursor"] if args.no_hyprcursor else ["xcursor", "hyprcursor"],
        "bgRemove": args.bg_remove,
        "bgTolerance": args.bg_tolerance,
        "trimAlpha": args.trim,
        "paddingPct": args.padding,
        "shadow": args.shadow,
        "outlineWidth": args.outline,
        "outlineColor": args.outline_color,
        "twoImageExtraPointerAliases": not args.no_extra_links,
        "items": items,
    }
    target = Path(args.out_dir) if args.out_dir else None
    return build_from_spec(spec, target_root=target)


def cmd_convert(args: argparse.Namespace) -> dict:
    require_pillow()
    aliases_data = load_aliases()
    with tempfile.TemporaryDirectory(prefix="ii-curconv-") as tmp:
        files, infs, suggested = _collect_inputs([args.path], Path(tmp))
        if not files:
            raise ValueError("No supported cursor files found.")
        inf_map: dict[str, Path] = {}
        for inf in infs:
            parsed = parse_windows_inf(inf, aliases_data)
            if parsed:
                inf_map = parsed
                break
        role_by_path = {path.resolve(): role for role, path in inf_map.items()}
        used: set[str] = set()
        items = []
        for f in files:
            if f.resolve() in role_by_path:
                role = role_by_path[f.resolve()]
            else:
                role, _ = guess_role_from_name(f.name, aliases_data)
            if role == "skip" or role in used:
                continue
            used.add(role)
            items.append({
                "role": role,
                "path": str(f),
                "keepHotspot": f.suffix.lower() in WIN_EXTS,
                "shadow": args.shadow,
            })
        if not items:
            raise ValueError("Could not map any cursor files to Linux roles.")
        sizes = [int(s.strip()) for s in args.sizes.split(",") if s.strip()]
        spec = {
            "name": args.name or suggested,
            "inherits": args.inherits,
            "sizes": sizes,
            "scaling": args.scaling,
            "formats": ["xcursor"] if args.no_hyprcursor else ["xcursor", "hyprcursor"],
            "shadow": args.shadow,
            "items": items,
        }
        target = Path(args.out_dir) if args.out_dir else None
        return build_from_spec(spec, target_root=target)


def cmd_preview(args: argparse.Namespace) -> dict:
    """Render a processed preview PNG for one cursor slot without installing a theme."""
    require_pillow()
    src_path = Path(args.path).expanduser().resolve()
    if not src_path.is_file():
        raise FileNotFoundError(f"Source file not found: {src_path}")
    frames, fmt = load_source_frames(src_path, max_target_size=128)
    keep_embedded = args.keep_hotspot and fmt in ("cur", "ani")
    hotspot_norm = None if keep_embedded else (args.hotspot_x, args.hotspot_y)
    rgba_frames, final_hx, final_hy, _delays = prepare_canvas_frames(
        frames[:1],
        hotspot_norm,
        bg_remove=args.bg_remove if fmt not in ("cur", "ani") or args.force_bg_remove else "none",
        bg_tolerance=args.bg_tolerance,
        bg_color=args.bg_color or None,
        trim_alpha=args.trim,
        padding_pct=args.padding,
        rotate_deg=args.rotate,
        flip_x=args.flip_x,
        outline_width=args.outline,
        outline_color=args.outline_color,
        shadow=args.shadow,
        scaling=args.scaling,
    )
    out_img = render_size(rgba_frames[0], min(256, max(64, int(args.size))), args.scaling)
    out_path = Path(args.out) if args.out else (preview_cache_dir() / f"live-{os.getpid()}-{int.from_bytes(os.urandom(3), 'big'):06x}.png")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_img.save(out_path, "PNG")
    return {
        "ok": True,
        "previewPng": str(out_path),
        "hotspotX": round(final_hx, 4),
        "hotspotY": round(final_hy, 4),
        "width": out_img.width,
        "height": out_img.height,
        "frames": len(frames),
        "format": fmt,
    }


def export_cursor_pack(spec: dict, dest_zip: Path) -> dict:
    """Export a portable shareable cursor pack (.zip with cursor-pack.json + assets/)."""
    aliases_data = load_aliases()
    roles_by_id = {r["id"]: r for r in aliases_data["roles"]}

    theme_name = validate_theme_name(spec.get("name") or "CustomCursor")
    display_name = str(spec.get("title") or theme_name).strip()
    author = str(spec.get("author") or "").strip()
    comment = str(spec.get("comment") or "Custom cursor pack exported from Cursor Studio").strip()
    raw_items = spec.get("items") or []
    active_items = [it for it in raw_items if it.get("role") and it.get("role") != "skip" and it.get("path")]
    if not active_items:
        raise ValueError("Add at least one cursor image or file before exporting.")

    role_ids = {str(it["role"]) for it in active_items}
    kind = str(spec.get("kind") or ("two" if (len(active_items) <= 2 and role_ids <= {"default", "pointer"}) else "pack"))

    out_path = dest_zip.expanduser().resolve()
    if out_path.suffix.lower() != ".zip":
        out_path = out_path.with_suffix(".zip")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_zip = out_path.parent / f".{sanitize_theme_name(out_path.stem)}-{os.getpid()}.tmp.zip"

    manifest_items = []
    used_asset_names: set[str] = set()
    try:
        with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for item in active_items:
                role = str(item["role"])
                if role not in roles_by_id:
                    raise ValueError(f"Unknown cursor role: {role}")
                src = Path(str(item["path"])).expanduser().resolve()
                if not src.is_file():
                    raise FileNotFoundError(f"Source file not found: {src}")
                ext = src.suffix.lower() or ".png"
                asset_base = sanitize_theme_name(role)
                asset_name = f"{asset_base}{ext}"
                suffix_i = 2
                while asset_name in used_asset_names:
                    asset_name = f"{asset_base}-{suffix_i}{ext}"
                    suffix_i += 1
                used_asset_names.add(asset_name)
                rel_asset = f"assets/{asset_name}"
                zf.write(src, rel_asset)
                entry_out = {
                    "role": role,
                    "asset": rel_asset,
                    "hotspotX": round(float(item.get("hotspotX", roles_by_id[role]["defaultHotspot"][0])), 4),
                    "hotspotY": round(float(item.get("hotspotY", roles_by_id[role]["defaultHotspot"][1])), 4),
                    "keepHotspot": bool(item.get("keepHotspot", ext in WIN_EXTS)),
                }
                slot_rot = int(item.get("slotRotateDeg", 0)) % 360
                if slot_rot:
                    entry_out["rotateDeg"] = slot_rot
                manifest_items.append(entry_out)

            manifest = {
                "format": PACK_FORMAT_ID,
                "version": 1,
                "kind": kind,
                "name": theme_name,
                "title": display_name,
                "author": author,
                "comment": comment,
                "inherits": str(spec.get("inherits") or "Bibata-Modern-Classic"),
                "sizes": spec.get("sizes") or DEFAULT_SIZES,
                "scaling": "nearest" if spec.get("scaling") == "nearest" else "bilinear",
                "formats": spec.get("formats") or ["xcursor", "hyprcursor"],
                "bgRemove": str(spec.get("bgRemove") or "none"),
                "bgTolerance": float(spec.get("bgTolerance", 28.0)),
                "trimAlpha": bool(spec.get("trimAlpha", False)),
                "paddingPct": float(spec.get("paddingPct", 0.0)),
                "shadow": bool(spec.get("shadow", False)),
                "outlineEnabled": bool(spec.get("outlineEnabled", False)),
                "outlineColor": str(spec.get("outlineColor") or "#FFFFFF"),
                "rotateDeg": int(spec.get("rotateDeg", 0)),
                "flipX": bool(spec.get("flipX", False)),
                "twoImageExtraPointerAliases": bool(spec.get("twoImageExtraPointerAliases", True)),
                "items": manifest_items,
            }
            zf.writestr(PACK_MANIFEST_NAME, json.dumps(manifest, indent=2) + "\n")
            readme = (
                f"# {display_name}\n\n"
                f"{comment}\n\n"
                + (f"Author: {author}\n\n" if author else "")
                + "## Import\n"
                "Open **Settings -> Hyprland -> Cursor & icons -> Make a custom cursor**,\n"
                "click **Import pack** (or paste a direct URL to this zip), and click **Create & apply**.\n"
            )
            zf.writestr("README.md", readme)
        tmp_zip.replace(out_path)
    except Exception:
        tmp_zip.unlink(missing_ok=True)
        raise

    return {
        "ok": True,
        "path": str(out_path),
        "kind": kind,
        "name": theme_name,
        "itemCount": len(manifest_items),
        "sizeBytes": out_path.stat().st_size,
    }


def cmd_export_pack(args: argparse.Namespace) -> dict:
    raw = sys.stdin.read() if args.spec == "-" else Path(args.spec).read_text(encoding="utf-8")
    spec = json.loads(raw)
    return export_cursor_pack(spec, Path(args.out))


def cmd_install_theme(args: argparse.Namespace) -> dict:
    """Atomically install a prebuilt Linux cursor theme directory into ~/.local/share/icons."""
    src_dir = Path(args.theme_dir).expanduser().resolve()
    if not src_dir.is_dir():
        raise FileNotFoundError(f"Theme directory not found: {src_dir}")
    if not ((src_dir / "cursors").is_dir() or (src_dir / "hyprcursors").is_dir()):
        raise ValueError("Directory does not contain cursors/ or hyprcursors/.")

    title = _read_theme_title(src_dir)
    theme_name = validate_theme_name(args.name or src_dir.name or title)
    dest_root = (Path(args.out_dir) if args.out_dir else icons_dir()).expanduser().resolve()
    dest_root.mkdir(parents=True, exist_ok=True)
    final_dir = dest_root / theme_name
    overwrite = bool(getattr(args, "overwrite", False))
    if final_dir.exists() and not overwrite:
        raise FileExistsError(f"Theme {theme_name!r} already exists. Enable overwrite or pick another name.")
    stage_dir = Path(tempfile.mkdtemp(prefix=f".{sanitize_theme_name(theme_name)}-", dir=str(dest_root)))
    os.chmod(stage_dir, 0o755)

    try:
        shutil.copytree(src_dir, stage_dir, symlinks=True, dirs_exist_ok=True)
        # Verify every symlink stays inside stage_dir so archives cannot escape ~/.local/share/icons.
        stage_resolved = stage_dir.resolve()
        for entry in stage_dir.rglob("*"):
            if entry.is_symlink():
                target = os.readlink(entry)
                if os.path.isabs(target):
                    raise ValueError(f"Absolute symlink rejected: {entry.name} -> {target}")
                resolved = (entry.parent / target).resolve()
                if stage_resolved not in resolved.parents and resolved != stage_resolved:
                    raise ValueError(f"Escaping symlink rejected: {entry.name} -> {target}")

        backup_dir = None
        if final_dir.exists():
            backup_dir = dest_root / f".{sanitize_theme_name(theme_name)}-bak-{os.getpid()}"
            if backup_dir.exists():
                shutil.rmtree(backup_dir)
            final_dir.rename(backup_dir)
        try:
            stage_dir.rename(final_dir)
        except Exception:
            if backup_dir and backup_dir.exists():
                backup_dir.rename(final_dir)
            raise
        if backup_dir and backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
    except Exception:
        if stage_dir.exists():
            shutil.rmtree(stage_dir, ignore_errors=True)
        raise

    has_xcur = (final_dir / "cursors").is_dir()
    has_hypr = (final_dir / "hyprcursors").is_dir()
    return {
        "ok": True,
        "theme": theme_name,
        "title": title,
        "dir": str(final_dir),
        "xcursor": has_xcur,
        "hyprcursor": has_hypr,
        "shapesBuilt": len([p for p in (final_dir / "cursors").iterdir() if not p.is_symlink()]) if has_xcur else 0,
        "aliasesCreated": len([p for p in (final_dir / "cursors").iterdir() if p.is_symlink()]) if has_xcur else 0,
    }


def _sync_store_index_after_remove(name: str, removed_path: Path, roots: list[Path]) -> bool:
    """Drop stale Cursor Store entry when the removed folder matches or no local copy remains."""
    state_base = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state"))
    idx_file = state_base / "quickshell" / "cursor-store" / "index.json"
    if not idx_file.is_file():
        return False
    try:
        data = json.loads(idx_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return False
    themes = data.get("themes") if isinstance(data, dict) else None
    if not isinstance(themes, dict) or name not in themes:
        return False

    entry = themes.get(name) if isinstance(themes.get(name), dict) else {}
    recorded_dir = str(entry.get("installDir") or "").strip()
    removed_resolved = removed_path.resolve()
    should_remove = False
    if recorded_dir:
        try:
            should_remove = Path(recorded_dir).expanduser().resolve() == removed_resolved
        except OSError:
            should_remove = False
    else:
        still_exists = any(
            (r / name).is_dir() and (((r / name) / "cursors").is_dir() or ((r / name) / "hyprcursors").is_dir())
            for r in roots
        )
        should_remove = not still_exists

    if not should_remove:
        return False
    themes.pop(name, None)
    tmp = idx_file.parent / f".{idx_file.name}-{os.getpid()}.tmp"
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    tmp.replace(idx_file)
    return True


def cmd_remove(args: argparse.Namespace) -> dict:
    name = validate_theme_name(args.name)
    roots = [Path(args.icons_dir).expanduser().resolve()] if args.icons_dir else [r.resolve() for r in user_icon_roots()]
    system_prefixes = [Path("/usr/share/icons").resolve(), Path("/usr/local/share/icons").resolve()]
    for root in roots:
        if any(root == sp or sp in root.parents for sp in system_prefixes):
            raise ValueError(f"Refusing to remove themes from system directory: {root}")

    explicit_dir = str(getattr(args, "dir", "") or "").strip()
    if explicit_dir:
        candidate = Path(explicit_dir).expanduser().resolve()
        if any(candidate == sp or sp in candidate.parents for sp in system_prefixes):
            raise ValueError(f"Refusing to remove themes from system directory: {candidate}")
        if candidate.parent not in roots:
            raise ValueError(f"Refusing to remove path outside allowed user icon directories: {candidate}")
        if candidate.name != name:
            raise ValueError(f"Selected directory {candidate.name!r} does not match theme name {name!r}.")
        if not candidate.is_dir():
            raise FileNotFoundError(f"User cursor theme directory not found: {candidate}")
        if not ((candidate / "cursors").is_dir() or (candidate / "hyprcursors").is_dir()):
            raise ValueError(f"{candidate} does not look like a cursor theme directory")
        shutil.rmtree(candidate)
        synced = _sync_store_index_after_remove(name, candidate, roots)
        return {"ok": True, "removed": [str(candidate)], "storeSynced": synced}

    matches: list[Path] = []
    for root in roots:
        candidate = (root / name).resolve()
        if candidate.parent != root:
            raise ValueError(f"Refusing to remove path outside {root}")
        if not candidate.is_dir():
            continue
        if not ((candidate / "cursors").is_dir() or (candidate / "hyprcursors").is_dir()):
            raise ValueError(f"{candidate} does not look like a cursor theme directory")
        matches.append(candidate)

    if not matches:
        raise FileNotFoundError(f"User cursor theme not found: {name}")
    if len(matches) > 1:
        joined = ", ".join(str(m) for m in matches)
        raise ValueError(f"Multiple installations of '{name}' found ({joined}). Specify --dir to delete only one.")

    target = matches[0]
    shutil.rmtree(target)
    synced = _sync_store_index_after_remove(name, target, roots)
    return {"ok": True, "removed": [str(target)], "storeSynced": synced}


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Create Linux cursor themes from images or Windows cursors.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("capabilities", help="Report available image and cursor tools as JSON.")

    p_inspect = sub.add_parser("inspect", help="Inspect image(s), .cur/.ani, archives, cursor-pack.json, Install.inf, or a folder.")
    p_inspect.add_argument("paths", nargs="+")

    p_fetch = sub.add_parser("fetch", help="Download a cursor image/archive from an http(s) URL and auto-classify it.")
    p_fetch.add_argument("url")

    p_prev = sub.add_parser("preview", help="Render a single processed preview PNG with transforms.")
    p_prev.add_argument("path")
    p_prev.add_argument("--out", default="")
    p_prev.add_argument("--size", type=int, default=192)
    p_prev.add_argument("--scaling", choices=["bilinear", "nearest"], default="bilinear")
    p_prev.add_argument("--keep-hotspot", action="store_true")
    p_prev.add_argument("--hotspot-x", type=float, default=0.0)
    p_prev.add_argument("--hotspot-y", type=float, default=0.0)
    p_prev.add_argument("--bg-remove", choices=["none", "edge-flood", "color-key"], default="none")
    p_prev.add_argument("--bg-tolerance", type=float, default=28.0)
    p_prev.add_argument("--bg-color", default="")
    p_prev.add_argument("--force-bg-remove", action="store_true")
    p_prev.add_argument("--trim", action="store_true")
    p_prev.add_argument("--padding", type=float, default=0.0)
    p_prev.add_argument("--rotate", type=float, default=0.0)
    p_prev.add_argument("--flip-x", action="store_true")
    p_prev.add_argument("--shadow", action="store_true")
    p_prev.add_argument("--outline", type=int, default=0)
    p_prev.add_argument("--outline-color", default="#FFFFFF")

    p_build = sub.add_parser("build", help="Build a cursor theme from a JSON spec file (or '-' for stdin).")
    p_build.add_argument("--spec", required=True)
    p_build.add_argument("--out-dir", default="")

    p_export = sub.add_parser("export-pack", help="Export a shareable cursor pack (.zip with cursor-pack.json + assets/).")
    p_export.add_argument("--spec", required=True)
    p_export.add_argument("--out", required=True)

    p_install = sub.add_parser("install-theme", help="Atomically install a prebuilt Linux cursor theme directory.")
    p_install.add_argument("theme_dir")
    p_install.add_argument("--name", default="")
    p_install.add_argument("--out-dir", default="")
    p_install.add_argument("--overwrite", action="store_true")

    p_two = sub.add_parser("two-images", help="Quickly build a cursor theme from 1 normal + 1 hover/link image.")
    p_two.add_argument("--normal", required=True)
    p_two.add_argument("--pointer", default="")
    p_two.add_argument("--name", required=True)
    p_two.add_argument("--inherits", default="Bibata-Modern-Classic")
    p_two.add_argument("--sizes", default="16,24,32,48,64")
    p_two.add_argument("--scaling", choices=["bilinear", "nearest"], default="bilinear")
    p_two.add_argument("--normal-hotspot", default="0,0")
    p_two.add_argument("--pointer-hotspot", default="0.25,0.05")
    p_two.add_argument("--bg-remove", choices=["none", "edge-flood", "color-key"], default="none")
    p_two.add_argument("--bg-tolerance", type=float, default=28.0)
    p_two.add_argument("--trim", action="store_true")
    p_two.add_argument("--padding", type=float, default=0.0)
    p_two.add_argument("--shadow", action="store_true")
    p_two.add_argument("--outline", type=int, default=0)
    p_two.add_argument("--outline-color", default="#FFFFFF")
    p_two.add_argument("--no-hyprcursor", action="store_true")
    p_two.add_argument("--no-extra-links", action="store_true")
    p_two.add_argument("--out-dir", default="")

    p_conv = sub.add_parser("convert", help="Convert a Windows .cur/.ani/.zip/folder into a Linux cursor theme.")
    p_conv.add_argument("path")
    p_conv.add_argument("--name", default="")
    p_conv.add_argument("--inherits", default="Bibata-Modern-Classic")
    p_conv.add_argument("--sizes", default="16,24,32,48,64")
    p_conv.add_argument("--scaling", choices=["bilinear", "nearest"], default="bilinear")
    p_conv.add_argument("--shadow", action="store_true")
    p_conv.add_argument("--no-hyprcursor", action="store_true")
    p_conv.add_argument("--out-dir", default="")

    p_rm = sub.add_parser("remove", help="Delete a user-installed cursor theme from ~/.local/share/icons or ~/.icons.")
    p_rm.add_argument("name")
    p_rm.add_argument("--dir", default="")
    p_rm.add_argument("--icons-dir", default="")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    dispatch = {
        "capabilities": cmd_capabilities,
        "inspect": cmd_inspect,
        "fetch": cmd_fetch,
        "preview": cmd_preview,
        "build": cmd_build,
        "export-pack": cmd_export_pack,
        "install-theme": cmd_install_theme,
        "two-images": cmd_two_images,
        "convert": cmd_convert,
        "remove": cmd_remove,
    }
    try:
        result = dispatch[args.cmd](args)
        print(json.dumps(result))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
