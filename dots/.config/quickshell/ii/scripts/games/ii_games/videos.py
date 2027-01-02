"""A piece of a game's trailer, to be behind the hub: from Steam's shop, without its sound.

It is a file and not a stream. Played again and again it costs no more network, and whoever
shows it needs no more than a player of files. The shop cuts its trailers in pieces of a few
seconds, in several sizes: the first ones of a middle size are taken, and put together they
are a video by themselves.
"""

import os
import re
import time
import urllib.parse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from . import about, art, library, paths

TALL = 720  # More than this is work for the processor that under a veil nobody sees.
LONG = 40.0  # seconds
MOST = 48 << 20  # bytes of one
KEPT = 10  # videos on the disk, the last that were shown
NONE_FOR = 7 * 86400  # until a game with no trailer is asked about again


def folder() -> Path:
    return paths.cache_dir() / "video"


def _lines(url: str) -> list[str]:
    text = art._get(url).decode("utf-8", "replace")
    return [line.strip() for line in text.splitlines() if line.strip()] if text.startswith("#EXTM3U") else []


def _of_the_shop(url: str, base: str) -> str:
    """Only from the same place as the list that names it: a list could name anything."""
    out = urllib.parse.urljoin(base, url)
    one, other = urllib.parse.urlsplit(out), urllib.parse.urlsplit(base)
    return out if one.scheme == "https" and one.netloc == other.netloc else ""


def _pieces(url: str) -> list[str]:
    """The addresses of the beginning of a trailer, in the order they go."""
    lines, sizes = _lines(url), []
    for info, line in zip(lines, lines[1:]):
        if info.startswith("#EXT-X-STREAM-INF:") and not line.startswith("#"):
            tall = re.search(r"RESOLUTION=\d+x(\d+)", info)
            if "avc1" in info or "CODECS" not in info:
                sizes.append((int(tall.group(1)) if tall else 0, _of_the_shop(line, url)))
    if sizes:
        fit = [s for s in sizes if s[0] <= TALL]
        url = (max(fit) if fit else min(sizes))[1]
        lines = _lines(url) if url else []
    out, seconds, length = [], 0.0, 0.0
    for line in lines:
        first = re.match(r'#EXT-X-MAP:.*URI="([^"]+)"', line)
        if first:
            out.append(_of_the_shop(first.group(1), url))
        elif line.startswith("#EXTINF:"):
            length = float(re.match(r"[\d.]*", line[8:]).group() or 0)
        elif line.startswith("#EXT-X-BYTERANGE"):
            return []  # Parts of one file, which the shop does not use.
        elif not line.startswith("#"):
            out.append(_of_the_shop(line, url))
            seconds += length
            if seconds >= LONG:
                break
    return out if all(out) else []


def _trailer(number: str, game: dict) -> str:
    """The address of the first one. The page of the game may have asked for it before."""
    kept = paths.read_json(about._place(game["id"]) / "about.json", {})
    known = (kept.get("trailers") if isinstance(kept, dict) else None) or [
        {"url": str(m.get("hls_h264") or "")} for m in about._data(number, "english", filters="movies").get("movies") or () if isinstance(m, dict)]
    return next((t["url"] for t in known if re.match(r"https://[^?]+\.m3u8", t.get("url", ""))), "")


def _forget_old() -> None:
    kept = sorted(folder().glob("*.mp4"), key=lambda p: -p.stat().st_mtime)
    full = [p for p in kept if p.stat().st_size]
    for old in full[KEPT:] + [p for p in kept if not p.stat().st_size and time.time() - p.stat().st_mtime > NONE_FOR]:
        old.unlink(missing_ok=True)
    # Of one that was stopped half way: the person went to another game.
    for left in folder().glob("*.tmp"):
        if time.time() - left.stat().st_mtime > 600:
            left.unlink(missing_ok=True)


def get(gid: str) -> dict:
    game = library.find(gid)
    number = str((game or {}).get("appid") or "")
    if not number.isdigit():
        return {"ok": False, "code": "none"}
    folder().mkdir(parents=True, exist_ok=True)
    _forget_old()
    file = folder() / f"{number}.mp4"
    if file.is_file():
        if not file.stat().st_size:
            return {"ok": False, "code": "none"}
        os.utime(file)
        return {"ok": True, "id": gid, "file": str(file)}
    try:
        url = _trailer(number, game)
        pieces = _pieces(url) if url else []
        if not pieces:
            file.touch()
            return {"ok": False, "code": "none"}
        tmp, size = file.with_suffix(f".{os.getpid()}.tmp"), 0
        with ThreadPoolExecutor(max_workers=3) as pool, open(tmp, "wb") as out:
            for piece in pool.map(art._get, pieces):
                size += len(piece)
                # One that did not come whole would leave a hole. What came before it is a video too.
                if not piece or len(piece) > art.MAX_BYTES or size > MOST:
                    break
                out.write(piece)
        with open(tmp, "rb") as read:
            whole = read.read(8)[4:] == b"ftyp"
        if not whole:
            tmp.unlink()
            file.touch()
            return {"ok": False, "code": "none"}
        os.replace(tmp, file)
    except art.Unreachable:
        return {"ok": False, "code": "offline"}
    return {"ok": True, "id": gid, "file": str(file)}
