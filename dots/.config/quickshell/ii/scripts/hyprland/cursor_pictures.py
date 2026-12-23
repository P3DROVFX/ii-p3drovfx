#!/usr/bin/env python3
"""Pictures of a cursor theme, for the settings page.

Qt cannot load XCursor files, so the shapes the page shows are written out as PNGs. Themes
are looked up the way XCursor does, and a shape is only converted again when its file changed.

Usage: cursor_pictures.py OUT_DIR THEME...
Prints one line per theme: {"theme": name, "pictures": {shape: png path}}. A theme that ships
nothing but hyprcursors has no pictures.
"""

import json
import os
import struct
import sys
import zlib
from pathlib import Path

SHAPES = ("left_ptr", "hand2", "xterm", "watch", "crosshair", "fleur", "sb_h_double_arrow", "not-allowed")
IMAGE_CHUNK = 0xFFFD0002
WANTED_SIZE = 96
MAX_SIDE = 512


def search_path() -> list[Path]:
    dirs = [d for d in os.environ.get("XCURSOR_PATH", "").split(":") if d]
    data_home = os.environ.get("XDG_DATA_HOME") or "~/.local/share"
    dirs += ["~/.icons", f"{data_home}/icons", "/usr/share/icons"]
    return [Path(d).expanduser() for d in dirs]


def read_shape(path: Path) -> tuple[int, int, bytes]:
    """The image nearest to WANTED_SIZE: width, height, premultiplied BGRA."""
    data = path.read_bytes()
    if data[:4] != b"Xcur":
        raise ValueError("not an XCursor file")
    count = struct.unpack_from("<I", data, 12)[0]
    entries = (struct.unpack_from("<III", data, 16 + i * 12) for i in range(count))
    images = [(size, at) for kind, size, at in entries if kind == IMAGE_CHUNK]
    if not images:
        raise ValueError("no image")
    at = min(images, key=lambda image: abs(image[0] - WANTED_SIZE))[1]
    width, height = struct.unpack_from("<II", data, at + 16)
    pixels = data[at + 36:at + 36 + width * height * 4]
    if not 0 < width <= MAX_SIDE or not 0 < height <= MAX_SIDE or len(pixels) < width * height * 4:
        raise ValueError("bad image")
    return width, height, pixels


def png(width: int, height: int, pixels: bytes) -> bytes:
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for i in range(y * width * 4, (y + 1) * width * 4, 4):
            b, g, r, a = pixels[i:i + 4]
            if a:
                r, g, b = (min(255, v * 255 // a) for v in (r, g, b))
            rows += bytes((r, g, b, a))

    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows))) + chunk(b"IEND", b""))


def draw(theme: str, out: Path) -> dict[str, str]:
    if not theme or "/" in theme or theme.startswith("."):
        return {}
    cursors = next((d / theme / "cursors" for d in search_path() if (d / theme / "cursors").is_dir()), None)
    if cursors is None:
        return {}
    pictures = {}
    for shape in SHAPES:
        source, target = cursors / shape, out / theme / f"{shape}.png"
        try:
            changed = source.stat().st_mtime_ns
            if not target.exists() or target.stat().st_mtime_ns != changed:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(png(*read_shape(source)))
                os.utime(target, ns=(changed, changed))
        except (OSError, ValueError, struct.error):
            continue
        pictures[shape] = str(target)
    return pictures


def main() -> None:
    out = Path(sys.argv[1])
    for theme in sys.argv[2:]:
        print(json.dumps({"theme": theme, "pictures": draw(theme, out)}), flush=True)


if __name__ == "__main__":
    main()
