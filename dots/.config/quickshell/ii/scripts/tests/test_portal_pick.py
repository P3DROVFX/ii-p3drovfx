#!/usr/bin/env python3
"""Tests for scripts/portal_pick.py, the xdg-desktop-portal FileChooser bridge.

portal_pick talks to the session bus through PyGObject. These tests load the
script against stub gi/gi.repository modules and a recording fake bus, so they
run anywhere: no PyGObject, no portal backend and no display server needed.
"""

import contextlib
import importlib.util
import io
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock


SCRIPT = Path(__file__).resolve().parents[1] / "portal_pick.py"


class FakeError(Exception):
    """Stands in for GLib.Error; the script reads error.message."""

    def __init__(self, message=""):
        super().__init__(message)
        self.message = message


class FakeVariant:
    def __init__(self, type_string, value=None):
        self.type_string = type_string
        self.value = value


class FakeVariantType:
    def __init__(self, type_string):
        self.type_string = type_string


class FakeMainLoop:
    def __init__(self):
        self.runs = 0
        self.quit_calls = 0

    def run(self):
        self.runs += 1

    def quit(self):
        self.quit_calls += 1


class FakeParams:
    def __init__(self, payload):
        self.payload = payload

    def unpack(self):
        return self.payload


class FakeBus:
    """Records D-Bus traffic; optionally answers the OpenFile call at once."""

    def __init__(self, response=None, call_error=None):
        self.response = response
        self.call_error = call_error
        self.subscriptions = []
        self.calls = []

    def get_unique_name(self):
        return ":1.42"

    def signal_subscribe(self, dest, interface, signal, path, reply, flags, callback):
        self.subscriptions.append((dest, interface, signal, path, callback))
        return len(self.subscriptions)

    def signal_unsubscribe(self, subscription_id):
        pass

    def call_sync(self, bus_name, path, interface, method, params, reply_type,
                  flags, timeout, cancellable):
        self.calls.append({
            "bus_name": bus_name,
            "path": path,
            "interface": interface,
            "method": method,
            "params": params,
        })
        if self.call_error is not None:
            raise self.call_error
        if self.response is not None:
            callback = self.subscriptions[-1][4]
            callback(None, None, None, None, None, FakeParams(self.response))


def load_portal_pick():
    """exec portal_pick.py with stubbed gi modules; returns the live module."""
    fake_gi = types.ModuleType("gi")
    fake_gi.require_version = lambda *args, **kwargs: None
    fake_repository = types.ModuleType("gi.repository")

    gio = types.ModuleType("gi.repository.Gio")
    gio.BusType = types.SimpleNamespace(SESSION="session")
    gio.DBusSignalFlags = types.SimpleNamespace(NONE=0)
    gio.DBusCallFlags = types.SimpleNamespace(NONE=0)
    gio.bus_get_sync = lambda *args, **kwargs: None

    glib = types.ModuleType("gi.repository.GLib")
    glib.Error = FakeError
    glib.MainLoop = FakeMainLoop
    glib.Variant = FakeVariant
    glib.VariantType = FakeVariantType

    fake_repository.Gio = gio
    fake_repository.GLib = glib
    fake_gi.repository = fake_repository

    names = ("gi", "gi.repository")
    saved = {name: sys.modules.get(name) for name in names}
    sys.modules["gi"] = fake_gi
    sys.modules["gi.repository"] = fake_repository
    try:
        spec = importlib.util.spec_from_file_location("portal_pick_under_test", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        for name, previous in saved.items():
            if previous is None:
                sys.modules.pop(name, None)
            else:
                sys.modules[name] = previous
    return module


class PortalPickTests(unittest.TestCase):
    def setUp(self):
        self.module = load_portal_pick()
        self.stdout = io.StringIO()
        self.stderr = io.StringIO()

    def run_main(self, bus, arguments=()):
        argv = ["portal_pick.py", *arguments]
        with mock.patch.object(self.module.Gio, "bus_get_sync", return_value=bus), \
                mock.patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(self.stdout), \
                contextlib.redirect_stderr(self.stderr):
            return self.module.main()

    def options_of(self, bus):
        _, title, options = bus.calls[0]["params"].value
        return title, options

    def test_missing_session_bus_exits_2(self):
        with mock.patch.object(self.module.Gio, "bus_get_sync",
                               side_effect=self.module.GLib.Error("no session bus")), \
                mock.patch.object(sys, "argv", ["portal_pick.py"]), \
                contextlib.redirect_stderr(self.stderr):
            code = self.module.main()
        self.assertEqual(code, 2)

    def test_portal_call_failure_reports_and_exits_2(self):
        bus = FakeBus(call_error=self.module.GLib.Error("portal refused"))
        code = self.run_main(bus)
        self.assertEqual(code, 2)
        self.assertIn("portal refused", self.stderr.getvalue())

    def test_accepted_selection_prints_decoded_paths_and_exits_0(self):
        bus = FakeBus(response=(0, {"uris": [
            "file:///home/user/my%20photo.png",
            "file:///tmp/other.txt",
        ]}))
        code = self.run_main(bus)
        self.assertEqual(code, 0)
        self.assertEqual(self.stdout.getvalue().splitlines(),
                         ["/home/user/my photo.png", "/tmp/other.txt"])

    def test_main_loop_runs_once_and_is_quitted_by_the_response(self):
        loops = []

        class RecordingMainLoop(FakeMainLoop):
            def __init__(self):
                super().__init__()
                loops.append(self)

        bus = FakeBus(response=(0, {"uris": []}))
        with mock.patch.object(self.module.GLib, "MainLoop", RecordingMainLoop):
            code = self.run_main(bus)
        self.assertEqual(code, 0)
        self.assertEqual(len(loops), 1)
        self.assertEqual(loops[0].runs, 1)
        self.assertEqual(loops[0].quit_calls, 1)

    def test_cancelled_selection_exits_1(self):
        bus = FakeBus(response=(1, {}))
        self.assertEqual(self.run_main(bus), 1)

    def test_non_file_uris_are_ignored(self):
        bus = FakeBus(response=(0, {"uris": [
            "smb://share/secret.txt",
            "file:///tmp/kept.txt",
        ]}))
        self.assertEqual(self.run_main(bus), 0)
        self.assertEqual(self.stdout.getvalue().splitlines(), ["/tmp/kept.txt"])

    def test_open_file_call_targets_the_portal(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus)
        call = bus.calls[0]
        self.assertEqual(call["bus_name"], "org.freedesktop.portal.Desktop")
        self.assertEqual(call["path"], "/org/freedesktop/portal/desktop")
        self.assertEqual(call["interface"], "org.freedesktop.portal.FileChooser")
        self.assertEqual(call["method"], "OpenFile")
        # The response subscription is registered before the call is made.
        self.assertEqual(len(bus.subscriptions), 1)
        dest, interface, signal, path, _callback = bus.subscriptions[0]
        self.assertEqual(dest, "org.freedesktop.portal.Desktop")
        self.assertEqual((interface, signal), ("org.freedesktop.portal.Request", "Response"))
        self.assertTrue(path.startswith("/org/freedesktop/portal/desktop/request/1_42/ii"))

    def test_title_flags_and_token_reach_the_options(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus, ["--title", "Pick stuff", "--directory", "--multiple"])
        title, options = self.options_of(bus)
        self.assertEqual(title, "Pick stuff")
        self.assertTrue(options["directory"].value)
        self.assertTrue(options["multiple"].value)
        self.assertTrue(options["modal"].value)
        self.assertEqual(options["handle_token"].type_string, "s")
        self.assertTrue(options["handle_token"].value.startswith("ii"))

    def test_filter_specs_become_portal_filter_variants(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus, ["--filter", "Images|*.png;*.jpg", "--filter", "Docs|*.pdf"])
        _, options = self.options_of(bus)
        filters = options["filters"]
        self.assertEqual(filters.type_string, "a(sa(us))")
        self.assertEqual(filters.value, [
            ("Images", [(0, "*.png"), (0, "*.jpg")]),
            ("Docs", [(0, "*.pdf")]),
        ])
        current = options["current_filter"]
        self.assertEqual(current.type_string, "(sa(us))")
        self.assertEqual(current.value, ("Images", [(0, "*.png"), (0, "*.jpg")]))

    def test_incomplete_filter_specs_are_dropped(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus, ["--filter", "*.png", "--filter", "Name|", "--filter", "|*.txt"])
        _, options = self.options_of(bus)
        self.assertNotIn("filters", options)
        self.assertNotIn("current_filter", options)

    def test_existing_folder_becomes_current_folder(self):
        bus = FakeBus(response=(1, {}))
        with tempfile.TemporaryDirectory() as folder:
            self.run_main(bus, ["--folder", folder])
            _, options = self.options_of(bus)
            current = options["current_folder"]
            self.assertEqual(current.type_string, "ay")
            self.assertEqual(current.value, os.fsencode(folder) + b"\0")

    def test_missing_folder_is_not_passed(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus, ["--folder", "/nonexistent/ii-portal-test"])
        _, options = self.options_of(bus)
        self.assertNotIn("current_folder", options)


if __name__ == "__main__":
    unittest.main()