#!/usr/bin/env python3
"""The mixer's downloads: what stays on disk, what stops, and how far ahead they go."""
import os
import tempfile
import threading
import time
import unittest
import wave
from pathlib import Path

import mix_cache
import mix_analyzer
from mix_analyzer import BATCH_WINDOW, AnalysisStore, AnalysisWorker
from mix_cache import AudioCache


class CacheTest(unittest.TestCase):
    def setUp(self):
        self._folder = tempfile.TemporaryDirectory()
        self.addCleanup(self._folder.cleanup)
        self.dir = Path(self._folder.name)
        self.cache = AudioCache(cache_dir=self.dir / "audio")
        self.addCleanup(self.cache.close)

    def file(self, name, size=9000, age=0):
        path = self.cache.cache_dir / name
        path.write_bytes(b"0" * size)
        os.utime(path, (time.time() - age,) * 2)
        return path

    def test_what_a_deck_plays_is_not_evicted(self):
        self.cache.max_bytes = 20000
        playing, old = self.file("playing.webm", age=90), self.file("old.webm", age=80)
        self.file("new.webm")
        mix_cache.pin(playing)      # on deck A and in the preview
        mix_cache.pin(playing)
        mix_cache.unpin(playing)
        self.cache._evict_lru()
        self.assertTrue(playing.exists())
        self.assertFalse(old.exists())
        mix_cache.unpin(playing)
        self.file("newer.webm", 15000)
        self.cache._evict_lru()
        self.assertFalse(playing.exists())
        self.assertEqual(dict(mix_cache._pins), {})

    def test_leftovers_go_and_live_downloads_stay(self):
        gone = self.file("aaaaaaaaaaa.4194399.5.part")          # beyond pid_max: nobody's
        mine = self.file(f"bbbbbbbbbbb.{os.getpid()}.5.part.webm")
        quiet = self.file(f"ccccccccccc.{os.getpid()}.6.part", age=400)
        self.cache.clear_stale_parts()
        self.assertEqual([p.exists() for p in (gone, mine, quiet)], [False, True, False])

    def test_another_playlist_stops_the_downloads_of_the_last(self):
        gate, events = threading.Event(), []

        def fetch(video_id, _local=None):
            gate.wait(5)
            raise RuntimeError("no network")
        self.cache._fetch_and_store = fetch
        store = AnalysisStore(self.dir / "analysis.db")
        worker = AnalysisWorker(self.cache, store, on_event=events.append)
        try:
            songs = [{"videoId": f"{i:011d}"} for i in range(200)]
            first = worker.enqueue_playlist("A", songs[:100])
            self.assertEqual((first["pending"], first["total"]), (100, 100))
            self.assertEqual(len(self.cache._jobs) + len(self.cache._inflight.keys() - self.cache._jobs.keys()), BATCH_WINDOW)
            worker.prioritize_queue(songs[10:20], 0)
            wanted = {s["videoId"] for s in songs[30:33]}
            worker.drop_batches({"queue", "B"}, wanted)
            left = {int(v) for v in self.cache._jobs}
            self.assertLessEqual({30, 31, 32}, left, "the new playlist has them too")
            self.assertLessEqual({13, 14, 15}, left, "they play next")
            self.assertFalse(left & set(range(33, BATCH_WINDOW)))
            # What was dropped can be asked for again.
            worker.enqueue_playlist("A", songs[40:50])
            self.assertLessEqual(set(range(40, 50)), {int(v) for v in self.cache._jobs})
        finally:
            gate.set()
            worker.close()
            store.close()

    def test_a_long_playlist_is_worked_through_to_the_end(self):
        events, asked = [], []

        def fetch(video_id, _local=None):
            asked.append(video_id)
            raise RuntimeError("no network")
        self.cache._fetch_and_store = fetch
        store = AnalysisStore(self.dir / "analysis.db")
        worker = AnalysisWorker(self.cache, store, on_event=events.append)
        try:
            songs = [{"videoId": f"{i:011d}"} for i in range(5 * BATCH_WINDOW)]
            worker.enqueue_playlist("A", songs)
            worker.enqueue_playlist("A", songs[-1:])        # one song asked again meanwhile
            until = time.time() + 20
            while time.time() < until and worker._batches:
                time.sleep(0.05)
            self.assertEqual(set(asked), {s["videoId"] for s in songs})
            last = [e for e in events if e["event"] == "analysisProgress"][-1]
            self.assertEqual((last["done"], last["total"], last["active"]), (len(songs), len(songs), False))
        finally:
            worker.close()
            store.close()

    def test_a_set_of_hours_is_not_analysed(self):
        # Seven hours decoded into memory froze the computer. It still plays, with a plain fade.
        song = self.dir / "set.wav"
        with wave.open(str(song), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(1)
            out.setframerate(1000)
            out.writeframes(bytes([128, 140]) * int(1000 * (mix_analyzer.MAX_SONG_SEC + 60) / 2))
        with self.assertRaises(mix_analyzer.TooLong):
            mix_analyzer.analyze_audio_file("set", song)
        events, store = [], AnalysisStore(self.dir / "analysis.db")
        worker = AnalysisWorker(self.cache, store, on_event=events.append)
        try:
            meta = worker.ensure_sync("set", str(song))
            self.assertTrue(meta["isFallback"])
            self.assertAlmostEqual(meta["duration"], mix_analyzer.MAX_SONG_SEC + 60, delta=1)
            worker.enqueue_playlist("A", [{"videoId": "set", "localPath": str(song)}])
            until = time.time() + 10
            while time.time() < until and worker._batches:
                time.sleep(0.05)
            self.assertIn({"event": "analysisError", "videoId": "set", "error": "too_long"}, events)
            self.assertFalse(worker._batches)
        finally:
            worker.close()
            store.close()


if __name__ == "__main__":
    unittest.main()
