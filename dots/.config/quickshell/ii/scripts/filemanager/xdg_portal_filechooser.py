#!/usr/bin/env python3
"""
org.freedesktop.impl.portal.FileChooser D-Bus backend for Expressive File Manager (Phase 14C).

Exposes:
  Bus name:    org.freedesktop.impl.portal.desktop.ii-filemanager
  Object path: /org/freedesktop/portal/desktop
  Interface:   org.freedesktop.impl.portal.FileChooser (version 4)
  Methods:     OpenFile, SaveFile, SaveFiles
  Request:     org.freedesktop.impl.portal.Request.Close (cancels active picker cleanly)

Launches the lightweight standalone `apps/filemanager-picker.qml` window per request
and exits cleanly after IDLE_TIMEOUT_SEC when no requests are active (0 MB idle RAM).
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

IDLE_TIMEOUT_SEC = 45
SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
_CANONICAL_PICKER = Path.home() / ".config" / "quickshell" / "ii" / "apps" / "filemanager-picker.qml"
PICKER_QML = _CANONICAL_PICKER if _CANONICAL_PICKER.is_file() else (REPO_ROOT / "apps" / "filemanager-picker.qml")

PORTAL_IFACE = "org.freedesktop.impl.portal.FileChooser"
REQUEST_IFACE = "org.freedesktop.impl.portal.Request"
PROPS_IFACE = "org.freedesktop.DBus.Properties"


def decode_cstr_bytes(raw: Any) -> str:
    """Decode a portal `ay` (null-terminated byte array) option into a filesystem path."""
    if raw is None:
        return ""
    if isinstance(raw, (bytes, bytearray)):
        b = bytes(raw)
    elif isinstance(raw, str):
        return raw.rstrip("\x00")
    else:
        try:
            b = bytes(int(x) for x in raw)
        except Exception:
            return ""
    b = b.split(b"\x00", 1)[0]
    return b.decode("utf-8", errors="replace")


def parse_filter_struct(f_struct: Any) -> dict[str, Any] | None:
    """Convert portal filter `(sa(us))` into a JSON-serializable dict."""
    try:
        name = str(f_struct[0])
        raw_pats = f_struct[1]
        patterns = []
        for item in raw_pats:
            patterns.append({
                "type": int(item[0]),      # 0 = glob, 1 = mime
                "pattern": str(item[1]),
            })
        return {"name": name, "patterns": patterns}
    except Exception:
        return None


def parse_choices(raw_choices: Any) -> list[dict[str, Any]]:
    """Convert portal choices `a(ssa(ss)s)` into JSON-serializable list."""
    out: list[dict[str, Any]] = []
    if not raw_choices:
        return out
    for ch in raw_choices:
        try:
            cid = str(ch[0])
            label = str(ch[1])
            opts = [[str(o[0]), str(o[1])] for o in ch[2]]
            selected = str(ch[3])
            out.append({
                "id": cid,
                "label": label,
                "options": opts,
                "selected": selected,
            })
        except Exception:
            continue
    return out


_MIME_DB: tuple[dict[str, set[str]], dict[str, str], dict[str, set[str]]] | None = None
_MATCH_ALL_PATTERNS = {"*", "*.*", "*/*", "application/octet-stream"}


def _mime_dirs() -> list[Path]:
    data_home = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
    data_dirs = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    out: list[Path] = []
    for d in [data_home, *data_dirs]:
        if d:
            p = Path(d) / "mime"
            if p not in out:
                out.append(p)
    return out


def _load_mime_db() -> tuple[dict[str, set[str]], dict[str, str], dict[str, set[str]]]:
    """shared-mime-info: mime -> globs, alias -> canonical, parent -> direct children."""
    global _MIME_DB
    if _MIME_DB is not None:
        return _MIME_DB
    globs: dict[str, set[str]] = {}
    aliases: dict[str, str] = {}
    children: dict[str, set[str]] = {}
    for mdir in _mime_dirs():
        try:
            for line in (mdir / "globs2").read_text(encoding="utf-8", errors="replace").splitlines():
                if not line or line.startswith("#"):
                    continue
                parts = line.split(":")
                if len(parts) >= 3:
                    globs.setdefault(parts[1].lower(), set()).add(parts[2].lower())
        except OSError:
            pass
        try:
            for line in (mdir / "aliases").read_text(encoding="utf-8", errors="replace").splitlines():
                parts = line.split()
                if len(parts) == 2:
                    aliases.setdefault(parts[0].lower(), parts[1].lower())
        except OSError:
            pass
        try:
            for line in (mdir / "subclasses").read_text(encoding="utf-8", errors="replace").splitlines():
                parts = line.split()
                if len(parts) == 2:
                    children.setdefault(parts[1].lower(), set()).add(parts[0].lower())
        except OSError:
            pass
    _MIME_DB = (globs, aliases, children)
    return _MIME_DB


def mime_to_globs(mime: str) -> set[str]:
    """Every filename glob whose type is `mime` or a subclass of it (`image/*` wildcards too)."""
    mime = mime.strip().lower()
    globs, aliases, children = _load_mime_db()
    mime = aliases.get(mime, mime)
    if mime.endswith("/*"):
        prefix = mime[:-1]
        roots = {m for m in globs if m.startswith(prefix)}
        roots |= {a for a, c in aliases.items() if c.startswith(prefix)}
    else:
        roots = {mime}
    seen: set[str] = set()
    stack = [aliases.get(m, m) for m in roots]
    while stack:
        m = stack.pop()
        if m in seen:
            continue
        seen.add(m)
        stack.extend(children.get(m, ()))
    out: set[str] = set()
    for m in seen:
        out |= globs.get(m, set())
    if not out and not mime.endswith("/*"):
        # Non-registered names apps still send (image/jpg, image/x-webp, …): try Python's
        # table, then treat the subtype as the extension.
        import mimetypes
        out = {"*" + ext.lower() for ext in mimetypes.guess_all_extensions(mime, strict=False)}
        sub = mime.split("/", 1)[-1]
        if sub.startswith("x-"):
            sub = sub[2:]
        if sub and sub.isalnum():
            out.add("*." + sub)
            if sub == "jpg":
                out |= mime_to_globs("image/jpeg")
    return out


def annotate_filter(f: dict[str, Any]) -> dict[str, Any]:
    """Add `match_globs` (lowercase globs incl. MIME expansion) and `match_all` for the picker."""
    match_all = False
    match_globs: set[str] = set()
    mimes: set[str] = set()
    for p in f.get("patterns") or []:
        pat = str(p.get("pattern", "")).strip()
        if pat.lower() in _MATCH_ALL_PATTERNS:
            match_all = True
            continue
        if int(p.get("type", 0)) == 1:
            mimes.add(pat.lower())
            match_globs |= mime_to_globs(pat)
        elif pat:
            match_globs.add(pat.lower())
    f["match_all"] = match_all
    f["match_globs"] = sorted(match_globs)
    f["match_mimes"] = sorted(mimes)
    return f


def build_picker_request(mode: str, title: str, options: dict[str, Any]) -> dict[str, Any]:
    cur_folder = decode_cstr_bytes(options.get("current_folder"))
    cur_file = decode_cstr_bytes(options.get("current_file"))
    cur_name = str(options.get("current_name", "") or "")

    if cur_file and not cur_folder:
        p = Path(cur_file)
        cur_folder = str(p.parent)
        if not cur_name:
            cur_name = p.name

    filters: list[dict[str, Any]] = []
    for raw_f in options.get("filters") or []:
        parsed = parse_filter_struct(raw_f)
        if parsed:
            filters.append(parsed)

    cur_filter_obj = parse_filter_struct(options.get("current_filter"))
    cur_filter_idx = 0
    if cur_filter_obj and filters:
        for idx, f in enumerate(filters):
            if f == cur_filter_obj or f["name"] == cur_filter_obj["name"]:
                cur_filter_idx = idx
                break
        else:
            filters.insert(0, cur_filter_obj)
            cur_filter_idx = 0

    for f in filters:
        annotate_filter(f)

    # Opening files: default to every format the app accepts (a synthetic union of its
    # filters) instead of the app's narrow current filter, and always offer "All files".
    is_open = mode == "open" and not bool(options.get("directory", False))
    if is_open and filters:
        if len(filters) > 1 and not any(f["match_all"] for f in filters):
            union_pats: list[dict[str, Any]] = []
            seen_pats: set[tuple[int, str]] = set()
            for f in filters:
                for p in f["patterns"]:
                    key = (int(p["type"]), str(p["pattern"]))
                    if key not in seen_pats:
                        seen_pats.add(key)
                        union_pats.append(dict(p))
            union = annotate_filter({"name": "All supported files", "patterns": union_pats})
            union["synthetic"] = True
            filters.insert(0, union)
            cur_filter_idx = 0
        if not any(f["match_all"] for f in filters):
            all_files = annotate_filter({"name": "All files", "patterns": [{"type": 0, "pattern": "*"}]})
            all_files["synthetic"] = True
            filters.append(all_files)

    files_list: list[str] = []
    for raw_fn in options.get("files") or []:
        decoded = decode_cstr_bytes(raw_fn)
        if decoded:
            files_list.append(decoded)

    return {
        "mode": mode,
        "title": str(title or ""),
        "accept_label": str(options.get("accept_label", "") or ""),
        "multiple": bool(options.get("multiple", False)),
        "directory": bool(options.get("directory", False)),
        "current_folder": cur_folder or str(Path.home()),
        "current_name": cur_name,
        "files": files_list,
        "filters": filters,
        "current_filter_index": cur_filter_idx,
        "choices": parse_choices(options.get("choices")),
    }


def path_to_uri(path_str: str) -> str:
    p = Path(path_str)
    if not p.is_absolute():
        p = Path.home() / p
    return p.as_uri()


def run_portal_service() -> int:
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    session_bus = dbus.SessionBus()
    bus_name = dbus.service.BusName("org.freedesktop.impl.portal.desktop.ii-filemanager", session_bus)
    loop = GLib.MainLoop()

    def to_dbus_filter(f_dict: dict[str, Any]):
        pats = dbus.Array(
            [dbus.Struct((dbus.UInt32(int(p["type"])), dbus.String(str(p["pattern"]))), signature=None)
             for p in f_dict.get("patterns") or []],
            signature="(us)",
        )
        return dbus.Struct((dbus.String(str(f_dict.get("name", ""))), pats), signature=None)

    class ActiveRequest(dbus.service.Object):
        def __init__(self, handle: str, cancel_cb) -> None:
            super().__init__(bus_name, handle)
            self._cancel_cb = cancel_cb
            self._closed = False

        @dbus.service.method(REQUEST_IFACE, in_signature="", out_signature="")
        def Close(self) -> None:
            if not self._closed:
                self._closed = True
                self._cancel_cb()

    class FileChooserPortal(dbus.service.Object):
        def __init__(self) -> None:
            super().__init__(bus_name, "/org/freedesktop/portal/desktop")
            self._active: dict[str, dict[str, Any]] = {}
            self._idle_source: int | None = None
            self._arm_idle_timer()

        def _arm_idle_timer(self) -> None:
            if self._idle_source is not None:
                GLib.source_remove(self._idle_source)
                self._idle_source = None
            if not self._active:
                self._idle_source = GLib.timeout_add_seconds(IDLE_TIMEOUT_SEC, self._on_idle)

        def _on_idle(self) -> bool:
            self._idle_source = None
            if not self._active:
                loop.quit()
            return False

        @dbus.service.method(PROPS_IFACE, in_signature="ss", out_signature="v")
        def Get(self, interface_name: str, property_name: str):
            if str(interface_name) == PORTAL_IFACE and str(property_name) == "version":
                return dbus.UInt32(4)
            raise dbus.exceptions.DBusException(
                f"Unknown property {interface_name}.{property_name}",
                name="org.freedesktop.DBus.Error.InvalidArgs",
            )

        @dbus.service.method(PROPS_IFACE, in_signature="s", out_signature="a{sv}")
        def GetAll(self, interface_name: str):
            if str(interface_name) == PORTAL_IFACE:
                return dbus.Dictionary({"version": dbus.UInt32(4)}, signature="sv")
            return dbus.Dictionary({}, signature="sv")

        def _launch_dialog(self, mode: str, handle: str, title: str, options, reply_cb, error_cb) -> None:
            handle_str = str(handle)
            req_payload = build_picker_request(mode, str(title), dict(options or {}))

            runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
            req_fd, req_path = tempfile.mkstemp(prefix="ii-fm-picker-req-", suffix=".json", dir=runtime_dir)
            resp_fd, resp_path = tempfile.mkstemp(prefix="ii-fm-picker-resp-", suffix=".json", dir=runtime_dir)
            os.close(resp_fd)
            try:
                os.unlink(resp_path)
            except OSError:
                pass
            with os.fdopen(req_fd, "w", encoding="utf-8") as fh:
                json.dump(req_payload, fh)

            env = os.environ.copy()
            env["II_FM_PICKER_REQUEST"] = req_path
            env["II_FM_PICKER_RESPONSE"] = resp_path

            try:
                proc = subprocess.Popen(
                    ["qs", "-p", str(PICKER_QML)],
                    env=env,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )
            except OSError as exc:
                for p in (req_path, resp_path):
                    try:
                        os.unlink(p)
                    except OSError:
                        pass
                error_cb(dbus.exceptions.DBusException(f"Failed to launch picker: {exc}"))
                return

            state: dict[str, Any] = {
                "proc": proc,
                "req_path": req_path,
                "resp_path": resp_path,
                "req_payload": req_payload,
                "reply_cb": reply_cb,
                "done": False,
                "req_obj": None,
                "poll_id": None,
            }

            def cleanup_and_reply(code: int, results_dict: dict[str, Any]) -> None:
                if state["done"]:
                    return
                state["done"] = True
                if state["poll_id"] is not None:
                    GLib.source_remove(state["poll_id"])
                    state["poll_id"] = None
                req_obj = state.get("req_obj")
                if req_obj is not None:
                    try:
                        req_obj.remove_from_connection()
                    except Exception:
                        pass
                for p in (req_path, resp_path):
                    try:
                        os.unlink(p)
                    except OSError:
                        pass
                self._active.pop(handle_str, None)
                self._arm_idle_timer()
                reply_cb(dbus.UInt32(code), dbus.Dictionary(results_dict, signature="sv"))

            def on_cancel() -> None:
                if proc.poll() is None:
                    try:
                        proc.terminate()
                        proc.wait(timeout=1.5)
                    except Exception:
                        try:
                            proc.kill()
                        except Exception:
                            pass
                cleanup_and_reply(2, {})

            def poll_proc() -> bool:
                if state["done"]:
                    return False
                if proc.poll() is None:
                    return True
                # Process exited — read response JSON
                code = 1
                results: dict[str, Any] = {}
                if os.path.isfile(resp_path):
                    try:
                        data = json.loads(Path(resp_path).read_text(encoding="utf-8"))
                        code = int(data.get("response", 1))
                        if code == 0:
                            raw_paths = data.get("paths") or []
                            uris = [dbus.String(path_to_uri(str(p))) for p in raw_paths if str(p)]
                            results["uris"] = dbus.Array(uris, signature="s")
                            results["writable"] = dbus.Boolean(True)

                            f_idx = data.get("current_filter_index")
                            filters = req_payload.get("filters") or []
                            if (isinstance(f_idx, int) and 0 <= f_idx < len(filters)
                                    and not filters[f_idx].get("synthetic")):
                                results["current_filter"] = to_dbus_filter(filters[f_idx])

                            raw_choices = data.get("choices") or []
                            if raw_choices:
                                results["choices"] = dbus.Array(
                                    [(dbus.String(str(c[0])), dbus.String(str(c[1]))) for c in raw_choices if len(c) >= 2],
                                    signature="(ss)",
                                )
                    except Exception:
                        code = 1
                        results = {}
                cleanup_and_reply(code, results)
                return False

            req_obj = ActiveRequest(handle_str, on_cancel)
            state["req_obj"] = req_obj
            self._active[handle_str] = state
            if self._idle_source is not None:
                GLib.source_remove(self._idle_source)
                self._idle_source = None
            state["poll_id"] = GLib.timeout_add(60, poll_proc)

        @dbus.service.method(
            PORTAL_IFACE,
            in_signature="osssa{sv}",
            out_signature="ua{sv}",
            async_callbacks=("reply_cb", "error_cb"),
        )
        def OpenFile(self, handle, app_id, parent_window, title, options, reply_cb, error_cb) -> None:
            self._launch_dialog("open", handle, title, options, reply_cb, error_cb)

        @dbus.service.method(
            PORTAL_IFACE,
            in_signature="osssa{sv}",
            out_signature="ua{sv}",
            async_callbacks=("reply_cb", "error_cb"),
        )
        def SaveFile(self, handle, app_id, parent_window, title, options, reply_cb, error_cb) -> None:
            self._launch_dialog("save", handle, title, options, reply_cb, error_cb)

        @dbus.service.method(
            PORTAL_IFACE,
            in_signature="osssa{sv}",
            out_signature="ua{sv}",
            async_callbacks=("reply_cb", "error_cb"),
        )
        def SaveFiles(self, handle, app_id, parent_window, title, options, reply_cb, error_cb) -> None:
            self._launch_dialog("save_files", handle, title, options, reply_cb, error_cb)

    _portal = FileChooserPortal()
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        assert decode_cstr_bytes(b"/home/pedro/Pictures\x00") == "/home/pedro/Pictures"
        assert decode_cstr_bytes([47, 116, 109, 112, 0]) == "/tmp"
        req = build_picker_request(
            "save",
            "Export Image",
            {
                "accept_label": "Export",
                "current_folder": b"/tmp\x00",
                "current_name": "shot.png",
                "filters": [("PNG images", [(0, "*.png"), (1, "image/png")])],
                "choices": [("compress", "Optimize", [], "true")],
            },
        )
        assert req["mode"] == "save"
        assert req["current_folder"] == "/tmp"
        assert req["current_name"] == "shot.png"
        assert req["filters"][0]["patterns"][0]["pattern"] == "*.png"
        assert req["choices"][0]["id"] == "compress"
        assert "*.png" in req["filters"][0]["match_globs"]
        assert len(req["filters"]) == 1  # save mode: no synthetic filters
        req = build_picker_request(
            "open",
            "Pick",
            {
                "filters": [("PNG", [(1, "image/png")]), ("JPEG", [(1, "image/jpg")]), ("Images", [(1, "image/*")])],
                "current_filter": ("PNG", [(1, "image/png")]),
            },
        )
        names = [f["name"] for f in req["filters"]]
        assert names == ["All supported files", "PNG", "JPEG", "Images", "All files"], names
        assert req["current_filter_index"] == 0
        assert "*.jpeg" in req["filters"][2]["match_globs"]  # image/jpg alias -> image/jpeg
        assert "*.webp" in req["filters"][3]["match_globs"]
        assert req["filters"][-1]["match_all"]
        assert "*.py" in mime_to_globs("text/plain")  # subclasses
        assert path_to_uri("/tmp/a b.png") == "file:///tmp/a%20b.png"
        assert PICKER_QML.is_file(), f"Missing {PICKER_QML}"
        print("OK")
        return 0
    return run_portal_service()


if __name__ == "__main__":
    raise SystemExit(main())
