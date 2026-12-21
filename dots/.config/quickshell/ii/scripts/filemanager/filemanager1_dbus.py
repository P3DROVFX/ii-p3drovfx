#!/usr/bin/env python3
"""
org.freedesktop.FileManager1 D-Bus activatable micro-service (Phase 14B).

Handles:
  - ShowFolders(uris, startup_id)        -> opens folder(s) via launch.sh
  - ShowItems(uris, startup_id)          -> opens parent folder & selects item (--select)
  - ShowItemProperties(uris, startup_id) -> opens parent folder, selects item & pins DetailsPanel (--properties)

Auto-exits cleanly after IDLE_TIMEOUT_SEC seconds of inactivity so it consumes 0 MB RAM when idle.
"""

from __future__ import annotations

import os
import subprocess
import sys
import urllib.parse
from pathlib import Path

IDLE_TIMEOUT_SEC = 30
SCRIPT_DIR = Path(__file__).resolve().parent
LAUNCH_SH = SCRIPT_DIR / "launch.sh"


def uri_to_path(uri: str) -> str:
    raw = str(uri or "").strip()
    if not raw:
        return ""
    if raw.startswith("file://"):
        parsed = urllib.parse.urlsplit(raw)
        return urllib.parse.unquote(parsed.path or "")
    return raw


def spawn_launcher(args: list[str]) -> None:
    cmd = [str(LAUNCH_SH), *args]
    try:
        subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError as exc:
        print(f"filemanager1_dbus: failed to spawn launcher: {exc}", file=sys.stderr)


def run_service() -> int:
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    session_bus = dbus.SessionBus()
    bus_name = dbus.service.BusName("org.freedesktop.FileManager1", session_bus)
    loop = GLib.MainLoop()

    class FileManager1Service(dbus.service.Object):
        def __init__(self) -> None:
            super().__init__(bus_name, "/org/freedesktop/FileManager1")
            self._idle_source: int | None = None
            self._arm_idle_timer()

        def _arm_idle_timer(self) -> None:
            if self._idle_source is not None:
                GLib.source_remove(self._idle_source)
            self._idle_source = GLib.timeout_add_seconds(IDLE_TIMEOUT_SEC, self._on_idle_timeout)

        def _on_idle_timeout(self) -> bool:
            self._idle_source = None
            loop.quit()
            return False

        @dbus.service.method("org.freedesktop.FileManager1", in_signature="ass", out_signature="")
        def ShowFolders(self, uris, startup_id) -> None:
            self._arm_idle_timer()
            paths = [p for p in (uri_to_path(u) for u in uris) if p]
            if not paths:
                spawn_launcher(["home"])
            else:
                spawn_launcher(paths)

        @dbus.service.method("org.freedesktop.FileManager1", in_signature="ass", out_signature="")
        def ShowItems(self, uris, startup_id) -> None:
            self._arm_idle_timer()
            paths = [p for p in (uri_to_path(u) for u in uris) if p]
            if not paths:
                spawn_launcher(["home"])
                return
            spawn_launcher(["--select", paths[0]])
            for extra in paths[1:]:
                parent = str(Path(extra).parent)
                spawn_launcher(["--new-tab", parent])

        @dbus.service.method("org.freedesktop.FileManager1", in_signature="ass", out_signature="")
        def ShowItemProperties(self, uris, startup_id) -> None:
            self._arm_idle_timer()
            paths = [p for p in (uri_to_path(u) for u in uris) if p]
            if not paths:
                return
            spawn_launcher(["--properties", paths[0]])

    _svc = FileManager1Service()
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        assert uri_to_path("file:///tmp/hello%20world/test%2B1.txt") == "/tmp/hello world/test+1.txt"
        assert uri_to_path("/home/pedro") == "/home/pedro"
        assert LAUNCH_SH.is_file(), f"Missing {LAUNCH_SH}"
        print("OK")
        return 0
    return run_service()


if __name__ == "__main__":
    raise SystemExit(main())
