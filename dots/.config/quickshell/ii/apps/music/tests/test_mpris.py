"""Run with dbus-run-session -- python3 apps/music/tests/test_mpris.py."""
import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

from test_integrations import APPS, prepare_root

HARNESS = """
//@ pragma UseQApplication
import QtQuick
import Quickshell
import qs.music
ShellRoot {
    Component.onCompleted: {
        MusicMpris.start();
        MusicPlayer.queue.append(MusicPlayer.normalizeTrack({
            title: "Canção", videoId: "test", artists: ["Artist"], album: "Album",
            durationMs: 180000
        }, ""));
        MusicPlayer.applyCurrentFromQueue(0);
        MusicPlayer.state = "playing";
    }
    Timer {
        interval: 50
        running: !MusicIntegrations.prefs.private
        repeat: true
        onTriggered: {
            if (MusicMpris.busy || !MusicMpris.available || MusicMpris.connected) return;
            MusicMpris.auth(MusicMpris.pending ? "session" : "token");
        }
    }
    Connections {
        target: MusicMpris
        function onRaiseRequested() {
            MusicMpris.auth("logout");
            MusicIntegrations.save({private: true});
        }
    }
    Timer { interval: 15000; running: true; onTriggered: Qt.quit() }
}
"""


def main():
    assert os.getenv("DBUS_SESSION_BUS_ADDRESS", "").startswith("unix:path=/tmp/")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        log = prepare_root(root)
        scripts = root / "scripts/ytmusic"
        for name in ("mpris.py", "scrobbler.py"):
            shutil.copyfile(APPS / "scripts/ytmusic" / name, scripts / name)
        local = root / ".local/lib/ii-music"
        local.mkdir(parents=True)
        signon = local / "mpris-scrobbler-signon"
        signon.write_text("""#!/bin/sh
set -eu
dir=$XDG_DATA_HOME/mpris-scrobbler
mkdir -p "$dir"
echo '[lastfm]' > "$dir/credentials"
echo 'enabled = true' >> "$dir/credentials"
echo "$1 = fixture" >> "$dir/credentials"
""")
        daemon = local / "mpris-scrobbler"
        daemon.write_text("""#!/usr/bin/python3
import dbus, os, time, pathlib
bus = dbus.SessionBus()
for _ in range(100):
    if bus.name_has_owner("org.mpris.MediaPlayer2.iiMusic"):
        obj = bus.get_object("org.mpris.MediaPlayer2.iiMusic", "/org/mpris/MediaPlayer2")
        data = obj.Get("org.mpris.MediaPlayer2.Player", "Metadata", dbus_interface=dbus.PROPERTIES_IFACE)
        pathlib.Path(os.environ["HOME"], "observed").write_text(data["xesam:title"])
        time.sleep(10)
        break
    time.sleep(.02)
""")
        for path in (daemon, signon):
            path.chmod(0o700)
        entry = root / "test.qml"
        entry.write_text(HARNESS.lstrip())
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   INTEGRATIONS_TEST_LOG=str(log), HOME=tmp, XDG_RUNTIME_DIR=str(root / "runtime"))
        for name in ("state", "data", "config", "cache"):
            env["XDG_" + name.upper() + "_HOME"] = str(root / name)
        for name in ("DISPLAY", "WAYLAND_DISPLAY", "MUSIC_FAKE", "HYPRLAND_INSTANCE_SIGNATURE"):
            env.pop(name, None)
        with subprocess.Popen(["qs", "-p", entry], env=env) as proc:
            def ctl(*args):
                return subprocess.run(["playerctl", "-p", "iiMusic", *args],
                    capture_output=True, text=True, timeout=3).stdout.strip()

            def expect(args, value):
                for _ in range(50):
                    result = ctl(*args)
                    if result == value:
                        return
                    time.sleep(.05)
                raise AssertionError((args, value, result))

            try:
                expect(["status"], "Playing")
                expect(["metadata", "title"], "Canção")
                expect(["metadata", "artist"], "Artist")
                expect(["metadata", "album"], "Album")
                for _ in range(50):
                    if (root / "observed").exists():
                        break
                    time.sleep(.05)
                assert (root / "observed").read_text() == "Canção"
                credentials = root / "data/ii-music/external/mpris-scrobbler/credentials"
                assert credentials.stat().st_mode & 0o077 == 0
                ctl("pause")
                expect(["status"], "Paused")
                ctl("position", "30")
                expect(["position"], "30.000000")
                ctl("volume", "0.35")
                expect(["volume"], "0.350000")
                ctl("play")
                expect(["status"], "Playing")
                subprocess.run(["gdbus", "call", "--session", "-d", "org.mpris.MediaPlayer2.iiMusic",
                                "-o", "/org/mpris/MediaPlayer2", "-m", "org.mpris.MediaPlayer2.Raise"], check=True)
                expect(["status"], "")
                for _ in range(50):
                    if not credentials.exists():
                        break
                    time.sleep(.05)
                assert not credentials.exists()
                print("MPRIS OK")
            finally:
                proc.terminate()
                proc.wait(3)


if __name__ == "__main__":
    main()
