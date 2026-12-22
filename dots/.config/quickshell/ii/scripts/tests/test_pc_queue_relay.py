#!/usr/bin/env python3
"""The PC's queue on its way to the phone: the "PC's queue" part of IiLinkService, alone.

The part is cut out of the service and run offscreen with stand-ins for the link and the
player, against a fake player on the other end of the socket.
"""

import json
import os
import re
import shutil
import socket
import subprocess
import tempfile
from pathlib import Path

II = Path(__file__).resolve().parents[2]
HARNESS = """
import QtQuick
import Quickshell
import Quickshell.Io
ShellRoot {
    id: root
    QtObject { id: directories; property string cache: Quickshell.env("XDG_CACHE_HOME") }
    readonly property var stubs: ({ Directories: directories, FileUtils: { trimFileProtocol: p => p } })
    property var pcMediaPlayer: ({ metadata: { "ii:queue": Quickshell.env("QUEUE_SOCKET") } })
    property var connections: ({ phone: true })
    property int _fileSerial: 0
    readonly property string helperDir: "@HELPERS@"
    function sendTo(dev, m) { console.info("OUT=" + JSON.stringify({ dev: dev, m: m })); }
    function send(m) { console.info("OUT=" + JSON.stringify(m)); }
    IpcHandler {
        target: "test"
        function run(arg: string): string { return root._runPcQueue("phone", JSON.parse(arg)); }
        function leave(): void { root.pcMediaPlayer = null; }
    }
    Component.onCompleted: console.info("READY")
@PART@
}
"""


def main():
    text = (II / "services/IiLinkService.qml").read_text()
    part = re.search(r"    // ── The PC's queue on the phone.*?(?=\n    // ── )", text, re.S)[0]
    part = part.replace("Directories.", "root.stubs.Directories.").replace("FileUtils.", "root.stubs.FileUtils.")
    with tempfile.TemporaryDirectory(prefix="ii-pcq-") as tmp:
        root = Path(tmp)
        (root / "shell.qml").write_text(HARNESS.replace("@HELPERS@", str(II / "scripts/iiLink")).replace("@PART@", part))
        (root / "run").mkdir(mode=0o700)
        cover = root / "cover.png"
        subprocess.run(["magick", "-size", "300x200", "gradient:red-blue", cover], check=True)
        address = root / "run/ii-test.sock"
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_RUNTIME_DIR=str(root / "run"), XDG_CACHE_HOME=str(root / "cache"),
                   QUEUE_SOCKET=str(address), QT_LOGGING_RULES="qml.info=true")
        env.pop("WAYLAND_DISPLAY", None)
        with socket.socket(socket.AF_UNIX) as server:
            server.bind(str(address))
            server.listen()
            server.settimeout(10)
            proc = subprocess.Popen(["qs", "-p", root], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            seen = []

            def out(mark):
                for line in proc.stdout:
                    seen.append(line)
                    if mark in line:
                        return json.loads(line.split("OUT=", 1)[1].split("\x1b")[0]) if mark == "OUT=" else None
                raise AssertionError("the shell ended:\n" + "".join(seen))

            def ipc(name, *args):
                return subprocess.run(["qs", "-p", root, "ipc", "call", "test", name, *args], env=env, text=True,
                                      capture_output=True, timeout=10).stdout.strip()

            try:
                out("READY")
                assert ipc("run", '{"a":"select","id":"b"}') == "not_found"
                assert ipc("run", '{"a":"watch","on":true,"after":50}') == ""
                player, _ = server.accept()
                player.settimeout(10)
                asked = player.makefile("r")
                assert json.loads(asked.readline()) == {"op": "watch", "before": 20, "after": 50}
                rows = [{"id": "a", "title": "A", "artist": "X", "length": 1000, "cover": ""},
                        {"id": "b", "title": "B", "artist": "Y", "length": 2000, "cover": f"file://{cover}"}]
                player.sendall((json.dumps({"index": 0, "total": 2, "start": 0, "more": False, "rows": rows}) + "\n").encode())
                sent = out("OUT=")
                assert sent["dev"] == "phone" and sent["m"]["t"] == "pcQueue" and sent["m"]["on"] is True, sent
                items = sent["m"]["items"]
                assert items[0]["art"] == "" and re.fullmatch("[0-9a-f]{32}", items[1]["art"]), items
                assert "cover" not in json.dumps(sent), "the phone is only told the cover's name"

                assert ipc("run", '{"a":"select","id":"b"}') == ""
                assert json.loads(asked.readline()) == {"op": "select", "id": "b"}
                assert ipc("run", json.dumps({"a": "art", "keys": [items[1]["art"], "f" * 32]})) == ""
                file = out("OUT=")
                assert (file["op"], file["purpose"], file["name"]) == ("sendFile", "pcQueueArt", items[1]["art"]), file
                assert Path(file["path"]).stat().st_size > 0

                # A longer list asks the player again; the end of the watch hangs up.
                assert ipc("run", '{"a":"watch","on":true,"after":100}') == ""
                assert json.loads(asked.readline())["after"] == 100
                assert out("OUT=")["m"]["on"] is True
                ipc("leave")
                assert out("OUT=")["m"] == {"t": "pcQueue", "on": False}
                assert asked.readline() == ""
                assert ipc("run", '{"a":"nope"}') == "bad_arg"
            finally:
                proc.terminate()
                seen.append(proc.communicate(timeout=5)[0] or "")
        bad = [l for l in "".join(seen).splitlines() if "Error" in l or "WARN scene" in l]
        assert not bad, "\n".join(bad)
    print("PC QUEUE RELAY OK")


if __name__ == "__main__":
    main()
