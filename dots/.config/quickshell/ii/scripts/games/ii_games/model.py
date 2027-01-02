"""What a game is here, and how the same game from two launchers becomes one."""

import os
import re
import unicodedata

# The states a game can be in, as the library tells them.
INSTALLED = "installed"
UPDATING = "updating"          # Steam is changing its files: it may not open
DOWNLOADING = "downloading"    # not whole yet
AVAILABLE = "available"        # on the account, not on this machine
OFFLINE = "offline"            # on a drive that is not connected
MISSING = "missing"            # the launcher knows it, its files are gone

# Which launcher runs a game that several have: the one whose state is best, then this order.
_SOURCES = ["steam", "heroic", "lutris", "bottles", "itch", "omikuji", "minecraft", "desktop", "custom", "emu"]
_STATES = [INSTALLED, UPDATING, DOWNLOADING, OFFLINE, MISSING, AVAILABLE]


def game(gid: str, title: str, source: str, **more) -> dict:
    """One entry. `launch` is what launch.py needs, and nothing else has to look inside it."""
    out = {
        "id": gid, "title": title, "source": source, "platform": "PC", "runner": "", "state": INSTALLED,
        "folder": "", "file": "", "size": 0, "playtime": 0, "last": 0, "added": 0,
        "progress": None, "needsUpdate": False, "launch": {}, "art": {}, "artUrls": {}, "versions": [],
    }
    out.update(more)
    return out


def plain(text: str) -> str:
    """Only letters and numbers, without accents. Letters of any alphabet: a name in Japanese is a name too."""
    text = unicodedata.normalize("NFKD", re.sub(r"[™®©]", "", text or "")).casefold()
    return "".join(ch for ch in text if ch.isalnum())


def clean_title(raw: str) -> str:
    """"Name (USA) (Rev 1) [!]" of a file as somebody would say it."""
    text = re.sub(r"\[[^\]]*\]|\([^)]*\)", " ", raw.replace("_", " "))
    text = re.sub(r"\s+", " ", text).strip(" -+.")
    # "Legend of Zelda, The - A Link to the Past"
    text = re.sub(r"^(.+?), (The|A|An|Os?|As?|Les?|La|El|Die|Der|Das)\b(?= - |$)", r"\2 \1", text)
    return text or raw.strip()


_GENERIC_DIRS = {"bin", "binaries", "win64", "win32", "x64", "x86", "x86_64", "linux", "game", "games", "build", "release", "retail", "windows"}


def title_from_path(path: str) -> str:
    """"RDR2.exe" in ".../Red Dead Redemption 2/bin/" is better called by its folder."""
    name = os.path.basename(path)
    if re.search(r"\.(exe|sh|x86_64|x86|bat)$", name, re.I):
        for folder in reversed(os.path.dirname(path).split("/")):
            if folder and folder.lower() not in _GENERIC_DIRS and folder != os.path.basename(os.path.expanduser("~")):
                return folder
    return re.sub(r"\.[A-Za-z0-9_]{1,8}$", "", name)


def drive_away(path: str) -> bool:
    """Whether `path` is not there because its drive is not, and not because it was deleted."""
    if not path or not os.path.isabs(path) or os.path.exists(path):
        return False
    up = os.path.dirname(path)
    while up != "/" and not os.path.isdir(up):
        up = os.path.dirname(up)
    if up in ("/", "/mnt", "/media", "/run", "/run/media") or os.path.dirname(up) in ("/run/media", "/media"):
        return True
    try:
        # An empty folder in one of those places is where a drive would be mounted.
        return up.startswith(("/mnt/", "/media/", "/run/media/")) and not os.listdir(up)
    except OSError:
        return True


def state_of(path: str) -> str:
    if not path or not os.path.isabs(path) or os.path.exists(path):
        return INSTALLED
    return OFFLINE if drive_away(path) else MISSING


def merge(games: list[dict]) -> list[dict]:
    """One entry for a game that several launchers have, run by the one that can.

    By Steam's number, by the name, or by the file it runs, and only across launchers: two
    entries of one launcher are two things that somebody wants to choose between. Not by
    folder, and not by a file that many entries share. Shortcuts that run an emulator all
    have the same program, and would become a single game.
    """
    uses: dict[str, int] = {}
    for g in games:
        path = g["file"]
        if path and g["source"] != "emu":
            uses[path] = uses.get(path, 0) + 1

    def rank(g: dict) -> tuple[int, int]:
        return _STATES.index(g["state"]), _SOURCES.index(g["source"]) if g["source"] in _SOURCES else len(_SOURCES)

    out: list[dict] = []
    by: dict[tuple, dict] = {}
    for g in sorted(games, key=rank):
        keys = []
        if g["source"] != "emu":
            if g.get("appid"):
                keys.append(("app", str(g["appid"])))
            if plain(g["title"]):
                keys.append(("name", plain(g["title"])))
            if g["file"] and uses.get(g["file"]) <= 2:
                keys.append(("file", os.path.realpath(g["file"])))
        first = next((by[k] for k in keys if k in by and _mergeable(by[k], g)), None)
        if first is None:
            out.append(g)
            first = g
        else:
            _absorb(first, g)
        for k in keys:
            by.setdefault(k, first)
    return out


def _mergeable(first: dict, other: dict) -> bool:
    """Epic and GOG are two launchers, although Heroic runs both."""
    return _shop(first) != _shop(other) and all(v["shop"] != _shop(other) for v in first["versions"])


def _shop(g: dict) -> str:
    return g.get("store") or g["source"]


def _absorb(first: dict, other: dict) -> None:
    first["versions"].append({"id": other["id"], "shop": _shop(other), "runner": other["runner"], "state": other["state"], "launch": other["launch"]})
    for field in ("folder", "file", "description", "developer", "year", "genre", "appid"):
        if not first.get(field) and other.get(field):
            first[field] = other[field]
    for field in ("size", "playtime", "last"):
        first[field] = max(first[field], other[field])
    for field in ("art", "artUrls"):
        first[field] = {**other[field], **first[field]}
