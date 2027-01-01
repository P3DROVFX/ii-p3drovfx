#!/usr/bin/env python3
"""
Real Linux Games Hub backend for Expressive File Manager (Phase 13F).
Discovers real installed Steam games (libraryfolders.vdf + appmanifest_*.acf +
loginusers.vdf), the other launchers' games, real local ROM files, and installed
emulators/tools. Zero mock data.

    discover          two lines of JSON: the library as soon as it is read from this
                      machine, then the covers that had to be asked for elsewhere
    launch PAYLOAD    runs one of those games
"""

from concurrent.futures import ThreadPoolExecutor
import glob
import hashlib
import json
import os
import re
import shlex
import shutil
import sqlite3
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path

COVER_CACHE = Path.home() / ".cache" / "ii-filemanager" / "game-covers"
UA = "ExpressiveFileManager/1.0 (Linux; Quickshell)"

HUES = ["rose", "tertiary", "violet", "amber", "blue", "primary", "secondary"]
SKIP_STEAM_RE = re.compile(r"^(Proton |Steam Linux Runtime|Steamworks Common)", re.I)

SWITCH = ["citron", "eden", "ryujinx", "yuzu", "suyu", "sudachi"]
N3DS = ["azahar", "citra-qt", "citra", "lime3ds", "mandarine", "panda3ds"]
DOLPHIN = ["dolphin-emu"]
# Platform: the emulators that run it, the first installed one is used.
EMULATORS = {
    "Switch": SWITCH,
    "3DS": N3DS,
    "GameCube": DOLPHIN,
    "Wii": DOLPHIN,
    "Wii U": ["cemu"],
    "PS1": ["duckstation-qt", "duckstation", "pcsx-redux", "retroarch"],
    "PS2": ["pcsx2-qt", "pcsx2"],
    "PSP": ["PPSSPPSDL", "PPSSPPQt", "ppsspp", "retroarch"],
    "Dreamcast": ["flycast", "retroarch"],
    "GBA": ["mgba-qt", "mgba", "retroarch"],
    "Game Boy": ["mgba-qt", "mgba", "sameboy", "retroarch"],
    "NES": ["fceux", "nestopia", "mesen", "retroarch"],
    "SNES": ["bsnes", "snes9x-gtk", "snes9x", "retroarch"],
    "N64": ["rosaliesmupengui", "rmg", "simple64-gui", "mupen64plus", "retroarch"],
    "DS": ["melonDS", "desmume", "retroarch"],
    "Mega Drive": ["blastem", "retroarch"],
}
ROM_PLATFORMS = {
    "nsp": "Switch", "xci": "Switch", "nsz": "Switch", "xcz": "Switch",
    "3ds": "3DS", "cci": "3DS", "cxi": "3DS",
    "rvz": "GameCube", "gcm": "GameCube", "wbfs": "Wii", "wua": "Wii U",
    "chd": "PS2", "cue": "PS1", "pbp": "PSP", "cso": "PSP", "gdi": "Dreamcast",
    "gba": "GBA", "gb": "Game Boy", "gbc": "Game Boy",
    "nes": "NES", "sfc": "SNES", "smc": "SNES",
    "z64": "N64", "n64": "N64", "v64": "N64", "nds": "DS", "gen": "Mega Drive", "smd": "Mega Drive",
}
# Disc images say nothing by their name: the folder they are in does.
DISC_EXTS = {"iso", "chd", "cue", "rvz", "pbp"}
FOLDER_PLATFORMS = {
    "ps1": "PS1", "psx": "PS1", "playstation": "PS1", "ps2": "PS2", "playstation2": "PS2", "psp": "PSP",
    "gc": "GameCube", "ngc": "GameCube", "gamecube": "GameCube", "wii": "Wii", "dc": "Dreamcast", "dreamcast": "Dreamcast",
}
# RetroArch opens its menu, not the game, unless it is told which core to use.
RETROARCH_CORES = {
    "PS1": ["swanstation", "mednafen_psx_hw", "pcsx_rearmed"], "PSP": ["ppsspp"], "Dreamcast": ["flycast"],
    "GBA": ["mgba", "vba_next"], "Game Boy": ["gambatte", "mgba", "sameboy"], "NES": ["mesen", "nestopia", "fceumm"],
    "SNES": ["snes9x", "bsnes"], "N64": ["mupen64plus_next", "parallel_n64"], "DS": ["melondsds", "melonds", "desmume"],
    "Mega Drive": ["genesis_plus_gx", "picodrive"],
}
# Names of the sets of box art at thumbnails.libretro.com.
LIBRETRO_SETS = {
    "3DS": "Nintendo - Nintendo 3DS", "GameCube": "Nintendo - GameCube", "Wii": "Nintendo - Wii", "Wii U": "Nintendo - Wii U",
    "PS1": "Sony - PlayStation", "PS2": "Sony - PlayStation 2", "PSP": "Sony - PlayStation Portable", "Dreamcast": "Sega - Dreamcast",
    "GBA": "Nintendo - Game Boy Advance", "Game Boy": "Nintendo - Game Boy", "NES": "Nintendo - Nintendo Entertainment System",
    "SNES": "Nintendo - Super Nintendo Entertainment System", "N64": "Nintendo - Nintendo 64", "DS": "Nintendo - Nintendo DS",
    "Mega Drive": "Sega - Mega Drive - Genesis",
}


# ── Emulators ───────────────────────────────────────────────────────────────

def _desktop_entries() -> list[dict]:
    """The apps of the menus, as { stem, name, argv }: AppImages and Flatpaks are only found there."""
    data = [os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share"), str(Path.home() / ".local/share/flatpak/exports/share")]
    data += (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") + ["/var/lib/flatpak/exports/share"]
    out, seen = [], set()
    for base in data:
        for path in sorted(glob.glob(os.path.join(glob.escape(base), "applications", "*.desktop"))):
            stem = os.path.basename(path)[:-8]
            if stem in seen:
                continue
            seen.add(stem)
            try:
                text = Path(path).read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            main = re.split(r"(?m)^\[(?!Desktop Entry\])", text)[0]
            keys = dict(re.findall(r"(?m)^(Name|Exec|TryExec|NoDisplay|Hidden)\s*=\s*(.*?)\s*$", main))
            if not keys.get("Exec") or "true" in (keys.get("NoDisplay", "").lower(), keys.get("Hidden", "").lower()):
                continue
            try:
                argv = shlex.split(keys["Exec"])
            except ValueError:
                continue
            tried = keys.get("TryExec")
            if argv and shutil.which(argv[0]) and (not tried or shutil.which(tried)):
                out.append({"stem": stem, "name": keys.get("Name", stem), "argv": argv})
    return out


_entries: list[dict] | None = None


def _plain(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", text.lower())


def _same_app(wanted: str, label: str) -> bool:
    """"citron" is "citron", "citron_nightly-0237" and "org.citron.Citron", but "citra" is not "citra-room"."""
    head = re.split(r"[_\- ](?=v?\d|nightly|linux|x86|canary|stable)", re.sub(r"\.appimage$", "", label.lower()))[0]
    return _plain(wanted) in (_plain(label), _plain(head), _plain(head.split(".")[-1]))


def find_emulator(name: str) -> list[str]:
    """How to run an emulator, with %f where the game goes. [] when it is not installed."""
    global _entries
    if not name:
        return []
    for cand in dict.fromkeys((name, name.lower())):
        if shutil.which(cand):
            return [shutil.which(cand), "%f"]
    if os.path.isfile(os.path.expanduser(name)) and os.access(os.path.expanduser(name), os.X_OK):
        return [os.path.expanduser(name), "%f"]
    if _entries is None:
        _entries = _desktop_entries()
    for entry in _entries:
        program = next((a for a in entry["argv"] if a != "env" and "=" not in a), "")
        if any(_same_app(name, label) for label in (entry["stem"], entry["name"], os.path.basename(program))):
            return _with_file_slot(entry["argv"])
    for folder in ("AppImages", "Applications", ".local/bin"):
        for path in sorted(glob.glob(str(Path.home() / folder / "*"))):
            if path.lower().endswith(".appimage") and os.access(path, os.X_OK) and _same_app(name, os.path.basename(path)):
                return [path, "%f"]
    return []


def _with_file_slot(argv: list[str]) -> list[str]:
    out = []
    for a in argv:
        if a in ("%f", "%F", "%u", "%U"):
            if "%f" not in out:
                out.append("%f")
        elif not re.fullmatch(r"%[a-zA-Z]", a):
            out.append(a)
    return out if "%f" in out else out + ["%f"]


def _retroarch_core(platform: str) -> str:
    dirs = (Path.home() / ".config/retroarch/cores", Path("/usr/lib64/libretro"), Path("/usr/lib/libretro"),
            Path("/usr/lib/x86_64-linux-gnu/libretro"), Path.home() / ".var/app/org.libretro.RetroArch/config/retroarch/cores")
    for core in RETROARCH_CORES.get(platform, []):
        for d in dirs:
            if (d / f"{core}_libretro.so").is_file():
                return str(d / f"{core}_libretro.so")
    return ""


def emulator_for(platform: str, wanted: str = "") -> tuple[str, list[str]]:
    """The emulator's name and command: the wanted one, or the first installed one for the platform."""
    for name in dict.fromkeys(([wanted] if wanted else []) + EMULATORS.get(platform, [])):
        argv = find_emulator(name)
        if not argv:
            continue
        if _plain(name) == "retroarch":
            core = _retroarch_core(platform)
            if not core:
                continue
            at = argv.index("%f")
            argv = argv[:at] + ["-L", core] + argv[at:]
        return name, argv
    return "", []


def deterministic_hue(text: str) -> str:
    h = 7
    for ch in text:
        h = (h * 31 + ord(ch)) & 0xFFFFFFFF
    return HUES[h % len(HUES)]


def steam_root() -> Path | None:
    for cand in (
        Path.home() / ".local" / "share" / "Steam",
        Path.home() / ".steam" / "steam",
        Path.home() / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam",
    ):
        if (cand / "steamapps").is_dir():
            return cand
    return None


def read_steam_persona(sroot: Path) -> str:
    lu = sroot / "config" / "loginusers.vdf"
    if not lu.is_file():
        return ""
    try:
        txt = lu.read_text(encoding="utf-8", errors="ignore")
        m = re.search(r'"PersonaName"\s+"([^"]+)"', txt)
        return m.group(1) if m else ""
    except Exception:
        return ""


def parse_acf(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    try:
        txt = path.read_text(encoding="utf-8", errors="ignore")
        for m in re.finditer(r'"([A-Za-z0-9_]+)"\s+"([^"]*)"', txt):
            out[m.group(1)] = m.group(2)
    except Exception:
        pass
    return out


def read_steam_playtime(sroot: Path) -> dict[str, tuple[int, int, str]]:
    """Parse real per-appid (playtime_minutes, last_played_epoch, launch_opts) from Steam localconfig.vdf."""
    result: dict[str, tuple[int, int, str]] = {}
    ud_root = sroot / "userdata"
    if not ud_root.is_dir():
        return result
    app_hdr_re = re.compile(r'^\s*"(\d{2,9})"\s*$')
    kv_re = re.compile(r'^\s*"([A-Za-z0-9_]+)"\s+"((?:\\.|[^"\\])*)"\s*$')
    for cfg in ud_root.glob("*/config/localconfig.vdf"):
        try:
            lines = cfg.read_text(encoding="utf-8", errors="ignore").splitlines()
        except Exception:
            continue
        in_apps = False
        apps_depth = 0
        cur_appid = ""
        cur_depth = 0
        mins = 0
        lp = 0
        launch = ""
        depth = 0
        pending_apps = False
        pending_appid = ""
        for line in lines:
            s = line.strip()
            if not s:
                continue
            if s == "{":
                depth += 1
                if pending_apps:
                    in_apps = True
                    apps_depth = depth
                    pending_apps = False
                elif in_apps and pending_appid and depth == apps_depth + 1:
                    cur_appid = pending_appid
                    cur_depth = depth
                    mins, lp, launch = 0, 0, ""
                    pending_appid = ""
                continue
            if s == "}":
                if cur_appid and depth == cur_depth:
                    prev_m, prev_l, prev_lo = result.get(cur_appid, (0, 0, ""))
                    result[cur_appid] = (max(prev_m, mins), max(prev_l, lp), launch or prev_lo)
                    cur_appid = ""
                if in_apps and depth == apps_depth:
                    in_apps = False
                depth = max(0, depth - 1)
                continue
            if not in_apps:
                if s.lower() == '"apps"':
                    pending_apps = True
                continue
            if depth == apps_depth:
                m = app_hdr_re.match(line)
                if m:
                    pending_appid = m.group(1)
            elif cur_appid and depth == cur_depth:
                km = kv_re.match(line)
                if km:
                    k, v = km.group(1).lower(), km.group(2).replace('\\"', '"')
                    if k == "playtime":
                        try:
                            mins = int(v)
                        except ValueError:
                            pass
                    elif k == "lastplayed":
                        try:
                            lp = int(v)
                        except ValueError:
                            pass
                    elif k == "launchoptions":
                        launch = v
    return result


def discover_steam_games() -> tuple[str, list[dict], dict]:
    sroot = steam_root()
    if not sroot:
        return "", [], {"complete": False, "elsewhere": []}
    persona = read_steam_persona(sroot)
    reach = {"complete": True, "elsewhere": []}  # the games Steam has on drives that are not there now
    playtime_map = read_steam_playtime(sroot)
    lib_dirs: list[Path] = [sroot]
    vdf = sroot / "steamapps" / "libraryfolders.vdf"
    if vdf.is_file():
        try:
            txt = vdf.read_text(encoding="utf-8", errors="ignore")
            for part in re.split(r'(?="path"\s)', txt)[1:]:
                p = Path(re.match(r'"path"\s+"([^"]+)"', part).group(1).replace("\\\\", "/"))
                if not (p / "steamapps").is_dir():
                    apps = re.search(r'"apps"\s*\{([^}]*)\}', part)
                    reach["elsewhere"] += re.findall(r'"(\d+)"\s+"\d+"', apps.group(1) if apps else "")
                elif p not in lib_dirs:
                    lib_dirs.append(p)
        except (OSError, AttributeError):
            reach["complete"] = False
    # Also detect mounted external SteamLibrary folders
    for extra in glob.glob("/mnt/*/SteamLibrary"):
        p = Path(extra)
        if (p / "steamapps").is_dir() and p not in lib_dirs:
            lib_dirs.append(p)

    games: list[dict] = []
    seen: set[str] = set()
    for lib in lib_dirs:
        sapps = lib / "steamapps"
        for acf in sorted(sapps.glob("appmanifest_*.acf")):
            kv = parse_acf(acf)
            appid = kv.get("appid", "")
            name = kv.get("name", "")
            if not appid or not name or appid in seen or SKIP_STEAM_RE.search(name):
                continue
            seen.add(appid)
            size = int(kv.get("SizeOnDisk", "0") or 0)
            if not int(kv.get("StateFlags", "4") or 0) & 4:
                continue  # queued or half downloaded
            pt_mins, lp_vdf, launch_opts = playtime_map.get(appid, (0, 0, ""))
            last_played = max(int(kv.get("LastPlayed", "0") or 0), lp_vdf)
            install_dir = kv.get("installdir", "")
            folder = str(sapps / "common" / install_dir) if install_dir else str(sapps)
            games.append({
                "id": f"steam:{appid}",
                "appid": appid,
                "title": name,
                "source": "steam",
                "platform": "PC",
                "runner": "Steam",
                "launch": launch_opts,
                "folder": folder if os.path.isdir(folder) else "",
                "file": "",
                "size": size,
                "playtime": pt_mins,
                "last": int(last_played * 1000),
                "added": int(acf.stat().st_mtime * 1000),
                "hue": deterministic_hue(name),
                "genre": "Steam",
                "cover": _local_steam_cover(appid, sroot),
                "fav": False,
            })
    games += discover_steam_shortcuts(sroot)
    return persona, games, reach


def parse_binary_vdf(data: bytes, at: int = 0) -> tuple[dict, int]:
    """Steam's binary maps: 0 is a map, 1 a string, 2 an int32, 8 the end."""
    out: dict = {}
    while at < len(data):
        kind = data[at]
        at += 1
        if kind == 8:
            break
        end = data.index(b"\0", at)
        key = data[at:end].decode("utf-8", "replace").lower()
        at = end + 1
        if kind == 0:
            out[key], at = parse_binary_vdf(data, at)
        elif kind == 1:
            end = data.index(b"\0", at)
            out[key] = data[at:end].decode("utf-8", "replace")
            at = end + 1
        elif kind == 2:
            out[key] = int.from_bytes(data[at:at + 4], "little")
            at += 4
        elif kind == 7:
            out[key] = int.from_bytes(data[at:at + 8], "little")
            at += 8
        else:
            break
    return out, at


GENERIC_DIRS = {"bin", "binaries", "win64", "win32", "x64", "x86", "game", "games", "build", "release", "retail", "windows"}


def _title_from_exe(name: str, exe: str) -> str:
    """"RDR2.exe" in ".../Red Dead Redemption 2/" is better called by its folder."""
    if not re.search(r"\.(exe|sh|x86_64|x86|appimage|bat)$", name, re.I):
        return name
    for folder in reversed(Path(exe).parent.parts):
        if folder.lower() not in GENERIC_DIRS and folder != "/":
            return folder
    return re.sub(r"\.[^.]+$", "", name)


def discover_steam_shortcuts(sroot: Path) -> list[dict]:
    """The games from elsewhere that were added to Steam by hand."""
    out = []
    for path in sroot.glob("userdata/*/config/shortcuts.vdf"):
        try:
            entries = parse_binary_vdf(path.read_bytes())[0].get("shortcuts", {})
        except (OSError, ValueError):
            continue
        for item in entries.values():
            if not isinstance(item, dict) or item.get("ishidden") or not item.get("appid"):
                continue
            name = str(item.get("appname") or "").strip()
            exe = str(item.get("exe") or "").strip()
            exe = exe[1:].split('"')[0] if exe.startswith('"') else exe
            if not name:
                continue
            sid = item["appid"]
            title = _title_from_exe(name, exe)
            grid = next((str(c) for ext in ("png", "jpg", "jpeg", "webp") for c in [path.parent / "grid" / f"{sid}p.{ext}"] if c.is_file()), "")
            folder = os.path.dirname(exe) if os.path.isabs(exe) else ""
            out.append({
                "id": f"steam:shortcut:{sid}",
                # What Steam calls a shortcut in its links: its id in the high half, 2 in the low one.
                "gameid": str((sid << 32) | 0x02000000),
                "title": title,
                "source": "steam",
                "platform": "Windows" if exe.lower().endswith((".exe", ".bat")) else "PC",
                "runner": "Steam",
                "folder": folder if os.path.isdir(folder) else "",
                "file": exe if os.path.isfile(exe) else "",
                "missing": files_gone(exe),
                "size": 0,
                "playtime": 0,
                "last": int(item.get("lastplaytime") or 0) * 1000,
                "hue": deterministic_hue(title),
                "genre": "Steam",
                "cover": grid,
                "fav": False,
            })
    return out


def files_gone(path: str) -> bool:
    """Whether a file was deleted, and not only on a drive that is not there now."""
    if not path or not os.path.isabs(path) or os.path.exists(path):
        return False
    up = os.path.dirname(path)
    while up != "/" and not os.path.isdir(up):
        up = os.path.dirname(up)
    if up in ("/", "/mnt", "/media", "/run", "/run/media") or os.path.dirname(up) == "/run/media":
        return False
    try:
        return bool(os.listdir(up))  # an empty folder is where a drive would be mounted
    except OSError:
        return False


def rom_folders() -> list[Path]:
    home = Path.home()
    out: list[Path] = [home / "Games"]
    spots = [home, home / "Emulation", home / "Games"] + [Path(p) for p in glob.glob("/mnt/*") + glob.glob("/run/media/*/*") + glob.glob("/media/*/*")]
    for spot in spots:
        try:
            out += [Path(e.path) for e in os.scandir(spot) if e.name.lower() == "roms" and e.is_dir()]
        except OSError:
            continue
    return out


def _rom_platform(ext: str, folder: str, base: Path) -> str:
    if ext in DISC_EXTS:
        for part in reversed(Path(folder).relative_to(base).parts):
            hint = FOLDER_PLATFORMS.get(_plain(part))
            if hint:
                return hint
    return ROM_PLATFORMS.get(ext, "")


def discover_roms(limit: int = 600) -> tuple[list[dict], dict]:
    found: list[dict] = []
    seen: set[str] = set()
    runners: dict[str, str] = {}
    reach = {"complete": True, "roots": []}
    for base in rom_folders():
        if not base.is_dir():
            continue
        reach["roots"].append(str(base))
        for root, dirnames, filenames in os.walk(base, followlinks=False):
            dirnames[:] = [] if len(Path(root).relative_to(base).parts) >= 3 else sorted(d for d in dirnames if not d.startswith("."))
            for fn in sorted(filenames):
                stem, dot, ext = fn.rpartition(".")
                plat = _rom_platform(ext.lower(), root, base) if dot and stem else ""
                full = os.path.join(root, fn)
                if not plat or os.path.realpath(full) in seen:
                    continue
                # Switch updates and extras have an id of their own, that does not end in 000.
                title_id = re.search(r"\[(01[0-9A-Fa-f]{14})\]", fn)
                if (title_id and not title_id.group(1).endswith("000")) or re.search(r"\[(UPD|DLC)\b", fn, re.I):
                    continue
                seen.add(os.path.realpath(full))
                try:
                    st = os.stat(full)
                except OSError:
                    continue
                if plat not in runners:
                    runners[plat] = emulator_for(plat)[0]
                title = _clean_game_title(stem)
                found.append({
                    "id": f"emu:{full}",
                    "title": title,
                    "source": "emu",
                    "platform": plat,
                    "runner": runners[plat],
                    "file": full,
                    "folder": root,
                    "size": int(st.st_size),
                    "playtime": 0,
                    "last": 0,
                    "added": int(st.st_mtime * 1000),
                    "hue": deterministic_hue(title),
                    "genre": f"{plat} ROM",
                    "fav": False,
                })
                if len(found) >= limit:
                    reach["complete"] = False
                    return found, reach
    return found, reach


def _norm_title(title: str) -> str:
    s = re.sub(r"[™®©]", "", title or "")
    s = re.sub(r"[^a-z0-9]+", "", s.lower())
    return s


def _dir_size_fast(path: str, max_files: int = 2500) -> int:
    if not path or not os.path.isdir(path):
        return 0
    total = 0
    seen = 0
    try:
        for root, _dirs, files in os.walk(path, followlinks=False):
            for fn in files:
                seen += 1
                if seen > max_files:
                    return total
                try:
                    total += os.lstat(os.path.join(root, fn)).st_size
                except OSError:
                    pass
    except OSError:
        pass
    return total


def _parse_iso_or_epoch_ms(val) -> int:
    if not val:
        return 0
    if isinstance(val, (int, float)):
        v = float(val)
        return int(v if v > 1e12 else v * 1000)
    s = str(val).strip()
    if s.isdigit():
        v = int(s)
        return v if v > 1e12 else v * 1000
    try:
        dt = datetime.fromisoformat(s.replace("Z", "+00:00"))
        return int(dt.timestamp() * 1000)
    except Exception:
        return 0


def discover_lutris_games() -> tuple[bool, list[dict], bool]:
    roots = [
        Path.home() / ".local" / "share" / "lutris",
        Path.home() / ".var" / "app" / "net.lutris.Lutris" / "data" / "lutris",
    ]
    found: list[dict] = []
    detected = bool(shutil.which("lutris"))
    unread = False
    for lroot in roots:
        db_path = lroot / "pga.db"
        if not db_path.is_file():
            continue
        detected = True
        try:
            conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=2.0)
            conn.row_factory = sqlite3.Row
            cols = {r[1] for r in conn.execute("PRAGMA table_info(games)").fetchall()}
            want = [c for c in ("id", "name", "slug", "runner", "directory", "installed",
                                "playtime", "lastplayed", "platform", "service", "service_id",
                                "configpath", "year", "description") if c in cols]
            if "name" not in want:
                conn.close()
                continue
            rows = conn.execute(f"SELECT {', '.join(want)} FROM games WHERE installed = 1").fetchall()
            conn.close()
        except Exception:
            unread = True
            continue

        for row in rows:
            d = dict(row)
            name = str(d.get("name") or "").strip()
            if not name:
                continue
            gid = str(d.get("id") or "")
            slug = str(d.get("slug") or "").strip()
            runner = str(d.get("runner") or "").strip()
            directory = str(d.get("directory") or "").strip()
            service = str(d.get("service") or "").strip()
            service_id = str(d.get("service_id") or "").strip()
            cfg_name = str(d.get("configpath") or "").strip()
            exe_path = ""
            steam_appid = service_id if (runner == "steam" or service == "steam") and service_id.isdigit() else ""

            # Read per-game YAML config for exe / appid / working dir
            if cfg_name:
                yml = lroot / "games" / (cfg_name if cfg_name.endswith(".yml") else f"{cfg_name}.yml")
                if yml.is_file():
                    try:
                        txt = yml.read_text(encoding="utf-8", errors="ignore")
                        m_exe = re.search(r"^\s*exe:\s*['\"]?([^'\"\n]+)['\"]?", txt, re.M)
                        if m_exe:
                            exe_path = os.path.expanduser(m_exe.group(1).strip())
                        if not steam_appid:
                            m_aid = re.search(r"^\s*appid:\s*['\"]?(\d+)['\"]?", txt, re.M)
                            if m_aid:
                                steam_appid = m_aid.group(1)
                        if not directory and exe_path:
                            directory = os.path.dirname(exe_path)
                    except Exception:
                        pass

            # Local Lutris coverart / banner
            cover = ""
            if slug:
                for sub in ("coverart", "banners"):
                    for ext in (".jpg", ".png", ".webp"):
                        cand = lroot / sub / f"{slug}{ext}"
                        if cand.is_file() and cand.stat().st_size > 1024:
                            cover = str(cand)
                            break
                    if cover:
                        break

            pt_hours = float(d.get("playtime") or 0.0)
            pt_mins = int(round(pt_hours * 60)) if pt_hours > 0 else 0
            last_ms = _parse_iso_or_epoch_ms(d.get("lastplayed"))
            runner_label = f"Lutris · {runner.capitalize()}" if runner else "Lutris"
            found.append({
                "id": f"lutris:{gid or slug}",
                "lutrisId": gid,
                "appid": steam_appid,
                "slug": slug,
                "title": name,
                "source": "lutris",
                "platform": str(d.get("platform") or "PC"),
                "runner": runner_label,
                "launch": f"lutris:rungameid/{gid}" if gid else "",
                "folder": directory if directory and os.path.isdir(directory) else "",
                "file": exe_path if exe_path and os.path.isfile(exe_path) else "",
                "missing": files_gone(exe_path),
                "size": _dir_size_fast(directory) if directory and os.path.isdir(directory) else 0,
                "playtime": pt_mins,
                "last": last_ms,
                "hue": deterministic_hue(name),
                "genre": f"Lutris ({service or runner or 'Game'})",
                "year": str(d.get("year") or ""),
                "description": str(d.get("description") or "").strip()[:280],
                "cover": cover,
                "fav": False,
            })
    return detected, found, not unread


def _heroic_read_json(path: Path):
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8", errors="ignore"))
    except Exception:
        return None


def _heroic_cover_file(url: str, key: str) -> Path:
    return COVER_CACHE / ("heroic_" + hashlib.sha1(f"heroic:{key}:{url}".encode()).hexdigest()[:16] + ".jpg")


def _heroic_cache_cover(url: str, key: str) -> tuple[str, str]:
    """The cover if it is here already, and else where to get it and keep it."""
    if not url or os.path.isfile(url):
        return url, ""
    dest = _heroic_cover_file(url, key)
    if _good(dest):
        return str(dest), ""
    return "", url if url.startswith("http") else ""


def discover_heroic_games() -> tuple[bool, list[dict]]:
    xdg_cfg = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
    roots = [
        xdg_cfg / "heroic",
        Path.home() / ".var" / "app" / "com.heroicgameslauncher.hgl" / "config" / "heroic",
    ]
    found: list[dict] = []
    detected = bool(shutil.which("heroic"))
    seen_roots: set[str] = set()

    for hroot in roots:
        if not hroot.is_dir():
            continue
        rp = str(hroot.resolve())
        if rp in seen_roots:
            continue
        seen_roots.add(rp)
        detected = True

        timestamps = _heroic_read_json(hroot / "store" / "timestamp.json") or {}

        # Load library metadata caches for rich info (art, developer, genre, description)
        meta_by_app: dict[str, dict] = {}
        for cache_file, list_key in (
            (hroot / "store_cache" / "legendary_library.json", "library"),
            (hroot / "store_cache" / "gog_library.json", "games"),
            (hroot / "store_cache" / "nile_library.json", "library"),
        ):
            raw = _heroic_read_json(cache_file)
            items = []
            if isinstance(raw, dict):
                items = raw.get(list_key) or raw.get("games") or raw.get("library") or []
            elif isinstance(raw, list):
                items = raw
            for it in items:
                if not isinstance(it, dict):
                    continue
                aid = str(it.get("app_name") or it.get("id") or "")
                if aid:
                    meta_by_app[aid] = it

        def _ts_info(app_name: str) -> tuple[int, int]:
            ts = timestamps.get(app_name) if isinstance(timestamps, dict) else None
            if not isinstance(ts, dict):
                return 0, 0
            pt = int(ts.get("totalPlayed") or 0)
            lp = _parse_iso_or_epoch_ms(ts.get("lastPlayed") or ts.get("firstPlayed"))
            return pt, lp

        def _add_heroic_entry(store: str, app_name: str, title: str, folder: str, exe: str, size: int, plat: str, meta_extra: dict | None = None):
            m = meta_extra or meta_by_app.get(app_name) or {}
            title = title or str(m.get("title") or app_name)
            if not title:
                return
            pt, lp = _ts_info(app_name)
            store_label = {"legendary": "Epic", "gog": "GOG", "nile": "Amazon", "sideload": "Sideload"}.get(store, store.title())
            art = str(m.get("art_cover") or m.get("art_square") or m.get("art_box") or "")
            cover, cover_url = _heroic_cache_cover(art, app_name)
            dev = str(m.get("developer") or "")
            desc = str((m.get("extra") or {}).get("about", {}).get("shortDescription") or m.get("description") or "").strip()[:280]
            genres = (m.get("extra") or {}).get("genres") or m.get("genres") or []
            genre = ", ".join(str(g) for g in genres[:2]) if isinstance(genres, list) and genres else f"Heroic ({store_label})"
            found.append({
                "id": f"heroic:{store}:{app_name}",
                "heroicAppName": app_name,
                "heroicStore": store,
                "title": title,
                "source": "heroic",
                "platform": plat or "PC",
                "runner": f"Heroic · {store_label}",
                "launch": f"heroic://launch/{store}/{app_name}",
                "folder": folder if folder and os.path.isdir(folder) else "",
                "file": exe if exe and os.path.isfile(exe) else "",
                "size": int(size or 0),
                "playtime": pt,
                "last": lp,
                "hue": deterministic_hue(title),
                "genre": genre,
                "developer": dev,
                "description": desc,
                "cover": cover,
                "coverUrl": cover_url,
                "coverKey": app_name,
                "missing": files_gone(folder),
                "fav": False,
            })

        # 1. Legendary (Epic Games)
        leg_inst = _heroic_read_json(hroot / "legendaryConfig" / "legendary" / "installed.json")
        if isinstance(leg_inst, dict):
            for app_name, info in leg_inst.items():
                if not isinstance(info, dict) or info.get("is_dlc"):
                    continue
                folder = str(info.get("install_path") or "")
                exe_rel = str(info.get("executable") or "")
                exe = os.path.join(folder, exe_rel) if (folder and exe_rel and not os.path.isabs(exe_rel)) else exe_rel
                _add_heroic_entry(
                    "legendary", str(app_name), str(info.get("title") or ""),
                    folder, exe, int(info.get("install_size") or 0), str(info.get("platform") or "Windows"),
                )

        # 2. GOG
        gog_inst = _heroic_read_json(hroot / "gog_store" / "installed.json")
        gog_list = gog_inst.get("installed", []) if isinstance(gog_inst, dict) else (gog_inst if isinstance(gog_inst, list) else [])
        for info in gog_list:
            if not isinstance(info, dict):
                continue
            app_name = str(info.get("appName") or info.get("app_name") or "")
            if not app_name:
                continue
            folder = str(info.get("install_path") or "")
            _add_heroic_entry(
                "gog", app_name, str(info.get("title") or ""),
                folder, "", int(info.get("install_size") or 0), str(info.get("platform") or "PC"),
            )

        # 3. Nile (Amazon Games)
        nile_inst = _heroic_read_json(hroot / "nile_config" / "nile" / "installed.json")
        if isinstance(nile_inst, list):
            for info in nile_inst:
                if not isinstance(info, dict):
                    continue
                app_name = str(info.get("id") or info.get("app_name") or "")
                if not app_name:
                    continue
                folder = str(info.get("path") or "")
                _add_heroic_entry(
                    "nile", app_name, str(info.get("title") or ""),
                    folder, "", int(info.get("size") or 0), "Windows",
                )

        # 4. Sideloaded apps
        side = _heroic_read_json(hroot / "sideload_apps" / "library.json")
        side_list = side.get("games", []) if isinstance(side, dict) else (side if isinstance(side, list) else [])
        for info in side_list:
            if not isinstance(info, dict):
                continue
            app_name = str(info.get("app_name") or "")
            if not app_name:
                continue
            inst = info.get("install") or {}
            exe = str(inst.get("executable") or "")
            folder = str(info.get("folder_name") or (os.path.dirname(exe) if exe else ""))
            _add_heroic_entry(
                "sideload", app_name, str(info.get("title") or ""),
                folder, exe, 0, str(inst.get("platform") or "PC"), meta_extra=info,
            )

    return detected, found


def discover_omikuji_games() -> tuple[bool, list[dict]]:
    data_dirs = [
        Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share")) / "omikuji",
        Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "omikuji",
    ]
    omi_bin = shutil.which("omikuji")
    detected = bool(omi_bin) or any(d.is_dir() for d in data_dirs)
    found: list[dict] = []
    seen_ids: set[str] = set()

    # 1. Inspect SQLite databases in ~/.local/share/omikuji/ (if present)
    for d in data_dirs:
        if not d.is_dir():
            continue
        for db_path in sorted(d.glob("*.db")) + sorted(d.glob("*.sqlite*")):
            try:
                conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=2.0)
                conn.row_factory = sqlite3.Row
                tables = [r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()]
                if "games" not in tables:
                    conn.close()
                    continue
                rows = conn.execute("SELECT * FROM games").fetchall()
                conn.close()
            except Exception:
                continue
            for row in rows:
                rd = dict(row)
                title = str(rd.get("title") or rd.get("name") or "").strip()
                if not title:
                    continue
                oid = str(rd.get("slug") or rd.get("id") or title)
                if oid in seen_ids:
                    continue
                seen_ids.add(oid)
                folder = str(rd.get("install_path") or rd.get("directory") or rd.get("path") or "")
                exe = str(rd.get("executable") or rd.get("exe") or "")
                store = str(rd.get("source") or rd.get("store") or rd.get("runner") or "Library")
                pt_sec = float(rd.get("playtime_seconds") or rd.get("playtime") or 0)
                pt_mins = int(pt_sec // 60) if pt_sec > 3600 else int(pt_sec)
                cover = str(rd.get("cover_path") or rd.get("cover") or "")
                if cover and not os.path.isfile(cover):
                    cover = ""
                found.append({
                    "id": f"omikuji:{oid}",
                    "omikujiId": oid,
                    "appid": str(rd.get("steam_app_id") or rd.get("appid") or ""),
                    "title": title,
                    "source": "omikuji",
                    "platform": str(rd.get("platform") or "PC"),
                    "runner": f"Omikuji · {store}",
                    "launch": f"omikuji run {oid}",
                    "folder": folder if folder and os.path.isdir(folder) else "",
                    "file": exe if exe and os.path.isfile(exe) else "",
                    "size": int(rd.get("size") or 0),
                    "playtime": pt_mins,
                    "last": _parse_iso_or_epoch_ms(rd.get("last_played") or rd.get("lastplayed")),
                    "hue": deterministic_hue(title),
                    "genre": str(rd.get("genre") or f"Omikuji ({store})"),
                    "description": str(rd.get("description") or "").strip()[:280],
                    "cover": cover,
                    "fav": False,
                })

        # 2. Inspect JSON library files in ~/.local/share/omikuji/
        for jf in (d / "library.json", d / "games.json"):
            raw = _heroic_read_json(jf)
            items = raw.get("games", []) if isinstance(raw, dict) else (raw if isinstance(raw, list) else [])
            for it in items:
                if not isinstance(it, dict):
                    continue
                title = str(it.get("title") or it.get("name") or "").strip()
                if not title:
                    continue
                oid = str(it.get("slug") or it.get("id") or title)
                if oid in seen_ids:
                    continue
                seen_ids.add(oid)
                folder = str(it.get("install_path") or it.get("directory") or "")
                exe = str(it.get("executable") or it.get("exe") or "")
                store = str(it.get("source") or it.get("store") or "Library")
                found.append({
                    "id": f"omikuji:{oid}",
                    "omikujiId": oid,
                    "appid": str(it.get("steam_app_id") or it.get("appid") or ""),
                    "title": title,
                    "source": "omikuji",
                    "platform": str(it.get("platform") or "PC"),
                    "runner": f"Omikuji · {store}",
                    "launch": f"omikuji run {oid}",
                    "folder": folder if folder and os.path.isdir(folder) else "",
                    "file": exe if exe and os.path.isfile(exe) else "",
                    "size": int(it.get("size") or 0),
                    "playtime": int(it.get("playtime") or 0),
                    "last": _parse_iso_or_epoch_ms(it.get("last_played") or it.get("lastplayed")),
                    "hue": deterministic_hue(title),
                    "genre": str(it.get("genre") or f"Omikuji ({store})"),
                    "description": str(it.get("description") or "").strip()[:280],
                    "cover": str(it.get("cover") or "") if os.path.isfile(str(it.get("cover") or "")) else "",
                    "fav": False,
                })

    # 3. Fallback: `omikuji list` CLI output if binary exists and DB/JSON yielded nothing
    if omi_bin and not found:
        try:
            r = subprocess.run([omi_bin, "list"], capture_output=True, text=True, timeout=4)
            if r.returncode == 0 and r.stdout.strip():
                for line in r.stdout.splitlines():
                    line = line.strip()
                    if not line or line.startswith(("-", "=", "ID", "Name", "Title")):
                        continue
                    parts = re.split(r"\s{2,}|\t|\|", line)
                    parts = [p.strip() for p in parts if p.strip()]
                    if len(parts) >= 2:
                        oid, title = parts[0], parts[1]
                        if oid in seen_ids:
                            continue
                        seen_ids.add(oid)
                        found.append({
                            "id": f"omikuji:{oid}",
                            "omikujiId": oid,
                            "title": title,
                            "source": "omikuji",
                            "platform": "PC",
                            "runner": "Omikuji",
                            "launch": f"omikuji run {oid}",
                            "folder": "",
                            "file": "",
                            "size": 0,
                            "playtime": 0,
                            "last": 0,
                            "hue": deterministic_hue(title),
                            "genre": "Omikuji",
                            "cover": "",
                            "fav": False,
                        })
        except Exception:
            pass

    return detected, found


def deduplicate_and_merge_games(games: list[dict]) -> list[dict]:
    """One entry for a game that several launchers have, with the details of all. The first one runs it.

    Names only tell launchers' games: two ROMs of the same one, or a ROM and its PC version, are
    different files that somebody wants to choose between.
    """
    merged: list[dict] = []
    by: dict[tuple, dict] = {}
    for g in games:
        appid = str(g.get("appid") or "").strip()
        name = _norm_title(str(g.get("title") or "")) if g.get("source") != "emu" else ""
        path = str(g.get("file") or g.get("folder") or "")
        keys = [k for k in (("app", appid), ("path", os.path.realpath(path) if path else ""), ("name", name)) if k[1]]
        g.setdefault("missing", False)
        g.setdefault("alsoIn", [])
        g.setdefault("aka", [])
        first = next((by[k] for k in keys if k in by), None)
        if first is None:
            merged.append(g)
            first = g
        else:
            first["aka"].append(g["id"])
            label = str(g.get("source") or "").title()
            if label and g.get("source") != first.get("source") and label not in first["alsoIn"]:
                first["alsoIn"].append(label)
            for field in ("cover", "coverUrl", "coverKey", "description", "developer", "year", "folder", "file"):
                if not first.get(field) and g.get(field):
                    first[field] = g[field]
            for field in ("size", "playtime", "last"):
                first[field] = max(int(first.get(field) or 0), int(g.get(field) or 0))
        for k in keys:
            by.setdefault(k, first)
    return merged


def without_uninstalled(games: list[dict], steam_ids: set[str], reach: dict) -> list[dict]:
    """Lutris goes on calling a Steam game installed long after Steam removed it."""
    if not reach["complete"]:
        return games
    known = steam_ids | set(reach["elsewhere"])
    return [g for g in games if not (g["source"] == "lutris" and "steam" in str(g.get("runner", "")).lower() and g.get("appid") and g["appid"] not in known)]


def _resolve_steam_cmd(appid: str) -> list[str]:
    uri = f"steam://rungameid/{appid}"
    for cand in ("steam", "steam-runtime", "steam-native"):
        bin_path = shutil.which(cand)
        if bin_path:
            return [bin_path, uri]
    if shutil.which("flatpak") and (Path.home() / ".var" / "app" / "com.valvesoftware.Steam").is_dir():
        return ["flatpak", "run", "com.valvesoftware.Steam", uri]
    xdg = shutil.which("xdg-open")
    if xdg:
        return [xdg, uri]
    return []


# What the shell sets for itself. A game or an emulator with its own Qt breaks or looks wrong with it.
SHELL_ENV = re.compile(r"^(QML\w*|QML2\w*|QSG_\w+|QT_QUICK_\w+|QS_\w+|II_\w+|MALLOC_CONF|QT_QPA_PLATFORMTHEME)$")


def game_env() -> dict[str, str]:
    env = {k: v for k, v in os.environ.items() if not SHELL_ENV.match(k)}
    if "jemalloc" in env.get("LD_PRELOAD", "") or "quickshell" in env.get("LD_PRELOAD", ""):
        del env["LD_PRELOAD"]
    return env


def with_options(cmd: list[str], options: str, env: dict[str, str]) -> list[str]:
    """As Steam reads them: "VAR=1 wrapper %command% -arg", or only arguments."""
    try:
        words = shlex.split(options)
    except ValueError:
        words = options.split()
    while words and re.match(r"^[A-Za-z_]\w*=", words[0]):
        key, value = words.pop(0).split("=", 1)
        env[key] = value
    if "%command%" not in words:
        return cmd + words
    at = words.index("%command%")
    return [os.path.expanduser(w) for w in words[:at]] + cmd + words[at + 1:]


def local_path(text: str) -> str:
    text = text.strip().strip("'\"")
    return os.path.expanduser(urllib.parse.unquote(text[7:]) if text.startswith("file://") else text)


def command_for(game: dict, env: dict[str, str]) -> tuple[list[str], str, str]:
    """The command, the folder it runs in and, when there is none, why."""
    src = str(game.get("source", ""))
    fpath = local_path(str(game.get("file") or ""))
    options = str(game.get("launch") or "")
    if game.get("missing"):
        return [], "", f"The files of {game.get('title') or 'this game'} are not there any more"
    if src == "steam":
        gameid = str(game.get("gameid") or game.get("appid") or str(game.get("id", "")).partition(":")[2])
        cmd = _resolve_steam_cmd(gameid) if gameid.isdigit() else []
        return cmd, "", "" if cmd else "Steam not found on PATH or Flatpak"
    if src == "lutris" and game.get("lutrisId"):
        uri = f"lutris:rungameid/{game['lutrisId']}"
        if shutil.which("lutris"):
            return [shutil.which("lutris"), uri], "", ""
        if shutil.which("flatpak"):
            return ["flatpak", "run", "net.lutris.Lutris", uri], "", ""
        return [], "", "Lutris not found on PATH"
    if src == "heroic" and game.get("heroicAppName"):
        if not shutil.which("xdg-open"):
            return [], "", "xdg-open not found"
        return ["xdg-open", f"heroic://launch/{game.get('heroicStore') or 'legendary'}/{game['heroicAppName']}"], "", ""
    if src == "omikuji" and game.get("omikujiId"):
        omi = shutil.which("omikuji")
        return ([omi, "run", str(game["omikujiId"])], "", "") if omi else ([], "", "Omikuji not found on PATH")
    if not fpath:
        return [], "", "No executable or launcher target configured"
    if not os.path.isfile(fpath):
        return [], "", f"{os.path.basename(fpath)} is not there: it was moved, or its drive is not connected"
    folder = os.path.dirname(fpath)
    wrap = [shutil.which("gamemoderun")] if shutil.which("gamemoderun") and "gamemoderun" not in options else []
    if src == "emu":
        platform = str(game.get("platform") or "")
        name, argv = emulator_for(platform, str(game.get("runner") or ""))
        if not argv:
            return [], "", f"No emulator for {platform or 'this game'} was found"
        at = argv.index("%f")
        return wrap + with_options(argv[:at], options, env) + [fpath] + argv[at + 1:], folder, ""
    ext = fpath.rsplit(".", 1)[-1].lower()
    if ext in ("exe", "bat", "msi"):
        wine = shutil.which("wine") or shutil.which("umu-run")
        if not wine:
            return [], "", "Wine not found: it is needed for Windows games"
        cmd = [wine, fpath]
    elif ext == "desktop":
        return ["gio", "launch", fpath], folder, ""
    elif os.access(fpath, os.X_OK):
        cmd = [fpath]
    elif ext == "sh":
        cmd = ["bash", fpath]
    else:
        return [], "", f"{os.path.basename(fpath)} is not an executable file"
    return wrap + with_options(cmd, options, env), folder, ""


def launch_game(game: dict) -> dict:
    env = game_env()
    cmd, folder, why = command_for(game, env)
    if not cmd:
        return {"ok": False, "error": why}
    log = COVER_CACHE.parent / "last-game.log"
    try:
        log.parent.mkdir(parents=True, exist_ok=True)
        with open(log, "wb") as out:
            proc = subprocess.Popen(cmd, cwd=folder or str(Path.home()), env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
    except OSError as exc:
        return {"ok": False, "error": str(exc)}
    try:  # one that cannot start says so right away
        code = proc.wait(timeout=1.5)
    except subprocess.TimeoutExpired:
        code = 0
    if code != 0:
        said = [line.strip() for line in log.read_text(errors="replace").splitlines() if line.strip()]
        return {"ok": False, "error": said[-1][:160] if said else f"It closed at once (code {code})", "cmd": cmd}
    return {"ok": True, "pid": proc.pid, "cmd": cmd}


def _clean_game_title(raw: str) -> str:
    s = re.sub(r"\[[^\]]*\]|\([^)]*\)", " ", raw.replace("_", " "))
    s = re.sub(r"\b(pt[\s\-]*br|ptbr|eng|usa|eur|jpn|v?\d+\.\d+(?:\.\d+)*|update|patch|dlc|60\s*fps|nsp|xci|rom)\b", " ", s, flags=re.I)
    s = re.sub(r"\s+", " ", s).strip(" -+.")
    return s or raw.strip()


# ── Covers ──────────────────────────────────────────────────────────────────

MAX_COVER = 8 * 1024 * 1024


class Unreachable(Exception):
    """The site did not answer: no cover was found, which is not the same as there being none."""


def _good(path: Path) -> bool:
    return path.is_file() and path.stat().st_size > 1024


def _get(url: str, timeout: float = 5.0) -> tuple[bytes, str]:
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=timeout) as resp:
            return resp.read(MAX_COVER + 1), (resp.headers.get("Content-Type") or "").lower()
    except urllib.error.HTTPError as exc:
        if exc.code in (400, 403, 404, 410):
            return b"", ""
        raise Unreachable from exc
    except (OSError, ValueError) as exc:
        raise Unreachable from exc


def _get_json(url: str) -> dict:
    try:
        data = json.loads(_get(url)[0] or b"{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def _download_file(url: str, dest: Path) -> bool:
    data, _kind = _get(url)
    # Cut short, it would be half a picture for good.
    if not 2048 <= len(data) <= MAX_COVER or not data.startswith((b"\xff\xd8", b"\x89PNG", b"RIFF")):
        return False
    COVER_CACHE.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_bytes(data)
    os.replace(tmp, dest)
    return True


def _local_steam_cover(appid: str, sroot: Path | None) -> str:
    """What Steam itself shows: the picture somebody chose, or the one it downloaded."""
    if not appid or not sroot:
        return ""
    for ext in ("png", "jpg", "jpeg", "webp"):
        for chosen in sroot.glob(f"userdata/*/config/grid/{appid}p.{ext}"):
            if _good(chosen):
                return str(chosen)
    lc = sroot / "appcache" / "librarycache"
    spots = [lc / appid / "library_600x900.jpg", lc / appid / "library_capsule.jpg", lc / f"{appid}_library_600x900.jpg"]
    spots += sorted((lc / appid).rglob("library_600x900*.jpg")) + sorted((lc / appid).rglob("library_capsule*.jpg"))
    return next((str(c) for c in spots if _good(c)), "")


def _steam_cover(appid: str, sroot: Path | None) -> str:
    local = _local_steam_cover(appid, sroot)
    cached = COVER_CACHE / f"steam_{appid}.jpg"
    if local or _good(cached):
        return local or str(cached)
    for base in ("https://shared.fastly.steamstatic.com/store_item_assets/steam/apps", "https://cdn.akamai.steamstatic.com/steam/apps"):
        for name in ("library_600x900.jpg", "header.jpg"):
            if _download_file(f"{base}/{appid}/{name}", cached):
                return str(cached)
    header = sroot / "appcache" / "librarycache" / appid / "header.jpg" if sroot else None
    return str(header) if header and _good(header) else ""


def _words(text: str) -> list[str]:
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    return [w for w in re.findall(r"[a-z0-9]+", text) if w not in ("the", "of", "a", "an", "and", "edition", "version", "video", "game")]


def same_game(wanted: str, found: str) -> bool:
    """Every word of the name has to be there, and not many others: a search always finds something."""
    want, have = _words(wanted), _words(found)
    if not want or any(w not in have for w in want):
        return False
    return len(have) <= len(want) * 2 + 1 if len(want) > 1 else have == want


def _from_libretro(game: dict, dest: Path) -> bool:
    """Box art by the exact name of a ROM set's file, "Name (USA) (En,Fr)"."""
    folder = LIBRETRO_SETS.get(str(game.get("platform")))
    stem = re.sub(r"\.[^.]+$", "", os.path.basename(str(game.get("file") or "")))
    if not folder or "(" not in stem:
        return False
    for name in dict.fromkeys((stem, re.sub(r"\s*\((Rev|v)[^)]*\)", "", stem))):
        name = re.sub(r'[&*/:`<>?\\|"]', "_", name)
        if _download_file(f"https://thumbnails.libretro.com/{urllib.parse.quote(folder)}/Named_Boxarts/{urllib.parse.quote(name)}.png", dest):
            return True
    return False


def _from_steam_store(title: str, dest: Path) -> bool:
    data = _get_json(f"https://store.steampowered.com/api/storesearch/?term={urllib.parse.quote(title)}&l=english&cc=US")
    for item in data.get("items") or []:
        if item.get("id") and same_game(title, str(item.get("name") or "")):
            base = f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{item['id']}"
            return any(_download_file(f"{base}/{name}", dest) for name in ("library_600x900.jpg", "header.jpg"))
    return False


def _from_wikipedia(title: str, dest: Path) -> bool:
    query = urllib.parse.quote(f"{title} video game")
    data = _get_json("https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrlimit=5&prop=pageimages%7Cdescription"
                     f"&piprop=thumbnail&pithumbsize=600&pilicense=any&format=json&gsrsearch={query}")
    pages = sorted((data.get("query") or {}).get("pages", {}).values(), key=lambda p: p.get("index", 99))
    for page in pages:
        name = re.sub(r"\s*\([^)]*\)$", "", str(page.get("title") or ""))
        thumb = (page.get("thumbnail") or {}).get("source", "")
        # "2019 video game": the page of an actor or a film has a picture too.
        if thumb and re.search(r"\bgames?\b", str(page.get("description") or ""), re.I) and same_game(title, name):
            return _download_file(thumb, dest)
    return False


def _web_cover(game: dict) -> str:
    title = _clean_game_title(str(game.get("title") or ""))
    key = hashlib.sha1(f"{game.get('platform') if game.get('source') == 'emu' else 'pc'}:{title.lower()}".encode()).hexdigest()[:16]
    cached = COVER_CACHE / f"cover_{key}.jpg"
    nothing = COVER_CACHE / f"cover_{key}.none"
    if _good(cached):
        return str(cached)
    if nothing.is_file() and time.time() - nothing.stat().st_mtime < 14 * 86400:
        return ""
    if game.get("source") == "emu":
        found = _from_libretro(game, cached) or _from_wikipedia(title, cached)
    else:
        found = _from_steam_store(title, cached) or _from_wikipedia(title, cached)
    if found:
        return str(cached)
    COVER_CACHE.mkdir(parents=True, exist_ok=True)
    nothing.touch()
    return ""


def resolve_cover(game: dict, sroot: Path | None) -> str | None:
    """A path, "" when the game has no cover anywhere, None when that could not be found out."""
    try:
        if game.get("coverUrl"):
            dest = _heroic_cover_file(game["coverUrl"], str(game.get("coverKey")))
            if _download_file(game["coverUrl"], dest):
                return str(dest)
        if str(game.get("appid") or "").isdigit():
            return _steam_cover(str(game["appid"]), sroot) or _web_cover(game)
        return _web_cover(game)
    except (Unreachable, OSError):
        return None


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "discover"
    if cmd == "discover":
        persona, steam_games, steam_reach = discover_steam_games()
        has_heroic, heroic_games = discover_heroic_games()
        has_lutris, lutris_games, lutris_read = discover_lutris_games()
        has_omikuji, omikuji_games = discover_omikuji_games()
        roms, rom_reach = discover_roms()
        lutris_games = without_uninstalled(lutris_games, {g["appid"] for g in steam_games if g.get("appid")}, steam_reach)
        games = deduplicate_and_merge_games(steam_games + heroic_games + lutris_games + omikuji_games + roms)
        tools = {
            "steam": bool(
                shutil.which("steam")
                or shutil.which("steam-runtime")
                or shutil.which("steam-native")
                or (Path.home() / ".var" / "app" / "com.valvesoftware.Steam").is_dir()
            ),
            "heroic": has_heroic,
            "lutris": has_lutris,
            "omikuji": has_omikuji,
            "gamemode": bool(shutil.which("gamemoderun")),
            "mangohud": bool(shutil.which("mangohud")),
        }
        print(json.dumps({
            "ok": True,
            "steamUser": persona,
            "tools": tools,
            "games": games,
            # What was read in full: a game that is not in it any more is gone. One on a drive that is not
            # connected, or of a launcher that could not be read, is not.
            "reach": {"steam": steam_reach, "lutris": lutris_read, "emu": rom_reach},
        }), flush=True)
        wanting = [g for g in games if not g.get("cover")]
        sroot = steam_root()
        with ThreadPoolExecutor(max_workers=6) as pool:
            covers = dict(zip((g["id"] for g in wanting), pool.map(lambda g: resolve_cover(g, sroot), wanting)))
        print(json.dumps({"ok": True, "covers": {k: v for k, v in covers.items() if v is not None}}), flush=True)
        return 0

    if cmd == "launch":
        raw_payload = sys.argv[2] if len(sys.argv) > 2 else (sys.stdin.read() or "{}")
        try:
            payload = json.loads(raw_payload)
        except Exception as exc:
            print(json.dumps({"ok": False, "error": f"Invalid launch payload: {exc}"}))
            return 1
        result = launch_game(payload)
        print(json.dumps(result))
        return 0 if result.get("ok") else 1

    print(json.dumps({"ok": False, "error": "Unknown command"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
