#!/usr/bin/env python3
"""Tests for scripts/image_picker.py's dialog fallback and portal plumbing.

The script's selection flow goes through the session bus; these tests load it
against stub gi modules (no PyGObject, no portal backend) and cover
fallback_picker's zenity/kdialog matrix, the options main() builds for the
portal call, and the --profile-dir copy contract.
"""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock
from urllib.parse import quote


SCRIPT = Path(__file__).resolve().parents[1] / "image_picker.py"


class FakeError(Exception):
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

    def run(self):
        self.runs += 1

    def quit(self):
        pass


class FakeParams:
    def __init__(self, payload):
        self.payload = payload

    def unpack(self):
        return self.payload


class FakeFilePath:
    def __init__(self, path):
        self._path = path

    def get_path(self):
        return self._path


class FakeFile:
    @staticmethod
    def new_for_uri(uri):
        from urllib.parse import unquote, urlparse
        parsed = urlparse(uri)
        return FakeFilePath(unquote(parsed.path))

    @staticmethod
    def new_for_commandline_arg(arg):
        return FakeFilePath(arg)


class FakeMainContext:
    @staticmethod
    def default():
        return FakeMainContext()

    def find_source_by_id(self, source_id):
        return None


class FakeBus:
    """Records D-Bus traffic; answers the OpenFile call with a canned response."""

    def __init__(self, response):
        self.response = response
        self.subscriptions = []
        self.calls = []
        self._next_subscription = 0

    def get_unique_name(self):
        return ":1.42"

    def signal_subscribe(self, dest, interface, signal, path, reply, flags, callback):
        self._next_subscription += 1
        self.subscriptions.append((dest, interface, signal, path, callback))
        return self._next_subscription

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
        if method == "OpenFile":
            callback = self.subscriptions[-1][4]
            callback(None, None, None, None, None, FakeParams(self.response))


def load_image_picker():
    """exec image_picker.py with stubbed gi modules; returns the live module."""
    fake_gi = types.ModuleType("gi")
    fake_repository = types.ModuleType("gi.repository")

    gio = types.ModuleType("gi.repository.Gio")
    gio.BusType = types.SimpleNamespace(SESSION="session")
    gio.DBusCallFlags = types.SimpleNamespace(NONE=0)
    gio.DBusSignalFlags = types.SimpleNamespace(NONE=0)
    gio.File = FakeFile
    gio.bus_get_sync = lambda *args, **kwargs: None

    glib = types.ModuleType("gi.repository.GLib")
    glib.Error = FakeError
    glib.MainLoop = FakeMainLoop
    glib.Variant = FakeVariant
    glib.VariantType = types.SimpleNamespace(new=lambda type_string: FakeVariantType(type_string))
    glib.PRIORITY_DEFAULT = 0
    glib.MainContext = FakeMainContext
    glib.source_remove = lambda source_id: None

    glib_unix = types.ModuleType("gi.repository.GLibUnix")
    glib_unix.signal_add = lambda priority, sig, callback: 1

    fake_repository.Gio = gio
    fake_repository.GLib = glib
    fake_repository.GLibUnix = glib_unix
    fake_gi.repository = fake_repository

    names = ("gi", "gi.repository")
    saved = {name: sys.modules.get(name) for name in names}
    sys.modules["gi"] = fake_gi
    sys.modules["gi.repository"] = fake_repository
    try:
        spec = importlib.util.spec_from_file_location("image_picker_under_test", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        for name, previous in saved.items():
            if previous is None:
                sys.modules.pop(name, None)
            else:
                sys.modules[name] = previous
    return module


def completed(stdout="", returncode=0):
    return subprocess.CompletedProcess(args=[], returncode=returncode, stdout=stdout, stderr="")


class FallbackPickerTests(unittest.TestCase):
    def setUp(self):
        self.module = load_image_picker()

    def run_fallback(self, available, result, title="Pick", folder="", is_dir=False):
        def fake_which(name):
            return available.get(name)

        with mock.patch.object(self.module.shutil, "which", side_effect=fake_which), \
                mock.patch.object(self.module.subprocess, "run", return_value=result) as run:
            picked = self.module.fallback_picker(title, folder, is_dir)
        command = run.call_args.args[0] if run.called else None
        return picked, command

    def test_directory_mode_prefers_zenity(self):
        picked, command = self.run_fallback(
            {"zenity": "/usr/bin/zenity"}, completed("/home/u/Projects\n"), is_dir=True)
        self.assertEqual(picked, "/home/u/Projects")
        self.assertEqual(command,
                         ["zenity", "--file-selection", "--directory", "--title=Pick"])

    def test_directory_mode_passes_the_folder_to_zenity(self):
        _, command = self.run_fallback(
            {"zenity": "/usr/bin/zenity"}, completed("/home/u/Projects\n"),
            folder="/home/u", is_dir=True)
        self.assertEqual(command[-1], "--filename=/home/u/")

    def test_directory_mode_falls_back_to_kdialog(self):
        picked, command = self.run_fallback(
            {"kdialog": "/usr/bin/kdialog"}, completed("/home/u/docs\n"),
            title="Pick folder", folder="/home/u/docs", is_dir=True)
        self.assertEqual(picked, "/home/u/docs")
        self.assertEqual(command,
                         ["kdialog", "--title", "Pick folder",
                          "--getexistingdirectory", "/home/u/docs"])

    def test_kdialog_defaults_to_home_when_no_folder_is_given(self):
        _, command = self.run_fallback(
            {"kdialog": "/usr/bin/kdialog"}, completed("/home/u\n"), is_dir=True)
        self.assertEqual(command[-1], os.path.expanduser("~"))

    def test_file_mode_prefers_zenity(self):
        picked, command = self.run_fallback(
            {"zenity": "/usr/bin/zenity"}, completed("/home/u/avatar.png\n"),
            title="Pick file")
        self.assertEqual(picked, "/home/u/avatar.png")
        self.assertEqual(command, ["zenity", "--file-selection", "--title=Pick file"])

    def test_file_mode_falls_back_to_kdialog(self):
        _, command = self.run_fallback(
            {"kdialog": "/usr/bin/kdialog"}, completed("/home/u/avatar.png\n"),
            title="Pick file", folder="/home/u")
        self.assertEqual(command,
                         ["kdialog", "--title", "Pick file",
                          "--getopenfilename", "/home/u"])

    def test_no_dialog_tool_returns_none(self):
        picked, command = self.run_fallback({}, completed())
        self.assertIsNone(picked)
        self.assertIsNone(command)

    def test_cancelled_dialog_returns_none(self):
        picked, _ = self.run_fallback({"zenity": "/usr/bin/zenity"},
                                      completed(stdout="", returncode=1))
        self.assertIsNone(picked)

    def test_empty_dialog_output_returns_none(self):
        picked, _ = self.run_fallback({"zenity": "/usr/bin/zenity"}, completed("  \n"))
        self.assertIsNone(picked)

    def test_dialog_crash_returns_none(self):
        with mock.patch.object(self.module.shutil, "which",
                               side_effect=lambda name: "/usr/bin/zenity"), \
                mock.patch.object(self.module.subprocess, "run",
                                  side_effect=OSError("zenity exploded")):
            self.assertIsNone(self.module.fallback_picker("Pick", "", False))


class PortalSelectionTests(unittest.TestCase):
    def setUp(self):
        self.module = load_image_picker()
        self.stdout = io.StringIO()

    def run_main(self, bus, arguments=()):
        argv = ["image_picker.py", *arguments]
        with mock.patch.object(self.module.Gio, "bus_get_sync", return_value=bus), \
                mock.patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(self.stdout):
            return self.module.main()

    def options_of(self, bus):
        return bus.calls[0]["params"].value[2]

    def test_open_file_call_targets_the_portal(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus)
        call = bus.calls[0]
        self.assertEqual(call["bus_name"], "org.freedesktop.portal.Desktop")
        self.assertEqual(call["path"], "/org/freedesktop/portal/desktop")
        self.assertEqual(call["interface"], "org.freedesktop.portal.FileChooser")
        self.assertEqual(call["method"], "OpenFile")
        options = self.options_of(bus)
        self.assertEqual(options["handle_token"].value, f"picker_{os.getpid()}")
        self.assertFalse(options["multiple"].value)

    def test_filter_json_becomes_portal_filter_variants(self):
        bus = FakeBus(response=(1, {}))
        self.run_main(bus, ["--filters", json.dumps(["Images (*.png *.jpg)", "All (*)"])])
        filters = self.options_of(bus)["filters"]
        self.assertEqual(filters.type_string, "a(sa(us))")
        self.assertEqual(filters.value, [
            ("Images", [(0, "*.png"), (0, "*.jpg")]),
            ("All", [(0, "*")]),
        ])

    def test_cancelled_portal_response_is_silent_success(self):
        bus = FakeBus(response=(1, {}))
        self.assertEqual(self.run_main(bus), 0)
        self.assertEqual(self.stdout.getvalue(), "")

    def test_portal_error_response_raises(self):
        bus = FakeBus(response=(2, {}))
        with self.assertRaises(ValueError):
            self.run_main(bus)

    def test_selected_file_is_printed_as_json(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "avatar.png"
            source.write_bytes(b"pixels")
            bus = FakeBus(response=(0, {"uris": [f"file://{quote(str(source))}"]}))
            code = self.run_main(bus)
            self.assertEqual(code, 0)
            self.assertEqual(json.loads(self.stdout.getvalue()), str(source))

    def test_directory_mode_rejects_a_file(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "file.txt"
            source.write_text("not a directory", encoding="utf-8")
            bus = FakeBus(response=(0, {"uris": [f"file://{quote(str(source))}"]}))
            with self.assertRaises(ValueError):
                self.run_main(bus, ["--directory"])

    def test_profile_dir_copies_the_selection(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "avatar.png"
            source.write_bytes(b"avatar-bytes")
            profile = Path(directory) / "profile-dir"
            bus = FakeBus(response=(0, {"uris": [f"file://{quote(str(source))}"]}))
            code = self.run_main(bus, ["--profile-dir", str(profile)])
            self.assertEqual(code, 0)
            target = Path(json.loads(self.stdout.getvalue()))
            self.assertEqual(target, profile / "profile.png")
            self.assertEqual(target.read_bytes(), b"avatar-bytes")

    def test_profile_dir_keeps_the_extension_and_adds_a_png_copy(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "avatar.jpg"
            source.write_bytes(b"jpeg-bytes")
            profile = Path(directory) / "profile-dir"
            bus = FakeBus(response=(0, {"uris": [f"file://{quote(str(source))}"]}))
            self.run_main(bus, ["--profile-dir", str(profile)])
            self.assertEqual((profile / "profile.jpg").read_bytes(), b"jpeg-bytes")
            self.assertEqual((profile / "profile.png").read_bytes(), b"jpeg-bytes")


if __name__ == "__main__":
    unittest.main()