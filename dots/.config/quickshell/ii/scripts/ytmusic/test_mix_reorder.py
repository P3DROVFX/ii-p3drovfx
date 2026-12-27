"""Unit tests for smart reorder energy goals, glued pairs, anchor, and export cancel."""

from __future__ import annotations

import math
import os
import random
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from mix_cache import AudioCache
from mix_daemon import MixDaemon
from mix_exporter import export_mixed_audio
from mix_presets import compute_smart_reorder


def _make_set(n: int, seed: int = 1, missing: tuple[int, ...] = ()):
    rng = random.Random(seed)
    tracks = [{"videoId": f"v{i}"} for i in range(n)]
    meta = {}
    for i in range(n):
        if i in missing:
            continue
        bpm = rng.uniform(80.0, 140.0)
        energy = min(1.0, max(0.0, (bpm - 80.0) / 60.0 + rng.uniform(-0.08, 0.08)))
        meta[f"v{i}"] = {
            "bpm": bpm,
            "camelot": f"{rng.randint(1, 12)}{rng.choice('AB')}",
            "energyAvg": energy,
            "energyIn": energy,
            "energyOut": energy,
            "duration": 180.0,
        }
    return tracks, meta


def _intensities(video_ids: list[str], meta: dict[str, dict]) -> list[float]:
    analysed = [meta[vid] for vid in video_ids if vid in meta and float(meta[vid].get("bpm") or 0) > 0]
    if not analysed:
        return []
    bpms = sorted(float(m["bpm"]) for m in analysed)
    ref = bpms[len(bpms) // 2]

    def fold(b: float) -> float:
        return min((b, b * 0.5, b * 2.0), key=lambda c: abs(math.log2(c / ref)))

    fb = [fold(float(m["bpm"])) for m in analysed]
    es = [float(m.get("energyAvg", 0.5)) for m in analysed]
    b_lo, b_hi = min(fb), max(fb)
    e_lo, e_hi = min(es), max(es)
    out = []
    for b, e in zip(fb, es):
        bn = (b - b_lo) / (b_hi - b_lo) if b_hi > b_lo + 1e-6 else 0.5
        en = (e - e_lo) / (e_hi - e_lo) if e_hi > e_lo + 1e-6 else e
        out.append(0.5 * bn + 0.5 * en)
    return out


def _rankdata(vals: list[float]) -> list[float]:
    order = sorted(range(len(vals)), key=lambda i: vals[i])
    ranks = [0.0] * len(vals)
    i = 0
    while i < len(order):
        j = i
        while j + 1 < len(order) and vals[order[j + 1]] == vals[order[i]]:
            j += 1
        avg_rank = 0.5 * (i + j) + 1.0
        for k in range(i, j + 1):
            ranks[order[k]] = avg_rank
        i = j + 1
    return ranks


def _spearman(xs: list[float], ys: list[float]) -> float:
    n = len(xs)
    if n < 2:
        return 0.0
    rx = _rankdata(xs)
    ry = _rankdata(ys)
    mx = sum(rx) / n
    my = sum(ry) / n
    num = sum((a - mx) * (b - my) for a, b in zip(rx, ry))
    dx = math.sqrt(sum((a - mx) ** 2 for a in rx))
    dy = math.sqrt(sum((b - my) ** 2 for b in ry))
    return num / (dx * dy) if dx > 0 and dy > 0 else 0.0


def _count_crests(vals: list[float]) -> int:
    """Count distinct local peaks above the midpoint after light smoothing for large sets."""
    if len(vals) < 5:
        return 0
    if len(vals) >= 30:
        # 3-point moving average to avoid counting tiny single-track jitter as crests.
        s = [vals[0]] + [(vals[i - 1] + vals[i] + vals[i + 1]) / 3.0 for i in range(1, len(vals) - 1)] + [vals[-1]]
    else:
        s = vals
    mid = (min(s) + max(s)) * 0.5
    crests = 0
    in_high = False
    for v in s:
        if v >= mid + 0.05 * (max(s) - min(s)):
            if not in_high:
                crests += 1
                in_high = True
        elif v <= mid - 0.05 * (max(s) - min(s)):
            in_high = False
    return crests


class TestSmartReorder(unittest.TestCase):
    def test_goals_across_sizes(self):
        goals = ("smooth", "rise", "wave", "harmonic", "cooldown")
        for n in (5, 12, 60, 300):
            tracks, meta = _make_set(n, seed=1)
            orig_ids = [t["videoId"] for t in tracks]
            results = {}
            for g in goals:
                t0 = time.monotonic()
                res = compute_smart_reorder(tracks, meta, goal=g)
                dt = time.monotonic() - t0
                if n == 300:
                    self.assertLess(dt, 1.0, f"300/{g} took {dt:.3f}s")
                out_ids = res["videoIds"]
                self.assertEqual(sorted(out_ids), sorted(orig_ids), f"perm broken for {n}/{g}")
                # Determinism check for smaller sets (300 is also deterministic).
                if n <= 60:
                    res2 = compute_smart_reorder(tracks, meta, goal=g)
                    self.assertEqual(out_ids, res2["videoIds"], f"non-deterministic for {n}/{g}")
                results[g] = res

            # rise / cooldown rank correlation
            rise_i = _intensities(results["rise"]["videoIds"], meta)
            cool_i = _intensities(results["cooldown"]["videoIds"], meta)
            r_rise = _spearman(list(range(len(rise_i))), rise_i)
            r_cool = _spearman(list(range(len(cool_i))), cool_i)
            self.assertGreaterEqual(r_rise, 0.6, f"n={n} rise spearman={r_rise:.3f}")
            self.assertLessEqual(r_cool, -0.6, f"n={n} cooldown spearman={r_cool:.3f}")

            # wave has >= 2 crests from n = 12 on
            if n >= 12:
                wave_i = _intensities(results["wave"]["videoIds"], meta)
                crests = _count_crests(wave_i)
                self.assertGreaterEqual(crests, 2, f"n={n} wave crests={crests}")

            # harmonic has at least as many harmonicPairs as every other goal
            harm_pairs = results["harmonic"]["stats"]["harmonicPairs"]
            for g in goals:
                self.assertGreaterEqual(
                    harm_pairs,
                    results[g]["stats"]["harmonicPairs"],
                    f"n={n} harmonic ({harm_pairs}) < {g} ({results[g]['stats']['harmonicPairs']})",
                )

            # smooth has mean BPM jump <= original order
            smooth_st = results["smooth"]["stats"]
            self.assertLessEqual(
                smooth_st["avgBpmJump"],
                smooth_st["beforeAvgBpmJump"],
                f"n={n} smooth avgBpmJump {smooth_st['avgBpmJump']} > before {smooth_st['beforeAvgBpmJump']}",
            )

    def test_1000_songs_budget(self):
        tracks, meta = _make_set(1000, seed=7)
        for g in ("smooth", "rise", "wave", "harmonic", "cooldown"):
            t0 = time.monotonic()
            res = compute_smart_reorder(tracks, meta, goal=g)
            dt = time.monotonic() - t0
            self.assertLess(dt, 3.0, f"1000/{g} took {dt:.3f}s")
            self.assertEqual(len(res["videoIds"]), 1000)

    def test_glued_pairs_with_and_without_analysis(self):
        tracks, meta = _make_set(14, seed=3, missing=(4, 7, 10, 11))
        existing = [
            # analysed -> analysed
            {"from_track_id": "v1", "to_track_id": "v2", "mode": "custom"},
            # analysed -> unanalysed
            {"from_track_id": "v3", "to_track_id": "v4", "mode": "custom"},
            # unanalysed -> analysed
            {"from_track_id": "v7", "to_track_id": "v8", "mode": "custom"},
            # unanalysed -> unanalysed
            {"from_track_id": "v10", "to_track_id": "v11", "mode": "custom"},
            # hard cut and bypass are NOT pinned
            {"from_track_id": "v5", "to_track_id": "v6", "mode": "none"},
            {"from_track_id": "v12", "to_track_id": "v13", "mode": "custom", "bypass": True},
        ]
        for g in ("smooth", "rise", "wave", "harmonic", "cooldown"):
            res = compute_smart_reorder(tracks, meta, existing_transitions=existing, goal=g)
            out = res["videoIds"]
            self.assertEqual(len(out), 14)
            self.assertEqual(res["stats"]["preservedCustomCount"], 4, f"{g}: expected 4 pinned custom pairs")
            for a, b in (("v1", "v2"), ("v3", "v4"), ("v7", "v8"), ("v10", "v11")):
                self.assertEqual(out.index(b) - out.index(a), 1, f"{g}: {a}->{b} torn apart in {out}")

    def test_anchor_first_and_glued_chain_cut(self):
        tracks, meta = _make_set(12, seed=4)
        # v2 -> v3 -> v4 glued; anchor at v3 must cut only v2->v3, keeping v3->v4 glued at indices 0, 1.
        existing = [
            {"from_track_id": "v2", "to_track_id": "v3", "mode": "custom"},
            {"from_track_id": "v3", "to_track_id": "v4", "mode": "custom"},
        ]
        for g in ("smooth", "rise", "wave", "harmonic", "cooldown"):
            out = compute_smart_reorder(
                tracks, meta, existing_transitions=existing, anchor_video_id="v3", multi_start=False, goal=g
            )["videoIds"]
            self.assertEqual(out[0], "v3", f"{g}: anchor not first: {out}")
            self.assertEqual(out[1], "v4", f"{g}: link after anchor broken: {out}")
            self.assertEqual(sorted(out), sorted(t["videoId"] for t in tracks))

    def test_cancel_reorder(self):
        tracks, meta = _make_set(200, seed=5)
        cancel = threading.Event()
        cancel.set()
        with self.assertRaisesRegex(RuntimeError, "superseded"):
            compute_smart_reorder(tracks, meta, cancel=cancel)


class TestExportCancel(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="ii-mix-expcancel-")
        self.addCleanup(self._tmp.cleanup)
        self.base = Path(self._tmp.name)

    def _write_wav(self, name: str, sec: float = 20.0) -> Path:
        p = self.base / name
        sr = 48000
        total = int(sr * sec)
        chunk = (b"\x00\x01\x00\x01") * 4096
        with wave.open(str(p), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sr)
            written = 0
            while written < total:
                n = min(4096, total - written)
                wf.writeframes(chunk[: n * 4])
                written += n
        return p

    def test_cancel_during_export_cleans_temp_and_ffmpeg(self):
        wav_a = self._write_wav("a.wav", sec=25.0)
        wav_b = self._write_wav("b.wav", sec=25.0)
        out_dir = self.base / "out"
        out_dir.mkdir()
        dest = out_dir / "existing.wav"
        sentinel = b"EXISTING-FINISHED-EXPORT"
        dest.write_bytes(sentinel)

        cache = AudioCache(self.base / "cache")
        self.addCleanup(cache.close)

        class FakeAnalyzer:
            def ensure_sync(self, vid, local=None, include_waveform=False):
                return {"videoId": vid, "bpm": 120.0, "camelot": "8A", "energyAvg": 0.5, "duration": 25.0, "gainDb": 0.0}

        cancel = threading.Event()
        spawned: list[subprocess.Popen] = []
        real_popen = subprocess.Popen

        def spy_popen(*args, **kwargs):
            proc = real_popen(*args, **kwargs)
            spawned.append(proc)
            return proc

        errors: list[BaseException] = []
        done = threading.Event()

        def run():
            try:
                export_mixed_audio(
                    playlist_id="pl",
                    title="Test",
                    tracks=[
                        {"videoId": "a", "localPath": str(wav_a)},
                        {"videoId": "b", "localPath": str(wav_b)},
                    ],
                    transitions=[],
                    cache=cache,
                    analyzer=FakeAnalyzer(),
                    target_path=str(dest),
                    fmt="wav",
                    cancel=cancel,
                )
            except BaseException as exc:
                errors.append(exc)
            finally:
                done.set()

        with patch("mix_exporter.subprocess.Popen", side_effect=spy_popen):
            th = threading.Thread(target=run, daemon=True)
            th.start()
            # Wait for ffmpeg to actually start encoding.
            deadline = time.monotonic() + 3.0
            while not spawned and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue(spawned, "ffmpeg process was not spawned")
            time.sleep(0.05)

            t_cancel = time.monotonic()
            cancel.set()
            self.assertTrue(done.wait(0.5), "export did not cancel within 0.5s")
            dt = time.monotonic() - t_cancel
            self.assertLess(dt, 0.5, f"cancel took {dt:.3f}s")

        self.assertEqual(len(errors), 1)
        self.assertEqual(str(errors[0]), "cancelled")
        # No temp files left behind
        parts = list(out_dir.glob("*.part.*"))
        self.assertEqual(parts, [], f"leftover temp files: {parts}")
        # Older finished export untouched
        self.assertEqual(dest.read_bytes(), sentinel)
        # Spawned ffmpeg process exited
        for proc in spawned:
            self.assertIsNotNone(proc.poll(), f"ffmpeg pid {proc.pid} still running")

    def test_daemon_cancel_export_scoped_by_job_id(self):
        daemon = MixDaemon(
            silent=True,
            cache_dir=self.base / "cache",
            db_path=self.base / "db",
            playlists_dir=self.base / "playlists",
        )
        self.addCleanup(daemon.close)
        ev1 = threading.Event()
        ev2 = threading.Event()
        with daemon._export_lock:
            daemon._export_cancels[1] = ev1
            daemon._export_cancels[2] = ev2
            daemon._cancel_export = ev2
        daemon.handle({"op": "cancelExport", "jobId": 1})
        self.assertTrue(ev1.is_set())
        self.assertFalse(ev2.is_set())


if __name__ == "__main__":
    unittest.main()
