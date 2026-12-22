#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["PySide6==6.11.2"]
# ///
"""One-time, off-the-record web login. No browser profile or persistent WebEngine data."""

import json
import os
import subprocess
import sys
from pathlib import Path

from PySide6.QtCore import QObject, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtWebEngineQuick import QQuickWebEngineProfile, QtWebEngineQuick

from region import tr

# The app tells them apart: closed by the user, and nobody finished in time.
CLOSED = 10
TIMED_OUT = 11


def palette():
    """The shell's colors, so the window looks like part of it."""
    path = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    try:
        found = json.loads((path / "quickshell/user/generated/colors.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        found = {}
    names = {
        "surface": ("surface", "#141218"),
        "field": ("surface_container_high", "#2b2930"),
        "text": ("on_surface", "#e6e0e9"),
        "subtext": ("on_surface_variant", "#cac4d0"),
        "primary": ("primary", "#d0bcff"),
        "onPrimary": ("on_primary", "#381e72"),
    }
    return {name: found.get(key) or default for name, (key, default) in names.items()}


class Session(QObject):
    result = Signal(str)

    def __init__(self, profile):
        super().__init__()
        self.values = {}
        self.saved = False
        store = profile.cookieStore()
        store.cookieAdded.connect(self.add)
        store.cookieRemoved.connect(self.remove)

    def add(self, cookie):
        if cookie.domain().lower().lstrip(".") not in (
            "youtube.com",
            "music.youtube.com",
        ):
            return
        if not cookie.isSecure() or cookie.path() != "/":
            return
        name = bytes(cookie.name()).decode("ascii", errors="ignore")
        if name in (
            "SAPISID",
            "SSID",
            "__Secure-1PAPISID",
            "__Secure-3PAPISID",
            "__Secure-1PSID",
            "__Secure-3PSID",
            "__Secure-1PSIDTS",
            "__Secure-3PSIDTS",
            "__Secure-1PSIDCC",
            "__Secure-3PSIDCC",
        ):
            self.values[name] = bytes(cookie.value())

    def remove(self, cookie):
        name = bytes(cookie.name()).decode("ascii", errors="ignore")
        if self.values.get(name) == bytes(cookie.value()):
            self.values.pop(name, None)

    @Slot(QUrl)
    def save(self, url):
        if (
            url.scheme() != "https"
            or url.host() != "music.youtube.com"
            or not (self.values.get("SAPISID") or self.values.get("__Secure-3PAPISID"))
        ):
            self.result.emit(tr("Finish signing in to YouTube Music before connecting."))
            return
        data = b"; ".join(k.encode() + b"=" + v for k, v in self.values.items())
        try:
            subprocess.run(
                [
                    "secret-tool",
                    "store",
                    "--label=II Music Web",
                    "application",
                    "ii-ytmusic",
                    "type",
                    "web",
                ],
                input=data,
                timeout=20,
                capture_output=True,
                check=True,
            )
        except (OSError, subprocess.SubprocessError):
            self.result.emit(tr("Could not save the session in the system keyring."))
            return
        self.saved = True
        QGuiApplication.exit(0)


def main():
    test = "--check" in sys.argv
    if test:
        os.environ.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
    QtWebEngineQuick.initialize()
    app = QGuiApplication([sys.argv[0]])
    profile = QQuickWebEngineProfile()
    profile.setOffTheRecord(True)
    session = Session(profile)
    engine = QQmlApplicationEngine()
    engine.setInitialProperties(
        {
            "webProfile": profile,
            "session": session,
            "testMode": test,
            "colors": palette(),
            "texts": {
                "title": tr("ii Music · Connect YouTube Music"),
                "intro": tr(
                    "This is Google's own page, in a private window. ii Music does not read your password: "
                    "it keeps only the YouTube session, in your system keyring."
                ),
                "ready": tr("Signed in? Press Connect to finish. Nothing else from this window is kept."),
                "connect": tr("Connect"),
                "blocked": tr("The sign-in tried to open %1, which is not a Google page, so it stopped there."),
            },
        }
    )
    engine.load(
        QUrl.fromLocalFile(str(Path(__file__).with_name("WebLogin.qml").resolve()))
    )
    if not engine.rootObjects() or not profile.isOffTheRecord():
        return 1
    if test:
        QTimer.singleShot(750, app.quit)
    else:
        print("opened", flush=True)
        # Time for a second step on the phone, or to look for a password.
        QTimer.singleShot(900000, lambda: app.exit(TIMED_OUT))
    code = app.exec()
    if not test and code == 0 and not session.saved:
        code = CLOSED
    del engine
    return code


if __name__ == "__main__":
    sys.exit(main())
