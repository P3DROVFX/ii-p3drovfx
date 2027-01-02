"""Choosing the program that runs a system, for who has one that was not found by itself."""

import os
import stat

from . import apps, emulators, paths

MOST = 400  # files of a folder


def _row(file: str) -> dict:
    kind = emulators.known(file)
    return {"file": file, "name": os.path.basename(file), "folder": _short(os.path.dirname(file)), "label": emulators.EMULATORS[kind].label if kind else ""}


def _short(folder: str) -> str:
    home = str(paths.home())
    return "~" + folder[len(home):] if folder == home or folder.startswith(home + "/") else folder


def show(system: str, folder: str = "") -> dict:
    """Without a folder, what was found: the emulators, and every AppImage, the ones of this system first."""
    if folder:
        return _inside(os.path.abspath(os.path.expanduser(folder)))
    mine = set(emulators.SYSTEMS[system].emulators)
    files = [f for f in apps.loose_files() if f.lower().endswith(".appimage") and os.path.isfile(f)]
    files.sort(key=lambda f: (emulators.known(f) not in mine, not emulators.known(f), os.path.basename(f).lower()))
    return {"ok": True, "folder": "", "label": emulators.SYSTEMS[system].label, "choices": emulators.choices(system), "files": [_row(f) for f in files[:MOST]], "folders": [], "home": str(paths.home())}


def _inside(folder: str) -> dict:
    """The folders in one, and the files that can be a program."""
    folders, files = [], []
    try:
        for entry in sorted(os.scandir(folder), key=lambda e: e.name.lower()):
            if entry.name.startswith("."):
                continue
            try:
                if entry.is_dir():
                    folders.append({"file": entry.path, "name": entry.name})
                elif entry.name.lower().endswith((".appimage", ".sh", ".x86_64")) or "." not in entry.name and os.access(entry.path, os.X_OK):
                    files.append(_row(entry.path))
            except OSError:
                continue
    except OSError as exc:
        return {"ok": False, "code": "missing", "error": f"{_short(folder)}: {exc.strerror}"}
    up = os.path.dirname(folder)
    return {"ok": True, "folder": folder, "label": _short(folder), "up": up if up != folder else "", "choices": [], "files": files[:MOST], "folders": folders[:MOST]}


def use(system: str, file: str) -> dict:
    """The person chose it, so it is let run: what comes from a browser is not, and says nothing when it is opened."""
    if os.path.isabs(file):
        if not os.path.isfile(file):
            return {"ok": False, "code": "missing", "error": f"{_short(file)} is not a file"}
        if not os.access(file, os.X_OK):
            try:
                os.chmod(file, os.stat(file).st_mode | stat.S_IXUSR)
            except OSError as exc:
                return {"ok": False, "code": "notExecutable", "error": f"{_short(file)}: {exc.strerror}"}
    found = emulators.choose(system, file)
    if not found or found["key"] != file.partition(":")[0]:
        return {"ok": False, "code": "notExecutable", "error": f"{_short(file)} cannot be run"}
    return {"ok": True, "system": system, "file": file, "label": found["label"]}
