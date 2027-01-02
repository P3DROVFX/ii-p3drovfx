"""From a game of the library to a command, and from there to a watched session."""

import json
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

from . import apps, emulators, heroic, library, lutris, model, paths, shops, steam, watch


class CannotRun(Exception):
    """Why a game does not open. `code` is for the interface, which says it in the person's language."""

    def __init__(self, code: str, text: str):
        super().__init__(text)
        self.code = code


@dataclass
class Plan:
    argv: list[str]
    cwd: str = ""
    env: dict[str, str] = field(default_factory=dict)
    # How to know the game's processes when a launcher runs it. Without any, it is run here.
    rules: list[dict] = field(default_factory=list)
    patience: int = 120
    again: list[str] = field(default_factory=list)
    manifest: str = ""


def sessions_file() -> Path:
    return paths.runtime_dir() / "sessions.json"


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


def _need(argv: list[str], name: str) -> list[str]:
    if not argv:
        raise CannotRun("noLauncher", f"{name} is not installed")
    return argv


def plan(game: dict) -> Plan:
    """How this game is run. Raises CannotRun with the reason when it is known beforehand."""
    title, state, how = game["title"], game["state"], game["launch"]
    if state == model.AVAILABLE:
        raise CannotRun("notInstalled", f"{title} is not installed")
    if state == model.OFFLINE:
        raise CannotRun("offline", f"The drive of {title} is not connected")
    if state == model.MISSING:
        raise CannotRun("missing", f"The files of {title} are not there any more")
    settings, kind = paths.settings(), how["kind"]
    if kind == "steam":
        up = steam.is_running()
        rules = [{"args": ["SteamLaunch", f"AppId={how['appid']}"]}, {"env": ["SteamGameId", how["gameid"]]}]
        out = Plan(_need(steam.command(how["gameid"], how["via"], up), "Steam"), rules=rules, patience=120 if up else 300)
        if not up:
            out.again = steam.command(how["gameid"], how["via"], True)
        if how.get("library"):
            out.manifest = str(steam.manifest_path(how["appid"], how["library"]))
        return out
    under = [{"under": how["folder"]}] if _is_own(how.get("folder", "")) else []
    if kind == "heroic":
        return Plan(_need(heroic.command(how["store"], how["app"], how["via"]), "Heroic"), rules=[{"env": ["HEROIC_APP_NAME", how["app"]]}, *under], patience=240)
    if kind == "lutris":
        rules = [{"text": ["lutris-wrapper", how["title"]]}, *under]
        if how["steam"]:
            rules += [{"args": ["SteamLaunch", f"AppId={how['steam']}"]}]
        return Plan(_need(lutris.command(how["gid"], how["via"]), "Lutris"), rules=rules, patience=240)
    if kind == "bottles":
        rules = [{"text": [how["exe"]]}] if how["exe"] else []
        return Plan(_need(shops.bottles_command(how["bottle"], how["program"], how["via"]), "Bottles"), rules=rules, patience=240)
    if kind == "itch":
        return Plan(_need(shops.itch_command(how["cave"]), "itch"), rules=under, patience=180)
    if kind == "minecraft":
        return Plan(_need(shops.minecraft_command(how["program"], how["instance"], how["via"]), game["runner"]), rules=[{"text": [f"{how['folder']}/"]}], patience=300)
    if kind == "omikuji":
        program = shutil.which("omikuji")
        return Plan(_need([program, "run", how["slug"]] if program else [], "Omikuji"))

    # From here on it is run by this, and the person's own options apply.
    mine = library.read_store()["games"].get(game["id"], {})
    out = Plan([])
    if kind == "command":
        out.argv, out.cwd = list(how["argv"]), how["cwd"]
    elif kind == "emu":
        system = how["system"]
        wanted = str(mine.get("emulator") or (settings.get("emulators") or {}).get(system) or "")
        out.argv, out.cwd = emulators.command(system, how["file"], wanted), os.path.dirname(how["file"])
        if not out.argv:
            asleep = emulators.asleep(system)
            if asleep:
                raise CannotRun("asleep", f"{os.path.basename(asleep[0])} is not allowed to run")
            raise CannotRun("noEmulator", f"No emulator for {emulators.SYSTEMS[system].label} was found")
    elif kind == "file":
        out.argv, out.cwd = _file(how, out.env, game["id"]), os.path.dirname(how["file"])
    else:
        raise CannotRun("unknown", f"Nobody knows how to run {title}")
    out.argv = with_options(out.argv, str(mine.get("options") or how.get("options") or ""), out.env)
    if _wants(mine, settings, "gamemode", True) and shutil.which("gamemoderun") and "gamemoderun" not in out.argv:
        out.argv.insert(0, "gamemoderun")
    if _wants(mine, settings, "mangohud", False):
        out.env["MANGOHUD"] = "1"
    return out


def _is_own(folder: str) -> bool:
    """Whether a folder is only of this game: the home or a folder of many games says nothing."""
    return bool(folder) and os.path.isabs(folder) and len(Path(folder).parts) > 4


def _wants(mine: dict, settings: dict, key: str, usual: bool) -> bool:
    value = mine.get(key, settings.get(key, usual))
    return value if isinstance(value, bool) else value == "on"


def _file(how: dict, env: dict[str, str], gid: str) -> list[str]:
    file = how["file"]
    ext = file.rsplit(".", 1)[-1].lower()
    if ext in ("exe", "bat", "msi", "lnk"):
        umu = shutil.which("umu-run")
        if umu:
            # A place of its own, so that one game's libraries do not break another's.
            env["WINEPREFIX"] = how["prefix"] or str(paths.data_home() / "ii-games/prefixes" / gid.replace(":", "-"))
            return [umu, file]
        if how["prefix"]:
            env["WINEPREFIX"] = how["prefix"]
        wine = shutil.which("wine")
        if not wine:
            raise CannotRun("noWine", "umu-launcher or Wine is needed for Windows games")
        return [wine, "start", "/wait", "/unix", file] if ext in ("bat", "msi", "lnk") else [wine, file]
    if ext == "desktop":
        return ["gio", "launch", file]
    if os.access(file, os.X_OK):
        return [file]
    if ext == "sh":
        return ["bash", file]
    raise CannotRun("notExecutable", f"{os.path.basename(file)} is not an executable file")


def sessions() -> list[dict]:
    """What is open, and the last one that closed. Forgets the ones whose watcher was killed."""
    file = sessions_file()
    found = (paths.read_json(file, {}) or {}).get("sessions", [])
    if all(watch.alive(s) for s in found):
        return found
    return watch.update(str(file), lambda s: s)


def launch(gid: str) -> dict:
    game = library.find(gid)
    if not game:
        return {"ok": False, "code": "notFound", "error": f"{gid} is not in the library"}
    try:
        ready = plan(game)
    except CannotRun as exc:
        return {"ok": False, "code": exc.code, "error": str(exc)}
    for s in sessions():
        if s["id"] == game["id"] and s["state"] not in ("ended", "failed"):
            return {"ok": True, "already": True, "session": s}
    key = uuid.uuid4().hex[:12]
    folder = paths.runtime_dir()
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    logs = paths.cache_dir() / "logs"
    logs.mkdir(parents=True, exist_ok=True)
    for old in sorted(logs.glob("*.log"), key=os.path.getmtime)[:-9]:
        old.unlink(missing_ok=True)
    spec = {"key": key, "id": game["id"], "title": game["title"], "source": game["source"], "argv": ready.argv, "cwd": ready.cwd, "rules": ready.rules,
            "patience": ready.patience, "again": ready.again, "manifest": ready.manifest, "since": watch.now_ticks(), "log": str(logs / f"{key}.log"),
            "sessions": str(sessions_file()), "history": str(library.sessions_file())}
    if ready.env.get("WINEPREFIX"):
        os.makedirs(ready.env["WINEPREFIX"], exist_ok=True)
    path = folder / f"{key}.spec"
    paths.write_json(path, spec)
    # Without the site packages and the environment's own: a third less memory for something that only waits.
    process = subprocess.Popen([sys.executable, "-I", "-S", watch.__file__, str(path)], env={**apps.game_env(), **ready.env}, cwd="/",
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return _first_news(process, key, ready.argv)


def install(gid: str) -> dict:
    """Opens the launcher where a game of the account is installed from. Only the launcher installs."""
    game = library.find(gid)
    if not game:
        return {"ok": False, "code": "notFound", "error": f"{gid} is not in the library"}
    how = game["launch"]
    try:
        if how["kind"] == "steam":
            argv = _need(steam.install_command(how["appid"], how["via"]), "Steam")
        elif how["kind"] == "heroic":
            argv = _need(heroic.install_command(how["store"], how["app"], how["via"]), "Heroic")
        elif how["kind"] == "lutris" and how.get("service"):
            argv = _need(lutris.install_command(how["service"], how["appid"], how["via"]), "Lutris")
        else:
            raise CannotRun("unknown", f"{game['title']} is not installed by a launcher")
    except CannotRun as exc:
        return {"ok": False, "code": exc.code, "error": str(exc)}
    subprocess.Popen(argv, env=apps.game_env(), cwd="/", stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return {"ok": True, "id": game["id"], "cmd": argv}


def _first_news(process: subprocess.Popen, key: str, argv: list[str]) -> dict:
    """A program that cannot start says so right away. Waiting for that is waiting for one second and a half."""
    session, limit = None, time.monotonic() + 1.5
    while time.monotonic() < limit:
        time.sleep(0.05)
        session = next((s for s in (paths.read_json(sessions_file(), {}) or {}).get("sessions", []) if s["key"] == key), session)
        if session and session["state"] in ("failed", "ended"):
            break
        if process.poll() is not None and not session:
            break
    if not session:
        return {"ok": False, "code": "watcher", "error": "The game could not be started", "cmd": argv}
    if session["state"] == "failed":
        return {"ok": False, "code": session["code"], "error": session["error"] or "It closed at once", "cmd": argv, "session": session}
    return {"ok": True, "session": session, "cmd": argv}


def _processes(session: dict) -> list[int]:
    """All the processes of an open game, and never the watcher or the launcher."""
    if session["rules"]:
        roots = watch.find(session["rules"], session["since"])
    else:
        roots = [p for p in watch.tree([session["watcher"][0]]) if p != session["watcher"][0]]
    return [p for p in watch.tree(roots) if p not in (os.getpid(), session["watcher"][0])]


_SIGNALS = {"stop": signal.SIGTERM, "kill": signal.SIGKILL, "pause": signal.SIGSTOP, "resume": signal.SIGCONT}


def tell(what: str, gid: str = "") -> dict:
    """Closes, pauses or resumes the game that is open: the one named, or the last one that was opened."""
    running = [s for s in sessions() if s["state"] == "running" and gid in ("", s["id"])]
    if not running:
        return {"ok": False, "code": "notRunning", "error": "No game is open"}
    session = running[-1]
    found = _processes(session)
    if what in ("stop", "kill"):
        _send(found, signal.SIGCONT)  # a paused process does not hear that it has to close
    if what == "pause":
        # Steam's own process around the game goes on, or Steam takes the game for frozen.
        found = [p for p in found if watch.comm(p) != "reaper"]
    _send(found, _SIGNALS[what])

    def change(all_of_them: list[dict]) -> list[dict]:
        for s in all_of_them:
            if s["key"] == session["key"]:
                s["paused"] = what == "pause"
        return all_of_them
    if what in ("pause", "resume"):
        watch.update(str(sessions_file()), change)
    return {"ok": True, "id": session["id"], "processes": len(found)}


def _send(pids: list[int], what: signal.Signals) -> None:
    for pid in pids:
        try:
            os.kill(pid, what)
        except (ProcessLookupError, PermissionError):
            continue


def explain(gid: str) -> dict:
    """What would be run, without running it."""
    game = library.find(gid)
    if not game:
        return {"ok": False, "code": "notFound", "error": f"{gid} is not in the library"}
    try:
        ready = plan(game)
    except CannotRun as exc:
        return {"ok": False, "code": exc.code, "error": str(exc)}
    return {"ok": True, "cmd": ready.argv, "cwd": ready.cwd, "env": ready.env, "rules": ready.rules}


def as_json(value) -> str:
    return json.dumps(value, ensure_ascii=False)
