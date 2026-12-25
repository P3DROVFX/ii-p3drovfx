#!/usr/bin/env python3
"""Manage and resolve desktop files, folders and application entries in ~/Desktop."""
import json
import os
from pathlib import Path
import shutil
import sys
from urllib.parse import unquote, urlsplit

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GioUnix", "2.0")
from gi.repository import Gio, GioUnix, GLib


def icon_string(icon, fallback):
    if icon is None:
        return fallback
    names = getattr(icon, "get_names", None)
    if callable(names):
        try:
            first = names()[0]
        except (IndexError, TypeError):
            first = None
        if first:
            return first
    text = str(icon)
    return text.split(":")[0] if text else fallback


APPIMAGE_ICON_CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "ii" / "desktop-icons"
APPIMAGE_ICON_MAX_BYTES = 4 * 1024 * 1024


def appimage_squashfs_offset(path: Path):
    # A type 2 AppImage is an ELF runtime with the squashfs image appended
    # right after the section header table, the offset `--appimage-offset`
    # prints. Read from the headers so the file is never run.
    with path.open("rb") as f:
        head = f.read(64)
        if len(head) < 64 or head[:4] != b"\x7fELF" or head[8:11] != b"AI\x02":
            return None
        endian = "little" if head[5] == 1 else "big"
        field = lambda start, end: int.from_bytes(head[start:end], endian)
        if head[4] == 2:  # ELF64
            offset = field(0x28, 0x30) + field(0x3A, 0x3C) * field(0x3C, 0x3E)
        else:
            offset = field(0x20, 0x24) + field(0x2E, 0x30) * field(0x30, 0x32)
        f.seek(offset)
        return offset if f.read(4) == b"hsqs" else None


def appimage_icon(path: Path):
    """The icon an AppImage carries (its `.DirIcon`), extracted once into the
    cache. None when it cannot be read: the mime icon stands in."""
    unsquashfs = shutil.which("unsquashfs")
    if not unsquashfs:
        return None
    import hashlib
    import subprocess
    stat = path.stat()
    key = hashlib.sha1(str(path).encode()).hexdigest()
    stamp = f"{key}-{stat.st_mtime_ns}-{stat.st_size}"
    for ext in (".png", ".svg"):
        cached = APPIMAGE_ICON_CACHE / (stamp + ext)
        if cached.is_file():
            return str(cached)
    try:
        offset = appimage_squashfs_offset(path)
        if offset is None:
            return None
        # `-cat` follows .DirIcon's usual symlink to the real icon.
        data = subprocess.run([unsquashfs, "-o", str(offset), "-cat", str(path), ".DirIcon"],
                              capture_output=True, timeout=5, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    if not data or len(data) > APPIMAGE_ICON_MAX_BYTES:
        return None
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        ext = ".png"
    elif b"<svg" in data[:1024]:
        ext = ".svg"
    else:
        return None
    APPIMAGE_ICON_CACHE.mkdir(parents=True, exist_ok=True)
    # The AppImage changed (or moved back): its older extractions go.
    for stale in APPIMAGE_ICON_CACHE.glob(key + "-*"):
        stale.unlink(missing_ok=True)
    target = APPIMAGE_ICON_CACHE / (stamp + ext)
    partial = target.with_name(target.name + ".part")
    partial.write_bytes(data)
    partial.replace(target)
    return str(target)


THUMBNAIL_ROOT = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "thumbnails"
PREVIEW_IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".svg"}
PREVIEW_IMAGE_MAX_BYTES = 16 * 1024 * 1024
PREVIEW_MAX = 4
PREVIEW_SCAN_LIMIT = 2000


def cached_thumbnail(path: Path):
    """The freedesktop thumbnail a file manager already made for `path`
    (Dolphin, Nautilus...), when it is at least as new as the file."""
    import hashlib
    uri = Gio.File.new_for_path(str(path)).get_uri()
    name = hashlib.md5(uri.encode()).hexdigest() + ".png"
    mtime = path.stat().st_mtime
    for size in ("x-large", "large", "normal"):
        thumb = THUMBNAIL_ROOT / size / name
        try:
            if thumb.stat().st_mtime >= mtime:
                return str(thumb)
        except OSError:
            continue
    return None


def folder_previews(path: Path):
    """Up to four images for a folder's icon, like Dolphin's folder
    thumbnails: from its top level, in name order, the files that have a
    picture - a cached thumbnail, a small image, an AppImage's own icon."""
    import itertools
    previews = []
    try:
        with os.scandir(path) as it:
            names = sorted((e.name for e in itertools.islice(it, PREVIEW_SCAN_LIMIT)
                            if not e.name.startswith(".")), key=str.lower)
    except OSError:
        return previews
    for name in names:
        child = path / name
        try:
            if not child.is_file():
                continue
            real = child.resolve()
            picture = cached_thumbnail(real)
            if not picture and real.suffix.lower() in PREVIEW_IMAGE_SUFFIXES \
                    and real.stat().st_size <= PREVIEW_IMAGE_MAX_BYTES:
                picture = str(real)
            if not picture and real.suffix.lower() == ".appimage":
                picture = appimage_icon(real)
        except OSError:
            continue
        if picture:
            previews.append(picture)
            if len(previews) == PREVIEW_MAX:
                break
    return previews


def child_count(path: Path, cap=2):
    """How many visible entries a folder holds, counted up to `cap`: the
    folder art only tells an empty folder, one sheet and a stack apart."""
    count = 0
    try:
        with os.scandir(path) as it:
            for entry in it:
                if not entry.name.startswith("."):
                    count += 1
                    if count >= cap:
                        break
    except OSError:
        pass
    return count


def resolve_path(path: Path):
    # Everything up to the last component is resolved, the last is not: a
    # link on the desktop stays the link, so rename and trash act on it and
    # never on the folder it points to. Type and icon still follow it.
    path = Path(os.path.normpath(path))
    path = path.parent.resolve() / path.name
    item = describe_path(path)
    # Dropped files and folders are links: the icon wears a shortcut arrow.
    if path.is_symlink():
        item["link"] = True
    return item


SHELL_APPS = {
    "gallery": {"name": "Gallery", "icon": "material:photo_library", "exec": "qs -c ii ipc call gallery open"},
    "video": {"name": "Video", "icon": "material:movie", "exec": "qs -c ii ipc call video open"},
    "clock": {"name": "Clock", "icon": "material:alarm", "exec": "qs -c ii ipc call clock open"},
    "notes": {"name": "Notes", "icon": "material:note_stack", "exec": "qs -c ii ipc call notes open"},
    "easyeffects": {"name": "EasyEffects", "icon": "material:graphic_eq", "exec": "qs -c ii ipc call easyEffects open"},
    "email": {"name": "Email", "icon": "material:mail", "exec": "qs -c ii ipc call email open"},
    "calendar": {"name": "Calendar", "icon": "material:calendar_month", "exec": "qs -c ii ipc call calendar open"},
    "usage": {"name": "App Usage", "icon": "material:bar_chart", "exec": "qs -c ii ipc call usage open"},
    "modes": {"name": "Modes & Routines", "icon": "material:auto_mode", "exec": "qs -c ii ipc call modes open"},
}


def _read_desktop_kv(path: Path):
    meta = {}
    try:
        for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or line.startswith("["):
                continue
            if "=" in line:
                k, v = line.split("=", 1)
                meta.setdefault(k.strip(), v.strip())
    except OSError:
        pass
    return meta


def describe_path(path: Path):
    if path.is_dir():
        return {
            "id": "directory:" + str(path),
            "type": "directory",
            "path": str(path),
            "name": path.name or str(path),
            "fileName": path.name,
            "icon": "folder",
            "previews": folder_previews(path),
            "children": child_count(path),
            "modified": int(path.stat().st_mtime * 1000) if path.exists() else 0
        }
    if not path.is_file():
        raise ValueError("Not a local file or directory: " + str(path))
    if path.suffix == ".desktop":
        entry = GioUnix.DesktopAppInfo.new_from_filename(str(path))
        kv = _read_desktop_kv(path)
        display_name = (entry.get_display_name() if entry else None) or (entry.get_name() if entry else None) or kv.get("Name") or path.stem
        raw_icon = kv.get("Icon", "")
        if raw_icon.startswith("material:"):
            icon = raw_icon
        else:
            icon = icon_string(entry.get_icon() if entry else None, "application-x-executable")
        item = {
            "id": "desktop:" + str(path),
            "type": "app",
            "path": str(path),
            "name": display_name,
            "fileName": path.name,
            "icon": icon,
            "modified": int(path.stat().st_mtime * 1000) if path.exists() else 0
        }
        shell_action = kv.get("X-II-Shell-Action", "").strip()
        if shell_action:
            item["shellAction"] = shell_action
        return item
    content_type = Gio.content_type_guess(str(path), None)[0]
    icon = appimage_icon(path) if content_type == "application/vnd.appimage" else None
    item = {
        "id": "file:" + str(path),
        "type": "file",
        "path": str(path),
        "name": path.name or str(path),
        "fileName": path.name,
        "icon": icon or icon_string(Gio.content_type_get_icon(content_type), "text-x-generic"),
        "modified": int(path.stat().st_mtime * 1000) if path.exists() else 0
    }
    if not icon:
        picture = file_picture(path)
        if picture:
            item["thumbnail"] = picture
    return item


def file_picture(path: Path):
    """What a file manager draws for a file instead of its type icon: the
    cached freedesktop thumbnail, or a small image itself. Never made here,
    so a scan stays a few stats per file; `thumbnails` makes the missing."""
    try:
        real = path.resolve()
        picture = cached_thumbnail(real)
        if not picture and real.suffix.lower() in PREVIEW_IMAGE_SUFFIXES \
                and real.stat().st_size <= PREVIEW_IMAGE_MAX_BYTES:
            picture = str(real)
        return picture
    except OSError:
        return None


THUMBNAIL_SIZE = ("large", 256)
THUMBNAIL_TIMEOUT = 20
THUMBNAIL_LIMIT = 64
# Spec'd per-program failure cache: a file no thumbnailer can read is not
# retried on every scan, only once it changes.
THUMBNAIL_FAIL_DIR = THUMBNAIL_ROOT / "fail" / "ii-desktop"


def system_thumbnailers():
    """The installed freedesktop thumbnailers (what Nautilus runs), as
    (mime types, Exec) pairs; the user's own come first."""
    dirs = [Path(GLib.get_user_data_dir())] + [Path(d) for d in GLib.get_system_data_dirs()]
    found, seen = [], set()
    for base in dirs:
        folder = base / "thumbnailers"
        try:
            files = sorted(folder.glob("*.thumbnailer"))
        except OSError:
            continue
        for f in files:
            if f.name in seen:
                continue
            seen.add(f.name)
            key = GLib.KeyFile()
            try:
                key.load_from_file(str(f), GLib.KeyFileFlags.NONE)
                exec_line = key.get_string("Thumbnailer Entry", "Exec")
                mimes = [m for m in key.get_string_list("Thumbnailer Entry", "MimeType") if m]
            except GLib.Error:
                continue
            if exec_line and mimes:
                found.append((mimes, exec_line))
    return found


def thumbnailer_for(mime: str, thumbnailers):
    for mimes, exec_line in thumbnailers:
        if mime in mimes:
            return exec_line
    for mimes, exec_line in thumbnailers:
        if any(Gio.content_type_is_a(mime, m) for m in mimes):
            return exec_line
    return None


def tag_thumbnail(png: Path, uri: str, mtime: float):
    """Thumb::URI and Thumb::MTime, which file managers check before they
    trust a thumbnail; without Pillow the file is still a valid picture."""
    try:
        from PIL import Image, PngImagePlugin
    except ImportError:
        return
    try:
        with Image.open(png) as image:
            image.load()
            info = PngImagePlugin.PngInfo()
            info.add_text("Thumb::URI", uri)
            info.add_text("Thumb::MTime", str(int(mtime)))
            image.save(png, "PNG", pnginfo=info)
    except Exception:
        pass


def make_thumbnail(real: Path, thumbnailers):
    import hashlib
    import shlex
    import subprocess
    gfile = Gio.File.new_for_path(str(real))
    uri = gfile.get_uri()
    digest = hashlib.md5(uri.encode()).hexdigest()
    mtime = real.stat().st_mtime
    failed = THUMBNAIL_FAIL_DIR / (digest + ".png")
    try:
        if failed.stat().st_mtime >= mtime:
            return None
    except OSError:
        pass
    try:
        info = gfile.query_info("standard::content-type", Gio.FileQueryInfoFlags.NONE, None)
        mime = Gio.content_type_get_mime_type(info.get_content_type()) or ""
    except GLib.Error:
        mime = ""
    exec_line = thumbnailer_for(mime, thumbnailers) if mime else None
    if not exec_line:
        return None
    name, size = THUMBNAIL_SIZE
    folder = THUMBNAIL_ROOT / name
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / (digest + ".png")
    partial = folder / f"{digest}.ii-{os.getpid()}.png"
    fields = {"%u": uri, "%i": str(real), "%o": str(partial), "%s": str(size), "%%": "%"}
    argv = []
    for word in shlex.split(exec_line):
        for field, value in fields.items():
            word = word.replace(field, value)
        argv.append(word)
    ok = False
    try:
        result = subprocess.run(["nice", "-n", "15"] + argv, stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                timeout=THUMBNAIL_TIMEOUT)
        ok = result.returncode == 0 and partial.is_file() and partial.stat().st_size > 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    if not ok:
        partial.unlink(missing_ok=True)
        THUMBNAIL_FAIL_DIR.mkdir(parents=True, exist_ok=True)
        failed.touch()
        return None
    tag_thumbnail(partial, uri, mtime)
    partial.replace(target)
    return str(target)


def cmd_thumbnails(desktop_dir: str):
    """Make the thumbnails the desktop's files lack, with the system's own
    thumbnailers into the shared cache, so Nautilus and Dolphin reuse them.
    Reports desktop path → thumbnail for the ones it made."""
    p = Path(desktop_dir).expanduser().resolve()
    made, errors = {}, []
    thumbnailers = None
    try:
        entries = sorted(p.iterdir(), key=lambda x: x.name.lower())
    except OSError as e:
        return {"thumbnails": made, "errors": [str(e)]}
    budget = THUMBNAIL_LIMIT
    for entry in entries:
        if budget <= 0:
            break
        if entry.name.startswith(".") or entry.suffix in (".desktop", ".part", ".crdownload"):
            continue
        try:
            if not entry.is_file() or file_picture(entry):
                continue
            real = entry.resolve()
            if real.suffix.lower() == ".appimage":
                continue
            if thumbnailers is None:
                thumbnailers = system_thumbnailers()
            budget -= 1
            picture = make_thumbnail(real, thumbnailers)
            if picture:
                made[str(p / entry.name)] = picture
        except OSError as e:
            errors.append(f"{entry.name}: {e}")
    return {"thumbnails": made, "errors": errors}


def resolve_uri_or_path(value):
    uri = urlsplit(value)
    if uri.scheme:
        if uri.scheme != "file" or uri.netloc not in ("", "localhost"):
            raise ValueError("Only local files and folders are supported")
        path = Path(unquote(uri.path))
    else:
        path = Path(value)
    if not path.is_absolute():
        raise ValueError("An absolute path is required")
    return resolve_path(path)


def cmd_scan(desktop_dir: str):
    p = Path(desktop_dir).expanduser().resolve()
    p.mkdir(parents=True, exist_ok=True)
    items = []
    errors = []
    try:
        entries = sorted(p.iterdir(), key=lambda x: x.name.lower())
    except Exception as e:
        return {"items": [], "errors": [str(e)]}

    for entry in entries:
        if entry.name.startswith(".") or entry.name.endswith("~") or entry.name.endswith(".part") or entry.name.endswith(".crdownload"):
            continue
        try:
            items.append(resolve_path(entry))
        except Exception as e:
            errors.append(f"{entry.name}: {e}")
    return {"items": items, "errors": errors}


def cmd_create_folder(desktop_dir: str, name: str = ""):
    p = Path(desktop_dir).expanduser().resolve()
    p.mkdir(parents=True, exist_ok=True)
    base_name = name.strip() or "New Folder"
    target = p / base_name
    counter = 2
    while target.exists():
        target = p / f"{base_name} ({counter})"
        counter += 1
    target.mkdir(parents=True, exist_ok=True)
    return {"success": True, "item": resolve_path(target)}


def cmd_create_file(desktop_dir: str, name: str = ""):
    p = Path(desktop_dir).expanduser().resolve()
    p.mkdir(parents=True, exist_ok=True)
    base_name = name.strip() or "New Document.txt"
    stem = Path(base_name).stem
    suffix = Path(base_name).suffix or ".txt"
    target = p / f"{stem}{suffix}"
    counter = 2
    while target.exists():
        target = p / f"{stem} ({counter}){suffix}"
        counter += 1
    target.touch()
    return {"success": True, "item": resolve_path(target)}


def cmd_create_app(desktop_dir: str, app_id_or_path: str):
    p = Path(desktop_dir).expanduser().resolve()
    p.mkdir(parents=True, exist_ok=True)
    src_path = Path(app_id_or_path).expanduser()

    if src_path.exists() and src_path.is_file() and src_path.suffix == ".desktop":
        target = p / src_path.name
        counter = 2
        while target.exists():
            target = p / f"{src_path.stem} ({counter}).desktop"
            counter += 1
        shutil.copy2(src_path, target)
        try:
            target.chmod(0o755)
        except Exception:
            pass
        return {"success": True, "item": resolve_path(target)}

    app_id = app_id_or_path.strip()

    # Shell built-in apps (e.g. "shell:gallery", "shell:clock")
    if app_id.lower().startswith("shell:"):
        shell_id = app_id[6:].strip()
        info = SHELL_APPS.get(shell_id.lower()) or {
            "name": shell_id.replace("-", " ").title(),
            "icon": "material:apps",
            "exec": f"qs -c ii ipc call {shell_id} open"
        }
        base_name = f"ii-{shell_id}"
        target = p / f"{base_name}.desktop"
        counter = 2
        while target.exists():
            target = p / f"{base_name} ({counter}).desktop"
            counter += 1
        content = f"""[Desktop Entry]
Type=Application
Name={info['name']}
Exec={info['exec']}
Icon={info['icon']}
Terminal=false
X-II-Shell-Action={shell_id}
"""
        target.write_text(content, encoding="utf-8")
        try:
            target.chmod(0o755)
        except Exception:
            pass
        return {"success": True, "item": resolve_path(target)}

    app_id_with_ext = app_id if app_id.endswith(".desktop") else (app_id + ".desktop")

    found_file = None
    try:
        entry = GioUnix.DesktopAppInfo.new(app_id_with_ext) or GioUnix.DesktopAppInfo.new(app_id)
        if entry and entry.get_filename():
            cand = Path(entry.get_filename())
            if cand.exists():
                found_file = cand
    except Exception:
        pass

    if not found_file:
        for search_dir in [
            Path.home() / ".local/share/applications",
            Path("/usr/local/share/applications"),
            Path("/usr/share/applications"),
            Path("/var/lib/flatpak/exports/share/applications"),
            Path.home() / ".local/share/flatpak/exports/share/applications"
        ]:
            cand = search_dir / app_id_with_ext
            if cand.exists():
                found_file = cand
                break

    if found_file and found_file.exists():
        target = p / found_file.name
        counter = 2
        while target.exists():
            target = p / f"{found_file.stem} ({counter}).desktop"
            counter += 1
        shutil.copy2(found_file, target)
        try:
            target.chmod(0o755)
        except Exception:
            pass
        return {"success": True, "item": resolve_path(target)}

    # Fallback: synthesize a .desktop launcher
    clean_name = app_id.replace(".desktop", "").replace("-", " ").title()
    target = p / app_id_with_ext
    counter = 2
    while target.exists():
        target = p / f"{app_id.replace('.desktop', '')} ({counter}).desktop"
        counter += 1
    content = f"""[Desktop Entry]
Type=Application
Name={clean_name}
Exec={app_id.replace('.desktop', '')}
Icon=application-x-executable
Terminal=false
"""
    target.write_text(content, encoding="utf-8")
    try:
        target.chmod(0o755)
    except Exception:
        pass
    return {"success": True, "item": resolve_path(target)}


def cmd_rename(desktop_dir: str, item_id_or_path: str, new_name: str):
    p = Path(desktop_dir).expanduser().resolve()
    raw = item_id_or_path
    for prefix in ("directory:", "file:", "desktop:"):
        if raw.startswith(prefix):
            raw = raw[len(prefix):]
            break

    src = Path(raw)
    if not src.is_absolute():
        src = p / src
    if not src.exists():
        src = p / Path(raw).name

    if not src.exists():
        return {"success": False, "error": f"Path not found: {raw}"}

    new_name_clean = new_name.strip()
    if not new_name_clean:
        return {"success": False, "error": "New name cannot be empty"}

    if src.suffix == ".desktop":
        target_name = new_name_clean if new_name_clean.endswith(".desktop") else (new_name_clean + ".desktop")
        dst = src.parent / target_name
        if dst != src:
            os.rename(src, dst)
        try:
            # A linked launcher keeps its target's Name=: the rename is the link's.
            if dst.is_symlink():
                raise OSError("linked launcher")
            display_name = new_name_clean[:-8] if new_name_clean.endswith(".desktop") else new_name_clean
            lines = dst.read_text(encoding="utf-8").splitlines()
            updated = False
            new_lines = []
            for line in lines:
                if line.startswith("Name=") and not updated:
                    new_lines.append(f"Name={display_name}")
                    updated = True
                else:
                    new_lines.append(line)
            if updated:
                dst.write_text("\n".join(new_lines) + "\n", encoding="utf-8")
        except Exception:
            pass
        return {"success": True, "oldPath": str(src), "newPath": str(dst), "item": resolve_path(dst)}
    else:
        dst = src.parent / new_name_clean
        os.rename(src, dst)
        return {"success": True, "oldPath": str(src), "newPath": str(dst), "item": resolve_path(dst)}


def cmd_trash(item_id_or_path: str):
    raw = item_id_or_path
    for prefix in ("directory:", "file:", "desktop:"):
        if raw.startswith(prefix):
            raw = raw[len(prefix):]
            break

    src = Path(raw)
    if not src.exists() and not src.is_symlink():
        return {"success": True, "path": str(src), "note": "Path already gone"}

    try:
        gfile = Gio.File.new_for_path(str(src))
        gfile.trash(None)
        return {"success": True, "path": str(src), "trashed": True}
    except Exception as e:
        try:
            # A link goes alone: is_dir() follows it, and rmtree must never
            # reach the folder it points to.
            if src.is_symlink():
                src.unlink()
            elif src.is_dir():
                shutil.rmtree(src)
            else:
                src.unlink()
            return {"success": True, "path": str(src), "trashed": False}
        except Exception as del_err:
            return {"success": False, "error": f"{e}; delete fallback: {del_err}"}


def notify(summary: str, body: str = ""):
    notifier = shutil.which("notify-send")
    if notifier:
        import subprocess
        subprocess.run([notifier, "-a", "Desktop", "-i", "folder", summary, body],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, check=False)


def cmd_copy_to_desktop(desktop_dir: str, json_urls: str, mode: str = "link"):
    """Bring files and folders onto the desktop: "link" (a symlink, what a
    drop and Paste do), "copy" or "move"."""
    p = Path(desktop_dir).expanduser().resolve()
    p.mkdir(parents=True, exist_ok=True)
    try:
        urls = json.loads(json_urls)
    except Exception as e:
        return {"items": [], "errors": [f"Invalid JSON: {e}"]}

    items = []
    errors = []
    for value in urls:
        try:
            uri = urlsplit(value)
            if uri.scheme:
                if uri.scheme != "file" or uri.netloc not in ("", "localhost"):
                    errors.append(f"{value}: Only local files supported")
                    continue
                src = Path(unquote(uri.path))
            else:
                src = Path(value)

            # Already in the desktop directory (a link there included): only
            # placed. Checked before following links, or dragging a desktop
            # link back onto the desktop would link it a second time.
            lexical = Path(os.path.normpath(src))
            if lexical.parent.resolve() == p and (lexical.exists() or lexical.is_symlink()):
                items.append(resolve_path(lexical))
                continue

            src = src.resolve()
            if not src.exists():
                errors.append(f"{value}: File does not exist")
                continue

            if src.parent == p:
                items.append(resolve_path(src))
                continue

            # A folder that holds the desktop would copy into itself forever.
            if mode != "link" and src.is_dir() and p.is_relative_to(src):
                errors.append(f"{value}: Cannot {mode} a folder into itself")
                continue

            dst = p / src.name
            counter = 2
            while dst.exists() or dst.is_symlink():
                stem = src.stem if src.is_file() else src.name
                suffix = src.suffix if src.is_file() else ""
                dst = p / f"{stem} ({counter}){suffix}"
                counter += 1

            if mode == "link":
                dst.symlink_to(src)
            elif mode == "move":
                # A rename on the same filesystem; a copy and delete across.
                shutil.move(str(src), str(dst))
            elif src.is_dir():
                # Runs in the background with nothing on the desktop until it
                # ends, so a folder copy says when it starts and when it ends.
                notify(f"Copying “{src.name}” to the desktop", str(src))
                try:
                    shutil.copytree(src, dst, symlinks=True)
                except Exception:
                    notify(f"Could not copy “{src.name}” to the desktop", "The partial copy was left in place.")
                    raise
                notify(f"Copied “{src.name}” to the desktop", str(dst))
            else:
                shutil.copy2(src, dst)
                if dst.suffix == ".desktop":
                    try:
                        dst.chmod(0o755)
                    except Exception:
                        pass
            items.append(resolve_path(dst))
        except Exception as e:
            errors.append(f"{value}: {e}")

    return {"items": items, "errors": errors}


def cmd_resolve(json_urls: str):
    items, errors, seen = [], [], set()
    try:
        urls = json.loads(json_urls)
    except Exception as e:
        return {"items": [], "errors": [f"Invalid JSON: {e}"]}

    for value in urls:
        try:
            item = resolve_uri_or_path(value)
            if item["id"] not in seen:
                seen.add(item["id"])
                items.append(item)
        except (ValueError, OSError) as error:
            errors.append(f"{value}: {error}")
    return {"items": items, "errors": errors}


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No arguments provided"}))
        sys.exit(1)

    cmd = sys.argv[1]
    if cmd == "scan":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        print(json.dumps(cmd_scan(desktop_dir), ensure_ascii=False))
    elif cmd == "create-folder":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        name = sys.argv[3] if len(sys.argv) > 3 else ""
        print(json.dumps(cmd_create_folder(desktop_dir, name), ensure_ascii=False))
    elif cmd == "create-file":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        name = sys.argv[3] if len(sys.argv) > 3 else ""
        print(json.dumps(cmd_create_file(desktop_dir, name), ensure_ascii=False))
    elif cmd == "create-app":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        app = sys.argv[3] if len(sys.argv) > 3 else ""
        print(json.dumps(cmd_create_app(desktop_dir, app), ensure_ascii=False))
    elif cmd == "rename":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        item = sys.argv[3] if len(sys.argv) > 3 else ""
        new_name = sys.argv[4] if len(sys.argv) > 4 else ""
        print(json.dumps(cmd_rename(desktop_dir, item, new_name), ensure_ascii=False))
    elif cmd == "trash":
        item = sys.argv[2] if len(sys.argv) > 2 else ""
        print(json.dumps(cmd_trash(item), ensure_ascii=False))
    elif cmd == "copy-to-desktop":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        urls = sys.argv[3] if len(sys.argv) > 3 else "[]"
        mode = sys.argv[4] if len(sys.argv) > 4 else "link"
        if mode not in ("copy", "link", "move"):
            print(json.dumps({"items": [], "errors": [f"Unknown mode: {mode}"]}))
            return
        print(json.dumps(cmd_copy_to_desktop(desktop_dir, urls, mode), ensure_ascii=False))
    elif cmd == "thumbnails":
        desktop_dir = sys.argv[2] if len(sys.argv) > 2 else "~/Desktop"
        print(json.dumps(cmd_thumbnails(desktop_dir), ensure_ascii=False))
    elif cmd == "resolve":
        urls = sys.argv[2] if len(sys.argv) > 2 else "[]"
        print(json.dumps(cmd_resolve(urls), ensure_ascii=False))
    else:
        # Fallback to legacy array resolution if first argument is a JSON array
        print(json.dumps(cmd_resolve(cmd), ensure_ascii=False))


if __name__ == "__main__":
    main()
