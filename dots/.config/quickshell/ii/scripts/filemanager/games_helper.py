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
import sqlite3
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from datetime import datetime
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


def discover_lutris_games() -> tuple[bool, list[dict]]:
    roots = [
        Path.home() / ".local" / "share" / "lutris",
        Path.home() / ".var" / "app" / "net.lutris.Lutris" / "data" / "lutris",
    ]
    found: list[dict] = []
    detected = bool(shutil.which("lutris"))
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
    return detected, found


def _heroic_read_json(path: Path):
    if not path.is_file():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8", errors="ignore"))
    except Exception:
        return None


def _heroic_cache_cover(url: str, key: str) -> str:
    if not url:
        return ""
    if os.path.isfile(url):
        return url
    if url.startswith("http"):
        h = hashlib.sha1(f"heroic:{key}:{url}".encode("utf-8")).hexdigest()[:16]
        dest = COVER_CACHE / f"heroic_{h}.jpg"
        if dest.is_file() and dest.stat().st_size > 1024:
            return str(dest)
        if _download_file(url, dest):
            return str(dest)
    return ""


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
            cover = _heroic_cache_cover(art, app_name)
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
                "fav": False,
            })

        # 1. Legendary (Epic Games)
        leg_inst = _heroic_read_json(hroot / "legendaryConfig" / "legendary" / "installed.json")
        if isinstance(leg_inst, dict):
            for app_name, info in leg_inst.items():
                if not isinstance(info, dict):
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
    """Deduplicate games across Steam, Heroic, Lutris, Omikuji, and ROMs while merging richer metadata."""
    merged: list[dict] = []
    by_appid: dict[str, dict] = {}
    by_norm: dict[str, dict] = {}
    by_path: dict[str, dict] = {}

    for g in games:
        appid = str(g.get("appid") or "").strip()
        nt = _norm_title(str(g.get("title") or ""))
        fpath = str(g.get("file") or g.get("folder") or "").strip()
        rpath = os.path.realpath(fpath) if fpath and os.path.exists(fpath) else ""

        existing = None
        if appid and appid in by_appid:
            existing = by_appid[appid]
        elif rpath and rpath in by_path:
            existing = by_path[rpath]
        elif nt and nt in by_norm:
            existing = by_norm[nt]

        if existing is not None:
            # Merge extra details from secondary launcher without duplicating the game
            also = existing.setdefault("alsoIn", [])
            src_label = str(g.get("source") or "").title()
            if src_label and src_label.lower() != str(existing.get("source") or "").lower() and src_label not in also:
                also.append(src_label)
            if not existing.get("cover") and g.get("cover"):
                existing["cover"] = g["cover"]
            if not existing.get("description") and g.get("description"):
                existing["description"] = g["description"]
            if not existing.get("developer") and g.get("developer"):
                existing["developer"] = g["developer"]
            if not existing.get("year") and g.get("year"):
                existing["year"] = g["year"]
            if not existing.get("folder") and g.get("folder"):
                existing["folder"] = g["folder"]
            if not existing.get("file") and g.get("file"):
                existing["file"] = g["file"]
            if int(g.get("size") or 0) > int(existing.get("size") or 0):
                existing["size"] = int(g["size"])
            if int(g.get("playtime") or 0) > int(existing.get("playtime") or 0):
                existing["playtime"] = int(g["playtime"])
            if int(g.get("last") or 0) > int(existing.get("last") or 0):
                existing["last"] = int(g["last"])
            continue

        merged.append(g)
        if appid:
            by_appid[appid] = g
        if nt:
            by_norm[nt] = g
        if rpath:
            by_path[rpath] = g

    merged.sort(key=lambda x: int(x.get("last") or 0), reverse=True)
    return merged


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


def launch_game(game: dict) -> dict:
    src = str(game.get("source", ""))
    appid = str(game.get("appid", "")).strip()
    if not appid and src == "steam":
        gid = str(game.get("id", ""))
        if gid.startswith("steam:"):
            appid = gid.split(":", 1)[1].strip()
    fpath = str(game.get("file", ""))
    runner = str(game.get("runner", ""))

    cmd: list[str] = []
    if src == "steam" and appid:
        cmd = _resolve_steam_cmd(appid)
        if not cmd:
            return {"ok": False, "error": "Steam not found on PATH or Flatpak"}
    elif src == "lutris" and game.get("lutrisId"):
        lutris_bin = shutil.which("lutris")
        if lutris_bin:
            cmd = [lutris_bin, f"lutris:rungameid/{game['lutrisId']}"]
        elif shutil.which("flatpak"):
            cmd = ["flatpak", "run", "net.lutris.Lutris", f"lutris:rungameid/{game['lutrisId']}"]
        else:
            return {"ok": False, "error": "Lutris not found on PATH"}
    elif src == "heroic" and game.get("heroicAppName"):
        store = str(game.get("heroicStore") or "legendary")
        app_name = str(game.get("heroicAppName"))
        cmd = ["xdg-open", f"heroic://launch/{store}/{app_name}"]
    elif src == "omikuji" and game.get("omikujiId"):
        omi_bin = shutil.which("omikuji")
        if not omi_bin:
            return {"ok": False, "error": "Omikuji not found on PATH"}
        cmd = [omi_bin, "run", str(game["omikujiId"])]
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
        return {"ok": False, "error": "No executable or launcher target configured"}

    if shutil.which("gamemoderun") and src not in ("steam", "lutris", "heroic", "omikuji"):
        cmd = ["gamemoderun"] + cmd

    try:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            close_fds=True,
            start_new_session=True,
        )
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
        has_heroic, heroic_games = discover_heroic_games()
        has_lutris, lutris_games = discover_lutris_games()
        has_omikuji, omikuji_games = discover_omikuji_games()
        roms = discover_roms()
        deduped = deduplicate_and_merge_games(steam_games + heroic_games + lutris_games + omikuji_games + roms)
        all_games = attach_covers(deduped)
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
            "games": all_games,
        }))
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
