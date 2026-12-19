"""Opt-in end-to-end test. Uses the player's own web session and silent outputs."""

import json
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

import psutil

BASE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BASE))
from benchmark import report, sample

A = "wU26xVT_vBU"
B = "Rgrt_8mXrK8"


class Backend:
    def __init__(self):
        self.proc = subprocess.Popen(
            [BASE / "music", "--silent"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        )
        self.messages = queue.Queue()
        self.events = []
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.proc.stdout:
            self.messages.put(json.loads(line))
        self.messages.put(None)

    def request(self, op, **params):
        print(
            json.dumps({"op": op, "id": op, **params}), file=self.proc.stdin, flush=True
        )
        while True:
            msg = self.messages.get(timeout=65)
            assert msg is not None, "backend exited"
            if "event" in msg:
                self.events.append(msg)
                continue
            assert msg["id"] == op and "result" in msg, (op, msg.get("error"))
            return msg["result"]

    def event(self):
        msg = self.events.pop(0) if self.events else self.messages.get(timeout=125)
        print("event", msg.get("event"), msg.get("error"), flush=True)
        return msg["event"]

    def close(self):
        self.proc.stdin.close()
        self.proc.wait(timeout=15)
        self.proc.stdout.close()


def run(backend):
    call = backend.request
    cursor = None
    for i in range(4):
        result = call("page", playlistId="LM", limit=35, cursor=cursor)
        print("page", i + 1, len(result["items"]), result["hasMore"], flush=True)
        assert len(result["items"]) == 35
        if i < 3:
            assert result["hasMore"] and result["cursor"] != cursor
        cursor = result["cursor"]
    suggestions = call("related", videoId=A)
    assert suggestions and all(item["videoId"] != A for item in suggestions)
    print("related", len(suggestions), flush=True)
    call("queueSet", ids=[B, A, B], index=1)
    assert backend.event() == "loaded"
    result = call("lyrics")
    print("lyrics", result["kind"], len(result.get("lines", [])), flush=True)
    assert result["kind"] == "synced"
    call("pause")
    call("seek", value=47)
    time.sleep(0.75)
    status = call("status")
    print("position", status["position"], "line", status["lineIndex"], flush=True)
    assert status["paused"] and status["lineIndex"] >= 0
    time.sleep(0.35)
    assert call("status")["position"] == status["position"]
    old_line = status["lineIndex"]
    call("seek", value=85)
    call("resume")
    time.sleep(0.75)
    status = call("status")
    assert status["lineIndex"] != -1 and status["lineIndex"] != old_line
    snapshots = []
    stop = threading.Event()
    root = psutil.Process(backend.proc.pid)
    sampler = threading.Thread(target=sample, args=(root, stop, snapshots), daemon=True)
    sampler.start()
    try:
        call("video", enabled=True)
        assert backend.event() == "video_loaded"
        time.sleep(2)
        playing = call("status")
        assert playing["video"] and playing["position"] > status["position"]
        call("video", enabled=False)
        assert not call("status")["video"]
    finally:
        stop.set()
        sampler.join()
        report("clip", snapshots)
    assert call("next")["index"] == 2
    assert backend.event() == "loaded"
    call("video", enabled=True)
    assert backend.event() == "video_unavailable"
    audio = call("status")
    assert audio["videoId"] == B and not audio["video"]
    time.sleep(0.6)
    assert call("status")["position"] > (audio["position"] or 0)
    assert call("previous")["index"] == 1
    assert backend.event() == "loaded"
    assert call("queueRemove", index=1)["ids"] == [B, B]
    assert backend.event() == "loaded"

    def finish():
        for _ in range(30):
            duration = call("status")["duration"]
            if duration:
                break
            time.sleep(0.1)
        assert duration
        call("seek", value=duration - 1.5)

    finish()
    assert backend.event() == "ended"
    assert call("status")["idle"]
    call("queueSelect", index=0)
    assert backend.event() == "loaded"
    finish()
    assert backend.event() == "advanced"
    assert backend.event() == "loaded"
    assert call("queue")["index"] == 1
    call("autoplay", enabled=True)
    finish()
    assert backend.event() == "advanced"
    state = call("queue")
    assert state["index"] == 2 and state["ids"][2] != B
    assert backend.event() == "loaded"
    call("stop")
    assert not root.children(recursive=True)


if __name__ == "__main__":
    client = Backend()
    try:
        run(client)
    finally:
        client.close()
