"""Closing the window ends the music and every process; minimizing keeps it, also with the mixer.

Runs the real app offscreen, with made songs, muted. Needs qs, ffmpeg, mpv, and numpy and scipy for the
mixer (skipped without them). No account and no network.
"""

import importlib.util
import json
import os
import shutil
import signal
import subprocess
import tempfile
import time
from pathlib import Path

from test_base import APPS, write_test_config

HERE = Path(__file__).resolve().parent


class App:
    def __init__(self, root: Path, mixer: bool):
        self.root = root
        write_test_config(root)
        for item in APPS.iterdir():
            if item.name != "music.qml":
                (root / item.name).symlink_to(item)
        shutil.copyfile(APPS / "music.qml", root / "music.qml")
        shutil.copyfile(HERE / "close.qml", root / "close.qml")
        state = root / "state/quickshell/user/apps"
        state.mkdir(parents=True)
        # closeToTray: a choice of older versions. It must change nothing.
        (state / "music.json").write_text(json.dumps(
            {"version": 1, "mixer": mixer, "muted": True, "sourceStartup": "local", "closeToTray": True}))
        # Nothing here can download: the mixer's own fetch waits for this one.
        (root / "bin").mkdir()
        (root / "bin/yt-dlp").write_text("#!/bin/sh\nsleep 120\n")
        (root / "bin/yt-dlp").chmod(0o700)
        songs = []
        for i, tone in enumerate((220, 277, 330)):
            songs.append(str(root / f"{i} song.flac"))
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"sine={tone}:duration=90",
                            "-metadata", f"title=Song {i}", songs[-1]], check=True)
        request = root / "runtime/ii-music-open.test"
        request.write_text("\0".join(songs) + "\0")
        # The backend is downloaded once (backend-bundle.sh): use the one that is there.
        data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
        (root / "data/ii-music").symlink_to(data / "ii-music")
        self.env = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software",
                    "II_MUSIC_MIX_SILENT": "1", "II_MUSIC_OPEN": str(request), "PATH": f"{root}/bin:{os.environ['PATH']}",
                    **{f"XDG_{k.upper()}_HOME": str(root / k) for k in ("state", "config", "cache", "data")},
                    "XDG_RUNTIME_DIR": str(root / "runtime")}
        self.env.pop("WAYLAND_DISPLAY", None)
        self.log = open(root / "log", "w+", encoding="utf-8")
        self.proc = subprocess.Popen(["qs", "-p", str(root / "close.qml")], env=self.env, stdout=self.log,
                                     stderr=subprocess.STDOUT, start_new_session=True)

    def ipc(self, *call: str, entry: str = "close.qml") -> str:
        return subprocess.run(["qs", "-p", str(self.root / entry), "ipc", "call", *call], env=self.env,
                              capture_output=True, text=True, timeout=10, check=False).stdout

    def state(self) -> dict:
        try:
            return json.loads(self.ipc("close", "state"))
        except ValueError:
            return {}

    def processes(self) -> dict:
        """Everything alive that got this app's runtime folder, whoever its parent is now."""
        mark = f"XDG_RUNTIME_DIR={self.root}/runtime".encode()
        found = {}
        for p in Path("/proc").iterdir():
            try:
                if p.name.isdigit() and mark in (p / "environ").read_bytes().split(b"\0"):
                    cmd = (p / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace").strip()
                    if cmd and " ipc call " not in cmd:
                        found[int(p.name)] = cmd
            except OSError:
                pass
        return found

    def until(self, wanted, what: str, seconds: float = 40):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if got := wanted():
                return got
            time.sleep(0.15)
        self.log.seek(0)
        raise AssertionError(f"{what}: {self.state()} {self.processes()}\n{self.log.read()[-3000:]}")

    def stop(self):
        for pid in self.processes():
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        self.log.close()


def check(mixer: bool, minimize: bool, fetch: bool = False) -> None:
    with tempfile.TemporaryDirectory(prefix="ii-music-close-") as tmp:
        app = App(Path(tmp), mixer)
        try:
            def playing():
                s = app.state()
                return s if s.get("state") == "playing" and s["positionMs"] > 500 and s["mixing"] == mixer else None

            before = app.until(playing, "nothing plays")
            assert before["window"] and before["count"] == 3, before
            if minimize:
                app.ipc("music", "background")
                tray = app.until(lambda: (s := app.state()).get("background") and not s["window"] and s, "still has a window")
                time.sleep(1)
                tray = app.state()
                assert playing() and tray["positionMs"] > before["positionMs"], (before, tray)
                assert (tray["index"], tray["count"], tray["title"]) == (0, 3, before["title"]), tray
                assert sum("mix_daemon" in c for c in app.processes().values()) == 1, app.processes()
                app.ipc("music", "open")
                app.until(lambda: app.state().get("window") and playing(), "does not come back playing")
            if fetch:
                app.ipc("close", "fetch")
                app.until(lambda: any("yt-dlp" in c for c in app.processes().values()), "the mixer fetches nothing")
            app.ipc("close", "closeWindow")
            app.until(lambda: app.proc.poll() is not None, "the app did not end", 8)
            app.until(lambda: not app.processes(), "processes left behind", 5)
        finally:
            app.stop()
    print("close", "mixer" if mixer else "backend", "minimized before" if minimize else "", "fetching" if fetch else "", "OK", flush=True)


def main() -> None:
    check(mixer=False, minimize=False)
    if not all(map(importlib.util.find_spec, ("numpy", "scipy"))):
        return print("mixer SKIP (no numpy or scipy)")
    check(mixer=True, minimize=False)
    check(mixer=True, minimize=True)
    check(mixer=True, minimize=False, fetch=True)


if __name__ == "__main__":
    main()
