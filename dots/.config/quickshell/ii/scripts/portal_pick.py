#!/usr/bin/env python3
"""Pick files or a folder through xdg-desktop-portal's FileChooser.

The user's preferred FileChooser backend (portals.conf) answers, so the shell's
apps get the same picker as every other app instead of Qt's own dialog.

Usage: portal_pick.py [--title T] [--directory] [--multiple] [--folder START]
                      [--filter "Name|*.ext;*.ext2"]...
Prints one selected path per line. Exit 0 = picked, 1 = cancelled,
2 = no portal (the caller falls back to its own dialog).
"""
import argparse
import os
import random
import sys
from urllib.parse import unquote, urlparse

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--title", default="")
    parser.add_argument("--directory", action="store_true")
    parser.add_argument("--multiple", action="store_true")
    parser.add_argument("--folder", default="")
    # Repeatable; the first one is the picker's initial filter.
    parser.add_argument("--filter", action="append", default=[])
    args = parser.parse_args()

    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except GLib.Error:
        return 2

    token = "ii%d" % random.randrange(1 << 30)
    sender = bus.get_unique_name().lstrip(":").replace(".", "_")
    request_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
    loop = GLib.MainLoop()
    result = {"code": 2, "paths": []}

    def on_response(_conn, _sender, _path, _iface, _signal, params):
        code, results = params.unpack()
        result["code"] = 0 if code == 0 else 1
        for uri in results.get("uris", []):
            parsed = urlparse(uri)
            if parsed.scheme == "file":
                result["paths"].append(unquote(parsed.path))
        loop.quit()

    # Subscribe before the call so a fast answer is not missed.
    bus.signal_subscribe(BUS, "org.freedesktop.portal.Request", "Response", request_path,
                         None, Gio.DBusSignalFlags.NONE, on_response)

    options = {
        "handle_token": GLib.Variant("s", token),
        "modal": GLib.Variant("b", True),
        "multiple": GLib.Variant("b", args.multiple),
        "directory": GLib.Variant("b", args.directory),
    }
    filters = []
    for spec in args.filter:
        name, _, patterns = spec.partition("|")
        globs = [(0, pattern.strip()) for pattern in patterns.split(";") if pattern.strip()]
        if name and globs:
            filters.append((name, globs))
    if filters:
        options["filters"] = GLib.Variant("a(sa(us))", filters)
        options["current_filter"] = GLib.Variant("(sa(us))", filters[0])
    if args.folder and os.path.isdir(args.folder):
        options["current_folder"] = GLib.Variant("ay", os.fsencode(args.folder) + b"\0")
    try:
        bus.call_sync(BUS, PATH, "org.freedesktop.portal.FileChooser", "OpenFile",
                      GLib.Variant("(ssa{sv})", ("", args.title, options)),
                      GLib.VariantType("(o)"), Gio.DBusCallFlags.NONE, 10000, None)
    except GLib.Error as error:
        print(error.message, file=sys.stderr)
        return 2

    loop.run()
    for path in result["paths"]:
        print(path)
    return result["code"]


if __name__ == "__main__":
    sys.exit(main())
