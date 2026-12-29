#!/usr/bin/env python3
"""Isolated tests for local scanning, watching, and background scan scheduling."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

import sources
from sources import SourcesManager


def _make_audio(path: Path, title: str, artist: str = "Artist", duration: int = 1) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-v",
            "quiet",
            "-f",
            "lavfi",
            "-i",
            f"sine=frequency=440:duration={duration}",
            "-metadata",
            f"title={title}",
            "-metadata",
            f"artist={artist}",
            "-c:a",
            "flac",
            str(path),
        ],
        check=True,
    )


def _read_jsonl_until(proc: subprocess.Popen, predicate, timeout: float = 10.0) -> list[dict]:
    """Read JSONL lines from proc.stdout using a background reader thread until predicate(messages)."""
    messages: list[dict] = []
    cond = threading.Condition()
    done = False

    def reader() -> None:
        nonlocal done
        assert proc.stdout is not None
        for raw in proc.stdout:
            line = raw.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            with cond:
                messages.append(msg)
                cond.notify_all()
        with cond:
            done = True
            cond.notify_all()

    t = threading.Thread(target=reader, daemon=True)
    t.start()
    deadline = time.monotonic() + timeout
    with cond:
        while not predicate(messages) and not done:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            cond.wait(timeout=remaining)
        return list(messages)


class _ServeSession:
    def __init__(self, state_dir: Path, cache_dir: Path) -> None:
        env = dict(os.environ)
        env["II_MUSIC_SOURCES_DIR"] = str(state_dir)
        env["II_MUSIC_SOURCES_CACHE_DIR"] = str(cache_dir)
        env["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
        script = str(Path(sources.__file__).resolve())
        self.proc = subprocess.Popen(
            [sys.executable, script],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        self._messages: list[dict] = []
        self._cond = threading.Condition()
        self._eof = False
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()

    def _read_loop(self) -> None:
        assert self.proc.stdout is not None
        for raw in self.proc.stdout:
            line = raw.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            with self._cond:
                self._messages.append(msg)
                self._cond.notify_all()
        with self._cond:
            self._eof = True
            self._cond.notify_all()

    def send(self, req: dict) -> None:
        assert self.proc.stdin is not None
        self.proc.stdin.write(json.dumps(req) + "\n")
        self.proc.stdin.flush()

    def wait_for(self, predicate, timeout: float = 10.0) -> list[dict]:
        deadline = time.monotonic() + timeout
        with self._cond:
            while not predicate(self._messages) and not self._eof:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    break
                self._cond.wait(timeout=remaining)
            return list(self._messages)

    def messages(self) -> list[dict]:
        with self._cond:
            return list(self._messages)

    def close(self) -> None:
        if self.proc.stdin:
            try:
                self.proc.stdin.close()
            except OSError:
                pass
        try:
            self.proc.wait(timeout=5.0)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=2.0)
        self._reader.join(timeout=1.0)
        for pipe in (self.proc.stdout, self.proc.stderr):
            if pipe:
                try:
                    pipe.close()
                except OSError:
                    pass


class SourceScanTest(unittest.TestCase):
    def test_sync_direct_methods_preserved(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            music = root / "music"
            _make_audio(music / "a.flac", "Alpha")
            mgr = SourcesManager(state_dir=root / "state", cache_dir=root / "cache")
            try:
                res = mgr.add_folder(str(music))
                self.assertFalse(res["scanning"])
                self.assertEqual(res["folders"][0]["count"], 1)

                res2 = mgr.handle({"op": "sourceScan"})
                self.assertFalse(res2["scanning"])
                self.assertEqual(res2["folders"][0]["count"], 1)

                cat = mgr.catalog("local")
                self.assertEqual(len(cat["tracks"]), 1)
                self.assertEqual(cat["tracks"][0]["title"], "Alpha")
            finally:
                mgr.close()

    def test_covers_come_back_after_the_cache_is_emptied(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            music = root / "music"
            music.mkdir()
            song = music / "one.flac"
            _make_audio(song, "One")
            audio = sources.FLAC(str(song))
            picture = sources.Picture()
            picture.type, picture.mime, picture.data = 3, "image/png", b"\x89PNG" + b"x" * 64
            audio.add_picture(picture)
            audio.save()
            folders = {"state_dir": root / "state", "cache_dir": root / "cache"}
            first = SourcesManager(**folders)
            self.addCleanup(first.close)
            first.handle({"op": "sourceAddFolder", "path": str(music)})
            before = first.catalog("local")["tracks"][0]
            cover = Path(before["thumbnail"].removeprefix("file://"))
            self.assertTrue(cover.is_file())

            shutil.rmtree(root / "cache")
            again = SourcesManager(**folders)
            self.addCleanup(again.close)
            self.assertEqual(again.catalog("local")["tracks"][0]["thumbnail"], "")
            again.scan_local()
            self.assertEqual(again.catalog("local")["tracks"][0], before)
            self.assertTrue(cover.is_file())

    def test_nested_and_prefix_folder_removal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            music = root / "music"
            nested = music / "rock"
            other = root / "music2"
            _make_audio(music / "jazz" / "j1.flac", "Jazz 1")
            _make_audio(nested / "r1.flac", "Rock 1")
            _make_audio(other / "o1.flac", "Other 1")

            mgr = SourcesManager(state_dir=root / "state", cache_dir=root / "cache")
            try:
                mgr.add_folder(str(music))
                mgr.add_folder(str(nested))
                mgr.add_folder(str(other))

                # Removing parent with trailing slash keeps nested and sibling prefix folder
                res = mgr.remove_folder(str(music) + "/")
                folder_paths = [f["path"] for f in res["folders"]]
                self.assertIn(str(nested), folder_paths)
                self.assertIn(str(other), folder_paths)
                self.assertNotIn(str(music), folder_paths)

                titles = sorted(t["title"] for t in mgr.catalog("local")["tracks"])
                self.assertEqual(titles, ["Other 1", "Rock 1"])

                # Removing nested does not affect sibling
                res2 = mgr.remove_folder(str(nested))
                folder_paths2 = [f["path"] for f in res2["folders"]]
                self.assertEqual(folder_paths2, [str(other)])
                titles2 = [t["title"] for t in mgr.catalog("local")["tracks"]]
                self.assertEqual(titles2, ["Other 1"])
            finally:
                mgr.close()

    def test_background_scan_progress_throttling_and_partial_listening(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            music = root / "music"
            for i in range(6):
                _make_audio(music / f"t{i}.flac", f"Track {i}")

            events: list[dict] = []
            events_lock = threading.Lock()
            partial_seen = threading.Event()
            first_done = threading.Event()
            release_rest = threading.Event()
            orig_extract = sources._extract_local_metadata

            def slow_extract(path: Path, cache_dir: Path, extract_embedded_cover: bool):
                meta = orig_extract(path, cache_dir, extract_embedded_cover)
                if path.name == "t0.flac":
                    first_done.set()
                    time.sleep(0.06)
                elif path.name == "t1.flac":
                    release_rest.wait(timeout=5.0)
                return meta

            def on_event(**payload) -> None:
                with events_lock:
                    events.append(payload)

            mgr = SourcesManager(
                state_dir=root / "state",
                cache_dir=root / "cache",
                progress_interval=0.05,
                on_event=on_event,
            )
            try:
                mgr._config["folders"].append(str(music))
                mgr._save_config()

                with mock.patch.object(sources, "_extract_local_metadata", side_effect=slow_extract):
                    res = mgr.schedule_scan()
                    self.assertTrue(res["scanning"])

                    # Wait until first track is processed and throttled partial commit fires
                    self.assertTrue(first_done.wait(timeout=5.0))
                    deadline = time.monotonic() + 3.0
                    while time.monotonic() < deadline:
                        cat = mgr.catalog("local")
                        if any(t["title"] == "Track 0" for t in cat["tracks"]):
                            partial_seen.set()
                            # Partial track should already be playable while scan is blocked
                            t0 = next(t for t in cat["tracks"] if t["title"] == "Track 0")
                            play = mgr.resolve_play(t0["videoId"])
                            self.assertTrue(play["isLocal"])
                            self.assertTrue(mgr.scanning)
                            break
                        time.sleep(0.02)
                    self.assertTrue(partial_seen.is_set(), "Expected partial track visibility mid-scan")

                    release_rest.set()
                    # Wait for completion
                    deadline = time.monotonic() + 5.0
                    while mgr.scanning and time.monotonic() < deadline:
                        time.sleep(0.02)

                self.assertFalse(mgr.scanning)
                self.assertEqual(len(mgr.catalog("local")["tracks"]), 6)

                with events_lock:
                    progress_events = [e for e in events if e.get("event") == "sourceScanProgress"]
                    updated_events = [e for e in events if e.get("event") == "sourcesUpdated"]

                self.assertGreaterEqual(len(progress_events), 2)
                self.assertEqual(progress_events[0]["scanning"], True)
                self.assertEqual(progress_events[0]["total"], 6)
                self.assertEqual(progress_events[-1]["scanning"], False)
                self.assertEqual(progress_events[-1]["current"], 6)
                self.assertEqual(progress_events[-1]["total"], 6)
                self.assertEqual(len(updated_events), 1)
            finally:
                release_rest.set()
                mgr.close()

    def test_remove_folder_mid_scan_does_not_resurrect(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder_a = root / "a"
            folder_b = root / "b"
            _make_audio(folder_a / "a1.flac", "A1")
            _make_audio(folder_a / "a2.flac", "A2")
            _make_audio(folder_b / "b1.flac", "B1")

            entered_a = threading.Event()
            allow_continue = threading.Event()
            orig_extract = sources._extract_local_metadata

            def gated_extract(path: Path, cache_dir: Path, extract_embedded_cover: bool):
                meta = orig_extract(path, cache_dir, extract_embedded_cover)
                if path.name == "a1.flac":
                    entered_a.set()
                    allow_continue.wait(timeout=5.0)
                return meta

            mgr = SourcesManager(
                state_dir=root / "state",
                cache_dir=root / "cache",
                progress_interval=0.0,
            )
            try:
                mgr._config["folders"] = [str(folder_a), str(folder_b)]
                mgr._save_config()

                with mock.patch.object(sources, "_extract_local_metadata", side_effect=gated_extract):
                    mgr.schedule_scan()
                    self.assertTrue(entered_a.wait(timeout=5.0))
                    # Remove folder_a while scan is in flight
                    mgr.remove_folder(str(folder_a))
                    allow_continue.set()

                    deadline = time.monotonic() + 5.0
                    while mgr.scanning and time.monotonic() < deadline:
                        time.sleep(0.02)

                titles = sorted(t["title"] for t in mgr.catalog("local")["tracks"])
                self.assertEqual(titles, ["B1"])
                folder_paths = [f["path"] for f in mgr.sources()["folders"]]
                self.assertEqual(folder_paths, [str(folder_b)])
            finally:
                allow_continue.set()
                mgr.close()

    def test_watch_recursive_changes_and_no_duplicate_scans(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            music = root / "music"
            sub = music / "deep" / "album"
            _make_audio(sub / "song1.flac", "Song 1")

            events: list[dict] = []
            events_lock = threading.Lock()

            def on_event(**payload) -> None:
                with events_lock:
                    events.append(payload)

            mgr = SourcesManager(
                state_dir=root / "state",
                cache_dir=root / "cache",
                watch_daemon=True,
                watch_interval=0.15,
                on_event=on_event,
            )
            try:
                mgr.add_folder(str(music))
                # Wait a couple of watch intervals to confirm NO duplicate scan when unchanged
                time.sleep(0.45)
                with events_lock:
                    initial_updates = sum(1 for e in events if e.get("event") == "sourcesUpdated")
                self.assertEqual(initial_updates, 0)

                # Add file in deep subdirectory
                _make_audio(sub / "song2.flac", "Song 2")
                deadline = time.monotonic() + 5.0
                while time.monotonic() < deadline:
                    if len(mgr.catalog("local")["tracks"]) == 2:
                        break
                    time.sleep(0.05)
                self.assertEqual(len(mgr.catalog("local")["tracks"]), 2)

                # Modify existing file in place (rewrite with new title and different duration/size)
                _make_audio(sub / "song1.flac", "Song 1 Revised", duration=2)
                deadline = time.monotonic() + 5.0
                while time.monotonic() < deadline:
                    titles = {t["title"] for t in mgr.catalog("local")["tracks"]}
                    if "Song 1 Revised" in titles:
                        break
                    time.sleep(0.05)
                self.assertIn("Song 1 Revised", {t["title"] for t in mgr.catalog("local")["tracks"]})

                # Delete file in deep subdirectory
                (sub / "song2.flac").unlink()
                deadline = time.monotonic() + 5.0
                while time.monotonic() < deadline:
                    if len(mgr.catalog("local")["tracks"]) == 1:
                        break
                    time.sleep(0.05)
                self.assertEqual(len(mgr.catalog("local")["tracks"]), 1)
            finally:
                mgr.close()

    def test_serve_async_scan_and_restart_refresh(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state_dir = root / "state"
            cache_dir = root / "cache"
            music = root / "music"
            _make_audio(music / "first.flac", "First Track")

            session1 = _ServeSession(state_dir, cache_dir)
            try:
                session1.send({"id": 1, "op": "sourceAddFolder", "path": str(music)})
                msgs = session1.wait_for(
                    lambda ms: any(m.get("id") == 1 for m in ms)
                    and any(m.get("event") == "sourcesUpdated" for m in ms),
                    timeout=10.0,
                )
                reply1 = next(m for m in msgs if m.get("id") == 1)
                self.assertIn("result", reply1)
                self.assertTrue(reply1["result"]["scanning"])

                prog = [m for m in msgs if m.get("event") == "sourceScanProgress"]
                self.assertTrue(any(m.get("scanning") is True for m in prog))
                self.assertTrue(any(m.get("scanning") is False for m in prog))
                for p in prog:
                    self.assertIn("scanning", p)
                    self.assertIn("current", p)
                    self.assertIn("total", p)

                session1.send({"id": 2, "op": "sourceCatalog", "source": "local"})
                msgs = session1.wait_for(lambda ms: any(m.get("id") == 2 for m in ms), timeout=5.0)
                reply2 = next(m for m in msgs if m.get("id") == 2)
                self.assertEqual([t["title"] for t in reply2["result"]["tracks"]], ["First Track"])
            finally:
                session1.close()

            # Add a track while helper is stopped, then verify restart refresh picks it up automatically
            _make_audio(music / "second.flac", "Second Track")
            session2 = _ServeSession(state_dir, cache_dir)
            try:
                msgs = session2.wait_for(
                    lambda ms: any(m.get("event") == "sourcesUpdated" for m in ms),
                    timeout=10.0,
                )
                self.assertTrue(any(m.get("event") == "sourcesUpdated" for m in msgs))

                session2.send({"id": 3, "op": "sourceCatalog", "source": "local"})
                msgs = session2.wait_for(lambda ms: any(m.get("id") == 3 for m in ms), timeout=5.0)
                reply3 = next(m for m in msgs if m.get("id") == 3)
                titles = sorted(t["title"] for t in reply3["result"]["tracks"])
                self.assertEqual(titles, ["First Track", "Second Track"])

                # Explicit sourceScan also returns immediately with scanning=True
                session2.send({"id": 4, "op": "sourceScan"})
                msgs = session2.wait_for(lambda ms: any(m.get("id") == 4 for m in ms), timeout=5.0)
                reply4 = next(m for m in msgs if m.get("id") == 4)
                self.assertTrue(reply4["result"]["scanning"])
            finally:
                session2.close()


if __name__ == "__main__":
    unittest.main()
