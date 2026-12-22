#!/usr/bin/env python3
"""The queue socket the shell reads for the phone: window, change push, selection by id.

Offscreen with MUSIC_FAKE=empty in an isolated root: no network, no D-Bus, no user data.
"""

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]


def main():
    with tempfile.TemporaryDirectory(prefix="ii-mql-") as tmp:
        root = Path(tmp)
        for name in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml", "music"):
            (root / name).symlink_to(APPS / name)
        shutil.copyfile(TESTS_DIR / "queue_link.qml", root / "queue_link.qml")
        (root / "state/quickshell/user/generated").mkdir(parents=True)
        (root / "state/quickshell/user/generated/colors.json").write_text("{}")
        (root / "run").mkdir(mode=0o700)
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software", MUSIC_FAKE="empty",
                   QT_LOGGING_RULES="qml.info=true", XDG_RUNTIME_DIR=str(root / "run"), II_SANDBOX="1")
        for name in ("state", "data", "config", "cache"):
            env["XDG_" + name.upper() + "_HOME"] = str(root / name)
        for name in ("DISPLAY", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE"):
            env.pop(name, None)
        proc = subprocess.Popen(["qs", "-p", root / "queue_link.qml"], env=env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        log = []
        try:
            for line in proc.stdout:
                log.append(line)
                if "ADDRESS=" in line:
                    address = line.split("ADDRESS=", 1)[1].split("\x1b")[0].strip()
                    break
            else:
                raise AssertionError("no socket")
            with socket.socket(socket.AF_UNIX) as sock:
                sock.settimeout(8)
                sock.connect(address)
                lines = sock.makefile("r")

                def send(**msg):
                    sock.sendall((json.dumps(msg) + "\n").encode())

                def until(index):
                    while True:
                        got = json.loads(lines.readline())
                        if got["index"] == index:
                            return got

                send(op="watch", before=1, after=2)
                got = until(3)
                assert [r["title"] for r in got["rows"]] == ["Song 2", "Song 3", "Song 4", "Song 5"], got
                assert (got["start"], got["total"]) == (2, 35), got
                row = got["rows"][0]
                assert row["artist"] == "Artist 2" and row["length"] == 2000, row
                assert row["cover"].endswith("c2=w180-h180-l90-rj"), row

                send(op="watch", before=0, after=100)
                rows = until(3)["rows"]
                assert rows[-1]["title"] == "Song 34" and len({r["id"] for r in rows}) == 32, rows

                send(op="select", id=rows[4]["id"])
                assert until(7)["rows"][0]["title"] == "Song 7"
                # Past the player's window: it is rebuilt around the row.
                send(op="select", id=rows[-1]["id"])
                assert until(34)["rows"][0]["title"] == "Song 34"
                send(op="select", id="gone")
                sock.sendall(b"not json\n")
                send(op="watch", before=0, after=0)
                assert until(34)["rows"][0]["title"] == "Song 34"
        except Exception:
            proc.terminate()
            print("".join(log) + proc.communicate(timeout=5)[0], file=sys.stderr)
            raise
        proc.terminate()
        log.append(proc.communicate(timeout=5)[0])
        bad = [l for l in "".join(log).splitlines() if "MusicQueueLink" in l]
        assert not bad, "\n".join(bad)
    print("QUEUE LINK OK")


if __name__ == "__main__":
    main()
