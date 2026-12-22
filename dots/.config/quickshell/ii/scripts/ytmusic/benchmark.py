"""Linux smoke test and process-tree PSS/RSS sampling. No audio output."""

import argparse
import json
import os
import queue
import shutil
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import psutil

BASE = Path(__file__).resolve().parent


def memory(root):
    parts = {}
    for process in [root, *root.children(recursive=True)]:
        try:
            info = Path(f"/proc/{process.pid}/smaps_rollup").read_text()
            fields = {s.split(":")[0]: int(s.split()[1]) for s in info.splitlines()[1:]}
            parts[process.pid] = (
                process.name(),
                fields["Pss"] / 1024,
                fields["Rss"] / 1024,
            )
        except (OSError, psutil.Error, KeyError, ValueError):
            continue
    return parts


def sample(root, stop, snapshots):
    while not stop.is_set():
        try:
            snapshots.append(memory(root))
        except psutil.NoSuchProcess:
            break
        stop.wait(0.15)


def report(stage, snapshots):
    def pss(parts):
        return sum(p for _, p, _ in parts.values())

    last = snapshots[-1]
    peak = max(snapshots, key=pss)
    print(
        f"{stage:<15} PSS {pss(last):6.1f} RSS {sum(r for _, _, r in last.values()):6.1f} peak PSS {pss(peak):6.1f} MiB",
        " ".join(f"{n}={p:.1f}" for n, p, _ in peak.values()),
        flush=True,
    )
    snapshots.clear()


def run(proc, legacy, guest, cycles):
    responses = queue.Queue()

    def read():
        for line in proc.stdout:
            responses.put(json.loads(line))
        responses.put(None)

    threading.Thread(target=read, daemon=True).start()
    root = psutil.Process(proc.pid)
    snapshots = []
    stop = threading.Event()
    threading.Thread(target=sample, args=(root, stop, snapshots), daemon=True).start()

    def stage(name, delay=0.6):
        time.sleep(delay)
        report(name, snapshots)

    def request(op, **args):
        print(json.dumps({"op": op, "id": op, **args}), file=proc.stdin, flush=True)
        msg = responses.get(timeout=60)
        if not msg or msg.get("id") != op or "error" in msg:
            raise RuntimeError(f"{op} failed: {(msg or {}).get('error')}")
        return msg["result"]

    try:
        request("status" if legacy else "ping")
        stage("ready")
        song = request("search", query="Daft Punk One More Time", limit=3)[0]
        stage("search")
        home = request("home", guest=True, rows=8, limit=12)
        print("guest rows", len(home["sections"]), home["source"])
        stage("guest")
        if not guest:
            home = request("home", rows=8, limit=12)
            print(
                "home rows", len(home["sections"]), home["source"], home["personalized"]
            )
            stage("home")
            request("library", section="songs", limit=30)
            stage("library")
        request("play", videoId=song["videoId"])
        if responses.get(timeout=60).get("event") != "loaded":
            raise RuntimeError("load failed")
        stage("load", 1)
        if not request("status").get("position"):
            raise RuntimeError("no audio")
        stage("playing", 4)
        request("stop")
        stage("stopped", 2)
        for i in range(1, cycles):
            request("play", videoId="Rgrt_8mXrK8" if i % 2 else song["videoId"])
            if responses.get(timeout=60).get("event") != "loaded":
                raise RuntimeError("repeat load failed")
            time.sleep(0.4)
            request("pause")
            request("seek", value=45)
            request("volume", value=30)
            time.sleep(0.5)
            state = request("status")
            if (
                not state.get("paused")
                or abs((state.get("position") or 0) - 45) > 2
                or state.get("volume") != 30
            ):
                raise RuntimeError("controls failed")
            request("resume")
            request("stop")
            if not request("status").get("idle"):
                raise RuntimeError("player is still active")
            stage(f"stop {i + 1}", 0.7)
            if not legacy and root.children(recursive=True):
                raise RuntimeError("child process left alive")

    finally:
        stop.set()


def measure_qml(backend=None):
    # Use only public metadata. The temporary data is removed when the probe exits.
    response = subprocess.run(
        [BASE / "music", "--silent"],
        input='{"op":"home","guest":true,"rows":8,"limit":12}\n',
        capture_output=True,
        text=True,
        check=True,
        timeout=60,
    )
    sections = json.loads(response.stdout)["result"]["sections"]
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "MemoryProbe.qml"
        shutil.copyfile(BASE / "tests" / path.name, path)
        (path.parent / "guest.json").write_text(json.dumps(sections))
        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_LOGGING_RULES": "qml.debug=true;qt.qml.*.warning=true",
            "QT_FORCE_STDERR_LOGGING": "1",
            "QT_QUICK_BACKEND": "software",
            "QML_XHR_ALLOW_FILE_READ": "1",
        }
        monitored = None
        if backend is not None:
            monitored = psutil.Process(backend.pid)
            for item in [
                {"op": "home", "limit": 12},
                {"op": "play", "videoId": "wU26xVT_vBU"},
            ]:
                print(json.dumps(item), file=backend.stdin, flush=True)
                if "result" not in json.loads(backend.stdout.readline()):
                    raise RuntimeError("Combined workload failed")
            if json.loads(backend.stdout.readline()).get("event") != "loaded":
                raise RuntimeError("Audio load failed")
        with subprocess.Popen(
            ["qml-qt6", path], env=env, stderr=subprocess.PIPE, text=True
        ) as proc:
            root = psutil.Process(proc.pid)
            samples = []
            for _ in range(35):
                time.sleep(0.17)
                if proc.poll() is not None:
                    break
                parts = memory(root)
                if monitored is not None:
                    parts.update(memory(monitored))
                samples.append(parts)
            if samples:
                report("qml+player" if monitored is not None else "qml", samples)
            _, stderr = proc.communicate(timeout=8)
            summary = [s for s in stderr.splitlines() if "Covers " in s]
            if proc.returncode or not summary:
                print(stderr[-450:])
                raise RuntimeError("Offscreen QML probe failed")
            print(summary[-1])
        if monitored is not None:
            print('{"op":"status"}', file=backend.stdin, flush=True)
            if (
                not json.loads(backend.stdout.readline())
                .get("result", {})
                .get("position")
            ):
                raise RuntimeError("Playback stalled")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--legacy", action="store_true")
    parser.add_argument("--guest", action="store_true")
    parser.add_argument("--qml", action="store_true")
    parser.add_argument("--combined", action="store_true")
    parser.add_argument("--cycles", type=int, default=1, choices=range(1, 51))
    args = parser.parse_args()
    if args.qml:
        measure_qml()
        raise SystemExit
    with subprocess.Popen(
        [BASE / ("backend.py" if args.legacy else "music"), "--silent"],
        text=True,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
    ) as process:
        try:
            if args.combined:
                measure_qml(process)
            else:
                run(process, args.legacy, args.guest, args.cycles)
        finally:
            process.stdin.close()
            process.wait(timeout=50)
