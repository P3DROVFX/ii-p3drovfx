"""Covers and banners that are not on this machine yet. The only part that uses the network.

Asks, in this order: the address the game's own launcher gave, Steam's pictures for games
with a Steam number, libretro's box art for ROMs, and then by name: Nintendo's shop for what
runs on its consoles, Steam's shop and GOG's. None needs a key.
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

from . import emulators, library, model, owned, paths, steam

UA = "ii-gaming-mode/1.0 (Linux; Quickshell)"
MAX_BYTES = 8 * 1024 * 1024
FORGET_AFTER = 14 * 86400  # seconds until a game with no picture is asked about again
SEARCH = 2  # Goes up when more places are asked, and then what was not found is asked about again
STEAM = ("https://shared.fastly.steamstatic.com/store_item_assets/steam/apps", "https://cdn.akamai.steamstatic.com/steam/apps")
STEAM_FILES = {"cover": ("library_600x900.jpg",), "hero": ("library_hero.jpg",), "logo": ("logo.png",), "header": ("header.jpg",)}
# The names the shop has for the same files. New games keep them in a folder that only it knows.
STEAM_ASSETS = {"cover": ("library_capsule_2x", "library_capsule"), "hero": ("library_hero_2x", "library_hero"), "logo": ("logo",)}
NINTENDO = {"switch", "3ds", "ds", "wii", "wiiu", "gc", "n64", "snes", "nes", "gba", "gbc", "gb"}
# What the person who shared a file wrote after its name.
_NOT_THE_NAME = re.compile(r"\b(?:pt[ ._-]?br|traduzid[oa]|dublad[oa]|legendad[oa]|repack|fitgirl|dodi|nsp|nsz|xci|multi\d+|build \d+|v\d+(?:\.\d+)*|\d+(?:\.\d+)+)\b", re.I)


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


def save(url: str, name: str, place: Path | None = None) -> str:
    """Downloads a picture. Anything else that came instead, or half of one, is not kept."""
    place = place or folder()
    url = f"https:{url}" if url.startswith("//") else url
    if not url.startswith("https://"):
        return ""
    name = f"{name}-{hashlib.sha1(url.encode()).hexdigest()[:8]}"
    for ext in ("jpg", "png", "webp"):
        known = place / f"{name}.{ext}"
        if known.is_file():
            return str(known)
    data = _get(url)
    kind = "jpg" if data.startswith(b"\xff\xd8") else "png" if data.startswith(b"\x89PNG") else "webp" if data[:4] == b"RIFF" and data[8:12] == b"WEBP" else ""
    if not kind or not 1024 <= len(data) <= MAX_BYTES:
        return ""
    path = place / f"{name}.{kind}"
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


def _names(title: str) -> list[str]:
    """What to look for: the name without what was added to it, and then without its subtitle."""
    name = re.sub(r"\s+", " ", _NOT_THE_NAME.sub(" ", model.clean_title(title))).strip(" -:")
    head, _, tail = name.partition(" - ")
    # "Name - A Long Description of It", and not "Name 3 - Subtitle".
    return [n for n in (name, head if len(tail.split()) > 3 else "") if n] or [title]


def _best(title: str, found: list, name) -> dict | None:
    """Of what a shop answered, the one that is this game. `name` says where its title is."""
    for i, wanted in enumerate(_names(title)):
        # Without the subtitle it has to be the whole name, or one game would get the art of another of its series.
        same = [f for f in found if isinstance(f, dict) and (_words(wanted) == _words(str(name(f) or "")) if i else same_game(wanted, str(name(f) or "")))]
        if same:
            return min(same, key=lambda f: len(_words(str(name(f)))))
    return None


def ask(url: str, **values) -> dict:
    values = {k: v if isinstance(v, (str, int)) else json.dumps(v) for k, v in values.items()}
    try:
        answer = json.loads(_get(f"{url}?{urllib.parse.urlencode(values)}" if values else url) or b"{}")
    except ValueError:
        return {}
    return answer if isinstance(answer, dict) else {}


def steam_number(title: str) -> str:
    for name in _names(title):
        item = _best(title, ask("https://store.steampowered.com/api/storesearch/", term=name, l="english", cc="US").get("items") or [], lambda i: i.get("name"))
        if item and item.get("id"):
            return str(item["id"])
    return ""


def _from_steam(number: str, kinds: list[str], name: str) -> dict:
    out = {}
    for kind in kinds:
        for base in STEAM:
            for file in STEAM_FILES.get(kind, ()):
                path = out.get(kind) or save(f"{base}/{number}/{file}", f"{name}-{kind}")
                if path:
                    out[kind] = path
            if kind in out:
                break
    if all(k in out for k in kinds):
        return out
    asked = {"ids": [{"appid": int(number)}], "context": {"language": "english", "country_code": "US"}, "data_request": {"include_assets": True}}
    items = (ask("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/", input_json=asked).get("response") or {}).get("store_items") or [{}]
    assets = items[0].get("assets") or {}
    for kind in [k for k in kinds if k not in out]:
        for key in STEAM_ASSETS.get(kind, ()):
            if assets.get(key) and "${FILENAME}" in assets.get("asset_url_format", ""):
                path = save(f"{STEAM[0].rsplit('/steam/', 1)[0]}/{assets['asset_url_format'].replace('${FILENAME}', assets[key])}", f"{name}-{kind}")
                if path:
                    out[kind] = path
                    break
    if "hero" in kinds and "hero" not in out:
        data = (ask("https://store.steampowered.com/api/appdetails", appids=number).get(number) or {}).get("data") or {}
        for url in [s.get("path_full", "") for s in data.get("screenshots") or ()][:1]:
            path = save(url, f"{name}-hero")
            if path:
                out["hero"] = path
    return out


def _from_libretro(game: dict, kinds: list[str], name: str) -> dict:
    """By the exact name of the file, "Name (USA) (En,Fr)", which is how the sets are named."""
    system = emulators.SYSTEMS.get(game.get("system", ""))
    stem = re.sub(r"\.[^.]+$", "", os.path.basename(game["file"]))
    if not system or not system.art:
        return {}
    out = {}
    for kind, shelf in (("cover", "Named_Boxarts"), ("snap", "Named_Snaps")):
        for title in dict.fromkeys((stem, re.sub(r"\s*\((Disc|Rev|v)[^)]*\)", "", stem))) if kind in kinds else ():
            title = re.sub(r'[&*/:`<>?\\|"]', "_", title)
            path = save(f"https://thumbnails.libretro.com/{urllib.parse.quote(system.art)}/{shelf}/{urllib.parse.quote(title)}.png", f"{name}-{kind}")
            if path:
                out[kind] = path
                break
    return out


def _pictures(found: dict | None, fields: dict[str, tuple], kinds: list[str], name: str) -> dict:
    out = {}
    for kind in kinds if found else ():
        for field in fields.get(kind, ()):
            path = save(str(found.get(field) or ""), f"{name}-{kind}")
            if path:
                out[kind] = path
                break
    return out


def nintendo(title: str, fields: str, language: str = "en") -> dict | None:
    """What Nintendo's shop has of a game, as it has it."""
    for wanted in _names(title):
        answer = ask(f"https://searching.nintendo-europe.com/{language}/select", q=" ".join(re.findall(r"\w+", wanted)), fq="type:GAME", rows=40, wt="json", fl=fields)
        found = _best(title, (answer.get("response") or {}).get("docs") or [], lambda d: d.get("title"))
        if found:
            return found
    return None


def large(found: dict) -> str:
    """It answers with the small one, and has the same picture in the size of a screen."""
    return str(found.get("image_url_h2x1_s") or "").replace("_image500w.", "_image1600w.")


def _from_nintendo(title: str, kinds: list[str], name: str) -> dict:
    found = nintendo(title, "title,image_url,image_url_sq_s,image_url_h2x1_s")
    return _pictures({**found, "large": large(found)}, {"cover": ("image_url_sq_s", "image_url"), "hero": ("large", "image_url_h2x1_s")}, kinds, name) if found else {}


def _from_gog(title: str, kinds: list[str], name: str) -> dict:
    answer = ask("https://catalog.gog.com/v1/catalog", query=f"like:{_names(title)[0]}", limit=20, productType="in:game,pack", countryCode="US", locale="en-US", currencyCode="USD")
    return _pictures(_best(title, answer.get("products") or [], lambda p: p.get("title")), {"cover": ("coverVertical",), "hero": ("coverHorizontal",)}, kinds, name)


def _from_launcher(game: dict, kinds: list[str], name: str) -> dict:
    return _pictures(game["artUrls"], {k: (k,) for k in kinds}, kinds, name)


def _by_name_in_steam(title: str, kinds: list[str], name: str) -> dict:
    number = steam_number(title)
    return _from_steam(number, kinds, name) if number.isdigit() else {}


def wanting(game: dict, known: dict) -> list[str]:
    """The pictures this game has nowhere. A ROM has no logo, and a picture of it running is better than nothing."""
    kinds = ("cover", "hero") if game["source"] == "emu" else ("cover", "hero", "logo")
    if game["state"] == model.AVAILABLE:
        # There may be hundreds of them, and most are only seen as they go by.
        kinds = ("cover",)
    return [k for k in kinds if not game["art"].get(k) and not (known.get(k) and os.path.isfile(known[k]))]


def fetch(game: dict, known: dict) -> tuple[dict, bool]:
    """The pictures that were found, and whether everybody answered. If not, it is worth asking again soon."""
    title, name = game["title"], hashlib.sha1(game["id"].encode()).hexdigest()[:16]
    number = str(game.get("appid") or "")
    places = [lambda kinds: _from_launcher(game, kinds, name)]
    if game["source"] == "emu":
        places.append(lambda kinds: _from_libretro(game, kinds, name))
        if game.get("system") in NINTENDO:
            places.append(lambda kinds: _from_nintendo(title, kinds, name))
    if number.isdigit():
        places.append(lambda kinds: _from_steam(number, kinds, name))
    # A program of the system that is called like some game of a shop is not that game.
    elif game["source"] != "desktop":
        places.append(lambda kinds: _by_name_in_steam(title, kinds, name))
    if game["source"] != "desktop":
        places.append(lambda kinds: _from_gog(title, kinds, name))
    if game["source"] == "emu":
        places.append(lambda kinds: _from_libretro(game, ["snap"], name) if "hero" in kinds else {})
    left, out, all_answered = wanting(game, known), {}, True
    for one in places:
        # A logo is not worth a search of its own.
        if not [k for k in left if k != "logo"] and not (left and number.isdigit()):
            break
        try:
            out.update(one(left))
        except (Unreachable, OSError):
            all_answered = False
        left = [k for k in left if k not in out]
    return out, all_answered


def _clean(known: dict) -> None:
    """The pictures of games that are gone, and the ones that better ones took the place of."""
    used = {path for mine in known.values() for path in mine.values() if isinstance(path, str)}
    for path in folder().glob("*.*"):
        if re.match(r"[0-9a-f]{16}-\w+", path.name) and str(path) not in used and not path.name.endswith(".tmp"):
            path.unlink(missing_ok=True)


def run(ids: list[str], say) -> dict:
    """For these games, or for all that have none. `say` gets each one as it comes, for the page to fill in."""
    if not ids and [1 for one in steam.installs() if owned.read(one.root)["error"] and owned.names_from_the_shop(one.root)]:
        library.scan()
    games = library.load()["games"]
    known = paths.read_json(library.art_file(), {}) or {}
    now = int(time.time())
    todo = []
    for g in games.values():
        mine = known.get(g["id"], {})
        if mine.get("by") != SEARCH:
            # Was a picture of the game running, too small to be behind everything.
            mine = known[g["id"]] = {k: v for k, v in mine.items() if k != "asked" and not (k == "hero" and g["source"] == "emu")}
        if (not ids or g["id"] in ids) and wanting(g, mine) and (ids or now - mine.get("asked", 0) > FORGET_AFTER):
            todo.append(g)
    found = 0
    with ThreadPoolExecutor(max_workers=6) as pool:
        jobs = {pool.submit(fetch, g, known.get(g["id"], {})): g for g in todo}
        for job in as_completed(jobs):
            g, (out, all_answered) = jobs[job], job.result()
            known[g["id"]] = {**known.get(g["id"], {}), **out, "by": SEARCH}
            if all_answered:
                known[g["id"]]["asked"] = now
            if out:
                found += 1
                say({"id": g["id"], "art": out})
    known = {k: v for k, v in known.items() if k in games and v}
    paths.write_json(library.art_file(), known)
    _clean(known)
    library.refresh_index()
    return {"ok": True, "asked": len(todo), "found": found}
