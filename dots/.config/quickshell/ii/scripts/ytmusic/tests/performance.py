"""Opt-in checks for cancellation, progressive delivery, cache and queue reuse."""

import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

import psutil

BASE = Path(__file__).resolve().parents[1]


def check(proc):
    def send(i, op, **params):
        print(json.dumps(dict(id=i, op=op, **params)), file=proc.stdin, flush=True)

    def read():
        return json.loads(proc.stdout.readline())

    send(1, "home", progressive=True, refresh=True)
    send(2, "cancel", target=1)
    results = {msg["id"]: msg for msg in (read(), read())}
    assert results[1]["error"] == "cancelled" and results[2]["result"]
    print("cancel OK")
    start = time.monotonic()
    send(3, "home", progressive=True, refresh=True)
    send(4, "page", section="playlists", limit=50)
    send(5, "search", query="Daft Punk")
    pending = {3, 4, 5}
    preview = False
    while pending:
        msg = read()
        code = msg["id"]
        assert code in pending and "result" in msg
        if code == 3:
            assert (
                msg["result"]["source"] == "innertubex_web"
                and msg["result"]["sections"]
            )
        if msg.get("event") == "homePreview":
            preview = True
        else:
            pending.remove(code)
        print(msg.get("event", code), round((time.monotonic() - start) * 1000), "ms")
    assert preview
    send(6, "home")
    assert read()["result"]["sections"]
    print("cache OK")
    send(7, "search", query="Daft Punk One More Time", scope="page")
    send(8, "explore", scope="page")
    replies = {msg["id"]: msg for msg in (read(), read())}
    assert replies[7]["error"] == "cancelled" and replies[8]["result"]
    root = psutil.Process(proc.pid)
    send(9, "queueSet", ids=["wU26xVT_vBU", "Rgrt_8mXrK8"])
    assert read()["result"]["index"] == 0
    assert read()["event"] == "loaded"
    original = root.children()
    assert len(original) == 1 and original[0].name() == "mpv"
    time.sleep(1)
    send(10, "status")
    status = read()["result"]
    assert status["position"] > 0 and status["duration"]
    send(11, "seek", value=status["duration"] - 1.5)
    assert read()["id"] == 11
    assert read()["event"] == "advanced"
    assert read()["event"] == "loaded"
    assert root.children() == original
    send(12, "previous")
    assert read()["result"]["index"] == 0
    assert read()["event"] == "loaded"
    assert root.children() == original
    send(13, "stop")
    assert read()["id"] == 13 and not root.children()
    print("auto-advance, mpv reuse, stop OK")


if __name__ == "__main__":
    with (
        tempfile.TemporaryDirectory() as directory,
        subprocess.Popen(
            [BASE / "music", "--silent"],
            env={**os.environ, "II_MUSIC_CACHE_DIR": directory},
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        ) as proc,
    ):
        check(proc)
