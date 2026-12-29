"""The hands on the mixer: knobs per deck, pads and the crossfader. The engine is stepped block by block, no sound."""
import tempfile
import time
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

import numpy as np

from mix_cache import AudioCache
from mix_dsp import BLOCK_SIZE, SAMPLE_RATE, DualDeckEngine, LiveDeck, NullAudioOut

SECONDS = 60


def song(path: Path, bpm: float, tone: float, first: float = 0.0) -> dict:
    """A steady tone with a short click on every beat."""
    t = np.arange(SECONDS * SAMPLE_RATE) / SAMPLE_RATE
    beats = np.arange(first, SECONDS, 60 / bpm)
    x = 0.12 * np.sin(2 * np.pi * tone * t)
    click = 0.5 * np.sin(2 * np.pi * 5000 * np.arange(480) / SAMPLE_RATE) * np.exp(-np.arange(480) / 90)
    for b in beats:
        i = int(b * SAMPLE_RATE)
        x[i:i + 480] += click[:len(x[i:i + 480])]
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, SAMPLE_RATE, 0, "NONE", ""))
        out.writeframes((x * 32767).astype("<i2").tobytes())
    return {"bpm": bpm, "beats": beats.tolist(), "downbeats": beats[::4].tolist(), "duration": SECONDS,
            "firstActiveSec": 0.0, "lastActiveSec": SECONDS, "defaultInCue": 0.0, "lufs": -14.0}


class Songs:
    def __init__(self, metas):
        self.metas = metas
        self.store = self

    def get(self, video_id, *_a, **_k):
        return dict(self.metas[video_id])

    get_or_fast_fallback = ensure_sync = get

    def __getattr__(self, _name):
        return lambda *a, **k: None


class LiveMix(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        base = Path(cls.tmp.name)
        cls.metas = {"songA": song(base / "a.wav", 120, 440), "songB": song(base / "b.wav", 124, 880, first=0.3)}
        cls.tracks = [{"videoId": v, "localPath": str(base / f), "duration": SECONDS} for v, f in (("songA", "a.wav"), ("songB", "b.wav"))]

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.events = []
        with patch.object(DualDeckEngine, "_audio_loop", lambda self: None):
            self.cache = AudioCache(Path(self.tmp.name) / "cache")
            self.engine = DualDeckEngine(self.cache, Songs(self.metas), on_event=self.events.append,
                                         audio_out=NullAudioOut(SAMPLE_RATE, realtime=False))
        self.addCleanup(self.cache.close)
        self.addCleanup(self.engine.close)
        with patch.object(self.engine, "_measure_level", lambda *a: None):
            self.engine.play_queue("p", self.tracks, start_index=0, transitions=[], start_sec=4.0)

    def run_for(self, seconds: float, each=None) -> np.ndarray:
        out = []
        for i in range(int(seconds * SAMPLE_RATE / BLOCK_SIZE)):
            if each:
                each(i * BLOCK_SIZE / SAMPLE_RATE)
            with self.engine._lock:
                block, events = self.engine._step_playlist_locked()
            self.events += events
            out.append(block)
        return np.concatenate(out)

    def tone(self, x, freq):
        w = np.hanning(len(x))
        return 2 * abs(np.sum(x[:, 0] * w * np.exp(-2j * np.pi * freq * np.arange(len(x)) / SAMPLE_RATE))) / w.sum()

    def start_by_hand(self):
        self.assertTrue(self.engine.trigger_mix_now("by_hand")["ok"])
        for _ in range(200):
            if self.engine._armed_index == 1:
                break
            time.sleep(0.02)
        for _ in range(12):
            self.run_for(0.25)
            if self.engine._in_transition:
                return
        self.fail("the second song never came in")

    def test_the_crossfader_is_the_transition(self):
        self.start_by_hand()
        self.run_for(0.5)
        x = self.run_for(1)
        self.assertGreater(self.tone(x, 440), 0.02)
        self.assertLess(self.tone(x, 880), 0.002)          # B runs unheard until the hand moves
        self.engine.set_live_control({"fader": 0.5})
        self.run_for(0.3)
        x = self.run_for(1)
        # B plays at the tempo of A, and keeps its pitch.
        a, b = self.tone(x, 440), self.tone(x, 880)
        self.assertAlmostEqual(a / b, 1, delta=0.25)
        self.assertTrue(self.engine.status()["byHand"])
        self.engine.set_live_control({"fader": 0.0})
        self.run_for(0.3)
        self.assertLess(self.tone(self.run_for(1), 880), 0.002)
        self.assertTrue(self.engine._in_transition)
        self.engine.set_live_control({"fader": 1.0})
        x = self.run_for(1.5)
        self.assertFalse(self.engine._in_transition)
        self.assertEqual(self.engine._current_index, 1)
        self.assertLess(self.tone(x[-SAMPLE_RATE:], 440), 0.002)
        self.assertGreater(self.tone(x[-SAMPLE_RATE:], 880), 0.02)
        self.assertEqual(self.engine.set_live_control({})["fader"], 0.0)

    def test_the_beats_fall_together(self):
        self.start_by_hand()
        self.engine.set_live_control({"fader": 0.5})
        self.run_for(2)
        x = np.abs(self.run_for(6)[:, 0])
        smooth = np.convolve(x, np.ones(96) / 96, "same")
        period = SAMPLE_RATE // 2
        folded = smooth[:len(smooth) // period * period].reshape(-1, period).mean(0)
        peak = int(np.argmax(folded))
        folded = np.roll(folded, period // 2 - peak)
        away = np.r_[folded[:period // 2 - 960], folded[period // 2 + 960:]]
        self.assertLess(away.max() - np.median(away), 0.35 * (folded.max() - np.median(away)))

    def test_a_knob_turns_one_deck_and_goes_with_its_song(self):
        self.start_by_hand()
        self.engine.set_live_control({"fader": 0.5})
        self.run_for(0.3)
        free = self.run_for(1)
        self.engine.set_live_control({"deck": "b", "eqMid": 0.0})
        self.run_for(0.2)
        held = self.run_for(1)
        self.assertLess(self.tone(held, 880), 0.2 * self.tone(free, 880))
        self.assertAlmostEqual(self.tone(held, 440) / self.tone(free, 440), 1, delta=0.1)
        self.engine.set_live_control({"fader": 1.0})
        self.run_for(1)
        decks = [e for e in self.events if e["event"] == "liveState"][-1]["decks"]
        self.assertEqual((decks[0]["eqMid"], decks[1]["eqMid"]), (0.0, 1.0))
        self.assertLess(self.tone(self.run_for(1), 880), 0.2 * self.tone(free, 880))

    def test_the_end_of_a_brings_b_in(self):
        self.engine.seek(48.0)
        # Away from the automatic exit: nothing of it is left for this test.
        self.engine._skip_transition_for_idx = -1
        if not self.engine._in_transition:
            self.start_by_hand()
        self.run_for(16)
        self.assertEqual(self.engine._current_index, 1)

    def test_handing_back_leaves_a_alone(self):
        self.start_by_hand()
        self.engine.set_live_control({"fader": 0.6})
        self.run_for(0.5)
        self.assertTrue(self.engine.hand_back()["ok"])
        self.run_for(0.5)
        x = self.run_for(1)
        self.assertEqual(self.engine._current_index, 0)
        self.assertLess(self.tone(x, 880), 0.002)
        self.assertGreater(self.tone(x, 440), 0.02)
        self.assertFalse(self.engine.hand_back()["ok"])

    def test_every_pad_scales_with_its_amount(self):
        self.run_for(0.5)
        for pad in LiveDeck.PADS:
            with self.subTest(pad=pad):
                self.engine.set_live_control({"deck": "a", "fxPad": pad, "fxAmount": 0.0})
                dry = self.engine._live[0].fx()[1]
                self.engine.set_live_control({"deck": "a", "fxAmount": 1.0})
                x = self.run_for(0.5)
                self.assertTrue(np.all(np.isfinite(x)))
                self.assertLess(np.abs(x).max(), 2.0)
                self.assertGreater(self.engine._live[0].fx()[1], 0.8)
                if pad != "vinyl_brake":
                    self.assertEqual(dry, 0.0)
                self.engine.set_live_control({"fxPad": "none"})
                self.run_for(0.2)


if __name__ == "__main__":
    unittest.main()
