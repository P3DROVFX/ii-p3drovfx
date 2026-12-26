#!/usr/bin/env python3
"""The video app's file buttons must all go through the user's FileChooser portal (fake one, private bus)."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve()
SCRIPTS = HERE.parent.parent
LIBRARY = SCRIPTS / "video" / "library.py"
APP = SCRIPTS.parent / "apps" / "video"


def fake_portal(log: str, code: int, uris: list[str]) -> None:
    from gi.repository import Gio, GLib

    node = Gio.DBusNodeInfo.new_for_xml(
        "<node><interface name='org.freedesktop.portal.FileChooser'><method name='OpenFile'>"
        "<arg type='s' direction='in'/><arg type='s' direction='in'/><arg type='a{sv}' direction='in'/>"
        "<arg type='o' direction='out'/></method></interface></node>")

    def on_call(conn, sender, _path, _iface, _method, params, invocation):
        _parent, title, options = params.unpack()
        options["current_folder"] = bytes(options.get("current_folder", b"")).rstrip(b"\0").decode()
        Path(log).write_text(json.dumps({"title": title, **options}))
        request = f"/org/freedesktop/portal/desktop/request/{sender.lstrip(':').replace('.', '_')}/{options['handle_token']}"
        invocation.return_value(GLib.Variant("(o)", (request,)))
        conn.emit_signal(sender, request, "org.freedesktop.portal.Request", "Response",
                         GLib.Variant("(ua{sv})", (code, {"uris": GLib.Variant("as", uris)})))

    def on_bus(conn, _name):
        conn.register_object("/org/freedesktop/portal/desktop", node.interfaces[0], on_call, None, None)

    Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.portal.Desktop", Gio.BusNameOwnerFlags.NONE,
                     on_bus, lambda *_: print("ready", flush=True), None)
    GLib.MainLoop().run()


@unittest.skipUnless(shutil.which("dbus-run-session"), "needs dbus-run-session")
class TestPicker(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="ii-video-pick-"))
        self.addCleanup(shutil.rmtree, self.tmp)
        (self.tmp / "Videos").mkdir()
        (self.tmp / "bin").mkdir()
        # A toolkit dialog showing up here is the bug this test guards against.
        for tool in ("kdialog", "zenity"):
            stub = self.tmp / "bin" / tool
            stub.write_text(f'#!/bin/sh\necho {tool} >> "{self.tmp}/toolkit"\necho /from/{tool}\n')
            stub.chmod(0o755)

    def pick(self, mode, *args, code=0, uris=("file:///m/a%20b.mkv",), portal=True):
        log = self.tmp / "log.json"
        script = f'"{sys.executable}" "{LIBRARY}" pick-{mode} --title T ' + " ".join(f'"{a}"' for a in args)
        if portal:
            fake = f'"{sys.executable}" "{HERE}" --fake-portal "{log}" {code} ' + " ".join(f'"{u}"' for u in uris)
            script = f'exec 3< <({fake}); P=$!; read -r _ <&3; {script}; R=$?; kill $P; exit $R'
        env = {k: v for k, v in os.environ.items() if k != "DBUS_SESSION_BUS_ADDRESS"}
        env |= {"HOME": str(self.tmp), "XDG_CONFIG_HOME": str(self.tmp / "config"),
                "XDG_DATA_DIRS": str(self.tmp / "none"), "PATH": f"{self.tmp}/bin:{env['PATH']}"}
        res = subprocess.run(["dbus-run-session", "--", "bash", "-c", script], env=env,
                             capture_output=True, text=True, timeout=30)
        options = json.loads(log.read_text()) if log.exists() else {}
        return res.returncode, res.stdout.split("\n")[:-1], options

    def test_every_mode_uses_the_portal(self):
        for mode, directory, multiple, pattern in (
            ("file", False, False, "*.mkv"), ("files", False, True, "*.mkv"), ("folder", True, False, None),
            ("playlist", False, False, "*.m3u"), ("subtitle", False, False, "*.srt"), ("audio", False, False, "*.flac"),
        ):
            with self.subTest(mode=mode):
                code, paths, options = self.pick(mode)
                self.assertEqual((code, paths), (0, ["/m/a b.mkv"]))
                self.assertEqual((options["directory"], options["multiple"]), (directory, multiple))
                self.assertEqual(options["current_folder"], str(self.tmp / "Videos"))
                globs = [g for _kind, g in options["filters"][0][1]] if pattern else []
                self.assertEqual(pattern in globs, bool(pattern))
        self.assertFalse((self.tmp / "toolkit").exists())

    def test_starts_beside_the_video(self):
        (self.tmp / "série").mkdir()
        self.assertEqual(self.pick("subtitle", "--start", self.tmp / "série")[2]["current_folder"], str(self.tmp / "série"))

    def test_cancel_opens_nothing_else(self):
        self.assertEqual(self.pick("files", code=1, uris=())[:2], (1, []))
        self.assertFalse((self.tmp / "toolkit").exists())

    def test_without_portal_falls_back(self):
        self.assertEqual(self.pick("files", portal=False)[:2], (0, ["/from/kdialog"]))

    def test_no_other_dialog_in_the_app(self):
        found = [str(f) for f in APP.rglob("*.qml") if "QtQuick.Dialogs" in f.read_text()]
        self.assertEqual(found, [])


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--fake-portal":
        fake_portal(sys.argv[2], int(sys.argv[3]), sys.argv[4:])
    else:
        unittest.main()
