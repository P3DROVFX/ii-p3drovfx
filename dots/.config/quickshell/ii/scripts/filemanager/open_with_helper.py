#!/usr/bin/env python3
"""One-shot XDG MIME "Open With" discovery & launcher helper for the ii File Manager.

Subcommands (JSON stdout, exit 0 on ok / 1 on error):
  --action list   --path <filePath>
  --action launch --app-id <desktopId> --paths-json <jsonArray> [--set-default 0|1] [--mime <mime>]
"""

from __future__ import annotations

import argparse
import configparser
import json
import mimetypes
import os
import shutil
import subprocess
import sys
from pathlib import Path

try:
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio
    HAS_GIO = True
except Exception:
    HAS_GIO = False


SCRIPTS = Path(__file__).resolve().parents[1]
# The shell's own apps that open files. They are offered whether their desktop entry is there or
# not (it is only written when one is made a default app) and whether it is hidden or not.
SHELL_APPS = {
    "texteditor": {"name": "ii Text Editor", "description": "Markdown and plain text", "run": "texteditor/launch.sh",
                   "mimes": ("text/", "application/json", "application/xml", "application/x-shellscript", "application/javascript", "application/toml", "application/yaml", "application/x-yaml")},
    "gallery": {"name": "ii Gallery", "description": "Photos", "run": "gallery/open_in_gallery.sh", "mimes": ("image/",)},
    "video": {"name": "ii Video", "description": "Video player", "run": "video/open_in_video.sh", "mimes": ("video/",)},
    "music": {"name": "ii Music", "description": "Music player", "run": "ytmusic/open_in_music.sh", "mimes": ("audio/",)},
}


def _app_icon(key: str) -> str:
    """The icon the user chose for a shell app, else the one of the shell."""
    conf = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "illogical-impulse/config.json"
    try:
        chosen = str((json.loads(conf.read_text(encoding="utf-8")).get("appIcons") or {}).get(key) or "").strip()
    except (OSError, ValueError, AttributeError):
        chosen = ""
    drawn = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / f"quickshell/user/generated/apps/ii-{key}.svg"
    return chosen or (str(drawn) if drawn.is_file() else f"ii-{key}")


def _with_shell_apps(mime: str, rec: list[dict], other: list[dict], default_id: str) -> tuple[list[dict], list[dict]]:
    """Puts the shell's apps in: first among the others, or among the recommended for what they open."""
    fits, rest = [], []
    for key, app in SHELL_APPS.items():
        if not (SCRIPTS / app["run"]).is_file():
            continue
        aid = f"ii-{key}.desktop"
        good = mime.startswith(app["mimes"])
        item = {"id": aid, "name": app["name"], "description": app["description"], "icon": _app_icon(key),
                "isDefault": aid == default_id, "recommended": good or aid == default_id}
        (fits if item["recommended"] else rest).append(item)
    ours = {f"ii-{key}.desktop" for key in SHELL_APPS}
    rec = [a for a in rec if a["id"] not in ours]
    other = [a for a in other if a["id"] not in ours]
    first = [a for a in fits + rec if a["isDefault"]]
    return first + [a for a in fits + rec if not a["isDefault"]], rest + other


def _default_id(mime: str) -> str:
    try:
        return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True, timeout=3).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def _ensure_entry(key: str) -> None:
    """A default app needs a desktop entry. The app's own installer writes a fuller one over it."""
    entry = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / f"applications/ii-{key}.desktop"
    if entry.is_file():
        return
    app = SHELL_APPS[key]
    path = str(SCRIPTS / app["run"]).replace("%", "%%")
    entry.parent.mkdir(parents=True, exist_ok=True)
    entry.write_text(
        f"[Desktop Entry]\nType=Application\nName={app['name']}\nComment={app['description']}\n"
        f"Exec={path if ' ' not in path else chr(34) + path + chr(34)} {'%f' if key == 'gallery' else '%F'}\n"
        f"Icon=ii-{key}\nTerminal=false\nNoDisplay=true\n", encoding="utf-8")


def emit(obj: dict, rc: int = 0) -> int:
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    return rc


def _icon_to_str(icon) -> str:
    if not icon:
        return ""
    try:
        s = icon.to_string() or ""
        return str(s).strip()
    except Exception:
        return ""


def _detect_mime(path: str) -> tuple[str, str]:
    """Return (mime_type, human_description) for a file path."""
    mime = ""
    desc = ""
    if HAS_GIO:
        try:
            gfile = Gio.File.new_for_path(path)
            if os.path.exists(path):
                info = gfile.query_info("standard::content-type,standard::fast-content-type", Gio.FileQueryInfoFlags.NONE, None)
                mime = info.get_content_type() or info.get_attribute_string("standard::fast-content-type") or ""
        except Exception:
            mime = ""
        if not mime:
            try:
                guessed, _uncertain = Gio.content_type_guess(path, None)
                mime = guessed or ""
            except Exception:
                mime = ""
        if mime:
            try:
                desc = Gio.content_type_get_description(mime) or ""
            except Exception:
                desc = ""

    if not mime:
        guessed, _enc = mimetypes.guess_type(path)
        mime = guessed or "application/octet-stream"
    if not desc:
        desc = mime
    return mime, desc


def _app_dirs() -> list[Path]:
    dirs: list[Path] = []
    xdg_data_home = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
    dirs.append(xdg_data_home / "applications")
    xdg_data_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    for entry in xdg_data_dirs.split(":"):
        if entry:
            dirs.append(Path(entry) / "applications")
    # Flatpak exports
    dirs.append(Path.home() / ".local/share/flatpak/exports/share/applications")
    dirs.append(Path("/var/lib/flatpak/exports/share/applications"))
    seen: set[str] = set()
    out: list[Path] = []
    for d in dirs:
        s = str(d)
        if s not in seen and d.is_dir():
            seen.add(s)
            out.append(d)
    return out


def _find_desktop_file(app_id: str) -> str:
    if not app_id:
        return ""
    if HAS_GIO:
        try:
            info = Gio.DesktopAppInfo.new(app_id)
            if info:
                fn = info.get_filename()
                if fn and os.path.isfile(fn):
                    return fn
        except Exception:
            pass
    for d in _app_dirs():
        cand = d / app_id
        if cand.is_file():
            return str(cand)
    return ""


def _list_gio(path: str, mime: str) -> tuple[list[dict], list[dict]]:
    default_id = ""
    try:
        def_app = Gio.AppInfo.get_default_for_type(mime, False)
        if def_app:
            default_id = str(def_app.get_id() or "")
    except Exception:
        default_id = ""

    rec_list: list[dict] = []
    seen_ids: set[str] = set()
    seen_names: set[str] = set()

    def serialize(app, is_default: bool, recommended: bool) -> dict | None:
        aid = str(app.get_id() or "").strip()
        name = str(app.get_display_name() or app.get_name() or "").strip()
        if not aid or not name:
            return None
        if aid in seen_ids:
            return None
        # Skip hidden / NoDisplay entries
        try:
            if not app.should_show() and not is_default:
                return None
        except Exception:
            pass
        # Skip self (ii filemanager)
        if "ii-filemanager" in aid.lower():
            return None
        seen_ids.add(aid)
        key_name = name.lower()
        if key_name in seen_names and not is_default:
            return None
        seen_names.add(key_name)
        desc = ""
        try:
            desc = str(app.get_description() or "").strip()
        except Exception:
            desc = ""
        return {
            "id": aid,
            "name": name,
            "description": desc,
            "icon": _icon_to_str(app.get_icon()),
            "isDefault": is_default,
            "recommended": recommended,
        }

    # Recommended apps for this MIME type
    raw_rec = []
    try:
        raw_rec = Gio.AppInfo.get_all_for_type(mime) or []
    except Exception:
        raw_rec = []

    # Put default first if present
    ordered_rec = []
    for app in raw_rec:
        if str(app.get_id() or "") == default_id:
            ordered_rec.insert(0, app)
        else:
            ordered_rec.append(app)

    for app in ordered_rec:
        aid = str(app.get_id() or "")
        item = serialize(app, aid == default_id and bool(default_id), True)
        if item:
            rec_list.append(item)

    # Other installed GUI apps that accept files/URIs
    other_list: list[dict] = []
    try:
        all_apps = Gio.AppInfo.get_all() or []
    except Exception:
        all_apps = []

    for app in all_apps:
        try:
            if not app.should_show():
                continue
            if not (app.supports_files() or app.supports_uris()):
                continue
        except Exception:
            continue
        item = serialize(app, False, False)
        if item:
            other_list.append(item)

    other_list.sort(key=lambda x: x["name"].lower())
    return rec_list, other_list


def _list_fallback(mime: str) -> tuple[list[dict], list[dict]]:
    default_id = ""
    try:
        res = subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True, timeout=3)
        if res.returncode == 0:
            default_id = (res.stdout or "").strip()
    except (OSError, subprocess.SubprocessError):
        pass

    rec_list: list[dict] = []
    other_list: list[dict] = []
    seen_ids: set[str] = set()

    for d in _app_dirs():
        try:
            entries = sorted(d.glob("*.desktop"))
        except OSError:
            continue
        for p in entries:
            aid = p.name
            if aid in seen_ids or "ii-filemanager" in aid.lower():
                continue
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read(p, encoding="utf-8")
                if not cp.has_section("Desktop Entry"):
                    continue
                sec = cp["Desktop Entry"]
                if sec.get("Type", "") != "Application":
                    continue
                if sec.get("NoDisplay", "").lower() == "true" or sec.get("Hidden", "").lower() == "true":
                    continue
                name = sec.get("Name", "").strip()
                exec_cmd = sec.get("Exec", "").strip()
                if not name or not exec_cmd:
                    continue
                seen_ids.add(aid)
                mimes = {m.strip() for m in sec.get("MimeType", "").split(";") if m.strip()}
                is_rec = (mime in mimes) or (aid == default_id and bool(default_id))
                item = {
                    "id": aid,
                    "name": name,
                    "description": sec.get("Comment", "").strip() or sec.get("GenericName", "").strip(),
                    "icon": sec.get("Icon", "").strip(),
                    "isDefault": aid == default_id and bool(default_id),
                    "recommended": is_rec,
                }
                if is_rec:
                    if item["isDefault"]:
                        rec_list.insert(0, item)
                    else:
                        rec_list.append(item)
                elif any(tok in exec_cmd for tok in ("%f", "%F", "%u", "%U")):
                    other_list.append(item)
            except Exception:
                continue

    other_list.sort(key=lambda x: x["name"].lower())
    return rec_list, other_list


def cmd_list(path: str) -> int:
    if not path:
        return emit({"ok": False, "error": "No path provided"}, 1)
    mime, desc = _detect_mime(path)
    if HAS_GIO:
        rec, other = _list_gio(path, mime)
    else:
        rec, other = _list_fallback(mime)
    rec, other = _with_shell_apps(mime, rec, other, _default_id(mime))
    return emit({
        "ok": True,
        "path": path,
        "mime": mime,
        "mimeDesc": desc,
        "recommended": rec,
        "other": other,
    })


def cmd_launch(app_id: str, paths: list[str], set_default: bool, mime: str) -> int:
    if not app_id:
        return emit({"ok": False, "error": "No application selected"}, 1)
    clean_paths = [str(p) for p in paths if str(p).strip()]
    if not clean_paths:
        return emit({"ok": False, "error": "No files specified"}, 1)

    shell_key = app_id.removeprefix("ii-").removesuffix(".desktop") if app_id.startswith("ii-") else ""
    if shell_key not in SHELL_APPS:
        shell_key = ""
    if set_default and shell_key:
        _ensure_entry(shell_key)
    if set_default:
        target_mime = mime or _detect_mime(clean_paths[0])[0]
        if target_mime:
            done_def = False
            if HAS_GIO:
                try:
                    info = Gio.DesktopAppInfo.new(app_id)
                    if info:
                        info.set_as_default_for_type(target_mime)
                        done_def = True
                except Exception:
                    done_def = False
            if not done_def and shutil.which("xdg-mime"):
                try:
                    subprocess.run(["xdg-mime", "default", app_id, target_mime], capture_output=True, timeout=5)
                except (OSError, subprocess.SubprocessError):
                    pass

    if shell_key:
        script = SCRIPTS / SHELL_APPS[shell_key]["run"]
        # The gallery takes one file and shows the folder around it.
        args = clean_paths[:1] if shell_key == "gallery" else clean_paths
        try:
            subprocess.Popen(["bash", str(script), *args], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            return emit({"ok": True, "appId": app_id, "method": "shell"})
        except OSError as exc:
            return emit({"ok": False, "error": str(exc)}, 1)

    desktop_file = _find_desktop_file(app_id)

    # 1. Preferred: gio launch <desktop_file> <paths...> (cleanly detached)
    if desktop_file and shutil.which("gio"):
        try:
            subprocess.Popen(
                ["gio", "launch", desktop_file] + clean_paths,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return emit({"ok": True, "appId": app_id, "method": "gio"})
        except OSError:
            pass

    # 2. Fallback: gtk-launch <app_id> <paths...>
    if shutil.which("gtk-launch"):
        try:
            subprocess.Popen(
                ["gtk-launch", app_id] + clean_paths,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            return emit({"ok": True, "appId": app_id, "method": "gtk-launch"})
        except OSError:
            pass

    # 3. Fallback: Gio.DesktopAppInfo.launch_uris
    if HAS_GIO:
        try:
            info = Gio.DesktopAppInfo.new(app_id)
            if info:
                uris = [Gio.File.new_for_path(p).get_uri() for p in clean_paths]
                if info.launch_uris(uris, None):
                    return emit({"ok": True, "appId": app_id, "method": "gio-api"})
        except Exception as exc:
            return emit({"ok": False, "error": str(exc)}, 1)

    return emit({"ok": False, "error": f"Could not launch {app_id}"}, 1)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--action", required=True, choices=["list", "launch"])
    ap.add_argument("--path", default="")
    ap.add_argument("--app-id", default="")
    ap.add_argument("--paths-json", default="[]")
    ap.add_argument("--set-default", default="0")
    ap.add_argument("--mime", default="")
    args = ap.parse_args()

    if args.action == "list":
        return cmd_list(args.path)
    if args.action == "launch":
        try:
            paths = json.loads(args.paths_json)
            if not isinstance(paths, list):
                paths = []
        except ValueError:
            paths = []
        if not paths and args.path:
            paths = [args.path]
        return cmd_launch(args.app_id, paths, args.set_default == "1", args.mime)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
