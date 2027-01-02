"""Heroic: Epic, GOG, Amazon and the games added to it by hand."""

import os
import shutil
from datetime import datetime
from pathlib import Path

from . import apps, model, paths

APP = "com.heroicgameslauncher.hgl"
STORES = {"legendary": "Epic", "gog": "GOG", "nile": "Amazon", "sideload": "Heroic"}


def roots() -> list[tuple[Path, str]]:
    return [(paths.config_home() / "heroic", "native"), (paths.flatpak_app(APP) / "config/heroic", "flatpak")]


def program(via: str) -> apps.Program | None:
    native = apps.find(["heroic", "heroic-games-launcher", "heroic-games-launcher-bin"], [], ["Heroic*.AppImage", "heroic*.AppImage"])
    sandboxed = apps.flatpak(APP) if apps.has_flatpak(APP) else None
    return (sandboxed or native) if via == "flatpak" else (native or sandboxed)


def command(store: str, app: str, via: str) -> list[str]:
    """Heroic runs the game with no window of its own, and closes after it.

    The long form of the link, the one Heroic writes in its own shortcuts. It is given to the
    program itself: through xdg-open it depends on who owns heroic:// on this machine, and
    nobody says so when nobody does.
    """
    url = f"heroic://launch?appName={app}&runner={store}"
    found = program(via)
    if found:
        return found.command(["--no-gui", "--no-sandbox", url])
    return ["xdg-open", url] if shutil.which("xdg-open") else []


def install_command(store: str, app: str, via: str) -> list[str]:
    """The same link with the window: of one that is not installed, Heroic asks whether to do it and where."""
    found = program(via)
    return found.command([f"heroic://launch?appName={app}&runner={store}"]) if found else []


def epoch_ms(value) -> int:
    if not value:
        return 0
    if isinstance(value, (int, float)) or str(value).isdigit():
        number = float(value)
        return int(number if number > 1e12 else number * 1000)
    try:
        return int(datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp() * 1000)
    except ValueError:
        return 0


def _items(raw, *keys: str) -> list[dict]:
    if isinstance(raw, dict):
        raw = next((raw[k] for k in keys if isinstance(raw.get(k), list)), [])
    return [x for x in raw if isinstance(x, dict)] if isinstance(raw, list) else []


def _installed(root: Path) -> dict[tuple[str, str], dict]:
    """What is on the disk, by store and id, as each store's own tool wrote it."""
    out: dict[tuple[str, str], dict] = {}
    epic = paths.read_json(root / "legendaryConfig/legendary/installed.json", {})
    for app, info in epic.items() if isinstance(epic, dict) else ():
        if isinstance(info, dict) and not info.get("is_dlc"):
            folder = str(info.get("install_path") or "")
            out["legendary", str(app)] = {"title": info.get("title"), "folder": folder, "file": _join(folder, info.get("executable")),
                                          "size": info.get("install_size"), "platform": info.get("platform")}
    for info in _items(paths.read_json(root / "gog_store/installed.json"), "installed"):
        app = str(info.get("appName") or info.get("app_name") or "")
        if app and not info.get("is_dlc"):
            out["gog", app] = {"folder": str(info.get("install_path") or ""), "size": info.get("install_size"), "platform": info.get("platform")}
    for place in ("nile_store/installed.json", "nile_config/nile/installed.json"):
        for info in _items(paths.read_json(root / place), "installed"):
            app = str(info.get("id") or info.get("appName") or info.get("app_name") or "")
            if app:
                out.setdefault(("nile", app), {"folder": str(info.get("path") or info.get("install_path") or ""), "size": info.get("size"), "platform": "windows"})
    return out


def _join(folder: str, name) -> str:
    return os.path.join(folder, str(name)) if folder and name else ""


def _library(root: Path) -> dict[tuple[str, str], dict]:
    """What is on the accounts, installed or not, as Heroic last saw it."""
    out: dict[tuple[str, str], dict] = {}
    for store, places in {
        "legendary": ("store_cache/legendary_library.json",),
        "gog": ("store_cache/gog_library.json", "gog_store/library.json"),
        "nile": ("store_cache/nile_library.json", "nile_store/library.json"),
        "sideload": ("sideload_apps/library.json",),
    }.items():
        for place in places:
            for info in _items(paths.read_json(root / place), "library", "games"):
                app = str(info.get("app_name") or info.get("id") or "")
                if app:
                    out.setdefault((store, app), info)
    return out


def _size(value) -> int:
    return int(value) if isinstance(value, (int, float)) else 0


def scan() -> dict:
    games, seen_roots = [], set()
    found = bool(program("native"))
    for root, via in roots():
        real = os.path.realpath(root)
        if not root.is_dir() or real in seen_roots:
            continue
        seen_roots.add(real)
        found = True
        installed, library = _installed(root), _library(root)
        times = paths.read_json(root / "store/timestamp.json", {})
        for store, app in {**library, **installed}:
            entry = _entry(store, app, installed.get((store, app)), library.get((store, app), {}), times if isinstance(times, dict) else {}, via)
            if entry:
                games.append(entry)
    return {"found": found, "games": games, "away": []}


def _entry(store: str, app: str, disk: dict | None, info: dict, times: dict, via: str) -> dict | None:
    extra = info.get("extra") if isinstance(info.get("extra"), dict) else {}
    install = info.get("install") if isinstance(info.get("install"), dict) else {}
    if install.get("is_dlc") or info.get("installable") is False and not disk:
        return None
    if disk is None and (store == "sideload" or info.get("is_installed")):
        file = str(install.get("executable") or "")
        folder = str(install.get("install_path") or info.get("folder_name") or os.path.dirname(file))
        disk = {"folder": folder, "file": _join(folder, file) if file and not os.path.isabs(file) else file, "platform": install.get("platform"), "size": 0}
    title = str((disk or {}).get("title") or info.get("title") or "").strip()
    if not title:
        return None
    if disk is None:
        state = model.AVAILABLE
    else:
        state = model.state_of(disk.get("folder") or disk.get("file") or "")
    played = times.get(app) if isinstance(times.get(app), dict) else {}
    about = extra.get("about") if isinstance(extra.get("about"), dict) else {}
    genres = extra.get("genres") if isinstance(extra.get("genres"), list) else []
    folder = (disk or {}).get("folder") or ""
    return model.game(
        f"heroic:{store}:{app}", title, "heroic", store=STORES[store], runner=STORES[store], state=state,
        platform={"linux": "Linux", "browser": "Web"}.get(str((disk or {}).get("platform") or "").lower(), "Windows"),
        folder=folder if os.path.isdir(folder) else "", file=(disk or {}).get("file") or "", size=_size((disk or {}).get("size")),
        playtime=_size(played.get("totalPlayed")), last=epoch_ms(played.get("lastPlayed")),
        developer=str(info.get("developer") or ""), genre=", ".join(str(g) for g in genres[:2]),
        description=str(about.get("shortDescription") or about.get("description") or info.get("description") or "").strip()[:280],
        **_art(info), launch={"kind": "heroic", "store": store, "app": app, "via": via, "folder": folder},
    )


def _art(info: dict) -> dict:
    """Heroic only keeps the addresses. A file of the person's own comes as a path."""
    here, there = {}, {}
    for kind, names in {"cover": ("art_square", "art_cover"), "hero": ("art_background", "art_cover"), "logo": ("art_logo",)}.items():
        url = next((str(info[n]) for n in names if info.get(n)), "")
        local = url.removeprefix("file://")
        if url.startswith(("http://", "https://")):
            there[kind] = url
        elif os.path.isfile(local):
            here[kind] = local
    return {"art": here, "artUrls": there}
