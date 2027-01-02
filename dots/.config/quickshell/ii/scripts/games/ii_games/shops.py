"""The smaller launchers: Bottles, itch, Minecraft's, Omikuji, and the games that are just installed."""

import glob
import os
import re
import shutil
import sqlite3
from contextlib import closing
from pathlib import Path

from . import apps, model, paths
from .heroic import epoch_ms

# ── Bottles ─────────────────────────────────────────────────────────────────

BOTTLES = "com.usebottles.bottles"


def _yaml(text: str) -> dict:
    """Maps of plain values, which is all Bottles writes in these files. Lists are skipped.

    Python has no YAML of its own, and the shell does not ask anybody to install one for this.
    """
    root: dict = {}
    stack: list[tuple[int, dict]] = [(-1, root)]
    for line in text.splitlines():
        m = re.match(r"^( *)(?!- |#)([^:]+?|'[^']*'|\"[^\"]*\"):(?: +(.*?))? *$", line)
        if not m:
            continue
        depth, key, value = len(m.group(1)), m.group(2).strip("'\""), m.group(3)
        while stack[-1][0] >= depth:
            stack.pop()
        if value in (None, "", "{}", "[]"):
            child: dict = {}
            stack[-1][1][key] = child
            stack.append((depth, child))
        else:
            if value[:1] == value[-1:] and value[:1] in "'\"" and len(value) > 1:
                value = value[1:-1].replace("''", "'")
            stack[-1][1][key] = value
    return root


def _bottles_roots() -> list[tuple[Path, str]]:
    return [(paths.data_home() / "bottles", "native"), (paths.flatpak_app(BOTTLES) / "data/bottles", "flatpak")]


def scan_bottles() -> dict:
    games, seen = [], set()
    found = bool(shutil.which("bottles-cli")) or apps.has_flatpak(BOTTLES)
    for root, via in _bottles_roots():
        if not root.is_dir():
            continue
        found = True
        try:
            library = _yaml((root / "library.yml").read_text(encoding="utf-8", errors="replace"))
        except OSError:
            library = {}
        in_library = {(str((e.get("bottle") or {}).get("name") or ""), str(e.get("name") or "")): e for e in library.values() if isinstance(e, dict) and isinstance(e.get("bottle"), dict)}
        for config in sorted((root / "bottles").glob("*/bottle.yml")):
            try:
                bottle = _yaml(config.read_text(encoding="utf-8", errors="replace"))
            except OSError:
                continue
            name = str(bottle.get("Name") or config.parent.name)
            programs = bottle.get("External_Programs")
            gaming = str(bottle.get("Environment") or "").lower() == "gaming"
            for info in programs.values() if isinstance(programs, dict) else ():
                title = str(info.get("name") or "").strip() if isinstance(info, dict) else ""
                # A bottle also holds tools. Its library and its gaming bottles are about games.
                if not title or str(info.get("removed")).lower() == "true" or not (gaming or (name, title) in in_library):
                    continue
                gid = f"bottles:{name}:{title}"
                if gid in seen:
                    continue
                seen.add(gid)
                path = str(info.get("path") or "")
                games.append(model.game(
                    gid, title, "bottles", runner=f"Bottles · {name}", platform="Windows", state=model.state_of(path),
                    file=path if os.path.isabs(path) else "", folder=os.path.dirname(path) if os.path.isfile(path) else "",
                    art=_bottle_art(config.parent, in_library.get((name, title), {})),
                    launch={"kind": "bottles", "bottle": name, "program": title, "via": via, "exe": os.path.basename(path.replace("\\", "/"))},
                ))
    return {"found": found, "games": games, "away": []}


def _bottle_art(bottle: Path, entry: dict) -> dict:
    grid = str(entry.get("thumbnail") or "").removeprefix("grid:")
    path = bottle / "grids" / os.path.basename(grid) if grid else None
    return {"cover": str(path)} if path and path.is_file() else {}


def bottles_command(bottle: str, program: str, via: str) -> list[str]:
    native = shutil.which("bottles-cli")
    args = ["run", "-b", bottle, "-p", program]
    if apps.has_flatpak(BOTTLES) and (via == "flatpak" or not native):
        return apps.flatpak(BOTTLES, "--command=bottles-cli").argv + args
    return [native, *args] if native else []


# ── itch ────────────────────────────────────────────────────────────────────

ITCH = "io.itch.itch"


def scan_itch() -> dict:
    games, errors = [], []
    program = apps.find(["itch"], [ITCH]) or itch_own()
    found = bool(program)
    for root in (paths.config_home() / "itch", paths.flatpak_app(ITCH) / "config/itch"):
        db = root / "db/butler.db"
        if not db.is_file():
            continue
        found = True
        try:
            with closing(sqlite3.connect(f"{db.as_uri()}?mode=ro", uri=True, timeout=2.0)) as conn:
                conn.row_factory = sqlite3.Row
                rows = [dict(r) for r in conn.execute(
                    "SELECT caves.*, games.title AS title, games.short_text AS short_text, games.cover_url AS cover_url,"
                    " games.still_cover_url AS still_cover_url, games.classification AS classification, install_locations.path AS location"
                    " FROM caves JOIN games ON games.id = caves.game_id LEFT JOIN install_locations ON install_locations.id = caves.install_location_id")]
        except sqlite3.Error as exc:
            errors.append(f"{db}: {exc}")
            continue
        for row in rows:
            title = str(row.get("title") or "").strip()
            if not title or row.get("classification") not in (None, "", "game"):
                continue  # itch also has books, tools and music
            folder = str(row.get("custom_install_folder") or "") or os.path.join(str(row.get("location") or ""), str(row.get("install_folder_name") or ""))
            url = str(row.get("still_cover_url") or row.get("cover_url") or "")
            games.append(model.game(
                f"itch:{row['id']}", title, "itch", runner="itch", state=model.state_of(folder), folder=folder if os.path.isdir(folder) else "",
                size=int(row.get("installed_size") or 0), playtime=int(row.get("seconds_run") or 0) // 60, last=epoch_ms(row.get("last_touched_at")),
                added=epoch_ms(row.get("installed_at")), description=str(row.get("short_text") or "")[:280],
                artUrls={"cover": url} if url.startswith("https://") else {}, launch={"kind": "itch", "cave": str(row["id"]), "folder": folder},
            ))
    return {"found": found, "games": games, "away": [], "errors": errors}


def itch_own() -> apps.Program | None:
    """itch's installer puts it in the home, and tells no PATH about it."""
    path = paths.home() / ".itch/itch"
    return apps.Program([str(path)]) if os.access(path, os.X_OK) else None


def itch_command(cave: str) -> list[str]:
    program = apps.find(["itch"], [ITCH]) or itch_own()
    url = f"itch://caves/{cave}/launch"
    if program:
        return program.command([url])
    return ["xdg-open", url] if shutil.which("xdg-open") else []


# ── Minecraft ───────────────────────────────────────────────────────────────

# Launchers that share Prism's files and its command line.
_PRISM = {
    "prismlauncher": ("PrismLauncher", "org.prismlauncher.PrismLauncher", "Prism Launcher"),
    "multimc": ("multimc", "", "MultiMC"),
}


def scan_minecraft() -> dict:
    games, found = [], False
    for name, (folder, app, label) in _PRISM.items():
        for root, via in ((paths.data_home() / folder, "native"), (paths.flatpak_app(app) / "data" / folder if app else None, "flatpak")):
            if root is None or not (root / "instances").is_dir():
                continue
            found = True
            for config in sorted((root / "instances").glob("*/instance.cfg")):
                try:
                    keys = dict(re.findall(r"(?m)^(\w+)=(.*?)\s*$", config.read_text(encoding="utf-8", errors="replace")))
                except OSError:
                    continue
                instance = config.parent.name
                games.append(model.game(
                    f"minecraft:{name}:{instance}", keys.get("name") or instance, "minecraft", runner=label, platform="Linux", folder=str(config.parent),
                    playtime=int(keys.get("totalTimePlayed") or 0) // 60 if keys.get("totalTimePlayed", "").isdigit() else 0,
                    last=epoch_ms(keys.get("lastLaunchTime")), launch={"kind": "minecraft", "program": name, "instance": instance, "via": via, "folder": str(config.parent)},
                ))
    return {"found": found or bool(shutil.which("prismlauncher")), "games": games, "away": []}


def minecraft_command(name: str, instance: str, via: str) -> list[str]:
    app = _PRISM.get(name, ("", "", ""))[1]
    native = apps.find([name])
    sandboxed = apps.flatpak(app) if app and apps.has_flatpak(app) else None
    program = (sandboxed or native) if via == "flatpak" else (native or sandboxed)
    return program.command(["--launch", instance]) if program else []


# ── Omikuji ─────────────────────────────────────────────────────────────────

def scan_omikuji() -> dict:
    """Its library, in whichever of the forms its versions have kept it."""
    folders = [paths.data_home() / "omikuji", paths.config_home() / "omikuji"]
    rows: list[dict] = []
    errors: list[str] = []
    for folder in folders:
        for db in sorted(glob.glob(str(folder / "*.db")) + glob.glob(str(folder / "*.sqlite*"))):
            if db.endswith(("-wal", "-shm", "-journal")):
                continue
            try:
                with closing(sqlite3.connect(f"{Path(db).as_uri()}?mode=ro", uri=True, timeout=2.0)) as conn:
                    conn.row_factory = sqlite3.Row
                    if conn.execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'games'").fetchone():
                        rows += [dict(r) for r in conn.execute("SELECT * FROM games")]
            except sqlite3.Error as exc:
                errors.append(f"{db}: {exc}")
        for name in ("library.json", "games.json"):
            raw = paths.read_json(folder / name)
            raw = raw.get("games") if isinstance(raw, dict) else raw
            rows += [r for r in raw if isinstance(r, dict)] if isinstance(raw, list) else []
    games, seen = [], set()
    for row in rows:
        title = str(row.get("title") or row.get("name") or "").strip()
        oid = str(row.get("slug") or row.get("id") or title)
        if not title or oid in seen:
            continue
        seen.add(oid)
        folder = str(row.get("install_path") or row.get("directory") or "")
        exe = str(row.get("executable") or row.get("exe") or "")
        seconds = row.get("playtime_seconds")
        cover = str(row.get("cover_path") or row.get("cover") or "")
        games.append(model.game(
            f"omikuji:{oid}", title, "omikuji", runner="Omikuji", platform=str(row.get("platform") or "PC"), appid=str(row.get("steam_app_id") or ""),
            state=model.state_of(exe if os.path.isabs(exe) else folder), folder=folder if os.path.isdir(folder) else "", file=exe if os.path.isabs(exe) else "",
            playtime=int(seconds) // 60 if seconds else int(row.get("playtime") or 0), last=epoch_ms(row.get("last_played") or row.get("lastplayed")),
            art={"cover": cover} if os.path.isfile(cover) else {}, launch={"kind": "omikuji", "slug": oid, "folder": folder},
        ))
    return {"found": bool(shutil.which("omikuji")) or any(f.is_dir() for f in folders), "games": games, "away": [], "errors": errors}


# ── Games with a menu entry of their own ────────────────────────────────────

# Launchers and tools that call themselves games in the menu.
_NOT_GAMES = re.compile(
    r"steam|heroic|lutris|bottles|itch|prismlauncher|multimc|omikuji|gamescope|mangohud|protonup|protonplus|protontricks|winetricks|"
    r"retrodeck|emudeck|es-de|emulationstation|pegasus|cartridges|gamehub|minigalaxy|rare$|sunshine|moonlight|antimicro|piper|goverlay", re.I)
_TOOLS = {"Utility", "Network", "FileTransfer", "Development", "Office", "System", "Settings", "PackageManager", "Emulator"}


def scan_desktop(emulators: set[str]) -> dict:
    """What a package manager or a Flatpak installed. The shortcuts of other launchers are theirs already."""
    games = []
    for entry in apps.menu():
        if "Game" not in entry.categories or _TOOLS & set(entry.categories) or _NOT_GAMES.search(entry.stem) or entry.stem.lower() in emulators:
            continue
        line = " ".join(entry.argv)
        if re.search(r"steam://|heroic://|lutris:|bottles:|itch://|bottles-cli|--launch ", line) or os.path.basename(entry.argv[0]).lower() in emulators or any(a.lower().endswith(".appimage") and apps.is_called(a, list(emulators)) for a in entry.argv[:3]):
            continue
        box = entry.stem if "flatpak" in os.path.basename(entry.argv[0]) else ""
        games.append(model.game(
            f"desktop:{entry.stem}", entry.name, "desktop", runner="Flatpak" if box else "Linux", platform="Linux",
            icon=entry.icon, launch={"kind": "command", "argv": entry.argv, "cwd": entry.folder},
        ))
    return {"found": True, "games": games, "away": []}
