"""Covers and banners that are not on this machine yet. The only part that uses the network.

Asks, in this order: the address the game's own launcher gave, Steam's pictures for games
with a Steam number, libretro's box art for ROMs, and last a search by name in Steam's store.
"""

import hashlib
import json
import os
import re
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

from . import emulators, library, paths

UA = "ii-gaming-mode/1.0 (Linux; Quickshell)"
MAX_BYTES = 8 * 1024 * 1024
FORGET_AFTER = 14 * 86400  # seconds until a game with no picture is asked about again
STEAM = ("https://shared.fastly.steamstatic.com/store_item_assets/steam/apps", "https://cdn.akamai.steamstatic.com/steam/apps")
STEAM_FILES = {"cover": ("library_600x900.jpg",), "hero": ("library_hero.jpg",), "logo": ("logo.png",), "header": ("header.jpg",)}


class Unreachable(Exception):
    """The site did not answer: no picture was found, which is not the same as there being none."""


def folder() -> Path:
    return paths.cache_dir() / "art"


def _get(url: str, timeout: float = 6.0) -> bytes:
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=timeout) as answer:
            return answer.read(MAX_BYTES + 1)
    except urllib.error.HTTPError as exc:
        if exc.code in (400, 403, 404, 410):
            return b""
        raise Unreachable from exc
    except (OSError, ValueError) as exc:
        raise Unreachable from exc


def _save(url: str, name: str) -> str:
    """Downloads a picture. Anything else that came instead, or half of one, is not kept."""
    for ext in ("jpg", "png", "webp"):
        known = folder() / f"{name}.{ext}"
        if known.is_file():
            return str(known)
    data = _get(url)
    kind = "jpg" if data.startswith(b"\xff\xd8") else "png" if data.startswith(b"\x89PNG") else "webp" if data[:4] == b"RIFF" and data[8:12] == b"WEBP" else ""
    if not kind or not 1024 <= len(data) <= MAX_BYTES:
        return ""
    path = folder() / f"{name}.{kind}"
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(f".{os.getpid()}-{hashlib.sha1(url.encode()).hexdigest()[:6]}.tmp")
    tmp.write_bytes(data)
    os.replace(tmp, path)
    return str(path)


def _words(text: str) -> list[str]:
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    return [w for w in re.findall(r"[a-z0-9]+", text) if w not in ("the", "of", "a", "an", "and", "edition", "version")]


def same_game(wanted: str, found: str) -> bool:
    """Every word of the name has to be there, and not many others: a search always finds something."""
    want, have = _words(wanted), _words(found)
    if not want or any(w not in have for w in want) or [w for w in have if w.isdigit() and w not in want]:
        return False
    return len(have) <= len(want) * 2 + 1 if len(want) > 1 else have == want


def _steam_number(title: str) -> str:
    try:
        data = json.loads(_get(f"https://store.steampowered.com/api/storesearch/?term={urllib.parse.quote(title)}&l=english&cc=US") or b"{}")
    except ValueError:
        return ""
    for item in data.get("items") or () if isinstance(data, dict) else ():
        if item.get("id") and same_game(title, str(item.get("name") or "")):
            return str(item["id"])
    return ""


def _from_steam(number: str, kinds: list[str], name: str) -> dict:
    out = {}
    for kind in kinds:
        for base in STEAM:
            for file in STEAM_FILES.get(kind, ()):
                path = out.get(kind) or _save(f"{base}/{number}/{file}", f"{name}-{kind}")
                if path:
                    out[kind] = path
            if kind in out:
                break
    return out


def _from_libretro(game: dict, name: str) -> dict:
    """By the exact name of the file, "Name (USA) (En,Fr)", which is how the sets are named."""
    system = emulators.SYSTEMS.get(game.get("system", ""))
    stem = re.sub(r"\.[^.]+$", "", os.path.basename(game["file"]))
    if not system or not system.art:
        return {}
    out = {}
    for kind, shelf in (("cover", "Named_Boxarts"), ("hero", "Named_Snaps")):
        for title in dict.fromkeys((stem, re.sub(r"\s*\((Disc|Rev|v)[^)]*\)", "", stem))):
            title = re.sub(r'[&*/:`<>?\\|"]', "_", title)
            path = _save(f"https://thumbnails.libretro.com/{urllib.parse.quote(system.art)}/{shelf}/{urllib.parse.quote(title)}.png", f"{name}-{kind}")
            if path:
                out[kind] = path
                break
    return out


def wanting(game: dict, known: dict) -> list[str]:
    """The pictures this game has nowhere. A ROM has a box and a screen, and no logo."""
    kinds = ("cover", "hero") if game["source"] == "emu" else ("cover", "hero", "logo")
    return [k for k in kinds if not game["art"].get(k) and not (known.get(k) and os.path.isfile(known[k]))]


def fetch(game: dict, known: dict) -> dict | None:
    """The pictures that were found. None when the network did not answer, and it is worth asking again soon."""
    kinds = wanting(game, known)
    name = hashlib.sha1(game["id"].encode()).hexdigest()[:16]
    out: dict[str, str] = {}
    try:
        for kind in kinds:
            url = game["artUrls"].get(kind, "")
            path = _save(url, f"{name}-{kind}") if url.startswith("https://") else ""
            if path:
                out[kind] = path
        left = [k for k in kinds if k not in out]
        if left and game["source"] == "emu":
            out.update(_from_libretro(game, name))
        elif left:
            number = str(game.get("appid") or "") or _steam_number(game["title"])
            if number.isdigit():
                out.update(_from_steam(number, left, name))
    except (Unreachable, OSError):
        return out or None
    return out


def run(ids: list[str], say) -> dict:
    """For these games, or for all that have none. `say` gets each one as it comes, for the page to fill in."""
    games = library.load()["games"]
    known = paths.read_json(library.art_file(), {}) or {}
    now = int(time.time())
    todo = []
    for g in games.values():
        mine = known.get(g["id"], {})
        if (not ids or g["id"] in ids) and wanting(g, mine) and (ids or now - mine.get("asked", 0) > FORGET_AFTER):
            todo.append(g)
    found = 0
    with ThreadPoolExecutor(max_workers=6) as pool:
        jobs = {pool.submit(fetch, g, known.get(g["id"], {})): g for g in todo}
        for job in as_completed(jobs):
            g, out = jobs[job], job.result()
            if out is None:
                continue
            known[g["id"]] = {**known.get(g["id"], {}), **out, "asked": now}
            if out:
                found += 1
                say({"id": g["id"], "art": out})
    known = {k: v for k, v in known.items() if k in games}
    paths.write_json(library.art_file(), known)
    library.refresh_index()
    return {"ok": True, "asked": len(todo), "found": found}
