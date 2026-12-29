"""Run with dbus-run-session -- python3 apps/music/tests/test_mpris.py."""
import json
import os
import shutil
import socket
import subprocess
import sys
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
    property var cases: [
        {
            name: "ytm_w_h",
            coverUrl: "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj",
            expected: "https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj"
        },
        {
            name: "ytm_proto_relative",
            coverUrl: "//yt3.ggpht.com/xyz=s120-c-k-c0x00ffffff-no-rj",
            expected: "https://yt3.ggpht.com/xyz=s1200-c-k-c0x00ffffff-no-rj"
        },
        {
            name: "local_file",
            coverUrl: "file:///tmp/ii-music-test/cover.jpg",
            expected: "file:///tmp/ii-music-test/cover.jpg"
        },
        {
            name: "jellyfin_upgrade",
            coverUrl: "http://jellyfin.local:8096/Items/abc123/Images/Primary?tag=deadbeef&maxWidth=512",
            expected: "http://jellyfin.local:8096/Items/abc123/Images/Primary?tag=deadbeef&maxWidth=1200"
        },
        {
            name: "jellyfin_keep_larger",
            coverUrl: "http://jellyfin.local:8096/Items/abc123/Images/Primary?maxWidth=1600",
            expected: "http://jellyfin.local:8096/Items/abc123/Images/Primary?maxWidth=1600"
        },
        {
            name: "signed_google_untouched",
            coverUrl: "https://lh3.googleusercontent.com/abc=w120-h120?Signature=sig123&Expires=999999",
            expected: "https://lh3.googleusercontent.com/abc=w120-h120?Signature=sig123&Expires=999999"
        },
        {
            name: "signed_ytimg_untouched",
            coverUrl: "https://i.ytimg.com/vi/abc/hqdefault.jpg?sqp=-oaymw&rs=abc",
            expected: "https://i.ytimg.com/vi/abc/hqdefault.jpg?sqp=-oaymw&rs=abc"
        },
        {
            name: "unsupported_host",
            coverUrl: "https://example.com/covers/album.jpg",
            expected: "https://example.com/covers/album.jpg"
        },
        {
            name: "spoofed_host",
            coverUrl: "https://evil.example/?x=googleusercontent.com/a=w120-h120",
            expected: "https://evil.example/?x=googleusercontent.com/a=w120-h120"
        },
        {
            name: "userinfo_blocked",
            coverUrl: "https://user:pass@jellyfin.local:8096/Items/abc123/Images/Primary?maxWidth=512",
            expected: ""
        },
        {
            name: "apikey_blocked",
            coverUrl: "https://jellyfin.local:8096/Items/abc123/Images/Primary?maxWidth=512&api_key=SECRET",
            expected: ""
        },
        {
            name: "emby_token_blocked",
            coverUrl: "https://jellyfin.local:8096/Items/abc123/Images/Primary?X-Emby-Token=SECRET&maxWidth=512",
            expected: ""
        },
        {
            name: "data_uri_blocked",
            coverUrl: "data:image/png;base64,iVBORw0KGgo=",
            expected: ""
        }
    ]
    property string artResult: ""
    property bool artVerified: false
    Component.onCompleted: {
        const results = {};
        for (const c of cases)
            results[c.name] = MusicMpris.mprisArtUrl(c.coverUrl);
        artResult = JSON.stringify(results);
        console.info("ART_RESULTS=" + artResult);
        MusicMpris.start();
        MusicPlayer.queue.append(MusicPlayer.normalizeTrack({
            title: "Canção", videoId: "test", artists: ["Artist"], album: "Album",
            coverUrl: "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj",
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
        target: MusicPlayer
        function onVolumeChanged() {
            if (!artVerified && Math.abs(MusicPlayer.volume - 0.35) < 0.01) {
                artVerified = true;
                MusicIntegrations.save({cover: false});
            }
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


def test_bridge_safe_art_url():
    sys.path.insert(0, str(APPS / "scripts/ytmusic"))
    import mpris

    assert mpris.safe_art_url("https://lh3.googleusercontent.com/abc=w1200-h1200") == "https://lh3.googleusercontent.com/abc=w1200-h1200"
    assert mpris.safe_art_url("http://jellyfin.local:8096/Items/1/Images/Primary?maxWidth=1200") == "http://jellyfin.local:8096/Items/1/Images/Primary?maxWidth=1200"
    assert mpris.safe_art_url("file:///tmp/cover.jpg") == "file:///tmp/cover.jpg"
    assert mpris.safe_art_url("https://user:pass@example.com/a.jpg") == ""
    assert mpris.safe_art_url("https://example.com/a.jpg?api_key=secret") == ""
    assert mpris.safe_art_url("https://example.com/a.jpg?X-Emby-Token=secret") == ""
    assert mpris.safe_art_url("https://example.com/a.jpg?token=secret") == ""
    assert mpris.safe_art_url("https://example.com/a.jpg?Signature=ok&Expires=123") == "https://example.com/a.jpg?Signature=ok&Expires=123"
    assert mpris.safe_art_url("data:image/png;base64,abc") == ""
    assert mpris.safe_art_url("ftp://example.com/a.jpg") == ""
    assert mpris.safe_art_url("") == ""
    assert mpris.safe_art_url("https://[invalid/a.jpg") == ""
    assert mpris.safe_art_url("https://[::1/a.jpg") == ""
    assert mpris.safe_art_url("https:///a.jpg") == ""
    assert mpris.safe_art_url("http://:8096/a.jpg") == ""
    assert mpris.safe_art_url("https://example.com:bad/a.jpg") == ""
    assert mpris.safe_art_url("https://[::1]:8096/Items/1/Images/Primary") == "https://[::1]:8096/Items/1/Images/Primary"


def test_scrobbler_names_what_is_missing():
    """`status` must tell a missing dependency apart from a missing mpris-scrobbler."""
    script = APPS / "scripts/ytmusic/scrobbler.py"
    with tempfile.TemporaryDirectory() as tmp:
        home, tools = Path(tmp, "home"), Path(tmp, "bin")
        stubs = Path(tmp, "stubs")
        for path in (home, tools, stubs):
            path.mkdir()

        def status(**extra):
            env = {"HOME": str(home), "XDG_DATA_HOME": str(home), "PATH": str(tools), **extra}
            result = subprocess.run([sys.executable, script, "status"], env=env,
                                    capture_output=True, text=True, timeout=10, check=True)
            return json.loads(result.stdout)

        def add(name):
            (tools / name).write_text("#!/bin/sh\n")
            (tools / name).chmod(0o700)

        assert status()["missing"] == ["mpris-scrobbler", "dbus-daemon"]
        add("mpris-scrobbler")
        assert "mpris-scrobbler" in status()["missing"], "signon is needed too"
        add("mpris-scrobbler-signon")
        assert status()["missing"] == ["dbus-daemon"]
        add("dbus-daemon")
        result = status()
        assert result["available"] and result["missing"] == [], result
        (stubs / "dbus.py").write_text("raise ImportError")
        result = status(PYTHONPATH=str(stubs))
        assert not result["available"] and result["missing"] == ["python-dbus"], result


def main():
    test_bridge_safe_art_url()
    test_scrobbler_names_what_is_missing()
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
import dbus, json, os, time, pathlib
bus = dbus.SessionBus()
for _ in range(100):
    if bus.name_has_owner("org.mpris.MediaPlayer2.iiMusic"):
        obj = bus.get_object("org.mpris.MediaPlayer2.iiMusic", "/org/mpris/MediaPlayer2")
        data = obj.Get("org.mpris.MediaPlayer2.Player", "Metadata", dbus_interface=dbus.PROPERTIES_IFACE)
        pathlib.Path(os.environ["HOME"], "observed").write_text(json.dumps({
            "title": str(data.get("xesam:title", "")),
            "artUrl": str(data.get("mpris:artUrl", "")),
        }))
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
        with subprocess.Popen(["qs", "-p", entry], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as proc:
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
                expect(["metadata", "mpris:artUrl"], "https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj")
                # The shell finds the queue through this path; the queue is not on the bus.
                queue = ctl("metadata", "ii:queue")
                assert queue.startswith(str(root / "runtime")), queue
                with socket.socket(socket.AF_UNIX) as sock:
                    sock.settimeout(3)
                    sock.connect(queue)
                    sock.sendall(b'{"op":"watch","before":0,"after":5}\n')
                    rows = json.loads(sock.makefile("r").readline())["rows"]
                assert [r["title"] for r in rows] == ["Canção"], rows
                for _ in range(50):
                    if (root / "observed").exists():
                        break
                    time.sleep(.05)
                observed = json.loads((root / "observed").read_text())
                assert observed["title"] == "Canção", observed
                assert observed["artUrl"] == "https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj", observed
                credentials = root / "data/ii-music/external/mpris-scrobbler/credentials"
                assert credentials.stat().st_mode & 0o077 == 0
                ctl("pause")
                expect(["status"], "Paused")
                ctl("position", "30")
                expect(["position"], "30.000000")
                ctl("volume", "0.35")
                expect(["volume"], "0.350000")
                expect(["metadata", "mpris:artUrl"], "")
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
            finally:
                proc.terminate()
                out, _ = proc.communicate(timeout=3)
            art_line = next((l for l in out.splitlines() if "ART_RESULTS=" in l), "")
            assert art_line, f"Missing ART_RESULTS in output:\n{out}"
            raw_json = art_line.split("ART_RESULTS=", 1)[1].strip()
            results = json.loads(raw_json)
            expected_cases = {
                "ytm_w_h": "https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj",
                "ytm_proto_relative": "https://yt3.ggpht.com/xyz=s1200-c-k-c0x00ffffff-no-rj",
                "local_file": "file:///tmp/ii-music-test/cover.jpg",
                "jellyfin_upgrade": "http://jellyfin.local:8096/Items/abc123/Images/Primary?tag=deadbeef&maxWidth=1200",
                "jellyfin_keep_larger": "http://jellyfin.local:8096/Items/abc123/Images/Primary?maxWidth=1600",
                "signed_google_untouched": "https://lh3.googleusercontent.com/abc=w120-h120?Signature=sig123&Expires=999999",
                "signed_ytimg_untouched": "https://i.ytimg.com/vi/abc/hqdefault.jpg?sqp=-oaymw&rs=abc",
                "unsupported_host": "https://example.com/covers/album.jpg",
                "spoofed_host": "https://evil.example/?x=googleusercontent.com/a=w120-h120",
                "userinfo_blocked": "",
                "apikey_blocked": "",
                "emby_token_blocked": "",
                "data_uri_blocked": "",
            }
            for k, exp in expected_cases.items():
                assert results.get(k) == exp, (k, results.get(k), exp)
            print("MPRIS OK")


if __name__ == "__main__":
    main()
