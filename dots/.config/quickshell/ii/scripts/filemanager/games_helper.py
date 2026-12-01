#!/usr/bin/env python3
"""
Real Linux Games Hub backend for Expressive File Manager (Phase 13F).
Discovers real installed Steam games (libraryfolders.vdf + appmanifest_*.acf +
loginusers.vdf), real local ROM files, and installed emulators/tools on $PATH.
Zero mock data.
"""

from concurrent.futures import ThreadPoolExecutor
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

COVER_CACHE = Path.home() / ".cache" / "ii-filemanager" / "game-covers"
UA = "ExpressiveFileManager/1.0 (Linux; Quickshell)"

HUES = ["rose", "tertiary", "violet", "amber", "blue", "primary", "secondary"]
SKIP_STEAM_RE = re.compile(r"^(Proton |Steam Linux Runtime|Steamworks Common)", re.I)

ROM_PLATFORMS = {
    "nsp": ("Switch", ["citron", "eden", "ryujinx", "yuzu"]),
    "xci": ("Switch", ["citron", "eden", "ryujinx", "yuzu"]),
    "rvz": ("GameCube", ["dolphin-emu", "dolphin-emu-nogui"]),
    "gcm": ("GameCube", ["dolphin-emu"]),
    "chd": ("PS2", ["pcsx2-qt", "pcsx2", "retroarch"]),
    "cso": ("PSP", ["PPSSPPSDL", "ppsspp", "retroarch"]),
    "gba": ("GBA", ["mgba-qt", "mgba", "retroarch"]),
    "gb": ("Game Boy", ["mgba-qt", "retroarch"]),
    "gbc": ("Game Boy", ["mgba-qt", "retroarch"]),
    "sfc": ("SNES", ["bsnes", "snes9x-gtk", "retroarch"]),
    "smc": ("SNES", ["bsnes", "snes9x-gtk", "retroarch"]),
    "z64": ("N64", ["mupen64plus", "retroarch"]),
    "nds": ("DS", ["melonDS", "retroarch"]),
}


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


def discover_steam_games() -> tuple[str, list[dict]]:
    sroot = steam_root()
    if not sroot:
        return "", []
    persona = read_steam_persona(sroot)
    playtime_map = read_steam_playtime(sroot)
    lib_dirs: list[Path] = [sroot]
    vdf = sroot / "steamapps" / "libraryfolders.vdf"
    if vdf.is_file():
        try:
            txt = vdf.read_text(encoding="utf-8", errors="ignore")
            for m in re.finditer(r'"path"\s+"([^"]+)"', txt):
                p = Path(m.group(1).replace("\\\\", "/"))
                if (p / "steamapps").is_dir() and p not in lib_dirs:
                    lib_dirs.append(p)
        except Exception:
            pass
    # Also detect mounted external SteamLibrary folders
    for extra in glob.glob("/mnt/*/SteamLibrary"):
        p = Path(extra)
        if (p / "steamapps").is_dir() and p not in lib_dirs:
            lib_dirs.append(p)

    now = time.time()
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
                "last": int(last_played * 1000) if last_played > 0 else int(acf.stat().st_mtime * 1000),
                "hue": deterministic_hue(name),
                "genre": "Steam",
                "fav": False,
            })
    games.sort(key=lambda g: g["last"], reverse=True)
    return persona, games


def discover_roms() -> list[dict]:
    candidates = [
        Path.home() / "ROMs",
        Path.home() / "Roms",
        Path.home() / "Games",
    ]
    for extra in glob.glob("/mnt/*/ROMS") + glob.glob("/mnt/*/ROMs"):
        candidates.append(Path(extra))

    found: list[dict] = []
    seen: set[str] = set()
    for base in candidates:
        if not base.is_dir():
            continue
        for root, dirnames, filenames in os.walk(base, followlinks=False):
            depth = str(Path(root)).count(os.sep) - str(base).count(os.sep)
            if depth >= 3:
                dirnames[:] = []
            for fn in filenames:
                if "." not in fn:
                    continue
                ext = fn.rsplit(".", 1)[-1].lower()
                if ext not in ROM_PLATFORMS:
                    continue
                full = os.path.join(root, fn)
                if full in seen:
                    continue
                seen.add(full)
                plat, emus = ROM_PLATFORMS[ext]
                runner = next((e for e in emus if shutil.which(e)), emus[0])
                try:
                    st = os.stat(full)
                except OSError:
                    continue
                title = re.sub(r"\.[^.]+$", "", fn).replace("_", " ").strip()
                found.append({
                    "id": f"emu:{full}",
                    "title": title,
                    "source": "emu",
                    "platform": plat,
                    "runner": runner,
                    "file": full,
                    "folder": root,
                    "size": int(st.st_size),
                    "playtime": 0,
                    "last": int(st.st_mtime * 1000),
                    "hue": deterministic_hue(title),
                    "genre": f"{plat} ROM",
                    "fav": False,
                })
                if len(found) >= 40:
                    return found
    return found


def launch_game(game: dict) -> dict:
    src = str(game.get("source", ""))
    appid = str(game.get("appid", ""))
    fpath = str(game.get("file", ""))
    runner = str(game.get("runner", ""))

    cmd: list[str] = []
    if src == "steam" and appid:
        cmd = ["steam", f"steam://rungameid/{appid}"]
    elif src == "emu" and fpath and os.path.isfile(fpath):
        emu_bin = shutil.which(runner)
        if not emu_bin:
            return {"ok": False, "error": f"Emulator '{runner}' not found on PATH"}
        cmd = [emu_bin, fpath]
    elif fpath and os.path.isfile(fpath):
        if fpath.lower().endswith(".exe") and shutil.which("wine"):
            cmd = ["wine", fpath]
        else:
            cmd = [fpath]
    else:
        return {"ok": False, "error": "No executable or Steam appid configured"}

    if shutil.which("gamemoderun") and src != "steam":
        cmd = ["gamemoderun"] + cmd

    try:
        proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return {"ok": True, "pid": proc.pid, "cmd": cmd}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _clean_game_title(raw: str) -> str:
    s = re.sub(r"\[[^\]]*\]|\([^)]*\)", " ", raw)
    s = re.sub(r"\b(pt[\s\-]*br|ptbr|eng|usa|eur|jpn|v?\d+\.\d+(?:\.\d+)?|update|patch|dlc|60\s*fps|nsp|xci|rom)\b", " ", s, flags=re.I)
    s = re.sub(r"[+_]+", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s or raw.strip()


def _download_file(url: str, dest: Path, timeout: float = 4.0) -> bool:
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            ctype = (resp.headers.get("Content-Type") or "").lower()
            data = resp.read(2 * 1024 * 1024)
            if len(data) < 2048 or ("image" not in ctype and not data[:4].startswith((b"\xff\xd8", b"\x89PNG", b"RIFF"))):
                return False
            COVER_CACHE.mkdir(parents=True, exist_ok=True)
            tmp = dest.with_suffix(".tmp")
            tmp.write_bytes(data)
            os.replace(tmp, dest)
            return True
    except Exception:
        return False


def _resolve_steam_cover(appid: str, sroot: Path | None) -> str:
    if not appid:
        return ""
    if sroot:
        lc = sroot / "appcache" / "librarycache"
        for cand in (
            lc / appid / "library_600x900.jpg",
            lc / appid / "library_capsule.jpg",
            lc / f"{appid}_library_600x900.jpg",
            lc / appid / "header.jpg",
            lc / f"{appid}_header.jpg",
        ):
            if cand.is_file() and cand.stat().st_size > 1024:
                return str(cand)
        # Check hashed subdirectory assets in newer Steam librarycache
        app_dir = lc / appid
        if app_dir.is_dir():
            for p in app_dir.rglob("library_600x900*.jpg"):
                if p.stat().st_size > 1024:
                    return str(p)
            for p in app_dir.rglob("library_capsule*.jpg"):
                if p.stat().st_size > 1024:
                    return str(p)

    cached = COVER_CACHE / f"steam_{appid}.jpg"
    if cached.is_file() and cached.stat().st_size > 1024:
        return str(cached)

    for url in (
        f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{appid}/library_600x900_2x.jpg",
        f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{appid}/library_600x900.jpg",
        f"https://cdn.akamai.steamstatic.com/steam/apps/{appid}/library_600x900.jpg",
        f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{appid}/header.jpg",
    ):
        if _download_file(url, cached):
            return str(cached)
    return ""


def _resolve_web_cover(title: str) -> str:
    clean = _clean_game_title(title)
    if not clean:
        return ""
    key = hashlib.sha1(clean.lower().encode("utf-8")).hexdigest()[:16]
    cached = COVER_CACHE / f"web_{key}.jpg"
    if cached.is_file() and cached.stat().st_size > 1024:
        return str(cached)

    # 1. Wikipedia video game cover lookup (fast, free, great for Nintendo/console/PC titles)
    try:
        q = urllib.parse.quote(f"{clean} video game")
        api = f"https://en.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch={q}&gsrlimit=3&prop=pageimages&piprop=thumbnail&pithumbsize=600&pilicense=any&format=json"
        req = urllib.request.Request(api, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=4.0) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
        pages = list((data.get("query") or {}).get("pages", {}).values())
        pages.sort(key=lambda p: p.get("index", 99))
        for page in pages:
            thumb = (page.get("thumbnail") or {}).get("source", "")
            if thumb and _download_file(thumb, cached):
                return str(cached)
    except Exception:
        pass

    # 2. Fallback: Steam Store search API
    try:
        q = urllib.parse.quote(clean)
        api = f"https://store.steampowered.com/api/storesearch/?term={q}&l=english&cc=US"
        req = urllib.request.Request(api, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=4.0) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="ignore"))
        items = data.get("items") or []
        if items and items[0].get("id"):
            aid = str(items[0]["id"])
            for url in (
                f"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/{aid}/library_600x900.jpg",
                items[0].get("tiny_image", ""),
            ):
                if url and _download_file(url, cached):
                    return str(cached)
    except Exception:
        pass

    return ""


def attach_covers(games: list[dict]) -> list[dict]:
    sroot = steam_root()

    def _one(g: dict) -> dict:
        if g.get("cover") and os.path.isfile(str(g["cover"])):
            return g
        if g.get("source") == "steam" and g.get("appid"):
            g["cover"] = _resolve_steam_cover(str(g["appid"]), sroot)
        else:
            g["cover"] = _resolve_web_cover(str(g.get("title", "")))
        return g

    with ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(_one, games))
    return games


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "discover"
    if cmd == "discover":
        persona, steam_games = discover_steam_games()
        roms = discover_roms()
        all_games = attach_covers(steam_games + roms)
        tools = {
            "steam": bool(shutil.which("steam")),
            "gamemode": bool(shutil.which("gamemoderun")),
            "mangohud": bool(shutil.which("mangohud")),
        }
        print(json.dumps({
            "ok": True,
            "steamUser": persona,
            "tools": tools,
            "games": all_games,
        }))
        return 0

    if cmd == "launch":
        payload = json.loads(sys.stdin.read() or "{}")
        print(json.dumps(launch_game(payload)))
        return 0

    print(json.dumps({"ok": False, "error": "Unknown command"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
