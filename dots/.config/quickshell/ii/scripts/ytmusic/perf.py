"""Compare native builds. No playback output, history sync or account mutations."""

import argparse
import json
import os
import queue
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import psutil

from benchmark import BASE, memory


def run(binary, cache):
    start = time.monotonic()
    proc = subprocess.Popen(
        [binary, "-Xmx64m", BASE / "worker", "--silent"],
        env={**os.environ, "II_MUSIC_CACHE_DIR": str(cache)},
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
    )
    root = psutil.Process(proc.pid)
    inbox = queue.Queue()
    stop = threading.Event()
    samples = []

    def sample():
        while not stop.wait(0.08):
            samples.append(sum(x[1] for x in memory(root).values()))

    def read():
        for line in proc.stdout:
            inbox.put(json.loads(line))

    threading.Thread(target=sample, daemon=True).start()
    threading.Thread(target=read, daemon=True).start()

    def send(op, **kw):
        print(json.dumps(dict(op=op, id=op, **kw)), file=proc.stdin, flush=True)

    def wait(label, t, event=None):
        while True:
            msg = inbox.get(timeout=55)
            if "error" in msg:
                print(label, msg["error"])
                if not event:
                    raise RuntimeError("catalog failed")
                return None
            if msg.get("event") == event:
                print(label, round((time.monotonic() - t) * 1000), flush=True)
                result = msg.get("result", True)
                if msg.get("id") == "home":
                    assert (
                        result.get("source") == "innertubex_web" and result["sections"]
                    )
                return result

    def call(op, **kw):
        t = time.monotonic()
        send(op, **kw)
        return wait(op, t)

    def stage(name):
        time.sleep(0.35)
        print(
            name,
            "PSS MiB",
            round(samples[-1], 1),
            "peak",
            round(max(samples), 1),
            flush=True,
        )
        samples.clear()

    try:
        send("ping")
        wait("ping", start)
        call("account")
        stage("idle")
        t = time.monotonic()
        send("profile")
        send("home")
        wait("first reply", t)
        wait("profile+home", t)
        call("page", section="playlists", limit=50)
        call("explore")
        call("home")
        songs = call("search", query="Daft Punk One More Time", limit=10)
        stage("catalog")
        ids = [s["videoId"] for s in songs[:2]]
        assert len(set(ids)) == 2
        for op in ("queueSet", "next", "previous"):
            t = time.monotonic()
            call(op, **({"ids": ids} if op == "queueSet" else {}))
            if not wait(op + " loaded", t, "loaded"):
                raise RuntimeError("playback failed")
            time.sleep(2)
            state = call("status")
            assert (
                state["videoId"] == ids[int(op == "next")]
                and (state["position"] or 0) > 0
            )
            stage(op)
            print("mpv", [x.pid for x in root.children() if x.name() == "mpv"])
        call("stop")
        stage("stop")
        assert not root.children()
    finally:
        stop.set()
        proc.stdin.close()
        proc.wait(timeout=10)


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument(
        "binary", type=Path, nargs="?", default=BASE / "kotlin/build/native/ii-music"
    )
    args.add_argument("--runs", type=int, default=2)
    args.add_argument(
        "--cold", action="store_true", help="discard disk cache between runs"
    )
    options = args.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        for i in range(options.runs):
            print("run", i + 1)
            run(options.binary, Path(directory) / str(i) if options.cold else directory)
