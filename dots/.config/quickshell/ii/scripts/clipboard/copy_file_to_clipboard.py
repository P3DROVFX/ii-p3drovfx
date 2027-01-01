#!/usr/bin/env python3
"""Put files or folders on the Wayland clipboard the way a file manager's Copy or Cut does.

`wl-copy --type text/uri-list` offers a single MIME type, and every target
picks a different one when deciding that a paste is a *file* and not text:
Electron and Qt apps (Discord, Telegram) and Chromium read `text/uri-list`,
GTK3 file managers (Nemo, Thunar, Caja) read `x-special/gnome-copied-files`,
and GTK4 apps go through the xdg-desktop-portal transfer types. GTK's own
file-list provider offers all of them at once, which is what a file manager
itself puts on the clipboard when you press Ctrl+C on a file.

The process owns the selection, so it stays alive until another client takes
the clipboard -- the same lifetime rule `wl-copy` follows. Without GTK, or
without a display, the copy falls back to a plain
`wl-copy --type text/uri-list`.

`--cut` marks them to be moved: the first line of GNOME's type, and KDE's own one (Dolphin).

Usage: copy_file_to_clipboard.py [--cut] /absolute/path/to/file...
"""

import os
import sys
from urllib.parse import quote


def uri_for(path):
    return "file://" + quote(path)


def copy_with_wl_clipboard(uris):
    os.execvp("wl-copy", ["wl-copy", "--type", "text/uri-list", "\r\n".join(uris)])


def copy_with_gtk(paths, uris, cut):
    import gi

    gi.require_version("Gdk", "4.0")
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gdk, Gio, GLib, Gtk

    Gtk.init()
    display = Gdk.Display.get_default()
    if display is None:
        raise RuntimeError("no display")

    clipboard = display.get_clipboard()
    loop = GLib.MainLoop()
    ours = False

    def on_changed(_clipboard):
        nonlocal ours
        if clipboard.is_local():
            ours = True
        elif ours:
            # Another client took the selection; nothing left to serve.
            loop.quit()

    clipboard.connect("changed", on_changed)
    targets = [Gio.File.new_for_path(path) for path in paths]
    offers = [("x-special/gnome-copied-files", "\n".join(["cut" if cut else "copy", *uris]))]
    if cut:
        offers.append(("application/x-kde-cutselection", "1"))
    clipboard.set_content(Gdk.ContentProvider.new_union([
        *(Gdk.ContentProvider.new_for_bytes(mime, GLib.Bytes.new(text.encode())) for mime, text in offers),
        Gdk.ContentProvider.new_for_value(Gdk.FileList.new_from_list(targets)),
    ]))
    loop.run()


def main():
    args = sys.argv[1:]
    cut = args[:1] == ["--cut"]
    given = args[1:] if cut else args
    if not given:
        print(f"usage: {sys.argv[0]} [--cut] PATH...", file=sys.stderr)
        return 2

    paths = [os.path.abspath(path) for path in given]
    paths = [path for path in paths if os.path.isfile(path) or os.path.isdir(path)]
    if not paths:
        print(f"not a file or folder: {given[0]}", file=sys.stderr)
        return 1

    uris = [uri_for(path) for path in paths]
    try:
        copy_with_gtk(paths, uris, cut)
    except Exception as error:
        print(f"gtk clipboard unavailable ({error}); falling back to wl-copy", file=sys.stderr)
        copy_with_wl_clipboard(uris)
    return 0


if __name__ == "__main__":
    sys.exit(main())
