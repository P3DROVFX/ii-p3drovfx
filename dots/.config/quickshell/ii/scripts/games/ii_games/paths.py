"""Where things are kept. Read each time and not at import, so that tests can move the home."""

import json
import os
import tempfile
from pathlib import Path


def home() -> Path:
    return Path(os.path.expanduser("~"))


def _xdg(name: str, fallback: str) -> Path:
    value = os.environ.get(name, "")
    return Path(value) if os.path.isabs(value) else home() / fallback


def data_home() -> Path:
    return _xdg("XDG_DATA_HOME", ".local/share")


def config_home() -> Path:
    return _xdg("XDG_CONFIG_HOME", ".config")


def state_home() -> Path:
    return _xdg("XDG_STATE_HOME", ".local/state")


def cache_home() -> Path:
    return _xdg("XDG_CACHE_HOME", ".cache")


def runtime_dir() -> Path:
    """What only matters until the computer is turned off: the game that is open now."""
    return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/ii-{os.getuid()}") / "ii-games"


def settings_file() -> Path:
    """What the person chose. Small, and apart from config.json: the gaming mode never loads that one."""
    return config_home() / "illogical-impulse" / "gaming-mode.json"


def user_dir() -> Path:
    """Favourites, hidden games, games added by hand and the history of what was played."""
    return state_home() / "quickshell" / "user" / "games"


def cache_dir() -> Path:
    """What can be made again: the library as it was last read, and the pictures."""
    return cache_home() / "quickshell" / "games"


def flatpak_app(app: str) -> Path:
    return home() / ".var" / "app" / app


def read_json(path: Path, fallback=None):
    try:
        return json.loads(path.read_text(encoding="utf-8", errors="replace"))
    except (OSError, ValueError):
        return fallback


def write_text(path: Path, text: str) -> None:
    """In one step: who reads it never sees half a file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as out:
            out.write(text)
        os.replace(tmp, path)
    except OSError:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def write_json(path: Path, value) -> None:
    write_text(path, json.dumps(value, ensure_ascii=False, separators=(",", ":")))


def settings() -> dict:
    found = read_json(settings_file(), {})
    return found if isinstance(found, dict) else {}
