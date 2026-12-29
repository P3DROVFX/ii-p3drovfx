"""Silent regression tests for the mixer and the ii Music source boundary."""
import io
import os
import subprocess
import tempfile
import threading
import time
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
        with patch.object(self.cache, "_fetch_and_store", side_effect=FileNotFoundError()):
            future = self.cache.prefetch("missing")
            self.assertIsInstance(future.exception(timeout=2), FileNotFoundError)
            self.assertFalse(self.cache._inflight)

    def test_downloads_follow_the_queue(self):
        order, gate = [], threading.Event()

        def fetch(video_id, _local=None):
            order.append(video_id)
            gate.wait(3)
            return self.audio

        with patch.object(self.cache, "_fetch_and_store", side_effect=fetch):
            far = [self.cache.prefetch(f"far{i}", priority=10) for i in range(4)]
            deadline = time.monotonic() + 2
            while not order and time.monotonic() < deadline:
                time.sleep(0.01)
            time.sleep(0.05)
            self.assertEqual(order, ["far0"])           # one at a time for long lists
            soon = self.cache.prefetch("next", priority=1)
            self.assertIs(self.cache.prefetch("far3", priority=0), far[3])
            deadline = time.monotonic() + 2
            while len(order) < 3 and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertEqual(set(order[1:3]), {"next", "far3"})
            gate.set()
            soon.result(timeout=2)
            for future in far:
                future.result(timeout=2)

    def test_refused_link_uses_the_other_resolver(self):
        tried = []

        def download(url, part):
            tried.append(url)
            if url == "--audio":
                return ""
            part.write_bytes(b"x" * 8192)
            return ".webm"

        self.cache._resolvers = ["--audio", "--audio-signed"]
        with patch.object(self.cache, "_resolve_stream_url", side_effect=lambda _id, flag: flag), \
                patch.object(self.cache, "_download_url", side_effect=download):
            self.cache.ensure("AAAAAAAAAAA")
            self.cache.ensure("BBBBBBBBBBB")
        self.assertEqual(tried, ["--audio", "--audio-signed", "--audio-signed"])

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

    def test_live_mix_override_matches_catalog_and_brakes(self):
        import numpy as np
        from mix_dsp import DualDeckEngine, SpecialFXUnit, SAMPLE_RATE, SUB_BLOCK
        from mix_presets import build_curves_from_macro, default_transition

        base = default_transition("track_a", "track_b")
        # Every catalog macro style in the "Join with" strip resolves to its exact catalog spec.
        for name in ("club_overlap", "drop_build", "echo_out", "rise", "blend"):
            expected = build_curves_from_macro(name)
            got = DualDeckEngine.resolve_live_mix_override(base, name)
            self.assertEqual(got["preset_name"], expected["preset_name"], name)
            self.assertEqual(got["bars"], expected["bars"], name)
            self.assertEqual(got["beatmatch_mode"], expected["beatmatch_mode"], name)
            self.assertEqual(got["volume_preset"], expected["volume_preset"], name)
            self.assertEqual(got["eq_preset"], expected["eq_preset"], name)
            self.assertEqual(got["fx_a"]["type"], expected["fx_a"]["type"], name)
            self.assertEqual(got["curves"]["filter_a"], expected["curves"]["filter_a"], name)
            self.assertEqual(got["curves"]["filter_b"], expected["curves"]["filter_b"], name)
            self.assertEqual(got["curves"]["vol_a"], expected["curves"]["vol_a"], name)
            self.assertEqual(got["curves"]["vol_b"], expected["curves"]["vol_b"], name)
            if name == "echo_out":
                self.assertEqual(got["fx_a"]["type"], "echo")
            if name == "drop_build":
                self.assertEqual(got["fx_a"]["type"], "flanger")
                self.assertGreater(max(pt[1] for pt in got["curves"]["filter_a"]), 0.9)

        # "auto" leaves the pair's base transition untouched.
        self.assertIs(DualDeckEngine.resolve_live_mix_override(base, "auto"), base)

        # "vinyl_brake" / "brake" resolves to real vinyl_brake FX and decelerates audio energy to silence.
        vb = DualDeckEngine.resolve_live_mix_override(base, "vinyl_brake")
        self.assertEqual(vb["preset_name"], "custom")
        self.assertEqual(vb["fx_a"]["type"], "vinyl_brake")
        self.assertEqual(vb["bars"], 1)
        self.assertEqual(vb["beatmatch_mode"], "off")
        self.assertGreaterEqual(vb["curves"]["vol_a"][1][1], 0.99)
        fx = SpecialFXUnit(SAMPLE_RATE)
        t = np.arange(SAMPLE_RATE, dtype=np.float32) / SAMPLE_RATE
        tone = np.column_stack([0.5 * np.sin(2 * np.pi * 440.0 * t)] * 2).astype(np.float32)
        outs = [
            fx.process(tone[i:i + SUB_BLOCK], "vinyl_brake", 1.0, 0.75, 124.0, auto_brake_timing=True)
            for i in range(0, SAMPLE_RATE, SUB_BLOCK)
        ]
        y = np.vstack(outs)
        rms_start = float(np.sqrt(np.mean(y[:int(0.10 * SAMPLE_RATE)] ** 2)))
        rms_end = float(np.sqrt(np.mean(y[int(0.86 * SAMPLE_RATE):int(0.98 * SAMPLE_RATE)] ** 2)))
        self.assertLess(rms_end, rms_start * 0.45, f"vinyl_brake did not brake: {rms_start:.3f} -> {rms_end:.3f}")


if __name__ == "__main__":
    unittest.main()
