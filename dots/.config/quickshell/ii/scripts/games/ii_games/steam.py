"""Steam: its games, the ones added to it by hand, and the program itself."""

import os
import re
import shutil
from dataclasses import dataclass
from pathlib import Path

from . import apps, model, paths, vdf

APP = "com.valvesoftware.Steam"
# Tools that come as "games": the runtimes, Proton and the redistributables.
_TOOL_NAME = re.compile(r"^(Proton (\d|Experimental|Hotfix|Next|EasyAntiCheat|BattlEye)|Steam Linux Runtime|Steamworks Common|SteamVR$)", re.I)
_TOOL_IDS = {"228980", "1070560", "1391110", "1628350", "1826330", "1161040", "250820"}

# appmanifest's StateFlags
_UPDATE_REQUIRED = 2
_WHOLE = 4
# Update running, paused or started, uninstalling, reconfiguring, validating, adding
# files, preallocating, downloading, staging, committing.
_BUSY = 256 | 512 | 1024 | 2048 | 65536 | 131072 | 262144 | 524288 | 1048576 | 2097152 | 4194304


@dataclass
class Steam:
    """One Steam: its folder, and the command that opens that one and not another."""
    root: Path
    program: apps.Program | None

    @property
    def via(self) -> str:
        return "flatpak" if self.program and self.program.flatpak else "native"


def installs() -> list[Steam]:
    """Every Steam of this machine, each with its own program.

    Somebody may have the package and the Flatpak. Reading the library of one and opening
    the other ends in Steam offering to install the game.
    """
    native = apps.find(["steam", "steam-runtime", "steam-native"])
    home = paths.home()
    spots = [
        (paths.data_home() / "Steam", native),
        (home / ".steam/steam", native),
        (home / ".steam/root", native),
        (home / ".steam/debian-installation", native),
        (paths.flatpak_app(APP) / ".local/share/Steam", apps.flatpak(APP) if apps.has_flatpak(APP) else None),
        (paths.flatpak_app(APP) / "data/Steam", apps.flatpak(APP) if apps.has_flatpak(APP) else None),
        (home / "snap/steam/common/.local/share/Steam", apps.find(["steam"]) if Path("/snap/bin/steam").exists() else None),
    ]
    out, seen = [], set()
    for root, program in spots:
        real = os.path.realpath(root)
        if real not in seen and (root / "steamapps").is_dir():
            seen.add(real)
            out.append(Steam(root, program))
    return out


def program_for(via: str) -> apps.Program | None:
    found = installs()
    for steam in found:
        if steam.via == via and steam.program:
            return steam.program
    return next((s.program for s in found if s.program), None) or apps.find(["steam"], [APP])


def _read(path: Path) -> dict:
    try:
        return vdf.parse_text(path.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        return {}


def _get(tree: dict, *keys: str) -> dict:
    for key in keys:
        tree = tree.get(key, {}) if isinstance(tree, dict) else {}
    return tree if isinstance(tree, dict) else {}


def libraries(root: Path) -> tuple[list[Path], list[Path]]:
    """Steam's folders of games, and the ones on drives that are not there now."""
    here, away, seen = [], [], set()
    found = [root]
    for entry in _get(_read(root / "steamapps/libraryfolders.vdf"), "libraryfolders").values():
        # Before 2021 each one was the path itself.
        path = entry.get("path") if isinstance(entry, dict) else entry
        if isinstance(path, str) and os.path.isabs(path):
            found.append(Path(path))
    for lib in found:
        real = os.path.realpath(lib)
        if real in seen:
            continue
        seen.add(real)
        (here if (lib / "steamapps").is_dir() else away).append(lib)
    return here, away


def _users(root: Path) -> list[Path]:
    """The accounts' folders, the last one that was used first."""
    found = [p for p in (root / "userdata").glob("*") if p.name.isdigit() and p.name != "0"]
    return sorted(found, key=lambda p: -_mtime(p / "config/localconfig.vdf"))


def _mtime(path: Path) -> float:
    try:
        return path.stat().st_mtime
    except OSError:
        return 0.0


def persona(root: Path) -> str:
    users = [u for u in _get(_read(root / "config/loginusers.vdf"), "users").values() if isinstance(u, dict)]
    users.sort(key=lambda u: u.get("mostrecent") != "1")
    return users[0].get("personaname", "") if users else ""


def _played(root: Path) -> dict[str, dict]:
    """Minutes and the last time for each game, of all the accounts that were used here."""
    out: dict[str, dict] = {}
    for user in _users(root):
        store = _read(user / "config/localconfig.vdf")
        for appid, info in _get(store, "userlocalconfigstore", "software", "valve", "steam", "apps").items():
            if not isinstance(info, dict):
                continue
            entry = out.setdefault(appid, {"playtime": 0, "last": 0})
            entry["playtime"] = max(entry["playtime"], vdf.number(info.get("playtime")))
            entry["last"] = max(entry["last"], vdf.number(info.get("lastplayed")))
    return out


def _is_tool(appid: str, name: str, folder: Path) -> bool:
    return appid in _TOOL_IDS or bool(_TOOL_NAME.match(name)) or (folder / "toolmanifest.vdf").is_file()


def manifest_state(manifest: dict) -> tuple[str, dict | None]:
    """What Steam is doing with it. One that is updating is still a game: it stays in the library."""
    flags = vdf.number(manifest.get("stateflags"))
    total, done = vdf.number(manifest.get("bytestodownload")), vdf.number(manifest.get("bytesdownloaded"))
    progress = {"done": done, "total": total} if total > 0 and done < total else None
    if flags & _WHOLE:
        return (model.UPDATING if flags & _BUSY else model.INSTALLED), progress
    return model.DOWNLOADING, progress


def manifest_path(appid: str, library: str) -> Path:
    return Path(library) / "steamapps" / f"appmanifest_{appid}.acf"


def scan() -> dict:
    games, away, names, seen = [], [], [], set()
    found = installs()
    for steam in found:
        if persona(steam.root):
            names.append(persona(steam.root))
        here, gone = libraries(steam.root)
        away += [str(p) for p in gone]
        played = _played(steam.root)
        for lib in here:
            for acf in sorted((lib / "steamapps").glob("appmanifest_*.acf")):
                manifest = _get(_read(acf), "appstate")
                appid, name = str(manifest.get("appid") or ""), str(manifest.get("name") or "").strip()
                folder = lib / "steamapps/common" / str(manifest.get("installdir") or "")
                if not appid.isdigit() or not name or appid in seen or _is_tool(appid, name, folder):
                    continue
                seen.add(appid)
                state, progress = manifest_state(manifest)
                times = played.get(appid, {})
                games.append(model.game(
                    f"steam:{appid}", name, "steam", appid=appid, runner="Steam", state=state, progress=progress,
                    needsUpdate=bool(vdf.number(manifest.get("stateflags")) & _UPDATE_REQUIRED),
                    root=str(lib), folder=str(folder) if folder.is_dir() else "",
                    size=vdf.number(manifest.get("sizeondisk")), playtime=times.get("playtime", 0),
                    last=max(vdf.number(manifest.get("lastplayed")), times.get("last", 0)) * 1000,
                    added=int(_mtime(acf) * 1000), art=local_art(steam.root, appid),
                    launch={"kind": "steam", "gameid": appid, "appid": appid, "via": steam.via, "library": str(lib)},
                ))
        games += _shortcuts(steam)
    return {"found": bool(found) or bool(apps.find(["steam"], [APP])), "games": games, "away": away, "user": names[0] if names else ""}


def _shortcuts(steam: Steam) -> list[dict]:
    """The games from elsewhere that were added to Steam by hand."""
    out, seen = [], set()
    for user in _users(steam.root):
        path = user / "config/shortcuts.vdf"
        try:
            entries = vdf.parse_binary(path.read_bytes())[0].get("shortcuts", {})
        except (OSError, ValueError, IndexError):
            continue
        for item in entries.values() if isinstance(entries, dict) else ():
            if not isinstance(item, dict) or item.get("ishidden") or not item.get("appid"):
                continue
            name, exe = str(item.get("appname") or "").strip(), _program_of(str(item.get("exe") or ""))
            sid = int(item["appid"])
            if not name or sid in seen:
                continue
            seen.add(sid)
            title = model.title_from_path(exe) if re.search(r"\.(exe|sh|x86_64|x86|bat)$", name, re.I) and exe else name
            # Steam's link for a shortcut has its number in the high half and 2 in the low one.
            gameid = str((sid << 32) | 0x02000000)
            # Only a file of its own says whether the game is still there: "/usr/bin/flatpak" does not.
            own = os.path.isabs(exe) and not exe.startswith(("/usr/", "/bin/", "/app/"))
            out.append(model.game(
                f"steam:shortcut:{sid}", title, "steam", runner="Steam", platform="Windows" if exe.lower().endswith((".exe", ".bat")) else "PC",
                state=model.state_of(exe) if own else model.INSTALLED, file=exe if own else "",
                folder=os.path.dirname(exe) if own and os.path.isdir(os.path.dirname(exe)) else "",
                last=vdf.number(item.get("lastplaytime")) * 1000, art=_grid_art(path.parent / "grid", str(sid)),
                launch={"kind": "steam", "gameid": gameid, "appid": str(sid), "via": steam.via},
            ))
    return out


def _program_of(exe: str) -> str:
    exe = exe.strip()
    return exe[1:].split('"')[0] if exe.startswith('"') else exe


# ── Pictures Steam already has ──────────────────────────────────────────────

_ART = {"cover": ("library_600x900", "library_capsule"), "hero": ("library_hero",), "logo": ("logo",), "header": ("header", "library_header")}
_GRID = {"cover": "p", "hero": "_hero", "logo": "_logo", "header": ""}


def _grid_art(grid: Path, gid: str) -> dict:
    """What somebody chose in Steam for this game."""
    out = {}
    for kind, suffix in _GRID.items():
        for ext in ("png", "jpg", "jpeg", "webp"):
            path = grid / f"{gid}{suffix}.{ext}"
            if path.is_file():
                out[kind] = str(path)
                break
    return out


def local_art(root: Path, appid: str) -> dict:
    """The chosen picture, or the one Steam downloaded. No network."""
    cache = root / "appcache/librarycache"
    own = cache / appid
    out: dict[str, str] = {}
    files: dict[str, str] = {}
    if own.is_dir():
        # New clients put each one in a folder named by its hash.
        for base, _dirs, names in os.walk(own):
            for name in names:
                files.setdefault(os.path.splitext(name)[0], os.path.join(base, name))
    for kind, names in _ART.items():
        for name in names:
            path = files.get(name) or str(cache / f"{appid}_{name}.jpg")
            if os.path.isfile(path):
                out[kind] = path
                break
    for user in reversed(_users(root)):
        out.update(_grid_art(user / "config/grid", appid))
    return out


# ── The program ─────────────────────────────────────────────────────────────

def is_running() -> bool:
    """Whether the client is up. Its web helper comes with it, and both are named in /proc."""
    return bool(_client_pid())


def _client_pid() -> int:
    uid = os.getuid()
    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        try:
            if entry.stat().st_uid == uid and Path(entry.path, "comm").read_text().strip() == "steam":
                return int(entry.name)
        except OSError:
            continue
    return 0


def command(gameid: str, via: str, running: bool) -> list[str]:
    """Steam opened by this link also signs in first. Without its window when it was not open."""
    program = program_for(via)
    if not program:
        if not shutil.which("xdg-open"):
            return []
        return ["xdg-open", f"steam://rungameid/{gameid}"]
    return program.command(([] if running else ["-silent"]) + [f"steam://rungameid/{gameid}"])


def install_command(appid: str, via: str) -> list[str]:
    """Steam asks where to install it, in its own window."""
    program = program_for(via)
    if program:
        return program.command([f"steam://install/{appid}"])
    return ["xdg-open", f"steam://install/{appid}"] if shutil.which("xdg-open") else []
