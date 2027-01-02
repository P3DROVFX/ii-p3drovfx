"""The programs of this machine, whatever they came in: a package, a Flatpak, an AppImage or a menu entry."""

import fnmatch
import glob
import os
import re
import shlex
import shutil
from dataclasses import dataclass, field
from pathlib import Path

from . import paths

# Commands that a terminal finds and a shell started with the session may not.
BINS = (".local/bin", "bin", ".local/share/soar/bin", ".nix-profile/bin")
# An AppImage is kept wherever its person left it: the whole home is looked through, this deep and no more.
DEEP, MANY = 3, 4000
# The hidden folders where tools that take care of AppImages put them.
HIDDEN = (".local/bin", ".local/opt", ".local/share/applications", ".local/share/AppImage", ".local/share/AppImages", ".local/share/appimages", ".appimages")
_NOT_HERE = {"node_modules", "steamapps", "compatdata", "__pycache__", "venv", "target", "build"}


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


def _which(name: str) -> str | None:
    return shutil.which(name) or shutil.which(name, path=":".join(str(paths.home() / b) for b in BINS) + ":/usr/local/bin:/opt/bin")


# ── Files that are programs, wherever they are ──────────────────────────────

_files: list[str] | None = None


def _places() -> list[tuple[str, int]]:
    """Each folder to look through, and how deep."""
    out = [(str(paths.home() / h), 1) for h in HIDDEN] + [(str(paths.home()), DEEP)]
    return out + [(d, 2) for d in ["/opt", *glob.glob("/mnt/*"), *glob.glob("/run/media/*/*"), *glob.glob("/media/*/*")]]


def loose_files() -> list[str]:
    """Every AppImage, and every file with no type, which is how an unpacked program is called. Looked for once."""
    global _files
    if _files is not None:
        return _files
    out, seen = [], set()
    for place, deep in _places():
        # The near ones first: with a home of a hundred thousand folders it stops before the far ones.
        todo, left = [(place, 0)], MANY
        while todo and left > 0:
            folder, depth = todo.pop(0)
            left -= 1
            try:
                info = os.stat(folder)
                if (info.st_dev, info.st_ino) in seen:
                    continue
                seen.add((info.st_dev, info.st_ino))
                entries = sorted(os.scandir(folder), key=lambda e: e.name)
            except OSError:
                continue
            # Somebody's code is not where a program is kept.
            inside = depth < deep and not any(e.name == ".git" for e in entries)
            for entry in entries:
                try:
                    if entry.is_dir():
                        if inside and not entry.name.startswith(".") and entry.name.lower() not in _NOT_HERE:
                            todo.append((entry.path, depth + 1))
                    elif entry.name.lower().endswith(".appimage") or "." not in entry.name:
                        out.append(entry.path)
                except OSError:
                    continue
    _files = out
    return out


def forget() -> None:
    global _files, _menu
    _files = _menu = None


# "Eden-Linux-v0.1.0-amd64.AppImage" is Eden and "citra-room.AppImage" is not Citra.
_PARTS = re.compile(r"^[ _.-]?(room|cli|cmd|server|updater|installer|setup|tools?|rom[ _-]?manager)\b")


def is_called(file: str, names: list[str], patterns: list[str] = ()) -> bool:
    """Whether a file's name says that it is one of these programs, with any version or machine after it."""
    name = re.sub(r"\.appimage$", "", os.path.basename(file).lower())
    for one in names:
        rest = name[len(one):]
        if name.startswith(one.lower()) and not rest[:1].isalpha() and not _PARTS.match(rest):
            return True
    return any(fnmatch.fnmatch(os.path.basename(file).lower(), p.lower()) for p in patterns)


def files_of(names: list[str], patterns: list[str] = ()) -> list[str]:
    """The files of a program, the newest first. Some may not be allowed to run."""
    exact = {n.lower() for n in names}
    mine = {os.path.realpath(f): f for f in loose_files()
            if (is_called(f, names, patterns) if f.lower().endswith(".appimage") else os.path.basename(f).lower() in exact and os.access(f, os.X_OK)) and os.path.isfile(f)}
    return sorted(mine.values(), key=lambda f: (-os.path.getmtime(f), f))


def _from_the_menus(names: list[str], patterns: list[str]) -> Program | None:
    """What a tool for AppImages wrote in the menus. An entry with a file in it opens that file, and is not the program."""
    for entry in menu():
        at = next((i for i, a in enumerate(entry.argv) if a != "env" and not re.match(r"^\w+=", a)), 0)
        if any(not a.startswith("-") for a in entry.argv[at + 1:]):
            continue
        if is_called(entry.argv[at], names, patterns) or entry.stem.lower() in {n.lower() for n in names} or entry.name.lower() in {n.lower() for n in names}:
            return Program(entry.argv, label=os.path.basename(entry.argv[at]))
    return None


def find(names: list[str], flatpaks: list[str] = (), appimages: list[str] = ()) -> Program | None:
    """The first of them that is here: a command, a Flatpak, one of the menus, or an AppImage anywhere in the home.

    `appimages` is how its files are called when it is not by its name. Without any it does not come as one.
    """
    for name in names:
        found = _which(name)
        if found:
            return Program([found], label=name)
    for app in flatpaks:
        if has_flatpak(app):
            return flatpak(app)
    if not appimages:
        return None
    found = _from_the_menus(names, appimages)
    if found:
        return found
    for path in files_of(names, appimages):
        if os.access(path, os.X_OK):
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


_menu: list[Entry] | None = None


def menu() -> list[Entry]:
    """The same, read once: each of thirty emulators is looked for in it."""
    global _menu
    if _menu is None:
        _menu = desktop_entries()
    return _menu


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
