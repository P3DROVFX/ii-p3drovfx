"""The whole library: read from every launcher, joined with what the person decided about it, and kept."""

import hashlib
import json
import os
import time
import traceback
from concurrent.futures import ThreadPoolExecutor

from . import emulators, heroic, launchers, lutris, model, paths, roms, shops, steam

VERSION = 1
# What a list needs to draw a game. The rest of it is asked for when a game is opened.
_INDEX = ("id", "title", "source", "platform", "runner", "state", "playtime", "last", "added", "progress", "needsUpdate", "fav", "hidden", "art", "icon")


def library_file():
    return paths.cache_dir() / "library.json"


def index_file():
    return paths.cache_dir() / "index.json"


def art_file():
    return paths.cache_dir() / "art.json"


def store_file():
    return paths.user_dir() / "store.json"


def sessions_file():
    return paths.user_dir() / "sessions.jsonl"


# ── What the person decided ─────────────────────────────────────────────────

def read_store() -> dict:
    """{ games: { id: { fav, hidden, title, options, emulator, ... } }, custom: { id: game } }"""
    store = paths.read_json(store_file())
    if isinstance(store, dict):
        store.setdefault("games", {})
        store.setdefault("custom", {})
        return store
    store = {"version": VERSION, "games": {}, "custom": {}}
    _from_file_manager(store)
    return store


def _from_file_manager(store: dict) -> None:
    """The first time only: the favourites, the removed games and the ones added by hand in the file manager."""
    old = paths.read_json(paths.state_home() / "quickshell/user/apps/filemanager.json", {})
    if not isinstance(old, dict):
        return
    for g in old.get("games") or ():
        if not isinstance(g, dict) or not g.get("id"):
            continue
        gid = str(g["id"])
        if g.get("fav"):
            store["games"].setdefault(gid, {})["fav"] = True
        source = str(g.get("source") or "")
        if source not in ("steam", "heroic", "lutris", "omikuji", "emu") and g.get("file"):
            entry = custom_game(str(g["file"]), str(g.get("title") or ""), str(g.get("launch") or ""))
            store["custom"][entry["id"]] = entry
    for gid in old.get("hiddenGames") or ():
        store["games"].setdefault(str(gid), {})["hidden"] = True


def write_store(store: dict) -> None:
    store["games"] = {k: v for k, v in store["games"].items() if v}
    paths.write_json(store_file(), store)


def custom_game(file: str, title: str = "", options: str = "", prefix: str = "") -> dict:
    """A program somebody pointed at."""
    file = os.path.abspath(os.path.expanduser(file))
    gid = "custom:" + hashlib.sha1(file.encode()).hexdigest()[:12]
    return {"id": gid, "title": title.strip() or model.clean_title(model.title_from_path(file)), "file": file, "options": options, "prefix": prefix, "added": int(time.time() * 1000)}


def _custom(store: dict) -> dict:
    games = []
    for entry in store["custom"].values():
        file = entry["file"]
        windows = file.lower().endswith((".exe", ".bat", ".msi", ".lnk"))
        games.append(model.game(
            entry["id"], entry["title"], "custom", runner="Wine" if windows else "Linux", platform="Windows" if windows else "Linux",
            state=model.state_of(file), file=file, folder=os.path.dirname(file), added=entry.get("added", 0),
            launch={"kind": "file", "file": file, "options": entry.get("options", ""), "prefix": entry.get("prefix", "")},
        ))
    return {"found": True, "games": games, "away": []}


# ── What was played ─────────────────────────────────────────────────────────

def history() -> dict[str, dict]:
    """Minutes and the last time of each game, as this library saw them. Emulators and programs keep no count."""
    out: dict[str, dict] = {}
    try:
        lines = sessions_file().read_text(encoding="utf-8").splitlines()
    except OSError:
        return out
    for line in lines:
        try:
            one = json.loads(line)
            entry = out.setdefault(one["id"], {"ms": 0, "last": 0, "times": 0})
            entry["ms"] += max(0, int(one["end"]) - int(one["start"]))
            entry["last"] = max(entry["last"], int(one["end"]))
            entry["times"] += 1
        except (ValueError, KeyError, TypeError):
            continue  # a line cut by the power going out
    return out


# ── Reading it all ──────────────────────────────────────────────────────────

def _safely(name: str, read) -> tuple[str, dict, int]:
    """One launcher with a file nobody expected does not take the others with it."""
    start = time.monotonic()
    try:
        out = read()
    except Exception as exc:  # noqa: BLE001
        where = traceback.extract_tb(exc.__traceback__)[-1]
        out = {"found": True, "games": [], "away": [], "errors": [f"{type(exc).__name__}: {exc} ({os.path.basename(where.filename)}:{where.lineno})"], "failed": True}
    return name, out, int((time.monotonic() - start) * 1000)


def scan() -> dict:
    settings, store = paths.settings(), read_store()
    wanted = settings.get("emulators") if isinstance(settings.get("emulators"), dict) else {}
    folders = [f for f in settings.get("romFolders") or [] if isinstance(f, str)]
    off = set(settings.get("sourcesOff") or [])
    readers = {
        "steam": steam.scan, "heroic": heroic.scan, "lutris": lutris.scan, "bottles": shops.scan_bottles, "itch": shops.scan_itch,
        "minecraft": shops.scan_minecraft, "omikuji": shops.scan_omikuji, "desktop": lambda: shops.scan_desktop(emulators.entry_names()),
        "emu": lambda: roms.scan(folders, wanted), "custom": lambda: _custom(store),
    }
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = list(pool.map(lambda kv: _safely(*kv), [(k, v) for k, v in readers.items() if k not in off]))
    read = {name: out for name, out, _ in results}
    if "lutris" in read and "steam" in read and not read["steam"].get("failed"):
        read["lutris"]["games"] = lutris.drop_removed(read["lutris"]["games"], read["steam"])

    before = paths.read_json(library_file(), {})
    games = model.merge([g for out in read.values() for g in out["games"]] + _remembered(before, read))
    sources = {name: {"found": out["found"], "games": len(out["games"]), "away": out["away"], "errors": out.get("errors", []) + out.get("warnings", []), "note": out.get("note", ""), "ms": ms} for name, out, ms in results}
    library = {"version": VERSION, "scannedAt": int(time.time() * 1000), "user": read.get("steam", {}).get("user", ""), "sources": sources,
               "launchers": launchers.scan(games), "games": {g["id"]: g for g in games}}
    paths.write_json(library_file(), library)
    if not store_file().exists():
        write_store(store)
    # Read again: a favourite can be chosen while this was reading the launchers.
    write_index(library, read_store())
    return library


def _remembered(before: dict, read: dict) -> list[dict]:
    """The games of a drive that is not connected, or of a launcher that could not be read now.

    Without this, a library changes size with every cable, and the favourites of an
    external disc look deleted.
    """
    out = []
    old = before.get("games") if isinstance(before, dict) else None
    for g in (old or {}).values():
        source = read.get(g.get("source"))
        if source is None or any(x["id"] == g["id"] for x in source["games"]):
            continue
        root = g.get("root") or ""
        if source.get("errors"):
            out.append(g)
        elif root and (root in source["away"] or model.drive_away(root)):
            out.append({**g, "state": model.OFFLINE, "progress": None})
    for g in out:
        g["versions"] = []
    return out


def write_index(library: dict, store: dict) -> None:
    """The small copy that the interface keeps in memory."""
    played, art = history(), paths.read_json(art_file(), {})
    rows = []
    for gid, g in library["games"].items():
        ids = [gid] + [v["id"] for v in g["versions"]]
        mine: dict = {}
        for one in reversed(ids):
            mine.update(store["games"].get(one, {}))
        times = [played[i] for i in ids if i in played]
        row = {**g, "fav": bool(mine.get("fav")), "hidden": bool(mine.get("hidden")), "title": mine.get("title") or g["title"]}
        row["art"] = {**{k: v for k, v in (art.get(gid) or {}).items() if isinstance(v, str)}, **g["art"], **(mine.get("art") or {})}
        row["playtime"] = max(g["playtime"], sum(t["ms"] for t in times) // 60000)
        row["last"] = max([g["last"]] + [t["last"] for t in times])
        # Left out when empty: with a thousand games the names of the fields weigh more than the games.
        rows.append({k: row[k] for k in _INDEX if row.get(k) or k in ("id", "title", "source", "state")})
    rows.sort(key=lambda r: (-r.get("last", 0), r["title"].casefold()))
    paths.write_json(index_file(), {"version": VERSION, "scannedAt": library["scannedAt"], "user": library["user"],
                                    "sources": {k: {"found": v["found"], "games": v["games"], "away": len(v["away"]), "errors": len(v["errors"]), "note": v.get("note", "")} for k, v in library["sources"].items()},
                                    "launchers": library.get("launchers", []), "games": rows})


def refresh_index() -> None:
    library = paths.read_json(library_file())
    if isinstance(library, dict):
        write_index(library, read_store())


def load() -> dict:
    """The library as it was last read, read now if it never was."""
    library = paths.read_json(library_file())
    return library if isinstance(library, dict) and library.get("version") == VERSION else scan()


def find(gid: str) -> dict | None:
    """A game, or the one that took it in when two launchers had it. Then `launch` is the one asked for."""
    games = load()["games"]
    if gid in games:
        return games[gid]
    for g in games.values():
        for version in g["versions"]:
            if version["id"] == gid:
                return {**g, "launch": version["launch"], "runner": version["runner"], "state": version["state"], "asked": gid}
    return None


def details(gid: str) -> dict | None:
    """All that is known of one game, for its own page."""
    g = find(gid)
    if not g:
        return None
    mine = read_store()["games"].get(g["id"], {})
    art = (paths.read_json(art_file(), {}) or {}).get(g["id"], {})
    out = {**g, **{k: v for k, v in mine.items() if k != "art"}, "art": {**art, **g["art"], **mine.get("art", {})}, "played": history().get(g["id"], {})}
    if g["source"] == "emu":
        out["emulators"] = emulators.choices(g["system"])
    return out


def change(gid: str, **values) -> dict:
    """Changes what the person decided about a game. None takes the decision back."""
    g = find(gid)
    store = read_store()
    mine = store["games"].setdefault(g["id"] if g else gid, {})
    for key, value in values.items():
        if value in (None, False, "", {}):
            mine.pop(key, None)
        else:
            mine[key] = value
    write_store(store)
    refresh_index()
    return mine


def add(file: str, title: str = "", options: str = "", prefix: str = "") -> dict:
    entry = custom_game(file, title, options, prefix)
    if not os.path.isfile(entry["file"]):
        raise FileNotFoundError(f"{entry['file']} is not a file")
    store = read_store()
    store["custom"][entry["id"]] = entry
    write_store(store)
    scan()
    return entry


def remove(gid: str) -> bool:
    """Takes a game that was added by hand off the library. Its files stay. Others can only be hidden."""
    store = read_store()
    if store["custom"].pop(gid, None) is None:
        return False
    store["games"].pop(gid, None)
    write_store(store)
    scan()
    return True
