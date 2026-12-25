#!/usr/bin/env python3
"""Opt-in end-to-end test for ii Music local + Jellyfin backend.

Spawns `scripts/ytmusic/music --silent` against isolated temp state/cache dirs
with `II_MUSIC_SOURCES_CRED_BACKEND=file` (never touches the real system keyring).

Usage:
    python3 scripts/ytmusic/tests/sources_e2e.py

Requirements:
    - python3, ffmpeg, mpv, java (or built native binary)
    - Optional: mutagen (falls back to ffprobe)
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

YTMUSIC_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(YTMUSIC_DIR))
from test_sources import MockJellyfinState, _make_audio, _start_mock_jellyfin


def send(proc: subprocess.Popen, req: dict, timeout: float = 15.0) -> tuple[dict, list[dict]]:
    assert proc.stdin is not None and proc.stdout is not None
    proc.stdin.write(json.dumps(req) + "\n")
    proc.stdin.flush()
    events: list[dict] = []
    deadline = time.time() + timeout
    while time.time() < deadline:
        line = proc.stdout.readline()
        if not line:
            raise RuntimeError(f"backend exited while waiting for {req}")
        msg = json.loads(line)
        if msg.get("id") == req.get("id"):
            return msg, events
        events.append(msg)
    raise TimeoutError(f"timeout waiting for {req}")


def wait_for_scan_done(proc: subprocess.Popen, initial_res: dict, next_id: int, timeout: float = 15.0) -> int:
    """Wait until async local scan finishes (scanning=False and folder count > 0)."""
    if not initial_res.get("scanning") and (initial_res.get("folders") or [{}])[0].get("count", 0) > 0:
        return next_id
    deadline = time.time() + timeout
    req_id = next_id
    while time.time() < deadline:
        r, events = send(proc, {"id": req_id, "op": "sources"}, timeout=5.0)
        req_id += 1
        res = r.get("result") or {}
        if not res.get("scanning") and (res.get("folders") or [{}])[0].get("count", 0) > 0:
            return req_id
        for ev in events:
            if ev.get("event") == "sourceScanProgress" and ev.get("scanning") is False:
                return req_id
        time.sleep(0.15)
    raise TimeoutError("async local scan did not complete in time")


def main() -> None:
    tmp = Path(tempfile.mkdtemp(prefix="ii-sources-e2e-"))
    music_dir = tmp / "music"
    state_dir = tmp / "state"
    cache_dir = tmp / "cache"
    flac = music_dir / "Artist" / "Album" / "song.flac"
    _make_audio(flac, 6, "Test Song", "Test Artist", "Test Album", "Jazz", "flac")
    flac.with_suffix(".lrc").write_text("[00:00.00]Primeira linha\n[00:02.00]Segunda linha\n", encoding="utf-8")

    # Single-file CUE album (6 seconds split into 3 tracks of 2s each)
    cue_dir = music_dir / "CueArtist" / "CueAlbum"
    cue_flac = cue_dir / "SingleFile.flac"
    _make_audio(cue_flac, 6, "Whole", "CueArtist", "CueAlbum", "Electronic", "flac")
    (cue_dir / "SingleFile.cue").write_text(
        'PERFORMER "CueArtist"\n'
        'TITLE "CueAlbum"\n'
        'FILE "SingleFile.flac" WAVE\n'
        "  TRACK 01 AUDIO\n"
        '    TITLE "Cue Track 1"\n'
        "    INDEX 01 00:00:00\n"
        "  TRACK 02 AUDIO\n"
        '    TITLE "Cue Track 2"\n'
        "    INDEX 01 00:02:00\n"
        "  TRACK 03 AUDIO\n"
        '    TITLE "Cue Track 3"\n'
        "    INDEX 01 00:04:00\n",
        encoding="utf-8",
    )

    jf_state = MockJellyfinState()
    jf_state.audio_bytes = flac.read_bytes()
    server, url = _start_mock_jellyfin(jf_state)

    env = dict(os.environ)
    env["II_MUSIC_SOURCES_DIR"] = str(state_dir)
    env["II_MUSIC_SOURCES_CACHE_DIR"] = str(cache_dir)
    env["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
    env["II_MUSIC_NATIVE"] = "0"

    proc = subprocess.Popen(
        [str(YTMUSIC_DIR / "music"), "--silent"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        env=env,
    )
    all_out: list[str] = []
    try:
        r, _ = send(proc, {"id": 1, "op": "sources"})
        assert "result" in r and r["result"]["folders"] == [], r

        r, _ = send(proc, {"id": 2, "op": "sourceAddFolder", "path": str(music_dir)})
        assert "result" in r, r
        next_id = wait_for_scan_done(proc, r["result"], next_id=10)

        r, _ = send(proc, {"id": next_id, "op": "sourceCatalog", "source": "local"})
        next_id += 1
        tracks = r["result"]["tracks"]
        assert len(tracks) == 4, r
        local_track = next(t for t in tracks if t["title"] == "Test Song")
        local_id = local_track["videoId"]
        assert local_id.startswith("local:"), local_id
        cue_tracks = sorted([t for t in tracks if t["album"] == "CueAlbum"], key=lambda t: t["trackNumber"])
        assert [t["title"] for t in cue_tracks] == ["Cue Track 1", "Cue Track 2", "Cue Track 3"], cue_tracks

        # Play local track silently with real mpv
        r, _ = send(proc, {"id": next_id, "op": "play", "videoId": local_id})
        next_id += 1
        assert r["result"]["loading"] is True, r
        loaded = False
        for _ in range(24):
            time.sleep(0.25)
            st, _ = send(proc, {"id": next_id, "op": "status"})
            next_id += 1
            all_out.append(json.dumps(st))
            res = st.get("result") or {}
            if not res.get("idle") and not res.get("loading"):
                loaded = True
                assert res.get("videoId") == local_id, res
                assert "FLAC" in (res.get("format") or ""), res
                break
        assert loaded, "local track did not finish loading in mpv"

        r, _ = send(proc, {"id": next_id, "op": "like", "videoId": local_id, "enabled": True})
        next_id += 1
        assert "result" in r, r
        r, _ = send(proc, {"id": next_id, "op": "sourceLyrics", "videoId": local_id})
        next_id += 1
        assert "Primeira linha" in r["result"]["lyrics"], r
        r, _ = send(proc, {"id": next_id, "op": "lyrics", "videoId": local_id})
        next_id += 1
        assert r["result"]["kind"] == "synced", r
        r, _ = send(proc, {"id": next_id, "op": "pause"})
        next_id += 1
        assert "result" in r, r
        r, _ = send(proc, {"id": next_id, "op": "resume"})
        next_id += 1
        assert "result" in r, r
        r, _ = send(proc, {"id": next_id, "op": "stop"})
        next_id += 1
        assert "result" in r, r

        # Play CUE Track 2 (segment 2.0s..4.0s of a 6.0s FLAC) and verify track-relative duration/position/seek
        cue_t2 = cue_tracks[1]["videoId"]
        r, _ = send(proc, {"id": next_id, "op": "play", "videoId": cue_t2})
        next_id += 1
        assert r["result"]["loading"] is True, r
        cue_loaded = False
        for _ in range(24):
            time.sleep(0.15)
            st, _ = send(proc, {"id": next_id, "op": "status"})
            next_id += 1
            res = st.get("result") or {}
            if not res.get("idle") and not res.get("loading") and res.get("position") is not None:
                cue_loaded = True
                assert res.get("videoId") == cue_t2, res
                assert 1.8 <= float(res.get("duration") or 0) <= 2.2, f"expected ~2s segment duration, got {res}"
                assert 0.0 <= float(res.get("position") or 0) <= 1.8, f"expected track-relative position, got {res}"
                break
        assert cue_loaded, "CUE track 2 did not finish loading in mpv"

        r, _ = send(proc, {"id": next_id, "op": "pause"})
        next_id += 1
        r, _ = send(proc, {"id": next_id, "op": "seek", "value": 1.0})
        next_id += 1
        time.sleep(0.2)
        st, _ = send(proc, {"id": next_id, "op": "status"})
        next_id += 1
        seek_pos = float((st.get("result") or {}).get("position") or -1)
        assert 0.7 <= seek_pos <= 1.3, f"expected track-relative seek near 1.0s, got {st}"
        r, _ = send(proc, {"id": next_id, "op": "stop"})
        next_id += 1
        assert "result" in r, r

        # Queue CUE Track 1 + Track 2 and verify gapless advance at track 1's endSeconds (2.0s)
        cue_t1 = cue_tracks[0]["videoId"]
        r, _ = send(proc, {"id": next_id, "op": "queueSet", "ids": [cue_t1, cue_t2], "index": 0})
        next_id += 1
        assert "result" in r, r
        advanced_to_t2 = False
        for _ in range(30):
            time.sleep(0.2)
            st, _ = send(proc, {"id": next_id, "op": "status"})
            next_id += 1
            res = st.get("result") or {}
            if not res.get("idle") and not res.get("loading") and res.get("videoId") == cue_t2:
                advanced_to_t2 = True
                assert 1.8 <= float(res.get("duration") or 0) <= 2.2, f"expected ~2s duration on advanced track 2, got {res}"
                break
        assert advanced_to_t2, "CUE track 1 did not advance gaplessly to CUE track 2"
        r, _ = send(proc, {"id": next_id, "op": "stop"})
        next_id += 1
        assert "result" in r, r
        r, _ = send(proc, {"id": next_id, "op": "sourceProbe", "url": url})
        next_id += 1
        assert r["result"]["name"] == "Casa JF", r

        r, _ = send(proc, {"id": next_id, "op": "sourceQuick", "url": url})
        next_id += 1
        qc_secret = r["result"]["secret"]
        assert r["result"]["code"] == "482910" and qc_secret, r

        r, _ = send(proc, {"id": next_id, "op": "sourceLogin", "url": url, "quickSecret": qc_secret})
        next_id += 1
        sid = r["result"]["servers"][0]["id"]
        assert sid.startswith("jf-"), sid
        all_out.append(json.dumps(r))

        r, _ = send(proc, {"id": next_id, "op": "sourceCatalog", "source": sid})
        next_id += 1
        assert r["result"].get("offline") is False, r
        jf_id = r["result"]["tracks"][0]["videoId"]
        all_out.append(json.dumps(r))

        r, _ = send(proc, {"id": next_id, "op": "sourceSettings", "settings": {"quality": "320"}})
        next_id += 1
        assert r["result"]["settings"]["quality"] == "320", r

        r, _ = send(proc, {"id": next_id, "op": "play", "videoId": jf_id})
        next_id += 1
        assert r["result"]["loading"] is True, r
        jf_loaded = False
        for _ in range(24):
            time.sleep(0.25)
            st, _ = send(proc, {"id": next_id, "op": "status"})
            next_id += 1
            all_out.append(json.dumps(st))
            res = st.get("result") or {}
            if not res.get("idle") and not res.get("loading"):
                jf_loaded = True
                assert res.get("videoId") == jf_id, res
                break
        assert jf_loaded, "jellyfin track did not finish loading in mpv"

        r, _ = send(proc, {"id": next_id, "op": "like", "videoId": jf_id, "enabled": True})
        next_id += 1
        assert "item-1" in jf_state.favorites, r
        r, _ = send(proc, {"id": next_id, "op": "sourceRelated", "videoId": jf_id})
        next_id += 1
        assert len(r["result"]["tracks"]) == 1, r
        r, _ = send(proc, {"id": next_id, "op": "stop"})
        next_id += 1
        assert "result" in r, r

        # Play CUE Track 2 (segment 2.0s..4.0s of a 6.0s FLAC) and verify track-relative duration/position/seek
        cue_t2 = cue_tracks[1]["videoId"]
        r, _ = send(proc, {"id": next_id, "op": "play", "videoId": cue_t2})
        next_id += 1
        assert r["result"]["loading"] is True, r
        cue_loaded = False
        for _ in range(24):
            time.sleep(0.15)
            st, _ = send(proc, {"id": next_id, "op": "status"})
            next_id += 1
            res = st.get("result") or {}
            if not res.get("idle") and not res.get("loading") and res.get("position") is not None:
                cue_loaded = True
                assert res.get("videoId") == cue_t2, res
                assert 1.8 <= float(res.get("duration") or 0) <= 2.2, f"expected ~2s segment duration, got {res}"
                assert 0.0 <= float(res.get("position") or 0) <= 1.8, f"expected track-relative position, got {res}"
                break
        assert cue_loaded, "CUE track 2 did not finish loading in mpv"

        r, _ = send(proc, {"id": next_id, "op": "pause"})
        next_id += 1
        r, _ = send(proc, {"id": next_id, "op": "seek", "value": 1.0})
        next_id += 1
        time.sleep(0.2)
        st, _ = send(proc, {"id": next_id, "op": "status"})
        next_id += 1
        seek_pos = float((st.get("result") or {}).get("position") or -1)
        assert 0.7 <= seek_pos <= 1.3, f"expected track-relative seek near 1.0s, got {st}"
        r, _ = send(proc, {"id": next_id, "op": "stop"})
        next_id += 1
        assert "result" in r, r
        time.sleep(0.3)

        # Shutdown mock server and verify offline: True fallback
        server.shutdown()
        server.server_close()
        r, _ = send(proc, {"id": next_id, "op": "sourceCatalog", "source": sid})
        next_id += 1
        assert r["result"].get("offline") is True, r
        assert len(r["result"]["tracks"]) == 2, r

        joined = "\n".join(all_out)
        assert jf_state.token not in joined, "TOKEN LEAKED IN STDOUT!"
        assert len(jf_state.reports) >= 1, f"expected playback report, got {jf_state.reports}"
        assert jf_state.reports[0][1].get("PlayMethod") == "Transcode", jf_state.reports

        print("E2E_OK: async scan + local + jellyfin + QuickConnect + silent mpv + offline fallback + no token leaks!")
    finally:
        if proc.stdin:
            proc.stdin.close()
        proc.wait(timeout=5)
        try:
            server.shutdown()
            server.server_close()
        except Exception:  # noqa: BLE001
            pass
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
