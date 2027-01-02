"""The programs of this machine, whatever they came in: a package, a Flatpak, an AppImage or a menu entry."""

import glob
import os
import re
import shlex
import shutil
from dataclasses import dataclass, field
from pathlib import Path

from . import paths

APPIMAGE_DIRS = ("Applications", "AppImages", ".local/share/applications", ".local/bin", "bin")


@dataclass
class Program:
    """How to run something. `flatpak` is the app's id when it runs in a sandbox."""
    argv: list[str]
    flatpak: str = ""
    label: str = ""

    def command(self, args: list[str], folders: list[str] = ()) -> list[str]:
        """With access to `folders`: a sandboxed emulator does not see the games of every drive.

        Not with Flatpak's own file forwarding (`@@ file @@` in the menu entry): it hands
        over that one file, and a .cue without its .bin does not run.
        """
        if not self.flatpak:
            return self.argv + args
        access = [f"--filesystem={f}" for f in dict.fromkeys(folders) if f and not _in_home_default(f)]
        return self.argv[:2] + access + self.argv[2:] + args


def _in_home_default(folder: str) -> bool:
    return folder.startswith(str(paths.home() / ".var" / "app"))


def flatpak_dirs() -> list[Path]:
    return [paths.data_home() / "flatpak", Path("/var/lib/flatpak")]


def has_flatpak(app: str) -> bool:
    return bool(shutil.which("flatpak")) and any((d / "app" / app).is_dir() for d in flatpak_dirs())


def flatpak(app: str, *args: str) -> Program:
    return Program([shutil.which("flatpak") or "flatpak", "run", *args, app], app, app)


def find(names: list[str], flatpaks: list[str] = (), appimages: list[str] = ()) -> Program | None:
    """The first of them that is here: on the PATH, as a Flatpak, as an AppImage in the usual folders."""
    for name in names:
        found = shutil.which(name)
        if found:
            return Program([found], label=name)
    for app in flatpaks:
        if has_flatpak(app):
            return flatpak(app)
    for pattern in appimages:
        for folder in APPIMAGE_DIRS:
            for path in sorted(glob.glob(os.path.join(glob.escape(str(paths.home() / folder)), pattern)), reverse=True):
                if os.path.isfile(path) and os.access(path, os.X_OK):
                    return Program([path], label=os.path.basename(path))
    return None


def at_path(text: str) -> Program | None:
    """A program somebody pointed at: a command, a file or a Flatpak's id."""
    text = os.path.expanduser(text.strip())
    if not text:
        return None
    if os.path.isabs(text):
        return Program([text], label=os.path.basename(text)) if os.path.isfile(text) and os.access(text, os.X_OK) else None
    return find([text], [text] if text.count(".") >= 2 else [])


# ── Menu entries ────────────────────────────────────────────────────────────

@dataclass
class Entry:
    stem: str
    name: str
    argv: list[str]
    categories: list[str] = field(default_factory=list)
    icon: str = ""
    path: str = ""
    folder: str = ""


def _entry_dirs() -> list[str]:
    data = [str(paths.data_home()), str(paths.data_home() / "flatpak/exports/share")]
    data += (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    data.append("/var/lib/flatpak/exports/share")
    return list(dict.fromkeys(d for d in data if d))


def desktop_entries() -> list[Entry]:
    """What the menus show. The first file of a name wins, as the menus do it."""
    out, seen = [], set()
    for base in _entry_dirs():
        for path in sorted(glob.glob(os.path.join(glob.escape(base), "applications", "**", "*.desktop"), recursive=True)):
            stem = os.path.basename(path)[:-8]
            if stem in seen:
                continue
            seen.add(stem)
            try:
                text = Path(path).read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            main = re.split(r"(?m)^\[(?!Desktop Entry\])", text)[0]
            keys = dict(re.findall(r"(?m)^([A-Za-z]+)[ \t]*=[ \t]*(.*?)[ \t]*$", main))
            if not keys.get("Exec") or "true" in (keys.get("NoDisplay", "").lower(), keys.get("Hidden", "").lower()):
                continue
            try:
                argv = [a for a in shlex.split(keys["Exec"]) if not re.fullmatch(r"%[a-zA-Z]|@@u?", a)]
            except ValueError:
                continue
            program = next((a for a in argv if a != "env" and not re.match(r"^\w+=", a)), "")
            if not program or not shutil.which(program) or (keys.get("TryExec") and not shutil.which(keys["TryExec"])):
                continue
            out.append(Entry(stem, keys.get("Name", stem), argv, [c for c in keys.get("Categories", "").split(";") if c],
                             keys.get("Icon", ""), path, keys.get("Path", "")))
    return out


# ── Environment ─────────────────────────────────────────────────────────────

# What the shell sets for itself. A game or an emulator with its own Qt breaks or looks wrong with it.
_SHELL_ENV = re.compile(r"^(QML\w*|QSG_\w+|QT_QUICK_\w+|QT_FFMPEG_\w+|QS_\w+|II_\w+|MALLOC_CONF|QT_QPA_PLATFORMTHEME)$")


def game_env() -> dict[str, str]:
    env = {k: v for k, v in os.environ.items() if not _SHELL_ENV.match(k)}
    if re.search(r"jemalloc|quickshell", env.get("LD_PRELOAD", "")):
        del env["LD_PRELOAD"]
    return env
