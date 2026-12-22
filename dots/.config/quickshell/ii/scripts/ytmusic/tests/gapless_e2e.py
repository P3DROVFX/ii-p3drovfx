#!/usr/bin/env python3
"""Real player, silent output, generated tones: the next track follows without a gap, a changed
queue takes the appended track back, "stop after this track" stops, untagged files get levelled.
Usage: gapless_e2e.py [path/to/music]. Isolated state; no network, no account."""
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

BASE = Path(__file__).resolve().parents[1]
MUSIC = sys.argv[1] if len(sys.argv) > 1 else str(BASE / "music")
SECONDS = 4


class Backend:
    def __init__(self, root: Path):
        env = {**os.environ, "XDG_STATE_HOME": str(root / "state"), "XDG_CACHE_HOME": str(root / "cache"),
               "XDG_CONFIG_HOME": str(root / "config"), "II_SANDBOX": "1"}
        env.pop("II_MUSIC_SOURCES_DIR", None)
        self.proc = subprocess.Popen([MUSIC, "--silent"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL, text=True, env=env)
        self.replies, self.events, self.serial = {}, queue.Queue(), 0
        self.cond = threading.Condition()
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.proc.stdout:
            msg = json.loads(line)
            if "event" in msg:
                self.events.put((time.monotonic(), msg))
            else:
                with self.cond:
                    self.replies[msg.get("id")] = msg
                    self.cond.notify_all()

    def call(self, op, **args):
        self.serial += 1
        mine = self.serial
        self.proc.stdin.write(json.dumps({"id": mine, "op": op, **args}) + "\n")
        self.proc.stdin.flush()
        with self.cond:
            assert self.cond.wait_for(lambda: mine in self.replies, 30), f"no reply to {op}"
            reply = self.replies.pop(mine)
        assert "error" not in reply, (op, reply)
        return reply.get("result")

    def wait(self, name, timeout=20):
        end = time.monotonic() + timeout
        while True:
            at, msg = self.events.get(timeout=max(0.01, end - time.monotonic()))
            assert msg["event"] != "error", msg
            if msg["event"] == name:
                return at, msg


def main():
    with tempfile.TemporaryDirectory(prefix="ii-gapless-") as tmp:
        root = Path(tmp)
        (root / "music").mkdir()
        for i, freq in enumerate((220, 330, 440, 550)):
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"sine={freq}:duration={SECONDS}",
                            "-af", "volume=12dB", "-metadata", f"title=T{i}", str(root / f"music/t{i}.flac")], check=True)
        b = Backend(root)
        try:
            b.call("sourceAddFolder", path=str(root / "music"))
            for _ in range(100):
                tracks = b.call("sourceCatalog", source="local").get("tracks") or []
                if len(tracks) == 4:
                    break
                time.sleep(0.1)
            ids = [t["videoId"] for t in sorted(tracks, key=lambda t: t["title"])]
            assert len(ids) == 4, tracks
            b.call("normalize", enabled=True)

            b.call("queueSet", ids=ids[:3], index=0)
            first, _ = b.wait("loaded")
            time.sleep(1)
            assert b.call("status")["armed"], "next track was not appended"
            order = []
            for want in (1, 2):
                at, msg = b.wait("advanced")
                order.append(at)
                assert msg["index"] == want, msg
                b.wait("loaded")
                assert b.call("status")["videoId"] == ids[want]
            end, _ = b.wait("ended")
            extra = end - first - SECONDS * 3
            print(f"PASS gapless: 3 tracks, {extra * 1000:+.0f} ms over their length")
            assert extra < 0.5, extra

            b.call("queueSet", ids=ids[:2], index=0)
            b.wait("loaded")
            time.sleep(1)
            assert b.call("status")["armed"]
            b.call("queueInsert", videoId=ids[3], next=True)
            _, msg = b.wait("advanced")
            b.wait("loaded")
            got = b.call("status")
            assert got["videoId"] == ids[3] and msg["index"] == 1, (got, ids)
            print("PASS a changed queue replaces the appended track")

            b.call("stopAfter", enabled=True)
            _, msg = b.wait("stoppedAfter")
            assert msg["index"] == 2 and msg["waiting"] and b.call("status")["idle"]
            print("PASS stop after this track")

            b.call("repeatMode", mode="one")
            b.call("queueSelect", index=0)
            for _ in range(2):
                b.wait("loaded")
            _, msg = b.wait("advanced")
            assert msg["index"] == 0, msg
            b.call("speed", value=2.0)
            b.call("stop")
            print("PASS repeat one and speed")

            levels = json.loads((root / "state/ii-music/sources/loudness.json").read_text())
            assert levels and all(-20 <= v[1] <= 12 for v in levels.values()), levels
            print("PASS levels measured:", sorted(v[1] for v in levels.values()))
        finally:
            b.proc.stdin.close()
            try:
                b.proc.wait(5)
            except subprocess.TimeoutExpired:
                b.proc.kill()


if __name__ == "__main__":
    if not shutil.which("ffmpeg") or not shutil.which("mpv"):
        sys.exit("needs ffmpeg and mpv")
    main()
