"""Lutris, from its own database."""

import os
import re
import sqlite3
from contextlib import closing
from pathlib import Path

from . import apps, model, paths

APP = "net.lutris.Lutris"
_COLUMNS = ("id", "name", "slug", "runner", "directory", "playtime", "lastplayed", "platform", "service",
            "service_id", "configpath", "year", "installed_at", "hidden")


def places() -> list[tuple[Path, Path, str]]:
    """Its data, its settings, and which Lutris it is of."""
    box = paths.flatpak_app(APP)
    return [(paths.data_home() / "lutris", paths.config_home() / "lutris", "native"), (box / "data/lutris", box / "config/lutris", "flatpak")]


def program(via: str) -> apps.Program | None:
    native = apps.find(["lutris"])
    sandboxed = apps.flatpak(APP) if apps.has_flatpak(APP) else None
    return (sandboxed or native) if via == "flatpak" else (native or sandboxed)


def command(gid: str, via: str) -> list[str]:
    found = program(via)
    return found.command([f"lutris:rungameid/{gid}"]) if found else []


def _rows(db: Path) -> list[dict]:
    """Read only, and never waiting long for a Lutris that is writing. Raises sqlite3.Error."""
    with closing(sqlite3.connect(f"{db.as_uri()}?mode=ro", uri=True, timeout=2.0)) as conn:
        conn.row_factory = sqlite3.Row
        have = {r[1] for r in conn.execute("PRAGMA table_info(games)")}
        want = [c for c in _COLUMNS if c in have]
        if not {"id", "name", "installed"} <= have:
            return []
        rows = [dict(r) for r in conn.execute(f"SELECT {', '.join(want)} FROM games WHERE installed = 1")]
        # New versions hide a game with a category.
        tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
        if {"categories", "games_categories"} <= tables:
            hidden = {r[0] for r in conn.execute(
                "SELECT game_id FROM games_categories JOIN categories ON categories.id = category_id WHERE categories.name = '.hidden'")}
            rows = [r for r in rows if r["id"] not in hidden]
    return [r for r in rows if not r.get("hidden")]


def _config(data: Path, config: Path, name: str) -> dict[str, str]:
    """The few lines of a game's .yml that matter here. They are plain `key: value`."""
    for folder in (data / "games", config / "games"):
        try:
            text = (folder / f"{name}.yml").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        main = re.search(r"(?m)^game:\s*\n((?:[ \t]+.*\n?|\s*\n)*)", text)
        pairs = re.findall(r"(?m)^[ \t]+(exe|appid|main_file|working_dir|prefix):[ \t]*(.+?)[ \t]*$", main.group(1) if main else text)
        return {k: v.strip("'\"") for k, v in reversed(pairs)}
    return {}


def _picture(data: Path, slug: str) -> dict:
    out = {}
    for kind, folder in (("cover", "coverart"), ("header", "banners")):
        for ext in ("jpg", "png", "webp"):
            path = data / folder / f"{slug}.{ext}"
            if slug and path.is_file() and path.stat().st_size > 1024:
                out[kind] = str(path)
                break
    return out


def scan() -> dict:
    games, errors, seen = [], [], set()
    found = bool(program("native"))
    for data, config, via in places():
        db = data / "pga.db"
        if not db.is_file() or os.path.realpath(db) in seen:
            continue
        seen.add(os.path.realpath(db))
        found = True
        try:
            rows = _rows(db)
        except sqlite3.Error as exc:
            errors.append(f"{db}: {exc}")
            continue
        for row in rows:
            title = str(row.get("name") or "").strip()
            if title:
                games.append(_entry(row, title, data, config, via))
    return {"found": found, "games": games, "away": [], "errors": errors}


def _entry(row: dict, title: str, data: Path, config: Path, via: str) -> dict:
    runner, service = str(row.get("runner") or ""), str(row.get("service") or "")
    info = _config(data, config, str(row["configpath"])) if row.get("configpath") else {}
    folder = str(row.get("directory") or "")
    exe = os.path.expanduser(info.get("exe") or info.get("main_file") or "")
    if exe and not os.path.isabs(exe) and folder:
        exe = os.path.join(folder, exe)
    steam = info.get("appid", "") if runner == "steam" else ""
    if not steam and service == "steam":
        steam = str(row.get("service_id") or "")
    return model.game(
        f"lutris:{row['id']}", title, "lutris", runner=f"Lutris · {runner.title()}" if runner else "Lutris",
        platform=str(row.get("platform") or "PC"), appid=steam if steam.isdigit() else "",
        state=model.state_of(exe), folder=folder if os.path.isdir(folder) else os.path.dirname(exe) if os.path.isfile(exe) else "",
        file=exe, playtime=round(float(row.get("playtime") or 0) * 60), last=int(row.get("lastplayed") or 0) * 1000,
        added=int(row.get("installed_at") or 0) * 1000, year=str(row.get("year") or ""), icon=f"lutris_{row['slug']}" if row.get("slug") else "", art=_picture(data, str(row.get("slug") or "")),
        launch={"kind": "lutris", "gid": str(row["id"]), "title": title, "via": via, "folder": folder, "steam": steam if runner == "steam" else ""},
    )


def drop_removed(games: list[dict], steam: dict) -> list[dict]:
    """Lutris goes on calling a Steam game installed long after Steam removed it."""
    if steam["away"] or not steam["found"]:
        return games
    here = {g.get("appid") for g in steam["games"]}
    return [g for g in games if not (g["launch"]["steam"] and g["launch"]["steam"] not in here)]
