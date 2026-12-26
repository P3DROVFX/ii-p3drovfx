"""Silent regression tests for the mixer and the ii Music source boundary."""
import io
import os
import subprocess
import tempfile
import threading
import unittest
import wave
from concurrent.futures import Future
from pathlib import Path
from unittest.mock import patch

from mix_cache import AudioCache
from mix_daemon import MixDaemon
from mix_presets import ALL_MACRO_PRESETS, build_curves_from_macro, compute_smart_reorder, editor_catalog
from sources import SourcesManager


class MixerIntegration(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        env = patch.dict(os.environ, {
            "II_MUSIC_SOURCES_DIR": str(self.base / "sources"),
            "II_MUSIC_SOURCES_CACHE_DIR": str(self.base / "covers"),
            "II_MUSIC_SOURCES_CRED_BACKEND": "file",
        })
        env.start()
        self.addCleanup(env.stop)
        self.audio = self.base / "album.wav"
        with wave.open(str(self.audio), "wb") as out:
            out.setparams((1, 2, 48000, 0, "NONE", ""))
            for level in (1000, 2000, 3000):
                out.writeframes(level.to_bytes(2, "little") * 48000)
        self.cache = AudioCache(self.base / "cache")
        self.addCleanup(self.cache.close)

    def test_editor_uses_dsp_curves(self):
        catalog = editor_catalog()
        self.assertEqual(set(catalog["patches"]), set(ALL_MACRO_PRESETS))
        for name, patch in catalog["patches"].items():
            self.assertEqual(patch["curves"], build_curves_from_macro(name)["curves"])
            self.assertNotIn("out_start_sec", patch)
            self.assertNotIn("speed_override_a", patch)
        self.assertEqual(catalog["patches"]["no_mix"]["mode"], "bypass")
        self.assertEqual(catalog["patches"]["no_transition"]["mode"], "none")

    def test_reverb_continuity_with_and_without_fast_path(self):
        import mix_dsp
        import numpy as np
        from scipy import signal

        sos = signal.butter(3, 0.3, output="sos")
        for channels in (2, 8):
            state = np.zeros((len(sos), 2, channels))
            frames = np.random.default_rng(245).normal(size=(128, channels))
            expected, final = signal.sosfilt(sos, frames, axis=0, zi=state)
            first, middle = mix_dsp.SpecialFXUnit._filter_taps(sos, frames[:64], state)
            with patch.object(mix_dsp, "_c_sosfilt", None):
                last, actual = mix_dsp.SpecialFXUnit._filter_taps(sos, frames[64:], middle)
            np.testing.assert_array_equal(np.vstack((first, last)), expected)
            np.testing.assert_array_equal(actual, final)

    def test_completed_future_does_not_deadlock(self):
        done = Future()
        done.set_exception(FileNotFoundError())
        with patch.object(self.cache._pool, "submit", return_value=done):
            worker = threading.Thread(target=self.cache.prefetch, args=("missing",), daemon=True)
            worker.start()
            worker.join(1)
            self.assertFalse(worker.is_alive())
            self.assertFalse(self.cache._inflight)

    def test_stop_supersedes_blocked_play(self):
        daemon = MixDaemon(silent=True, cache_dir=self.base / "audio",
                           db_path=self.base / "db", playlists_dir=self.base / "playlists")
        self.addCleanup(daemon.close)
        started, release, finished = threading.Event(), threading.Event(), threading.Event()
        replies = []

        def delayed(*args, **kwargs):
            started.set()
            release.wait(3)
            return self.audio

        def receive(msg):
            replies.append(msg)
            if msg.get("id") == 1:
                finished.set()

        daemon.emit = receive
        daemon.engine.on_event = receive
        with patch.object(daemon.cache, "ensure", delayed), patch.object(
                daemon.analyzer, "get_or_fast_fallback", return_value={"duration": 3}):
            daemon.dispatch({"id": 1, "op": "playQueue", "tracks": [{"videoId": "a"}]})
            self.assertTrue(started.wait(2))
            daemon.dispatch({"id": 2, "op": "stop"})
            release.set()
            self.assertTrue(finished.wait(3))
        self.assertEqual(daemon.engine.status()["mode"], "idle")
        self.assertIn({"id": 1, "error": "superseded"}, replies)
        self.assertFalse(any(m.get("event") == "trackChanged" for m in replies))

    def test_local_files_and_cue_are_track_relative(self):
        manager = SourcesManager()
        self.addCleanup(manager.close)
        opened = manager.handle({"op": "sourceCatalog", "source": "files",
                                 "paths": [str(self.audio)]})["tracks"][0]
        self.assertEqual(self.cache.ensure(opened["videoId"]), self.audio)
        folder = self.base / "music"
        folder.mkdir()
        (folder / "album.wav").write_bytes(self.audio.read_bytes())
        (folder / "album.cue").write_text(
            'FILE "album.wav" WAVE\n'
            '  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n'
            '  TRACK 02 AUDIO\n    INDEX 01 00:01:00\n'
            '  TRACK 03 AUDIO\n    INDEX 01 00:02:00\n')
        manager.add_folder(str(folder))
        rows = sorted(manager.catalog("local")["tracks"], key=lambda t: t["trackNumber"])
        self.assertEqual(len(rows), 3)
        for i, row in enumerate(rows, 1):
            segment = self.cache.ensure(row["videoId"], str(self.audio))
            pcm = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(segment),
                                           "-f", "s16le", "-"])
            self.assertEqual(len(pcm), 96000)
            self.assertTrue(pcm == (1000 * i).to_bytes(2, "little") * 48000)

    def test_authenticated_source_does_not_leak(self):
        info = {"url": "https://example.invalid/audio?token=secret", "isLocal": False,
                "headers": {"X-Emby-Token": "secret"}}
        with patch.object(self.cache, "_resolve_source", return_value=info), patch(
                "sources._NO_REDIRECT_OPENER.open", return_value=io.BytesIO(self.audio.read_bytes())) as fetch:
            path = self.cache.ensure("jf-demo:track")
            self.assertEqual(path.read_bytes(), self.audio.read_bytes())
            self.assertNotIn("secret", str(path))
            self.assertIn("secret", dict(fetch.call_args.args[0].header_items()).values())
            fetch.side_effect = OSError("secret")
            with self.assertRaisesRegex(RuntimeError, "^source_unavailable$"):
                self.cache.ensure("jf-demo:other")

    def test_reorder_cancellation_and_large_playlist(self):
        rows = [{"videoId": str(i)} for i in range(200)]
        meta = {str(i): {"bpm": 100 + i % 50, "duration": 120} for i in range(200)}
        cancel = threading.Event()
        cancel.set()
        with self.assertRaisesRegex(RuntimeError, "superseded"):
            compute_smart_reorder(rows, meta, cancel=cancel)
        result = compute_smart_reorder(rows, meta, anchor_video_id="7", multi_start=False)
        self.assertCountEqual(result["videoIds"], meta.keys())
        self.assertEqual(result["videoIds"][0], "7")


if __name__ == "__main__":
    unittest.main()
