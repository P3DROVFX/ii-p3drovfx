"""The games for emulators: where collections are kept, and which files in them are a game."""

import glob
import os
import re
import xml.etree.ElementTree as xml
from pathlib import Path

from . import emulators, model, paths

MAX_DEPTH = 4
MAX_GAMES = 20000
# Folders of a collection that hold no games: pictures, saves, and what emulators keep.
_SKIP = {"media", "images", "videos", "manuals", "saves", "savestates", "states", "bios", "downloaded_media", "gamelists", "textures", "cheats", "screenshots", "updates", "dlc", "mods"}


def roots(extra: list[str] = ()) -> list[str]:
    """The folders to read, without one that is inside another."""
    home = paths.home()
    spots = [os.path.expanduser(str(p)) for p in extra]
    spots += _frontend_folders() + _emulator_folders()
    bases = [home, home / "Games", home / "Emulation", home / "retrodeck"]
    for drive in glob.glob("/mnt/*") + glob.glob("/run/media/*/*") + glob.glob("/media/*/*"):
        bases += [Path(drive), Path(drive) / "Games", Path(drive) / "Emulation", Path(drive) / "retrodeck"]
    for base in bases:
        try:
            inside = [e for e in os.scandir(base) if not e.name.startswith(".") and e.is_dir()]
        except OSError:
            continue
        spots += [e.path for e in inside if e.name.lower() == "roms"]
        if base.name in ("Games", "Emulation"):
            # "~/Games/switch", with no folder of ROMs around it.
            spots += [e.path for e in inside if e.name.lower() in emulators.FOLDERS]
    out: list[str] = []
    for real, spot in sorted({os.path.realpath(s): s for s in spots if os.path.isabs(s)}.items()):
        if not any(real == os.path.realpath(o) or real.startswith(os.path.realpath(o).rstrip("/") + "/") for o in out):
            out.append(spot)
    return out


def _frontend_folders() -> list[str]:
    """Where ES-DE, EmuDeck and RetroDECK were told the games are."""
    home, out = paths.home(), []
    for settings in (home / "ES-DE/settings/es_settings.xml", home / ".emulationstation/es_settings.xml"):
        try:
            # The file is a list of tags with no root of its own.
            text = re.sub(r"<\?xml[^>]*\?>", "", settings.read_text(encoding="utf-8", errors="replace"))
            for tag in xml.fromstring(f"<all>{text}</all>").iter("string"):
                if tag.get("name") == "ROMDirectory" and tag.get("value"):
                    out.append(os.path.expanduser(tag.get("value")))
        except (OSError, xml.ParseError):
            continue
    for settings in (home / "emudeck/settings.sh", paths.config_home() / "EmuDeck/settings.sh"):
        try:
            m = re.search(r"(?m)^romsPath=[\"']?([^\"'\n]+)", settings.read_text(encoding="utf-8", errors="replace"))
            if m:
                out.append(os.path.expandvars(m.group(1).strip()))
        except OSError:
            continue
    deck = paths.read_json(paths.flatpak_app("net.retrodeck.retrodeck") / "config/retrodeck/retrodeck.json", {})
    folder = (deck.get("paths") or {}).get("roms_path") if isinstance(deck, dict) and isinstance(deck.get("paths"), dict) else ""
    return [*out, *([folder] if folder else [])]


# Where the emulators of one family keep their settings, by the folder's name and the Flatpak's.
_QT = {"eden": "dev.eden_emu.eden", "citron": "", "suyu": "", "sudachi": "", "yuzu": "org.yuzu_emu.yuzu", "azahar-emu": "org.azahar_emu.Azahar",
       "lime3ds-emu": "io.github.lime3ds.Lime3DS", "citra-emu": "org.citra_emu.citra"}


def _emulator_folders() -> list[str]:
    """The folders that were added in the emulators themselves, whatever they are called."""
    files = []
    for name, box in _QT.items():
        files.append(paths.config_home() / name / "qt-config.ini")
        if box:
            files.append(paths.flatpak_app(box) / "config" / name / "qt-config.ini")
        # With a folder called "user" beside it, an emulator keeps everything there.
        found = emulators.program(name.removesuffix("-emu"))
        if found and not found.flatpak:
            files += [Path(a).parent / "user/config/qt-config.ini" for a in found.argv if os.path.isabs(a)]
    out = []
    for file in files:
        try:
            text = file.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for path in re.findall(r"(?mi)^Paths\\(?:gamedirs\\\d+\\path|gameListRootDir)\s*=\s*(.+?)\s*$", text):
            out.append(re.sub(r"\\x([0-9a-fA-F]{1,4})", lambda m: chr(int(m.group(1), 16)), path.strip('"')).replace("\\\\", "\\"))
    for folder in (paths.config_home(), paths.flatpak_app("io.github.ryubing.Ryujinx") / "config", paths.flatpak_app("org.ryujinx.Ryujinx") / "config"):
        read = paths.read_json(folder / "Ryujinx/Config.json", {})
        out += [d for d in (read.get("game_dirs") if isinstance(read, dict) else None) or [] if isinstance(d, str)]
    # "SDMC" and "UserNAND" are not folders, and one that was deleted is not a drive that will come back.
    return [d for d in out if os.path.isabs(d) and d != "/" and (os.path.isdir(d) or model.drive_away(d))]


_EXTRA = re.compile(r"\[(UPD|DLC)\b|\((Update|DLC)\b", re.I)
_DISC = re.compile(r"[ _-]*[(\[](?:Disc|Disk|CD|Side)[ _]?([0-9A-D]+)(?: of \d+)?[)\]]", re.I)


def _is_extra(name: str) -> bool:
    """A Switch update or addition. Its own id does not end in 000, and it does not run by itself."""
    m = re.search(r"\[(01[0-9A-F]{14})\]", name, re.I)
    return bool(_EXTRA.search(name)) or bool(m and not m.group(1).endswith("000"))


def scan(extra: list[str] = (), wanted: dict[str, str] | None = None) -> dict:
    wanted = wanted or {}
    games: list[dict] = []
    seen: set[str] = set()
    here, away = [], []
    runners: dict[str, str] = {}
    for root in roots(extra):
        if not os.path.isdir(root):
            away.append(root)
            continue
        here.append(root)
        for folder, names in _walk(root, MAX_DEPTH):
            inside = [os.path.basename(root)] + [p for p in os.path.relpath(folder, root).split("/") if p != "."]
            _add(games, seen, folder, _games_in(names, inside), root, runners, wanted)
    # Loose ones in the folder of games, where launchers also install theirs: only types that are nothing else.
    loose = str(paths.home() / "Games")
    for folder, names in _walk(loose, 2):
        _add(games, seen, folder, _games_in([n for n in names if n.rsplit(".", 1)[-1].lower() in emulators.CLEAR], []), loose, runners, wanted)
    games += _playstation3(here, runners, wanted)
    return {"found": bool(here), "games": games, "away": away, "roots": here}


def _add(games: list[dict], seen: set[str], folder: str, found: list[tuple[str, str, int]], root: str, runners: dict, wanted: dict) -> None:
    for name, system, discs in found:
        path = os.path.join(folder, name)
        real = os.path.realpath(path)
        if real in seen or len(games) >= MAX_GAMES:
            continue
        seen.add(real)
        entry = _entry(path, root, system, discs, runners, wanted)
        if entry:
            games.append(entry)


def _walk(root: str, deepest: int):
    """Follows links to folders, which is how many collections are put together, and never the same one twice."""
    visited: set[tuple[int, int]] = set()
    stack = [(root, 0)]
    while stack:
        folder, depth = stack.pop()
        try:
            info = os.stat(folder)
            if (info.st_dev, info.st_ino) in visited:
                continue
            visited.add((info.st_dev, info.st_ino))
            entries = sorted(os.scandir(folder), key=lambda e: e.name)
        except OSError:
            continue
        files = []
        for entry in entries:
            if entry.name.startswith("."):
                continue
            try:
                if entry.is_dir():
                    if depth < deepest and entry.name.lower() not in _SKIP:
                        stack.append((entry.path, depth + 1))
                else:
                    files.append(entry.name)
            except OSError:
                continue
        yield folder, files


def _games_in(names: list[str], inside: list[str]) -> list[tuple[str, str, int]]:
    """(file, system, discs). A game of several discs is one game: its .m3u, or else its first disc."""
    found = [(n, emulators.system_of(n, inside)) for n in names if "." in n and not _is_extra(n)]
    found = [(n, s) for n, s in found if s]
    listed = {_disc_title(n) for n, _ in found if n.lower().endswith(".m3u")}
    # A .cue and the .bin, or the .iso and .chd, it describes.
    cues = {os.path.splitext(n)[0] for n, _ in found if n.lower().endswith((".cue", ".gdi", ".ccd"))}
    out: dict[tuple[str, str], tuple[str, str, int]] = {}
    for name, system in found:
        stem, ext = os.path.splitext(name)
        title = _disc_title(name)
        if ext.lower() == ".m3u":
            out["m3u", name] = (name, system, sum(1 for n, _ in found if _DISC.search(n) and _disc_title(n) == title) or 1)
        elif title in listed and _DISC.search(name) or ext.lower() in (".bin", ".img", ".iso") and stem in cues:
            continue
        elif _DISC.search(name):
            key = (system, title)
            first = out.get(key)
            out[key] = (min(first[0], name), system, first[2] + 1) if first else (name, system, 1)
        else:
            out["file", name] = (name, system, 1)
    return list(out.values())


def _disc_title(name: str) -> str:
    return _DISC.sub("", os.path.splitext(name)[0]).strip().lower()


def _entry(path: str, root: str, system: str, discs: int, runners: dict[str, str], wanted: dict[str, str]) -> dict | None:
    try:
        info = os.stat(path)
    except OSError:
        return None
    title = model.clean_title(_DISC.sub("", os.path.splitext(os.path.basename(path))[0]))
    return model.game(
        f"emu:{path}", title, "emu", platform=emulators.SYSTEMS[system].label, system=system, runner=_runner(system, runners, wanted), root=root,
        file=path, folder=os.path.dirname(path), size=info.st_size, added=int(info.st_mtime * 1000), discs=discs, launch={"kind": "emu", "system": system, "file": path},
    )


def _runner(system: str, runners: dict[str, str], wanted: dict[str, str]) -> str:
    """Empty when no emulator here runs it, which the interface shows and the launch says."""
    if system not in runners:
        picked = emulators.choose(system, str(wanted.get(system) or ""))
        runners[system] = picked["label"] if picked else ""
    return runners[system]


def _playstation3(here: list[str], runners: dict[str, str], wanted: dict[str, str]) -> list[dict]:
    """A PS3 game is a folder, and what runs is the EBOOT.BIN inside. Also the ones installed in RPCS3."""
    out = []
    spots = [(root, f"{glob.escape(root)}/{name}/*/PS3_GAME/USRDIR/EBOOT.BIN") for root in here for name in ("ps3", "PS3", "playstation3")]
    for box in (paths.config_home() / "rpcs3", paths.flatpak_app("net.rpcs3.RPCS3") / "config/rpcs3"):
        spots.append((str(box), f"{glob.escape(str(box))}/dev_hdd0/game/NP*/USRDIR/EBOOT.BIN"))
    for root, pattern in spots:
        for path in sorted(glob.glob(pattern)):
            usrdir = Path(path).parent
            title = _sfo_title(usrdir.parent / "PARAM.SFO")
            if not title and "/dev_hdd0/" in path:
                continue  # an update, or data of a game that is somewhere else
            folder = usrdir.parents[1] if usrdir.parent.name == "PS3_GAME" else usrdir.parent
            icon = usrdir.parent / "ICON0.PNG"
            out.append(model.game(
                f"emu:{path}", title or model.clean_title(re.sub(r"\.ps3(dir)?$", "", folder.name)), "emu", platform="PlayStation 3", system="ps3",
                runner=_runner("ps3", runners, wanted), root=root, file=path, folder=str(folder), discs=1, added=int(os.stat(path).st_mtime * 1000),
                art={"header": str(icon)} if icon.is_file() else {}, launch={"kind": "emu", "system": "ps3", "file": path},
            ))
    return out


def _sfo_title(path: Path) -> str:
    """The name inside PARAM.SFO: a table of keys and a table of values, both by offset."""
    try:
        data = path.read_bytes()
        if data[:4] != b"\0PSF":
            return ""
        number = lambda at, size=4: int.from_bytes(data[at:at + size], "little")
        keys, values = number(8), number(12)
        for i in range(min(number(16), 256)):
            at = 20 + i * 16
            start = keys + number(at, 2)
            if data[start:data.index(b"\0", start)] == b"TITLE":
                begin = values + number(at + 12)
                return " ".join(data[begin:begin + number(at + 4)].split(b"\0")[0].decode("utf-8", "replace").split())
    except (OSError, ValueError):
        pass
    return ""
