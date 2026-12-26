#!/usr/bin/env python3
"""Shared default video player manager for ii Video and ii Gallery."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

VIDEO_DESKTOP_ID = "ii-video.desktop"
GALLERY_DESKTOP_ID = "ii-gallery.desktop"
OUR_IDS = {VIDEO_DESKTOP_ID, GALLERY_DESKTOP_ID}

VIDEO_MIMES = [
    "video/mp4",
    "video/mp4v-es",
    "video/x-m4v",
    "video/x-matroska",
    "video/webm",
    "video/quicktime",
    "video/vnd.avi",
    "video/avi",
    "video/x-msvideo",
    "video/msvideo",
    "video/mpeg",
    "video/mp2t",
    "video/x-mpeg2",
    "video/x-ms-wmv",
    "video/x-ms-asf",
    "video/x-flv",
    "video/flv",
    "video/ogg",
    "video/x-ogm+ogg",
    "video/x-theora+ogg",
    "video/3gpp",
    "video/3gpp2",
    "video/divx",
    "video/x-flic",
    "video/vnd.rn-realvideo",
]

GALLERY_IMAGE_MIMES = [
    "image/jpeg",
    "image/png",
    "image/webp",
    "image/gif",
    "image/bmp",
    "image/avif",
    "image/heic",
    "image/heif",
    "image/x-portable-pixmap",
]

CHECK_MIMES = ("video/mp4", "video/webm", "video/x-matroska")

SCRIPT_DIR = Path(__file__).resolve().parent
OPEN_VIDEO_SCRIPT = SCRIPT_DIR / "open_in_video.sh"
OPEN_GALLERY_SCRIPT = (SCRIPT_DIR.parent / "gallery" / "open_in_gallery.sh").resolve()


def xdg_config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")


def xdg_data_home() -> Path:
    return Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")


def xdg_state_home() -> Path:
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")


def xdg_config_dirs() -> list[Path]:
    raw = os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg"
    return [xdg_config_home()] + [Path(p) for p in raw.split(":") if p]


def xdg_data_dirs() -> list[Path]:
    raw = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [xdg_data_home()] + [Path(p) for p in raw.split(":") if p]


def state_dir() -> Path:
    return xdg_state_home() / "quickshell" / "user" / "generated" / "apps"


def state_file() -> Path:
    return state_dir() / "video-default.json"


def gallery_image_backup() -> Path:
    return state_dir() / "gallery-prev-mime.json"


def gallery_video_backup() -> Path:
    return state_dir() / "gallery-prev-video-mime.json"


def apps_dir() -> Path:
    return xdg_data_home() / "applications"


def mimeapps_path() -> Path:
    return xdg_config_home() / "mimeapps.list"


def config_json_path() -> Path:
    return xdg_config_home() / "illogical-impulse" / "config.json"


def atomic_write(path: Path, text: str, mode: int = 0o644) -> None:
    is_link = path.is_symlink()
    target = path.resolve(strict=False)
    if not is_link:
        target.parent.mkdir(parents=True, exist_ok=True)
    try:
        file_mode = stat.S_IMODE(target.stat().st_mode)
    except FileNotFoundError:
        file_mode = mode
    fd, tmp_name = tempfile.mkstemp(prefix=f".{target.name}.", dir=str(target.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp_name, file_mode)
        os.replace(tmp_name, target)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def snapshot_file(path: Path) -> tuple[bytes, int] | None:
    try:
        st = path.stat()
        return (path.read_bytes(), stat.S_IMODE(st.st_mode))
    except FileNotFoundError:
        return None


def restore_file(path: Path, snap: tuple[bytes, int] | None) -> None:
    if snap is None:
        try:
            path.unlink()
        except FileNotFoundError:
            pass
        return
    data, mode = snap
    target = path.resolve(strict=False)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{target.name}.", dir=str(target.parent))
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, target)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def load_json_dict(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def load_state() -> dict:
    raw = load_json_dict(state_file())
    prev = raw.get("previous")
    if not isinstance(prev, dict):
        prev = {}
    return {
        "previous": {str(k): str(v) for k, v in prev.items() if isinstance(k, str) and isinstance(v, str)},
        "openWith": bool(raw.get("openWith", False)),
        "importedGalleryBackup": bool(raw.get("importedGalleryBackup", False)),
    }


def save_state(state: dict) -> None:
    atomic_write(state_file(), json.dumps(state, indent=2, sort_keys=True) + "\n")


def import_gallery_backup_once(state: dict) -> bool:
    if state.get("importedGalleryBackup"):
        return False
    backup = gallery_video_backup()
    if not backup.is_file():
        return False
    data = load_json_dict(backup)
    prev = state["previous"]
    for mime, handler in data.items():
        if isinstance(mime, str) and isinstance(handler, str) and handler and handler not in OUR_IDS:
            prev.setdefault(mime, handler)
    state["importedGalleryBackup"] = True
    return True


def desktop_names() -> list[str]:
    raw = os.environ.get("XDG_CURRENT_DESKTOP", "")
    return [p.strip().lower() for p in raw.split(":") if p.strip()]


def mimeapps_search_order() -> list[Path]:
    desktops = desktop_names()
    files: list[Path] = []
    for cfg in xdg_config_dirs():
        for d in desktops:
            files.append(cfg / f"{d}-mimeapps.list")
        files.append(cfg / "mimeapps.list")
    for data in xdg_data_dirs():
        app_dir = data / "applications"
        for d in desktops:
            files.append(app_dir / f"{d}-mimeapps.list")
        files.append(app_dir / "mimeapps.list")
    return files


def desktop_file_path(desktop_id: str) -> Path | None:
    if not desktop_id or "/" in desktop_id or not desktop_id.endswith(".desktop"):
        return None
    for data in xdg_data_dirs():
        candidate = data / "applications" / desktop_id
        if candidate.is_file():
            return candidate
    return None


def parse_ini_sections(path: Path) -> dict[str, dict[str, list[str]]]:
    sections: dict[str, dict[str, list[str]]] = {}
    current = ""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return sections
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1].strip()
            sections.setdefault(current, {})
            continue
        if "=" not in line or not current:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        items = [p.strip() for p in val.split(";") if p.strip()]
        if items:
            sections[current][key] = items
    return sections


def load_mime_lookup_tables() -> tuple[list[dict[str, dict[str, list[str]]]], list[dict[str, list[str]]]]:
    mimeapps_data: list[dict[str, dict[str, list[str]]]] = []
    for path in mimeapps_search_order():
        if path.is_file():
            mimeapps_data.append(parse_ini_sections(path))

    caches: list[dict[str, list[str]]] = []
    for data in xdg_data_dirs():
        cache = data / "applications" / "mimeinfo.cache"
        if cache.is_file():
            parsed = parse_ini_sections(cache)
            caches.append(parsed.get("MIME Cache", {}))
    return mimeapps_data, caches


def query_default(mime: str, tables: tuple | None = None) -> str:
    if tables is None:
        tables = load_mime_lookup_tables()
    mimeapps_data, caches = tables

    # 1. Explicit [Default Applications] in XDG priority order.
    for sections in mimeapps_data:
        defaults = sections.get("Default Applications", {})
        for desktop_id in defaults.get(mime, ()):
            if desktop_file_path(desktop_id) is not None:
                return desktop_id

    # 2. Fallback to [Added Associations] and mimeinfo.cache, honoring [Removed Associations].
    removed: set[str] = set()
    for sections in mimeapps_data:
        added = sections.get("Added Associations", {})
        for desktop_id in added.get(mime, ()):
            if desktop_id not in removed and desktop_file_path(desktop_id) is not None:
                return desktop_id
        rem = sections.get("Removed Associations", {})
        removed.update(rem.get(mime, ()))

    for cache in caches:
        for desktop_id in cache.get(mime, ()):
            if desktop_id not in removed and desktop_file_path(desktop_id) is not None:
                return desktop_id

    return ""


def parse_desktop_entry(path: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    in_entry = False
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return result
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            in_entry = line == "[Desktop Entry]"
            continue
        if in_entry and "=" in line:
            k, v = line.split("=", 1)
            result.setdefault(k.strip(), v.strip())
    return result


def list_other_players() -> list[dict[str, str]]:
    seen: set[str] = set()
    players: list[dict[str, str]] = []
    for data in xdg_data_dirs():
        app_dir = data / "applications"
        if not app_dir.is_dir():
            continue
        try:
            entries = sorted(app_dir.iterdir(), key=lambda p: p.name)
        except OSError:
            continue
        for path in entries:
            if not path.name.endswith(".desktop") or path.name in seen:
                continue
            if not path.is_file():
                continue
            seen.add(path.name)
            if path.name in OUR_IDS:
                continue
            info = parse_desktop_entry(path)
            if info.get("Hidden", "").lower() == "true":
                continue
            if info.get("Type", "Application") != "Application":
                continue
            mimes = {m.strip() for m in info.get("MimeType", "").split(";") if m.strip()}
            if "video/mp4" not in mimes:
                continue
            name = info.get("Name") or path.name[:-8]
            players.append({"id": path.name, "name": name})
    players.sort(key=lambda p: (p["name"].lower(), p["id"].lower()))
    return players


def app_icon(key: str, fallback: str) -> str:
    cfg = load_json_dict(config_json_path())
    icons = cfg.get("appIcons")
    if isinstance(icons, dict):
        val = icons.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip()
    return fallback


def update_desktop_database() -> None:
    tool = shutil.which("update-desktop-database")
    if tool:
        subprocess.run([tool, str(apps_dir())], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def desktop_exec(script: Path, field: str) -> str:
    """Build the Exec line. Outside GNOME/KDE, xdg-open splits Exec on spaces and
    never strips quotes, so a quoted command is "not found" and the file goes to
    a web browser. Quote only the paths that the spec requires to be quoted."""
    path = str(script).replace("%", "%%")
    if not re.fullmatch(r"[\w@%+:,./-]+", path):
        # Two escaping levels: the quoted argument, then the desktop-file string.
        path = re.sub(r'(["`$\\])', r"\\\1", path).replace("\\", "\\\\")
        path = f'"{path}"'
    return f"Exec={path} {field}"


def write_video_desktop() -> None:
    icon = app_icon("video", "ii-video")
    content = (
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Name=ii Video\n"
        "GenericName=Video Player\n"
        "Comment=Play videos in ii Video\n"
        f"{desktop_exec(OPEN_VIDEO_SCRIPT, '%F')}\n"
        f"Icon={icon}\n"
        "Terminal=false\n"
        "NoDisplay=true\n"
        "StartupNotify=false\n"
        "StartupWMClass=ii-video\n"
        "Categories=AudioVideo;Video;Player;\n"
        f"MimeType={';'.join(VIDEO_MIMES)};\n"
    )
    atomic_write(apps_dir() / VIDEO_DESKTOP_ID, content, mode=0o644)
    update_desktop_database()


def write_gallery_desktop(include_images: bool, include_videos: bool) -> None:
    target = apps_dir() / GALLERY_DESKTOP_ID
    advertised: list[str] = []
    if include_images:
        advertised.extend(GALLERY_IMAGE_MIMES)
    if include_videos:
        advertised.extend(VIDEO_MIMES)
    if not advertised:
        try:
            target.unlink()
        except FileNotFoundError:
            pass
        update_desktop_database()
        return

    icon = app_icon("gallery", "ii-gallery")
    content = (
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Name=Gallery\n"
        "GenericName=Photo and Video Viewer\n"
        "Comment=View photos and videos in ii Gallery\n"
        f"{desktop_exec(OPEN_GALLERY_SCRIPT, '%f')}\n"
        f"Icon={icon}\n"
        "Terminal=false\n"
        "NoDisplay=true\n"
        "StartupNotify=false\n"
        "Categories=Graphics;Viewer;\n"
        f"MimeType={';'.join(advertised)};\n"
    )
    atomic_write(target, content, mode=0o644)
    update_desktop_database()


def update_mimeapps_defaults(updates: dict[str, str | None], strip_id: str | None = None) -> None:
    """Atomically update [Default Applications] preserving comments, order, and other sections."""
    path = mimeapps_path()
    if path.exists():
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    else:
        lines = []

    out: list[str] = []
    in_defaults = False
    seen_defaults_section = False
    applied: set[str] = set()

    def flush_missing() -> None:
        for mime, handler in updates.items():
            if mime not in applied and handler:
                out.append(f"{mime}={handler};")
                applied.add(mime)

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_defaults:
                flush_missing()
            in_defaults = stripped == "[Default Applications]"
            if in_defaults:
                seen_defaults_section = True
            out.append(line)
            continue

        if in_defaults and "=" in line and not stripped.startswith("#") and not stripped.startswith(";"):
            key, val = line.split("=", 1)
            mime = key.strip()
            if mime in updates:
                applied.add(mime)
                new_handler = updates[mime]
                if new_handler:
                    out.append(f"{mime}={new_handler};")
                elif strip_id:
                    parts = [p.strip() for p in val.split(";") if p.strip() and p.strip() != strip_id]
                    if parts:
                        out.append(f"{mime}={';'.join(parts)};")
                continue
        out.append(line)

    if in_defaults:
        flush_missing()
    elif not seen_defaults_section:
        if any(updates.values()):
            if out and out[-1].strip():
                out.append("")
            out.append("[Default Applications]")
            flush_missing()

    atomic_write(path, "\n".join(out) + ("\n" if out else ""))


def build_status() -> dict:
    tables = load_mime_lookup_tables()
    resolved = [query_default(m, tables) for m in CHECK_MIMES]
    current = resolved[0]
    video_default = all(r == VIDEO_DESKTOP_ID for r in resolved)
    gallery_default = all(r == GALLERY_DESKTOP_ID for r in resolved)
    if current == VIDEO_DESKTOP_ID:
        owner = "video"
    elif current == GALLERY_DESKTOP_ID:
        owner = "gallery"
    elif current:
        owner = "other"
    else:
        owner = "none"
    return {
        "ok": True,
        "current": current,
        "owner": owner,
        "video": {
            "isDefault": video_default,
            "desktopInstalled": (apps_dir() / VIDEO_DESKTOP_ID).is_file(),
        },
        "gallery": {
            "isDefault": gallery_default,
        },
        "players": list_other_players(),
    }


def cmd_enable(target: str) -> dict:
    if target not in ("video", "gallery"):
        raise ValueError("Expected video or gallery")
    desktop_id = VIDEO_DESKTOP_ID if target == "video" else GALLERY_DESKTOP_ID

    state = load_state()
    import_gallery_backup_once(state)
    tables = load_mime_lookup_tables()

    for mime in VIDEO_MIMES:
        cur = query_default(mime, tables)
        if cur and cur not in OUR_IDS:
            state["previous"][mime] = cur

    primary_path = apps_dir() / desktop_id
    prev_primary = snapshot_file(primary_path)
    if target == "video":
        write_video_desktop()
    else:
        write_gallery_desktop(gallery_image_backup().is_file(), True)

    updates = {mime: desktop_id for mime in VIDEO_MIMES}
    try:
        update_mimeapps_defaults(updates)
    except Exception:
        restore_file(primary_path, prev_primary)
        update_desktop_database()
        raise

    if target == "video" and (apps_dir() / GALLERY_DESKTOP_ID).is_file():
        write_gallery_desktop(gallery_image_backup().is_file(), False)
    save_state(state)
    return build_status()


def cmd_disable(target: str) -> dict:
    if target not in ("video", "gallery"):
        raise ValueError("Expected video or gallery")
    desktop_id = VIDEO_DESKTOP_ID if target == "video" else GALLERY_DESKTOP_ID

    state = load_state()
    import_gallery_backup_once(state)
    tables = load_mime_lookup_tables()

    updates: dict[str, str | None] = {}
    for mime in VIDEO_MIMES:
        cur = query_default(mime, tables)
        if cur != desktop_id:
            continue
        prev = state["previous"].get(mime, "")
        if prev and prev not in OUR_IDS and desktop_file_path(prev) is not None:
            updates[mime] = prev
        else:
            updates[mime] = None

    if updates:
        update_mimeapps_defaults(updates, strip_id=desktop_id)

    if target == "video" and not state.get("openWith"):
        try:
            (apps_dir() / VIDEO_DESKTOP_ID).unlink()
        except FileNotFoundError:
            pass
        update_desktop_database()
    elif target == "gallery":
        try:
            gallery_video_backup().unlink()
        except FileNotFoundError:
            pass
        write_gallery_desktop(gallery_image_backup().is_file(), False)

    save_state(state)
    return build_status()


def cmd_set(desktop_id: str) -> dict:
    if desktop_id == VIDEO_DESKTOP_ID:
        return cmd_enable("video")
    if desktop_id == GALLERY_DESKTOP_ID:
        return cmd_enable("gallery")
    if desktop_file_path(desktop_id) is None:
        raise ValueError(f"Desktop entry not installed: {desktop_id}")

    state = load_state()
    import_gallery_backup_once(state)
    for mime in VIDEO_MIMES:
        state["previous"][mime] = desktop_id

    updates = {mime: desktop_id for mime in VIDEO_MIMES}
    update_mimeapps_defaults(updates)
    save_state(state)
    return build_status()


def cmd_install_entry() -> dict:
    state = load_state()
    import_gallery_backup_once(state)
    write_video_desktop()
    state["openWith"] = True
    save_state(state)
    return build_status()


def cmd_remove_entry() -> dict:
    state = load_state()
    import_gallery_backup_once(state)
    state["openWith"] = False
    status = build_status()
    if not status["video"]["isDefault"]:
        try:
            (apps_dir() / VIDEO_DESKTOP_ID).unlink()
        except FileNotFoundError:
            pass
        update_desktop_database()
    save_state(state)
    return build_status()


def cmd_refresh() -> dict:
    state = load_state()
    status = build_status()
    if status["video"]["isDefault"] or state.get("openWith") or (apps_dir() / VIDEO_DESKTOP_ID).is_file():
        write_video_desktop()
    has_images = gallery_image_backup().is_file()
    has_videos = status["gallery"]["isDefault"]
    if has_images or has_videos or (apps_dir() / GALLERY_DESKTOP_ID).is_file():
        write_gallery_desktop(has_images, has_videos)
    return build_status()


def cmd_repair() -> dict:
    """Fix the Exec line of entries written by older versions, which quoted it.
    Touches nothing else: no defaults change and no entry is created or removed."""
    repaired = []
    for desktop_id, script, field in (
        (VIDEO_DESKTOP_ID, OPEN_VIDEO_SCRIPT, "%F"),
        (GALLERY_DESKTOP_ID, OPEN_GALLERY_SCRIPT, "%f"),
    ):
        path = apps_dir() / desktop_id
        if not path.is_file():
            continue
        old = path.read_text(encoding="utf-8")
        line = desktop_exec(script, field)
        new = re.sub(r'^Exec=".*$', lambda _: line, old, flags=re.MULTILINE)
        if new != old:
            atomic_write(path, new, mode=0o644)
            repaired.append(desktop_id)
    if repaired:
        update_desktop_database()
    return {"ok": True, "repaired": repaired}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "status"
    try:
        if cmd == "status":
            result = build_status()
        elif cmd == "enable":
            result = cmd_enable(argv[2] if len(argv) > 2 else "")
        elif cmd == "disable":
            result = cmd_disable(argv[2] if len(argv) > 2 else "")
        elif cmd == "set":
            result = cmd_set(argv[2] if len(argv) > 2 else "")
        elif cmd == "install-entry":
            result = cmd_install_entry()
        elif cmd == "remove-entry":
            result = cmd_remove_entry()
        elif cmd == "refresh":
            result = cmd_refresh()
        elif cmd == "repair":
            result = cmd_repair()
        else:
            print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
            return 1
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1

    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
