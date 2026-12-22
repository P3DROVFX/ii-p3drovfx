#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["ytmusicapi==1.12.4", "python-mpv==1.0.8", "yt-dlp[default]==2026.12.12"]
# ///
"""One JSON object per line on stdin/stdout for a standalone Quickshell app."""

import argparse
import json
import shutil
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

from requests import RequestException

from account import Failure, configure, locale_lock
from catalog import Catalog, video_id

output_lock = threading.Lock()


def emit(**message):
    with output_lock:
        print(json.dumps(message, ensure_ascii=False, allow_nan=False), flush=True)


class Player:
    def __init__(self, silent):
        self.silent = silent
        self.engine = None

    def start(self):
        import mpv

        if not shutil.which("yt-dlp"):
            raise Failure("missing_yt_dlp")
        options = {"ytdl_raw_options": "ignore-config=,check-formats="}
        if self.silent:
            options["ao"] = "null"
        if shutil.which("node"):
            options["ytdl_raw_options"] += ",js-runtimes=node"
        with locale_lock:
            self.engine = mpv.MPV(
                config=False,
                vid="no",
                ytdl=True,
                ytdl_format="ba/b",
                audio_display="no",
                **options,
            )

        @self.engine.event_callback("file-loaded")
        def loaded(event):
            emit(event="loaded")

        @self.engine.event_callback("end-file")
        def ended(event):
            info = event.data
            if info.reason == info.ERROR:
                emit(event="error", error="playback_failed")
            elif info.reason == info.EOF:
                emit(event="ended")

    def handle(self, req):
        op = req["op"]
        if op == "play":
            track = video_id(req)
            if not self.engine:
                self.start()
            self.engine.play("https://www.youtube.com/watch?v=" + track)
            self.engine.pause = False
            return {"videoId": track, "loading": True}
        p = self.engine
        if op == "status":
            if not p or p.idle_active:
                return {"idle": True}
            return {
                "idle": False,
                "paused": p.pause,
                "position": p.time_pos,
                "duration": p.duration,
                "volume": p.volume,
                "title": p.media_title,
            }
        if op not in ("pause", "resume", "stop", "seek", "volume"):
            raise Failure("unknown_op")
        if not p:
            raise Failure("no_player")
        if op == "stop":
            p.stop()
        elif op in ("pause", "resume"):
            p.pause = op == "pause"
        else:
            value = req.get("value")
            if type(value) not in (float, int) or not 0 <= value <= (
                100 if op == "volume" else 86400
            ):
                raise Failure("invalid_value")
            if op == "volume":
                p.volume = value
            else:
                p.seek(value, "absolute")
        return {}


def respond(handler, req):
    try:
        result = handler(req)
    except Failure as exc:
        emit(id=req.get("id"), error=str(exc))
    except RequestException:
        emit(id=req.get("id"), error="network_error")
    except Exception:  # noqa: BLE001
        # Provider errors may contain OAuth data or signed URLs.
        emit(id=req.get("id"), error="request_failed")
    else:
        emit(id=req.get("id"), result=result)


def serve(silent):
    catalog, player = Catalog(), Player(silent)
    worker = ThreadPoolExecutor(max_workers=1)
    try:
        for line in sys.stdin:
            try:
                req = json.loads(line)
                if not isinstance(req, dict) or not isinstance(req.get("op"), str):
                    raise TypeError
                if type(req.get("id")) not in (str, int, type(None)):
                    raise TypeError
            except (TypeError, ValueError):
                emit(id=None, error="invalid_request")
                continue
            if req["op"] in Catalog.operations:
                worker.submit(respond, catalog.handle, req)
            else:
                respond(player.handle, req)
    finally:
        if player.engine:
            player.engine.terminate()
        worker.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--silent", action="store_true", help="Decode audio without sound"
    )
    parser.add_argument(
        "--configure", action="store_true", help="Store TV OAuth client in keyring"
    )
    parser.add_argument("--python-path", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.python_path:
        print(sys.executable)
    elif args.configure:
        try:
            configure()
        except Failure as exc:
            sys.exit(str(exc))
    else:
        serve(args.silent)
