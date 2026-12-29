"""Asynchronous low-priority musical audio analyzer (see SCHEMA_VERSION) with SQLite WAL cache.

Computes and caches per `videoId` in `~/.cache/ii-p3drovfx/music-mix/analysis.db`:
- `bpm`, `beats` (beatgrid), `downbeats` (beat 1 of each 4/4 bar) + `downbeatIndex`
- `camelot` / `camelotKey` (`1A..12B`) + `musicalKey` + `keyConfidence`
- `waveform_3band`: Low (<250 Hz), Mid (250-2500 Hz), High (>2500 Hz) at ~150 samples/sec
- `energyProfilePerBar`: normalized [0..1] RMS per bar (total + low/mid/high) + `energyIn` / `energyOut`
- `vocalPresencePerBar`: [0..1] lead vocal score per bar (300 Hz-3 kHz ratio + spectral stability)
- `phraseBoundaries`: 4/8/16-bar section transitions (>20% RMS energy jump or spectral flux shift)
- `introProfile` / `outroProfile`: local level, rhythm, bass, vocal likelihood and fade
- `firstActiveSec` / `lastActiveSec`: trimmed silences (< -45 dBFS)

Concurrency & Priority guarantee:
- Single low-priority background worker thread (Linux per-thread nice +10, ffmpeg nice +12)
  so background re-indexing NEVER competes with real-time Dual-Deck DSP audio.
- Priority queue always puts currently playing track (prio 0) + next 2 tracks (prio 1)
  ahead of playlist batch re-indexing (prio 10).
- `get_or_fast_fallback()` returns immediately (cached v7 -> legacy -> safe fallback)
  while scheduling background upgrade so UI & playback never block.
"""

from __future__ import annotations

import ctypes
import json
import math
import os
import queue
import re
import sqlite3
import subprocess
import threading
import time
import zlib
from collections import deque
from pathlib import Path
from typing import Any, Callable

import numpy as np
from scipy import signal

from mix_cache import AUDIO_CACHE_DIR, CACHE_ROOT, AudioCache, is_youtube_id

ANALYSIS_DB_PATH = CACHE_ROOT / "analysis.db"
SCHEMA_VERSION = 9
SAMPLE_RATE = 22050
WAVEFORM_FPS = 150.0  # ~150 samples/sec for crisp 3-band RGB waveforms & minimap
SILENCE_DBFS = -45.0
SILENCE_RMS_THRESH = 10.0 ** (SILENCE_DBFS / 20.0)  # ~0.0056234

_NOTE_NAMES = ("C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B")

_CAMELOT_MAJOR = (
    "8B", "3B", "10B", "5B", "12B", "7B", "2B", "9B", "4B", "11B", "6B", "1B",
)
_CAMELOT_MINOR = (
    "5A", "12A", "7A", "2A", "9A", "4A", "11A", "6A", "1A", "8A", "3A", "10A",
)

# Temperley (2005) pitch-class key profiles
_PROF_MAJOR = np.array([5.0, 2.0, 3.5, 2.0, 4.5, 4.0, 2.0, 4.5, 2.0, 3.5, 1.5, 4.0], dtype=np.float64)
_PROF_MINOR = np.array([5.0, 2.0, 3.5, 4.5, 2.0, 4.0, 2.0, 4.5, 3.5, 2.0, 1.5, 4.0], dtype=np.float64)


def _lower_current_thread_priority(nice_val: int = 10) -> None:
    """Lower ONLY the calling thread's scheduling priority on Linux (leaves audio thread untouched)."""
    try:
        tid = threading.get_native_id()
        libc = ctypes.CDLL("libc.so.6")
        # PRIO_PROCESS = 0; on Linux NPTL, passing TID adjusts only this thread!
        libc.setpriority(0, int(tid), int(nice_val))
    except Exception:
        pass


LEVEL_TARGET_LUFS = -14.0
# Longer than this it is a set or an album in one file, not a song to blend: it plays, with a plain
# fade. The analysis holds the whole song in memory, and a mix of seven hours froze the computer.
MAX_SONG_SEC = 1200.0
BASS_INTRO_SEC, BASS_OUTRO_SEC = 12.0, 64.0     # where bass_hits looks
LEVEL_MAX_SEC = 600           # enough of a long file to know its level
UNMEASURED_GAIN_DB = -5.0     # what most released music needs, until the song was measured


def _parse_loudness(log: str) -> tuple[float, float] | None:
    """(integrated LUFS, sample peak dBFS) out of the report of ffmpeg's ebur128 filter."""
    summary = log[log.rfind("Summary:"):] if "Summary:" in log else ""
    loud = re.search(r"\bI:\s*(-?[\d.]+) LUFS", summary)
    peak = re.search(r"\bPeak:\s*(-?[\d.]+) dBFS", summary)
    if not loud or float(loud[1]) <= -69.0:
        return None
    return float(loud[1]), float(peak[1]) if peak else 0.0


def measure_loudness(audio_path: Path) -> tuple[float, float] | None:
    """EBU R128 loudness and peak of a file; about half a second for a song."""
    try:
        run = subprocess.run(
            ["ffmpeg", "-hide_banner", "-nostdin", "-nostats", "-t", str(LEVEL_MAX_SEC), "-i", str(audio_path),
             "-map", "0:a:0", "-af", "ebur128=peak=sample:framelog=quiet", "-f", "null", "-"],
            capture_output=True, text=True, errors="replace", timeout=30, check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    return _parse_loudness(run.stderr) if run.returncode == 0 else None


def level_gain_db(video_id: str, lufs: float, peak_db: float) -> float:
    """The gain the normal player gives this song, so Mix sounds as loud as without it.

    YouTube songs are only turned down to -14 LUFS (serviceGain in Player.kt). The user's own
    files are also turned up, as far as their peak allows (_measure_gain in sources.py)."""
    gain = LEVEL_TARGET_LUFS - lufs
    if gain > 0.0:
        gain = 0.0 if is_youtube_id(video_id) else min(gain, max(0.0, -peak_db))
    return round(max(-20.0, min(12.0, gain)), 2)


class TooLong(RuntimeError):
    """The file is no song to analyse; `duration` is how long it is, in seconds."""

    def __init__(self, duration: float):
        super().__init__("too_long")
        self.duration = duration


def _listed_duration(audio_path: Path) -> float:
    """What the file says about its length, without decoding it. 0 = it does not say."""
    try:
        out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(audio_path)],
                             capture_output=True, text=True, timeout=15, check=False).stdout
        return float(out.strip() or 0.0)
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0.0


def _decode_mono_22k(audio_path: Path, low_priority: bool = False) -> tuple[np.ndarray, tuple[float, float] | None]:
    """Decode audio file to mono 22050 Hz float32 numpy array, measuring its loudness on the way."""
    listed = _listed_duration(audio_path)
    if listed > MAX_SONG_SEC:
        raise TooLong(listed)
    cmd = [
        "ffmpeg",
        "-hide_banner", "-nostdin", "-nostats",
        "-i", str(audio_path),
        "-vn",
        "-t", str(MAX_SONG_SEC + 5.0),      # a file that lies about its length
        "-af", "ebur128=peak=sample:framelog=quiet",
        "-ac", "1",
        "-ar", str(SAMPLE_RATE),
        "-f", "f32le",
        "pipe:1",
    ]

    def _preexec() -> None:
        try:
            os.nice(12)
        except Exception:
            pass

    proc = subprocess.run(
        cmd,
        capture_output=True,
        timeout=60,
        check=False,
        preexec_fn=_preexec if low_priority else None,
    )
    log = (proc.stderr or b"").decode("utf-8", errors="replace")
    if proc.returncode != 0 or len(proc.stdout) < 4096:
        err = log.strip()[-160:]
        raise RuntimeError(f"ffmpeg_decode_failed:{err or proc.returncode}")
    seconds = len(proc.stdout) / 4.0 / SAMPLE_RATE
    if seconds > MAX_SONG_SEC:
        raise TooLong(seconds)
    return np.frombuffer(proc.stdout, dtype=np.float32), _parse_loudness(log)


def _split_3band_and_waveform(
    samples: np.ndarray,
    sr: int = SAMPLE_RATE,
    fps: float = WAVEFORM_FPS,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Split signal into Low (<250 Hz), Mid (250-2500 Hz), High (>2500 Hz) and compute ~150 fps envelopes.

    Returns (wf_all, wf_low, wf_mid, wf_high, lo_sig, mid_sig, hi_sig).
    """
    hop = max(1, int(round(sr / fps)))
    n_frames = max(1, len(samples) // hop)
    n_use = n_frames * hop
    x = samples[:n_use]

    peaks = np.max(np.abs(x.reshape(n_frames, hop)), axis=1).astype(np.float32)
    p99 = float(np.percentile(peaks, 99.0)) if peaks.size > 10 else float(np.max(peaks))
    scale = max(p99, 1e-4)
    norm_all = np.clip(peaks / scale, 0.0, 1.0)

    nyq = sr * 0.5
    sos_lo = signal.butter(2, 250.0 / nyq, btype="low", output="sos")
    sos_hi = signal.butter(2, 2500.0 / nyq, btype="high", output="sos")
    lo_sig = signal.sosfilt(sos_lo, x).astype(np.float32)
    hi_sig = signal.sosfilt(sos_hi, x).astype(np.float32)
    mid_sig = (x - lo_sig - hi_sig).astype(np.float32)

    def _env(arr: np.ndarray) -> np.ndarray:
        pk = np.max(np.abs(arr.reshape(n_frames, hop)), axis=1).astype(np.float32)
        s = max(float(np.percentile(pk, 99.2)) if pk.size > 10 else float(np.max(pk)), 1e-4)
        return np.clip(pk / s, 0.0, 1.0)

    return norm_all, _env(lo_sig), _env(mid_sig), _env(hi_sig), lo_sig, mid_sig, hi_sig


def _detect_active_bounds_and_loudness(samples: np.ndarray, sr: int = SAMPLE_RATE) -> tuple[float, float, float, float]:
    """Trim silences (< -45 dBFS) and estimate loudness/energy.

    Returns (first_active_sec, last_active_sec, loudness_db, energy_avg). `loudness_db` is a plain
    RMS level, for the energy; how loud a song is played comes from its LUFS (level_gain_db).
    """
    hop = min(len(samples), max(1, int(sr * 0.05)))  # 50 ms RMS windows
    n_frames = len(samples) // hop
    frames = samples[: n_frames * hop].reshape(n_frames, hop)
    rms = np.sqrt(np.mean(frames * frames, axis=1) + 1e-12)
    dur = len(samples) / float(sr)

    active_idxs = np.where(rms >= SILENCE_RMS_THRESH)[0]
    if active_idxs.size >= 2:
        first_active = float(active_idxs[0]) * (hop / float(sr))
        last_active = min(dur, float(active_idxs[-1] + 1) * (hop / float(sr)))
        active_rms = rms[active_idxs]
    else:
        first_active = 0.0
        last_active = max(0.0, dur - 0.5)
        active_rms = rms

    mean_rms = float(np.sqrt(np.mean(active_rms * active_rms)))
    loudness_db = 20.0 * math.log10(max(mean_rms, 1e-6))
    energy_avg = max(0.0, min(1.0, (loudness_db + 28.0) / 22.0))
    return round(first_active, 3), round(last_active, 3), round(loudness_db, 2), round(energy_avg, 3)


def _stft_pieces(samples: np.ndarray, sr: int, n_fft: int, hop: int, frames: int = 2048):
    """The magnitudes of signal.stft, some seconds at a time: whole, they take 60 MB a minute."""
    total = max(1, (len(samples) - n_fft) // hop + 1)
    for first in range(0, total, frames):
        last = min(total, first + frames)
        _f, _t, z = signal.stft(samples[first * hop:(last - 1) * hop + n_fft], fs=sr, window="hann", nperseg=n_fft,
                                noverlap=n_fft - hop, boundary=None, padded=False)
        yield np.abs(z).astype(np.float32)


def _compute_stft_features(samples: np.ndarray, sr: int = SAMPLE_RATE) -> tuple[np.ndarray, float, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Compute STFT onset envelope, low-band energy, spectral flux, vocal ratio, vocal stability
    and how much the mids and the highs stir (for _intensity)."""
    n_fft = 1024
    hop = 256
    fps = sr / hop  # 86.1328125 Hz

    freqs = np.fft.rfftfreq(n_fft, 1.0 / sr)
    bass_mask = (freqs >= 25.0) & (freqs < 260.0)
    mid_mask = (freqs >= 260.0) & (freqs < 4500.0)
    hi_mask = freqs >= 4500.0
    vocal_mask = (freqs >= 300.0) & (freqs <= 3000.0)

    parts, before, fine_before = [], None, None
    for mag in _stft_pieces(samples, sr, n_fft, hop):
        power = (mag * mag).astype(np.float64)
        log_mag = np.log1p(10.0 * mag)
        step = np.diff(log_mag, axis=1, prepend=log_mag[:, :1] if before is None else before)
        before = log_mag[:, -1:].copy()
        diff = np.maximum(0.0, step)
        # The same on a steeper scale, where a hit under a wall of sound still shows.
        fine = np.log1p(1000.0 * mag[~bass_mask])
        stir = np.maximum(0.0, np.diff(fine, axis=1, prepend=fine[:, :1] if fine_before is None else fine_before))
        fine_before = fine[:, -1:].copy()
        parts.append((np.mean(diff[bass_mask], axis=0), np.mean(diff[mid_mask], axis=0), np.mean(diff[hi_mask], axis=0),
                      np.mean(diff, axis=0), np.mean(mag[bass_mask], axis=0), np.sum(power, axis=0),
                      np.sum(power[vocal_mask], axis=0), np.mean(np.abs(step[vocal_mask]), axis=0),
                      np.mean(log_mag[vocal_mask], axis=0),
                      np.mean(stir[mid_mask[~bass_mask]], axis=0), np.mean(stir[hi_mask[~bass_mask]], axis=0)))
    (flux_bass, flux_mid, flux_hi, flux, bass_mag, tot_pow, voc_pow, voc_flux,
     voc_mag, stir_mid, stir_hi) = (np.concatenate(p) for p in zip(*parts))

    raw_onset = (1.65 * flux_bass + 1.0 * flux_mid + 0.45 * flux_hi).astype(np.float64)
    total_flux = flux.astype(np.float64)

    win = max(5, int(round(fps * 0.40)))
    kernel = np.ones(win, dtype=np.float64) / win
    local_mean = np.convolve(raw_onset, kernel, mode="same")
    onset = np.maximum(0.0, raw_onset - local_mean)
    onset = np.convolve(onset, np.array([0.25, 0.5, 0.25]), mode="same")
    std = float(np.std(onset))
    if std > 1e-8:
        onset = onset / std

    low_energy = bass_mag.astype(np.float64)

    # Per-frame vocal band ratio (300 Hz - 3 kHz) & spectral stability (lower flux variation = sustained vocal)
    vocal_ratio = np.clip(voc_pow / (tot_pow + 1e-12), 0.0, 1.0)
    vocal_stability = np.clip(1.0 - (voc_flux / ((voc_mag + 1e-6) * 1.15)), 0.0, 1.0)

    return onset, fps, low_energy, total_flux, vocal_ratio, vocal_stability, np.array([stir_mid, stir_hi])


def _estimate_bpm(onset: np.ndarray, fps: float) -> float:
    """Estimate BPM via unbiased FFT autocorrelation, odd-harmonic octave gating & fine multi-harmonic comb.

    Fixes half/double-time hallucinations (e.g. 70 BPM misread as 140 BPM from 2x/4x even harmonics)
    and eliminates integer-lag quantization drift (< 0.05 BPM precision).
    """
    n = len(onset)
    if n < int(fps * 3):
        return 120.0

    fft_size = 1 << int(math.ceil(math.log2(2 * n)))
    x0 = onset - np.mean(onset)
    spec = np.fft.rfft(x0, n=fft_size)
    ac_raw = np.fft.irfft(spec * np.conj(spec), n=fft_size)[:n]
    if ac_raw[0] <= 1e-9:
        return 120.0

    # Unbiased autocorrelation normalization prevents attenuating 4x/8x/16x bar-level harmonics
    counts = np.arange(n, 0, -1, dtype=np.float64)
    ac = (ac_raw / counts) / (ac_raw[0] / float(n))
    ac_pos = np.maximum(0.0, ac)
    idx_grid = np.arange(n, dtype=np.float64)

    def _ac_interp(lag_arr: np.ndarray) -> np.ndarray:
        valid = (lag_arr >= 1.0) & (lag_arr < n - 1)
        out = np.zeros_like(lag_arr, dtype=np.float64)
        out[valid] = np.interp(lag_arr[valid], idx_grid, ac_pos)
        return out

    min_bpm = 62.0
    max_bpm = 186.0
    if (fps * 60.0 / min_bpm) >= n * 0.65:
        min_bpm = max(min_bpm, (fps * 60.0) / max(4.0, n * 0.5))
    if max_bpm <= min_bpm + 2.0:
        return 120.0

    cand_bpms = np.arange(min_bpm, max_bpm + 0.01, 0.25, dtype=np.float64)
    cand_lags = (fps * 60.0) / cand_bpms

    ac1 = _ac_interp(cand_lags)
    ac2 = _ac_interp(2.0 * cand_lags)
    ac3 = _ac_interp(3.0 * cand_lags)
    ac4 = _ac_interp(4.0 * cand_lags)
    ac8 = _ac_interp(8.0 * cand_lags)
    ac_half = _ac_interp(0.5 * cand_lags)

    # Fundamental beat-support gate: a candidate tempo MUST exhibit periodicity at 1*lag and 3*lag,
    # not merely inherit energy from its even 2*lag/4*lag sub-harmonics (stops 70->140 double-time errors!).
    even_ref = np.maximum(ac2, ac4) + 1e-6
    odd_support = np.clip((ac1 + 0.5 * ac3) / (1.5 * even_ref), 0.0, 1.2)
    gate = np.where(odd_support < 0.35, (odd_support / 0.35) ** 2, 1.0)

    comb = (
        1.25 * ac1
        + 0.55 * ac2
        + 0.55 * ac3
        + 0.70 * ac4
        + 0.35 * ac8
        + 0.15 * ac_half
    ) * gate

    # Gentle perceptual prior centered at 124 BPM (sigma=0.85) preserves 70-85 BPM grooves while resolving ties
    prior = np.exp(-0.5 * ((np.log2(cand_bpms / 124.0)) / 0.85) ** 2)
    scores = comb * prior

    best_idx = int(np.argmax(scores))
    best_bpm = float(cand_bpms[best_idx])

    # 3:2 triplet disambiguation (e.g. 100 BPM misread for 150 BPM)
    if 90.0 <= best_bpm <= 116.0:
        fast_bpm = best_bpm * 1.5
        if fast_bpm <= max_bpm:
            fl = np.array([(fps * 60.0) / fast_bpm])
            cl = np.array([(fps * 60.0) / best_bpm])
            if float(_ac_interp(4.0 * fl)[0]) > float(_ac_interp(4.0 * cl)[0]) * 1.25 and float(_ac_interp(fl)[0]) > 0.25:
                best_bpm = fast_bpm
    # Genuine double-time promotion (e.g. 160-184 BPM DnB/fast EDM where every half-beat has full-strength kicks/snares)
    # Triplet testing above also visits 90..93 BPM. If it declined the
    # triplet, still test for a real 180..186 BPM pulse.
    if 62.0 <= best_bpm <= max_bpm / 2:
        cur_lag = np.array([(fps * 60.0) / best_bpm])
        dbl_lag = 0.5 * cur_lag
        ac_cur = float(_ac_interp(cur_lag)[0])
        ac_dbl = float(_ac_interp(dbl_lag)[0])
        ac_dbl3 = float(_ac_interp(1.5 * cur_lag)[0])
        peaks_cnt = int(np.sum((onset[1:-1] > onset[:-2]) & (onset[1:-1] > onset[2:]) & (onset[1:-1] > 0.85)))
        peaks_per_sec = peaks_cnt / max(1.0, n / fps)
        if (
            ac_cur > 1e-6
            and ac_dbl >= max(0.20, ac_cur * 0.72)
            and ac_dbl3 >= ac_cur * 0.65
            and peaks_per_sec >= (best_bpm / 60.0) * 1.85
        ):
            best_bpm *= 2.0

    # The other way round: a band strumming sixteenths at 82 reads as 164. A real 164 that is
    # denser than eighths comes from a machine, and repeats itself exactly.
    if best_bpm >= 150.0:
        hits = int(np.sum((onset[1:-1] > onset[:-2]) & (onset[1:-1] > onset[2:]) & (onset[1:-1] > 0.85)))
        per_beat = hits / max(1.0, n / fps) / (best_bpm / 60.0)
        repeats = float(np.max(_ac_interp((2.0, 4.0, 8.0) * np.array([(fps * 60.0) / best_bpm]))))
        if per_beat >= 2.4 and repeats < 0.5:
            best_bpm *= 0.5

    # Continuous multi-harmonic fine comb refinement (harmonics 1..16 -> < 0.02 BPM precision)
    fine_bpms = np.linspace(max(min_bpm, best_bpm - 1.2), min(max_bpm, best_bpm + 1.2), 241)
    fine_lags = (fps * 60.0) / fine_bpms
    fine_score = np.zeros_like(fine_bpms)
    for k, w in ((1, 1.0), (2, 0.9), (3, 0.8), (4, 1.2), (6, 0.7), (8, 1.2), (12, 0.8), (16, 1.0)):
        kl = k * fine_lags
        if np.any(kl < n * 0.75):
            fine_score += w * _ac_interp(kl)
    fi = int(np.argmax(fine_score))
    best_bpm = float(fine_bpms[fi])
    if 0 < fi < len(fine_score) - 1:
        y0, y1, y2 = fine_score[fi - 1], fine_score[fi], fine_score[fi + 1]
        denom = y0 - 2.0 * y1 + y2
        if abs(denom) > 1e-12:
            delta = max(-0.5, min(0.5, 0.5 * (y0 - y2) / denom))
            best_bpm += delta * float(fine_bpms[1] - fine_bpms[0])

    return round(float(max(min_bpm, min(190.0, best_bpm))), 1)


def _track_beats_dp(onset: np.ndarray, fps: float, bpm: float) -> list[float]:
    """Unbiased Ellis (2007) dynamic-programming beat tracker with sub-frame transient refinement."""
    n = len(onset)
    period = fps * 60.0 / max(bpm, 40.0)
    if n < int(period * 2):
        return []

    sigma = max(1.0, period / 32.0)
    half_w = int(math.ceil(3 * sigma))
    gx = np.arange(-half_w, half_w + 1, dtype=np.float64)
    gwin = np.exp(-0.5 * (gx / sigma) ** 2)
    local_score = np.convolve(onset, gwin, mode="same")

    min_step = max(2, int(round(0.55 * period)))
    max_step = max(min_step + 1, int(round(1.95 * period)))
    steps = np.arange(min_step, max_step + 1, dtype=np.float64)
    tightness = 140.0
    tx_penalty = -tightness * (np.log(steps / period) ** 2)

    # Subtract subtle per-beat baseline to cancel Ellis DP's upward beat-count (short-period) bias
    adj_score = local_score - 0.15 * float(np.mean(local_score))

    cum_score = np.zeros(n, dtype=np.float64)
    backlink = np.full(n, -1, dtype=np.int32)
    cum_score[:min_step] = adj_score[:min_step]

    for t in range(min_step, n):
        lo = max(0, t - max_step)
        hi = t - min_step + 1
        prev_scores = cum_score[lo:hi]
        k = hi - lo
        pen = tx_penalty[:k][::-1]
        cand = prev_scores + pen
        best_rel = int(np.argmax(cand))
        best_prev = lo + best_rel
        best_val = cand[best_rel]
        if best_val > 0.0:
            cum_score[t] = adj_score[t] + best_val
            backlink[t] = best_prev
        else:
            cum_score[t] = adj_score[t]
            backlink[t] = -1

    tail_start = max(0, n - int(round(2.5 * period)))
    t = tail_start + int(np.argmax(cum_score[tail_start:]))
    beat_frames: list[float] = []
    while t >= 0:
        # Sub-frame parabolic peak refinement around each tracked beat frame
        bf = float(t)
        if 0 < t < n - 1:
            y0, y1, y2 = local_score[t - 1], local_score[t], local_score[t + 1]
            denom = y0 - 2.0 * y1 + y2
            if y1 >= y0 and y1 >= y2 and abs(denom) > 1e-12:
                bf += max(-0.5, min(0.5, 0.5 * (y0 - y2) / denom))
        beat_frames.append(bf)
        prev = int(backlink[t])
        if prev < 0 or prev >= t:
            break
        t = prev
    beat_frames.reverse()

    if beat_frames:
        first = float(beat_frames[0])
        pre = []
        while first - period >= 0.0:
            first -= period
            pre.append(first)
        pre.reverse()
        all_frames = pre + beat_frames
    else:
        all_frames = list(np.arange(0.0, n, period))

    return [round(f / fps, 4) for f in all_frames]


def _detect_downbeats(
    beats: list[float],
    low_energy: np.ndarray,
    onset: np.ndarray,
    fps: float,
    chroma_frames: np.ndarray | None = None,
    chroma_fps: float = 10.7666,
) -> tuple[list[float], int]:
    """Identify the 4/4 bar downbeat phase (0..3) and return (downbeats, downbeat_index)."""
    if len(beats) < 4:
        return beats[:1], 0

    phase_scores = np.zeros(4, dtype=np.float64)
    n_low = len(low_energy)
    n_on = len(onset)

    for idx, bt in enumerate(beats):
        fr = int(round(bt * fps))
        if fr < 0 or fr >= n_low:
            continue
        lo = max(0, fr - 2)
        hi = min(n_low, fr + 3)
        bass_val = float(np.max(low_energy[lo:hi]))
        on_val = float(np.max(onset[max(0, fr - 1): min(n_on, fr + 2)]))
        harm_change = 0.0
        if chroma_frames is not None and chroma_frames.shape[1] > 4:
            cf = int(round(bt * chroma_fps))
            if 2 <= cf < chroma_frames.shape[1] - 2:
                before = np.mean(chroma_frames[:, cf - 2: cf], axis=1)
                after = np.mean(chroma_frames[:, cf: cf + 2], axis=1)
                harm_change = float(np.linalg.norm(after - before))
        phase_scores[idx % 4] += bass_val + 0.5 * on_val + 1.4 * harm_change

    best_phase = int(np.argmax(phase_scores))
    return [beats[i] for i in range(best_phase, len(beats), 4)], best_phase


def _compute_chroma_and_key(samples: np.ndarray, sr: int = SAMPLE_RATE) -> tuple[str, str, float, np.ndarray, float]:
    """Estimate musical key & Camelot code using STFT pitch-class mapping + Temperley profiles."""
    n_fft = 4096
    hop = 2048
    chroma_fps = sr / hop

    freqs = np.fft.rfftfreq(n_fft, 1.0 / sr)

    proj = np.zeros((12, len(freqs)), dtype=np.float64)
    for bi, f in enumerate(freqs):
        if f < 65.0 or f > 2200.0:
            continue
        midi = 69.0 + 12.0 * math.log2(f / 440.0)
        pc = midi % 12.0
        lo = int(math.floor(pc)) % 12
        hi = (lo + 1) % 12
        frac = pc - math.floor(pc)
        w = math.exp(-0.5 * ((math.log2(f / 330.0)) / 1.4) ** 2)
        proj[lo, bi] += w * (1.0 - frac)
        proj[hi, bi] += w * frac

    parts = []
    for mag in _stft_pieces(samples, sr, n_fft, hop, 512):
        power = (mag * mag).astype(np.float64)
        parts.append((proj @ np.log1p(25.0 * power), np.sum(power, axis=0)))
    chroma = np.concatenate([p[0] for p in parts], axis=1)
    loud = np.concatenate([p[1] for p in parts])
    norms = np.linalg.norm(chroma, axis=0, keepdims=True) + 1e-9
    chroma_norm = chroma / norms

    nf = chroma_norm.shape[1]
    start = int(nf * 0.10)
    end = max(start + 1, int(nf * 0.90))
    frame_energy = loud[start:end]
    if frame_energy.size == 0 or np.sum(frame_energy) <= 1e-9:
        avg_chroma = np.mean(chroma_norm, axis=1)
    else:
        weights = frame_energy / (np.sum(frame_energy) + 1e-9)
        avg_chroma = chroma_norm[:, start:end] @ weights

    avg_chroma = avg_chroma - np.mean(avg_chroma)
    denom_c = float(np.linalg.norm(avg_chroma))
    if denom_c < 1e-9:
        return "8A", "A minor", 0.0, chroma_norm, chroma_fps

    best_corr = -2.0
    second_corr = -2.0
    best_camelot = "8A"
    best_name = "A minor"

    for root in range(12):
        for is_major, prof_base in ((True, _PROF_MAJOR), (False, _PROF_MINOR)):
            prof = np.roll(prof_base, root)
            prof_z = prof - np.mean(prof)
            corr = float(np.dot(avg_chroma, prof_z) / (denom_c * float(np.linalg.norm(prof_z)) + 1e-12))
            if corr > best_corr:
                second_corr = best_corr
                best_corr = corr
                best_camelot = _CAMELOT_MAJOR[root] if is_major else _CAMELOT_MINOR[root]
                best_name = f"{_NOTE_NAMES[root]} {'major' if is_major else 'minor'}"
            elif corr > second_corr:
                second_corr = corr

    confidence = round(max(0.0, min(1.0, (best_corr + 1.0) * 0.5 * (0.65 + 0.35 * max(0.0, best_corr - second_corr) * 5.0))), 3)
    return best_camelot, best_name, confidence, chroma_norm, chroma_fps


def _intensity(stirs: np.ndarray, fps: float, first: float, last: float, lufs: float) -> tuple[float, float]:
    """How hard a whole song hits, 0 (a slowed ballad) to 1 (hyperpop), and how busy its attacks are.

    Tempo does not say it: a calm song and a frantic one can share 150 BPM. Loudness, how much the
    mids and highs change all the time, and the attacks heard in them do. The attacks are counted
    against a fixed step: against the song's own peaks, a wall of sound had hardly any.
    """
    stirs = stirs[:, int(first * fps):max(int(first * fps) + 1, int(last * fps))]
    size = stirs.shape[1]
    sections = max(1, round(size / fps / 8))
    rates = []
    for stir in stirs:
        window = min(35, size)
        around = np.convolve(stir, np.ones(window) / window, mode="same")
        peaks, _ = signal.find_peaks(np.maximum(0.0, stir - around), distance=round(fps * 0.08), prominence=0.12)
        counts, _ = np.histogram(peaks, bins=sections, range=(0, size))
        rates.append(float(np.percentile(counts, 65)) * sections / (size / fps))
    mid, high = (float(np.percentile(stir, 60)) for stir in stirs)
    attacks = 0.5 * min(1.0, rates[0] / 5.0) + 0.5 * min(1.0, rates[1] / 5.5)
    stirring = 0.5 * float(np.clip((mid - 0.05) / 0.18, 0, 1)) + 0.5 * min(1.0, high / 0.16)
    loud = float(np.clip((lufs + 16.0) / 11.0, 0, 1))
    return round(0.45 * loud + 0.35 * stirring + 0.20 * attacks, 3), round(attacks, 3)


def _edge_profiles(samples: np.ndarray, bass: np.ndarray, onset: np.ndarray, flux: np.ndarray,
                   vocal_ratio: np.ndarray, stability: np.ndarray, fps: float,
                   first: float, last: float, stirs: np.ndarray, lufs: float, sr: int = SAMPLE_RATE) -> dict:
    """Measure the audible edges independently of the beat tracker (which can miss pickups)."""
    size = min(len(samples), len(bass))
    hop = min(round(sr * 0.25), size)

    def rms(x):
        frames = x[:size // hop * hop].reshape(-1, hop)
        return np.sqrt(np.mean(frames * frames, axis=1))

    # Compare short windows to the body of this recording, not to its loudest sample.
    levels = rms(samples)
    reference = max(0.01, float(np.percentile(levels, 80)))
    start = min(len(levels) - 1, int(first * sr / hop))
    stop = max(start + 1, min(len(levels), math.ceil(last * sr / hop)))
    levels = levels[start:stop] / reference
    lows = rms(bass)[start:stop] / reference
    voice = vocal_ratio * (0.45 + 0.55 * stability)

    # The character of a whole song survives a breakdown at either edge.
    intensity, density = _intensity(stirs, fps, first, last, lufs)
    peaks, _ = signal.find_peaks(onset[:len(flux)], distance=round(fps * 0.10), prominence=0.85)
    peaks = peaks[flux[peaks] >= max(0.0001, 1.2 * float(np.median(flux)))]
    bass_share = min(1.0, float(np.linalg.norm(lows)) / max(0.01, float(np.linalg.norm(levels))))

    def profile(incoming):
        # Work from the edge inward. A fade spans several windows, unlike a single
        # gap between kicks. The last second matters more than an earlier chorus.
        step = 1 if incoming else -1
        env = levels[::step]
        near = float(np.mean(env[:4]))
        body = float(np.mean(env[:12]))
        level = min(1.0, 0.6 * near + 0.4 * body)
        fade = 0.0
        if len(env) >= 16:
            contour = np.array([np.mean(chunk) for chunk in np.array_split(env[:48], 4)])
            rise = contour[-1] - contour[0]
            consistency = max(0.0, rise) / max(0.01, np.abs(np.diff(contour)).sum())
            fade = float(np.clip((rise - 0.10) / 0.55, 0, 1) * consistency)
        low = min(1.0, float(np.mean(lows[::step][:12])) * 1.5)
        lo = first if incoming else max(first, last - 4)
        hi = min(last, first + 4) if incoming else last
        sl = slice(int(lo * fps), max(int(lo * fps) + 1, round(hi * fps)))
        attacks, _ = signal.find_peaks(onset[:len(flux)][sl], distance=round(fps * 0.10), prominence=0.85)
        # The onset envelope is divided by its standard deviation. On a sustained
        # tone even tiny FFT fluctuations can then look like a fast drum pattern.
        local_flux = flux[sl]
        threshold = max(0.0001, 1.20 * float(np.median(local_flux))) if local_flux.size else 0
        hits = np.count_nonzero(local_flux[attacks] >= threshold)
        motion = min(1.0, hits / (4 * max(1, hi - lo)))
        v = voice[sl][::step]
        vocal = max((float(np.mean(v[:n])) for n in (round(fps * 0.85), round(fps * 2.5)) if v.size), default=0)
        vocal *= min(1.0, level * 3)
        # A sustained note can be loud without driving a dance transition.
        drive = (0.34 * level + 0.56 * motion + 0.10 * low) * (1 - 0.35 * fade)
        # Time available before a quiet intro reaches the main section (or,
        # in reverse, before a quiet outro would intrude into the last chorus).
        span = min(last - first, 12.0)
        if level < 0.4 and len(env) >= 3:
            sustained = np.convolve(env[:48], np.ones(3) / 3, mode="valid")
            full = np.flatnonzero(sustained >= 0.55)
            if full.size:
                span = (int(full[0]) + 1) * hop / sr
        features = dict(level=level, motion=motion, bass=low, vocal=vocal, fade=fade, drive=drive,
                        spanSec=span, bodyIntensity=intensity, bodyDensity=density,
                        bodyBass=bass_share)
        # A short wash of reverb after a beat is not a quiet movement. Measure
        # the last sustained pulse separately so a fast successor can take it.
        if not incoming and level < 0.45 and len(env) >= 12:
            for offset in range(1, min(25, len(env) - 7)):
                if np.mean(env[offset:offset + 8]) < 0.62:
                    continue
                tail = offset * hop / sr
                right = (last - tail) * fps
                hits = np.searchsorted(peaks, right) - np.searchsorted(peaks, right - 2 * fps)
                if hits >= 5 and np.mean(env[:offset]) < 0.4:
                    features.update(tailSec=tail, pulse=min(1.0, hits / 8))
                break
        return {k: round(float(val), 3) for k, val in features.items()}

    return {"introProfile": profile(True), "outroProfile": profile(False)}


EDGE_STEP = 0.25            # seconds per cell of the edge maps
EDGE_INTRO_SEC = 40.0
EDGE_OUTRO_SEC = 64.0


def _edge_maps(lo_sig: np.ndarray, mid_sig: np.ndarray, hi_sig: np.ndarray, onset: np.ndarray, flux: np.ndarray,
               vocal_ratio: np.ndarray, stability: np.ndarray, fps: float, first: float, last: float,
               sr: int = SAMPLE_RATE) -> dict:
    """What each end of the song sounds like, four times a second, for the transition planner.

    Bands are absolute dBFS, so two songs can be compared and added. `hit` is the strength of
    the attack in the cell and `voc` the vocal estimate, both from 0 to 100."""
    hop = round(sr * EDGE_STEP)
    cells = max(1, len(lo_sig) // hop)

    def level(x):
        frames = x[:cells * hop].reshape(cells, -1)
        return np.maximum(-80, np.round(20 * np.log10(np.sqrt(np.mean(frames * frames, axis=1)) + 1e-6))).astype(int)

    bands = {"lo": level(lo_sig), "mi": level(mid_sig), "hi": level(hi_sig)}
    n = min(len(onset), len(flux), len(vocal_ratio), len(stability))
    peaks, props = signal.find_peaks(onset[:n], distance=round(fps * 0.10), prominence=0.85)
    keep = flux[peaks] >= max(0.0001, 1.2 * float(np.median(flux[:n])))
    strength = props["prominences"][keep]
    hit = np.zeros(cells)
    if strength.size:
        np.maximum.at(hit, np.minimum(cells - 1, (peaks[keep] / fps / EDGE_STEP).astype(int)),
                      np.clip(strength / max(0.85, float(np.percentile(strength, 75))), 0, 1))
    at = np.minimum(cells - 1, (np.arange(n) / fps / EDGE_STEP).astype(int))
    voice = np.bincount(at, vocal_ratio[:n] * (0.45 + 0.55 * stability[:n]), cells) / np.maximum(1, np.bincount(at, minlength=cells))
    bands["hit"] = np.round(hit * 100).astype(int)
    bands["voc"] = np.round(np.clip(voice, 0, 1) * 100).astype(int)

    def cut(start, stop):
        i = max(0, min(cells - 1, int(start / EDGE_STEP)))
        j = max(i + 1, min(cells, math.ceil(stop / EDGE_STEP)))
        return {"start": round(i * EDGE_STEP, 3), **{k: v[i:j].tolist() for k, v in bands.items()}}

    return {"step": EDGE_STEP, "intro": cut(first, first + EDGE_INTRO_SEC), "outro": cut(last - EDGE_OUTRO_SEC, last)}


def _compute_bar_profiles_and_phrases(
    duration: float,
    samples: np.ndarray,
    lo_sig: np.ndarray,
    mid_sig: np.ndarray,
    hi_sig: np.ndarray,
    waveform: np.ndarray,
    downbeats: list[float],
    bpm: float,
    first_active: float,
    last_active: float,
    total_flux: np.ndarray,
    vocal_ratio: np.ndarray,
    vocal_stability: np.ndarray,
    stft_fps: float,
    sr: int = SAMPLE_RATE,
) -> dict[str, Any]:
    """Compute Phase 3 musical profiles per bar:
    - `energyProfilePerBar` (total, low, mid, high normalized [0..1])
    - `vocalPresencePerBar` ([0..1] combining 300-3kHz ratio + spectral stability)
    - `phraseBoundaries` (4/8/16-bar boundaries with >20% RMS jump or spectral flux shift)
    - `energyIn` / `energyOut` (first/last 8 active bars for Smart Reorder & Auto Decision Tree)
    - `defaultInCue`, `defaultOutCue`, `introEndSec`, `dropSec`, `outroStartSec`, `energyCurve`
    """
    bar_sec = (60.0 / max(bpm, 40.0)) * 4.0
    bar_times = downbeats if len(downbeats) >= 4 else list(np.arange(0.0, max(bar_sec, duration), bar_sec))
    n_bars = len(bar_times)

    # Compact 64-point energy contour for minimap / editor overview
    n_bins = 64
    if waveform.size >= n_bins:
        chunks = np.array_split(waveform, n_bins)
        energy_curve = [round(float(np.sqrt(np.mean(c * c))), 3) for c in chunks]
    else:
        energy_curve = [0.5] * n_bins

    raw_tot = np.zeros(n_bars, dtype=np.float64)
    raw_low = np.zeros(n_bars, dtype=np.float64)
    raw_mid = np.zeros(n_bars, dtype=np.float64)
    raw_hi = np.zeros(n_bars, dtype=np.float64)
    bar_flux = np.zeros(n_bars, dtype=np.float64)
    raw_voc = np.zeros(n_bars, dtype=np.float64)

    n_samp = min(len(samples), len(lo_sig), len(mid_sig), len(hi_sig))
    n_stft = len(total_flux)

    for b in range(n_bars):
        t0 = float(bar_times[b])
        t1 = float(bar_times[b + 1]) if b + 1 < n_bars else min(duration, t0 + bar_sec)
        s0 = max(0, min(n_samp - 1, int(round(t0 * sr))))
        s1 = max(s0 + 1, min(n_samp, int(round(t1 * sr))))
        raw_tot[b] = float(np.sqrt(np.mean(samples[s0:s1] ** 2) + 1e-12))
        raw_low[b] = float(np.sqrt(np.mean(lo_sig[s0:s1] ** 2) + 1e-12))
        raw_mid[b] = float(np.sqrt(np.mean(mid_sig[s0:s1] ** 2) + 1e-12))
        raw_hi[b] = float(np.sqrt(np.mean(hi_sig[s0:s1] ** 2) + 1e-12))

        f0 = max(0, min(n_stft - 1, int(round(t0 * stft_fps))))
        f1 = max(f0 + 1, min(n_stft, int(round(t1 * stft_fps))))
        bar_flux[b] = float(np.mean(total_flux[f0:f1]))
        vr = float(np.mean(vocal_ratio[f0:f1]))
        vs = float(np.mean(vocal_stability[f0:f1]))
        # Vocals dominate 300-3000 Hz with smooth harmonic continuity (higher stability than percussive noise)
        raw_voc[b] = max(0.0, min(1.0, (vr * 1.15) * (0.45 + 0.55 * vs)))

    def _norm(arr: np.ndarray) -> np.ndarray:
        if arr.size == 0:
            return arr
        p95 = float(np.percentile(arr, 95.0)) if arr.size >= 4 else float(np.max(arr))
        denom = max(p95, 1e-5)
        return np.clip(arr / denom, 0.0, 1.0)

    e_tot = _norm(raw_tot)
    e_low = _norm(raw_low)
    e_mid = _norm(raw_mid)
    e_hi = _norm(raw_hi)
    f_norm = _norm(bar_flux)

    # Gate vocal score on silent/near-silent bars so silence never looks like singing
    voc_scores = np.where(e_tot >= 0.12, np.clip(raw_voc, 0.0, 1.0), 0.0)

    energy_profile_per_bar = [
        {
            "bar": b,
            "time": round(float(bar_times[b]), 3),
            "total": round(float(e_tot[b]), 3),
            "low": round(float(e_low[b]), 3),
            "mid": round(float(e_mid[b]), 3),
            "high": round(float(e_hi[b]), 3),
        }
        for b in range(n_bars)
    ]
    vocal_presence_per_bar = [round(float(v), 3) for v in voc_scores]

    # Detect phrase boundaries on 4, 8, or 16-bar structural grid (>20% RMS energy jump or spectral flux shift)
    phrase_boundaries: list[dict[str, Any]] = []
    if n_bars > 0:
        first_active_bar = next((b for b, bt in enumerate(bar_times) if bt >= first_active - 0.15), 0)
        phrase_boundaries.append({
            "bar": first_active_bar,
            "time": round(float(bar_times[first_active_bar]), 3),
            "energyDelta": round(float(e_tot[first_active_bar]), 3),
            "kind": "intro",
        })
        last_added = first_active_bar
        for b in range(first_active_bar + 4, n_bars - 1):
            rel_bar = b - first_active_bar
            if rel_bar % 4 != 0:
                continue
            prev_e = float(np.mean(e_tot[max(0, b - 4): b]))
            next_e = float(np.mean(e_tot[b: min(n_bars, b + 4)]))
            rel_jump = (next_e - prev_e) / max(prev_e, next_e, 0.08)

            prev_f = float(np.mean(f_norm[max(0, b - 2): b]))
            next_f = float(np.mean(f_norm[b: min(n_bars, b + 2)]))
            flux_jump = abs(next_f - prev_f)

            is_major_grid = (rel_bar % 8 == 0) or (rel_bar % 16 == 0)
            if abs(rel_jump) > 0.20 or flux_jump > 0.24 or (is_major_grid and abs(rel_jump) > 0.13):
                if b - last_added >= 4:
                    kind = "drop" if rel_jump > 0.20 else ("outro" if rel_jump < -0.20 else "section")
                    phrase_boundaries.append({
                        "bar": b,
                        "time": round(float(bar_times[b]), 3),
                        "energyDelta": round(float(next_e - prev_e), 3),
                        "kind": kind,
                    })
                    last_added = b

    # Compute energyIn (first 8 active bars) and energyOut (last 8 active bars) for Smart Reorder & Auto
    active_bar_idxs = [
        b for b, bt in enumerate(bar_times)
        if bt >= first_active - 0.25 and bt <= last_active + 0.25 and e_tot[b] >= 0.08
    ]
    if active_bar_idxs:
        in_slice = active_bar_idxs[:8]
        out_slice = active_bar_idxs[-8:]
        energy_in = round(float(np.mean(e_tot[in_slice])), 3)
        energy_out = round(float(np.mean(e_tot[out_slice])), 3)
    else:
        energy_in = round(float(np.mean(e_tot[:8])) if n_bars else 0.5, 3)
        energy_out = round(float(np.mean(e_tot[-8:])) if n_bars else 0.5, 3)

    # Default structural cue landmarks (introEndSec, dropSec, outroStartSec, defaultInCue, defaultOutCue)
    p75 = float(np.percentile(e_tot, 75)) if n_bars >= 4 else 0.5
    p50 = float(np.percentile(e_tot, 50)) if n_bars >= 4 else 0.35

    intro_end = first_active
    for b in range(max(1, int(n_bars * 0.45))):
        if e_tot[b] >= max(0.18, p75 * 0.65):
            intro_end = float(bar_times[b])
            break

    drop_sec = intro_end
    if n_bars >= 8:
        lo_i = max(1, int(n_bars * 0.08))
        hi_i = max(lo_i + 1, int(n_bars * 0.65))
        best_sc = -1.0
        for b in range(lo_i, hi_i):
            prev_e = float(np.mean(e_tot[max(0, b - 2): b]))
            cur_e = float(np.mean(e_tot[b: min(n_bars, b + 2)]))
            sc = (cur_e - prev_e) * 1.4 + cur_e * 0.8
            if sc > best_sc and cur_e >= p50:
                best_sc = sc
                drop_sec = float(bar_times[b])

    # Only discard confirmed silence. A soft pickup can precede both firstActiveSec
    # and the first tracked beat by many seconds. Leave 100 ms of headroom.
    head = samples[:int(first_active * sr)]
    audible = np.flatnonzero(np.abs(head) > 0.0001)
    in_cue = max(0.0, (int(audible[0]) if audible.size else len(head)) / sr - 0.1)

    # Default Cue Out: phrase boundary in last 30% (>= 65% of duration) where bass or vocal drops
    out_floor = max(duration * 0.65, in_cue + bar_sec * 4.0)
    out_ceil = max(out_floor, last_active - bar_sec * 4.0)
    outro_start = max(out_floor, last_active - bar_sec * 8.0)

    out_cands = [
        pb for pb in phrase_boundaries
        if out_floor <= pb["time"] <= last_active - bar_sec * 3.0
    ]
    if out_cands:
        def _outro_score(pb: dict[str, Any]) -> float:
            b = int(pb["bar"])
            low_before = float(np.mean(e_low[max(0, b - 4): b])) if b > 0 else 0.5
            low_after = float(np.mean(e_low[b: min(n_bars, b + 4)]))
            voc_before = float(np.mean(voc_scores[max(0, b - 4): b])) if b > 0 else 0.5
            voc_after = float(np.mean(voc_scores[b: min(n_bars, b + 4)]))
            return (low_before - low_after) * 1.3 + (voc_before - voc_after) * 1.0 - pb["energyDelta"] * 0.6

        best_pb = max(out_cands, key=_outro_score)
        if _outro_score(best_pb) > 0.08:
            outro_start = float(best_pb["time"])

    out_target = min(outro_start, max(0.0, last_active - bar_sec * 4.0))
    if bar_times:
        valid = [t for t in bar_times if t >= in_cue + bar_sec and t <= max(in_cue + bar_sec, last_active - bar_sec * 2.0)]
        out_cue = min(valid, key=lambda t: abs(t - out_target)) if valid else out_target
    else:
        out_cue = out_target

    return {
        "defaultInCue": round(max(0.0, in_cue), 3),
        "defaultOutCue": round(max(0.0, out_cue), 3),
        "introEndSec": round(max(0.0, intro_end), 3),
        "dropSec": round(max(0.0, drop_sec), 3),
        "outroStartSec": round(max(0.0, outro_start), 3),
        "firstActiveSec": first_active,
        "lastActiveSec": last_active,
        "energyIn": energy_in,
        "energyOut": energy_out,
        "energyCurve": energy_curve,
        "energyProfilePerBar": energy_profile_per_bar,
        "vocalPresencePerBar": vocal_presence_per_bar,
        "phraseBoundaries": phrase_boundaries,
    }


def analyze_audio_file(video_id: str, audio_path: Path, low_priority: bool = False) -> dict[str, Any]:
    """Perform complete Phase 3 musical analysis of an audio file."""
    samples, loudness = _decode_mono_22k(audio_path, low_priority=low_priority)
    duration = round(len(samples) / float(SAMPLE_RATE), 3)

    waveform, wf_low, wf_mid, wf_high, lo_sig, mid_sig, hi_sig = _split_3band_and_waveform(
        samples, SAMPLE_RATE, WAVEFORM_FPS
    )
    first_active, last_active, loudness_db, energy_avg = _detect_active_bounds_and_loudness(
        samples, SAMPLE_RATE
    )

    onset, env_fps, low_energy, total_flux, vocal_ratio, vocal_stability, stirs = _compute_stft_features(
        samples, SAMPLE_RATE
    )
    bpm = _estimate_bpm(onset, env_fps)
    beats = _track_beats_dp(onset, env_fps, bpm)
    camelot, musical_key, key_conf, chroma_frames, chroma_fps = _compute_chroma_and_key(samples, SAMPLE_RATE)
    downbeats, downbeat_index = _detect_downbeats(beats, low_energy, onset, env_fps, chroma_frames, chroma_fps)

    # Refine BPM using robust 4-beat bar spans on interior tracked beats (suppresses 1-beat jitter & DP bias)
    if len(beats) >= 16:
        arr_b = np.asarray(beats[2:-2], dtype=np.float64)
        if arr_b.size >= 12:
            exp_dt = 60.0 / max(bpm, 40.0)
            span = 4
            span_dts = (arr_b[span:] - arr_b[:-span]) / float(span)
            inliers = span_dts[np.abs(span_dts - exp_dt) <= 0.04 * exp_dt]
            if inliers.size >= 6:
                med_dt = float(np.median(inliers))
                if 0.30 <= med_dt <= 1.05:
                    refined = 60.0 / med_dt
                    if abs(refined - bpm) <= 2.5:
                        bpm = round(refined, 1)

    structure = _compute_bar_profiles_and_phrases(
        duration, samples, lo_sig, mid_sig, hi_sig, waveform, downbeats, bpm,
        first_active, last_active, total_flux, vocal_ratio, vocal_stability, env_fps, SAMPLE_RATE,
    )

    audible = min(first_active, structure["defaultInCue"] + 0.1)
    return {
        "videoId": video_id,
        "schemaVersion": SCHEMA_VERSION,
        "duration": duration,
        "bpm": bpm,
        "camelot": camelot,
        "camelotKey": camelot,
        "musicalKey": musical_key,
        "keyConfidence": key_conf,
        "loudnessDb": loudness_db,
        "gainDb": level_gain_db(video_id, *loudness) if loudness else 0.0,
        "lufs": loudness[0] if loudness else None,
        "peakDb": loudness[1] if loudness else None,
        "energyAvg": energy_avg,
        # A quiet pickup below the activity gate belongs to the intro we actually play.
        **_edge_profiles(samples, lo_sig, onset, total_flux, vocal_ratio, vocal_stability, env_fps,
                         audible, last_active, stirs, loudness[0] if loudness else loudness_db - 0.9),
        "edges": _edge_maps(lo_sig, mid_sig, hi_sig, onset, total_flux, vocal_ratio, vocal_stability, env_fps,
                            audible, last_active),
        "energyIn": structure["energyIn"],
        "energyOut": structure["energyOut"],
        "firstActiveSec": structure["firstActiveSec"],
        "lastActiveSec": structure["lastActiveSec"],
        "defaultInCue": structure["defaultInCue"],
        "defaultOutCue": structure["defaultOutCue"],
        "introEndSec": structure["introEndSec"],
        "dropSec": structure["dropSec"],
        "outroStartSec": structure["outroStartSec"],
        "energyCurve": structure["energyCurve"],
        "energyProfilePerBar": structure["energyProfilePerBar"],
        "vocalPresencePerBar": structure["vocalPresencePerBar"],
        "phraseBoundaries": structure["phraseBoundaries"],
        "beats": beats,
        "downbeats": downbeats,
        "downbeatIndex": downbeat_index,
        "waveform": [round(float(v), 3) for v in waveform],
        "waveformLow": [round(float(v), 3) for v in wf_low],
        "waveformMid": [round(float(v), 3) for v in wf_mid],
        "waveformHigh": [round(float(v), 3) for v in wf_high],
        "waveformFps": WAVEFORM_FPS,
        "bassHits": bass_hits(wf_low, WAVEFORM_FPS),        # not saved: AnalysisStore.get reads it again
    }


def _pack_waveform(wf: list[float]) -> bytes:
    arr = np.clip(np.asarray(wf, dtype=np.float32) * 255.0, 0.0, 255.0).astype(np.uint8)
    return zlib.compress(arr.tobytes(), level=5)


def _unpack_waveform(blob: bytes) -> list[float]:
    if not blob:
        return []
    raw = zlib.decompress(blob)
    arr = np.frombuffer(raw, dtype=np.uint8).astype(np.float32) / 255.0
    return [round(float(v), 3) for v in arr]


def bass_hits(low, fps: float) -> list[list[float]]:
    """Where the bass strikes near both ends of a song: [second, strength 0..1, seconds it had rested].

    Read from the waveform, 150 times a second: the beat grid may name the wrong beat as the first
    of the bar and is some hundredths early, too much for one bass to take the place of another."""
    e = np.asarray(low, dtype=np.float32)
    n, look = len(e), 8
    if n < 4 * look:
        return []
    padded = np.concatenate([np.zeros(look, np.float32), e, np.zeros(look, np.float32)])
    around = np.lib.stride_tricks.sliding_window_view(padded, look)
    before, ahead = around[:n].mean(axis=1), around[look:look + n].max(axis=1)
    # The strike is in the `ahead` window and this frame is still quiet.
    quiet = np.concatenate([[0.0], e[:-1]])
    waits = (ahead >= 0.45) & (np.maximum(before, quiet) <= 0.4 * ahead)
    waits[int(BASS_INTRO_SEC * fps):max(int(BASS_INTRO_SEC * fps), n - int(BASS_OUTRO_SEC * fps))] = False
    last = np.flatnonzero(waits & ~np.append(waits[1:], False))
    hits: list[list[float]] = []
    for i in last:
        if hits and i / fps - hits[-1][0] < 0.12:
            continue
        loud = np.flatnonzero(e[:i] > 0.4 * ahead[i])
        rested = (i - loud[-1]) / fps if loud.size else i / fps
        hits.append([round(float(i / fps), 3), round(float(ahead[i]), 2), round(float(rested), 2)])
    return hits


def _pack_bands(lo: list[float], mi: list[float], hi: list[float]) -> bytes:
    m_len = min(len(lo), len(mi), len(hi))
    if m_len <= 0:
        return b""
    stacked = np.vstack([
        np.clip(np.asarray(lo[:m_len], dtype=np.float32) * 255.0, 0.0, 255.0).astype(np.uint8),
        np.clip(np.asarray(mi[:m_len], dtype=np.float32) * 255.0, 0.0, 255.0).astype(np.uint8),
        np.clip(np.asarray(hi[:m_len], dtype=np.float32) * 255.0, 0.0, 255.0).astype(np.uint8),
    ])
    return zlib.compress(stacked.tobytes(), level=5)


def _unpack_bands(blob: bytes) -> tuple[list[float], list[float], list[float]] | None:
    if not blob:
        return None
    try:
        raw = zlib.decompress(blob)
        arr = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) / 255.0).reshape(3, -1)
        return (
            [round(float(v), 3) for v in arr[0]],
            [round(float(v), 3) for v in arr[1]],
            [round(float(v), 3) for v in arr[2]],
        )
    except Exception:
        return None


class AnalysisStore:
    """Thread-safe SQLite WAL cache for track musical analysis (see SCHEMA_VERSION)."""

    def __init__(self, db_path: Path | None = None):
        self.db_path = Path(db_path) if db_path else ANALYSIS_DB_PATH
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        self._conn.execute("PRAGMA journal_mode=WAL")
        self._conn.execute("PRAGMA synchronous=NORMAL")
        self._init_schema()

    def _init_schema(self) -> None:
        with self._lock:
            self._conn.execute(
                """
                CREATE TABLE IF NOT EXISTS track_analysis (
                    video_id TEXT PRIMARY KEY,
                    schema_version INTEGER NOT NULL,
                    duration REAL NOT NULL,
                    bpm REAL NOT NULL,
                    camelot TEXT NOT NULL,
                    musical_key TEXT NOT NULL,
                    key_confidence REAL NOT NULL,
                    loudness_db REAL NOT NULL,
                    gain_db REAL NOT NULL,
                    energy_avg REAL NOT NULL,
                    default_in_cue REAL NOT NULL,
                    default_out_cue REAL NOT NULL,
                    structure_json TEXT NOT NULL DEFAULT '{}',
                    beats_json TEXT NOT NULL,
                    downbeats_json TEXT NOT NULL,
                    waveform_blob BLOB NOT NULL,
                    bands_blob BLOB NOT NULL DEFAULT X'',
                    waveform_fps REAL NOT NULL,
                    analyzed_at REAL NOT NULL
                )
                """
            )
            # Apart from the analysis: known for songs analysed before it was measured, and
            # before a song was analysed at all.
            self._conn.execute(
                "CREATE TABLE IF NOT EXISTS track_level (video_id TEXT PRIMARY KEY, lufs REAL NOT NULL, peak_db REAL NOT NULL)"
            )
            cols = {r[1] for r in self._conn.execute("PRAGMA table_info(track_analysis)").fetchall()}
            if "structure_json" not in cols:
                self._conn.execute("ALTER TABLE track_analysis ADD COLUMN structure_json TEXT NOT NULL DEFAULT '{}'")
            if "bands_blob" not in cols:
                self._conn.execute("ALTER TABLE track_analysis ADD COLUMN bands_blob BLOB NOT NULL DEFAULT X''")
            self._conn.commit()

    def close(self) -> None:
        with self._lock:
            try:
                self._conn.close()
            except Exception:
                pass

    def level(self, video_id: str) -> tuple[float, float] | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT lufs, peak_db FROM track_level WHERE video_id = ?", (video_id,)
            ).fetchone()
        return (float(row[0]), float(row[1])) if row else None

    def put_level(self, video_id: str, lufs: float, peak_db: float) -> None:
        with self._lock:
            self._conn.execute(
                "INSERT OR REPLACE INTO track_level VALUES (?, ?, ?)", (video_id, float(lufs), float(peak_db))
            )
            self._conn.commit()

    def _gain_of(self, video_id: str, loudness_db: float) -> float:
        """Gain of an analysed song; estimated from its RMS while its LUFS is not known."""
        return level_gain_db(video_id, *(self.level(video_id) or (loudness_db - 0.9, 0.0)))

    def override_bpm(self, video_id: str, new_bpm: float) -> dict[str, Any] | None:
        """Override a track's BPM (e.g. user corrected 100 -> 150 BPM) and rebuild its beatgrid."""
        cur = self.get(video_id, include_waveform=True) or self.get(video_id, include_waveform=True, allow_older=True)
        if not cur:
            return None
        bpm = round(max(45.0, min(220.0, float(new_bpm))), 1)
        dur = float(cur.get("duration") or 180.0)
        old_downbeats = cur.get("downbeats") or []
        old_beats = cur.get("beats") or []
        anchor = float(old_downbeats[0]) if old_downbeats else (float(old_beats[0]) if old_beats else 0.0)
        period = 60.0 / bpm
        while anchor - period >= 0.0:
            anchor -= period
        beats = []
        t = anchor
        while t <= dur:
            beats.append(round(t, 4))
            t += period
        orig_db0 = float(old_downbeats[0]) if old_downbeats else anchor
        best_phase = 0
        if len(beats) >= 4:
            best_phase = min(range(4), key=lambda ph: abs(beats[ph] - orig_db0))
        downbeats = [beats[i] for i in range(best_phase, len(beats), 4)]

        cur["bpm"] = bpm
        cur["beats"] = beats
        cur["downbeats"] = downbeats
        cur["downbeatIndex"] = best_phase
        cur["manualBpm"] = True
        self.put(cur)
        return cur

    def _row_to_dict(self, row: tuple[Any, ...], include_waveform: bool) -> dict[str, Any]:
        struct = json.loads(row[12] or "{}")
        en_avg = float(row[9])
        res: dict[str, Any] = {
            "videoId": row[0],
            "schemaVersion": int(row[1]),
            "duration": float(row[2]),
            "bpm": float(row[3]),
            "camelot": str(row[4]),
            "camelotKey": str(row[4]),
            "musicalKey": str(row[5]),
            "keyConfidence": float(row[6]),
            "loudnessDb": float(row[7]),
            "gainDb": self._gain_of(row[0], float(row[7])),
            "energyAvg": en_avg,
            "energyIn": float(struct.get("energyIn", en_avg)),
            "introProfile": struct.get("introProfile"),
            "outroProfile": struct.get("outroProfile"),
            "energyOut": float(struct.get("energyOut", en_avg)),
            "firstActiveSec": float(struct.get("firstActiveSec", 0.0)),
            "lastActiveSec": float(struct.get("lastActiveSec", max(0.0, float(row[2]) - 1.0))),
            "defaultInCue": float(row[10]),
            "defaultOutCue": float(row[11]),
            "introEndSec": float(struct.get("introEndSec", row[10])),
            "dropSec": float(struct.get("dropSec", row[10])),
            "outroStartSec": float(struct.get("outroStartSec", row[11])),
            "edges": struct.get("edges"),
            "energyCurve": struct.get("energyCurve", []),
            "energyProfilePerBar": struct.get("energyProfilePerBar", []),
            "vocalPresencePerBar": struct.get("vocalPresencePerBar", []),
            "phraseBoundaries": struct.get("phraseBoundaries", []),
            "downbeatIndex": int(struct.get("downbeatIndex", 0)),
            "manualBpm": bool(struct.get("manualBpm", False)),
            "beats": json.loads(row[13]),
            "downbeats": json.loads(row[14]),
            "waveformFps": float(row[17]),
        }
        res["bassHits"] = []
        if row[16]:
            try:
                bands = np.frombuffer(zlib.decompress(row[16]), dtype=np.uint8).reshape(3, -1)
                res["bassHits"] = bass_hits(bands[0] / 255.0, res["waveformFps"])
            except (ValueError, zlib.error):
                pass
        if include_waveform:
            res["waveform"] = _unpack_waveform(row[15])
            bands = _unpack_bands(row[16]) if row[16] else None
            if bands is None and struct.get("wfBandsHex"):
                try:
                    raw_b = zlib.decompress(bytes.fromhex(struct["wfBandsHex"]))
                    arr_b = (np.frombuffer(raw_b, dtype=np.uint8).astype(np.float32) / 255.0).reshape(3, -1)
                    bands = (
                        [round(float(v), 3) for v in arr_b[0]],
                        [round(float(v), 3) for v in arr_b[1]],
                        [round(float(v), 3) for v in arr_b[2]],
                    )
                except Exception:
                    bands = None
            if bands is not None:
                res["waveformLow"], res["waveformMid"], res["waveformHigh"] = bands
        return res

    def get(self, video_id: str, include_waveform: bool = True, allow_older: bool = False) -> dict[str, Any] | None:
        with self._lock:
            if allow_older:
                row = self._conn.execute(
                    """
                    SELECT video_id, schema_version, duration, bpm, camelot, musical_key, key_confidence,
                           loudness_db, gain_db, energy_avg, default_in_cue, default_out_cue,
                           structure_json, beats_json, downbeats_json, waveform_blob, bands_blob, waveform_fps
                    FROM track_analysis
                    WHERE video_id = ?
                    """,
                    (video_id,),
                ).fetchone()
            else:
                row = self._conn.execute(
                    """
                    SELECT video_id, schema_version, duration, bpm, camelot, musical_key, key_confidence,
                           loudness_db, gain_db, energy_avg, default_in_cue, default_out_cue,
                           structure_json, beats_json, downbeats_json, waveform_blob, bands_blob, waveform_fps
                    FROM track_analysis
                    WHERE video_id = ? AND schema_version = ?
                    """,
                    (video_id, SCHEMA_VERSION),
                ).fetchone()
        if not row:
            return None
        return self._row_to_dict(row, include_waveform)

    def get_summary(self, video_id: str, allow_older: bool = False) -> dict[str, Any] | None:
        """Fast lightweight lookup without decoding 150 fps waveforms or beatgrids."""
        with self._lock:
            if allow_older:
                row = self._conn.execute(
                    """
                    SELECT video_id, schema_version, duration, bpm, camelot, musical_key, key_confidence,
                           loudness_db, gain_db, energy_avg, default_in_cue, default_out_cue,
                           structure_json
                    FROM track_analysis
                    WHERE video_id = ?
                    """,
                    (video_id,),
                ).fetchone()
            else:
                row = self._conn.execute(
                    """
                    SELECT video_id, schema_version, duration, bpm, camelot, musical_key, key_confidence,
                           loudness_db, gain_db, energy_avg, default_in_cue, default_out_cue,
                           structure_json
                    FROM track_analysis
                    WHERE video_id = ? AND schema_version = ?
                    """,
                    (video_id, SCHEMA_VERSION),
                ).fetchone()
        if not row:
            return None
        struct = json.loads(row[12] or "{}")
        en_avg = float(row[9])
        return {
            "videoId": row[0],
            "schemaVersion": int(row[1]),
            "duration": float(row[2]),
            "bpm": float(row[3]),
            "camelot": str(row[4]),
            "camelotKey": str(row[4]),
            "musicalKey": str(row[5]),
            "keyConfidence": float(row[6]),
            "loudnessDb": float(row[7]),
            "gainDb": self._gain_of(row[0], float(row[7])),
            "energyAvg": en_avg,
            "energyIn": float(struct.get("energyIn", en_avg)),
            "introProfile": struct.get("introProfile"),
            "outroProfile": struct.get("outroProfile"),
            "energyOut": float(struct.get("energyOut", en_avg)),
            "firstActiveSec": float(struct.get("firstActiveSec", 0.0)),
            "lastActiveSec": float(struct.get("lastActiveSec", max(0.0, float(row[2]) - 1.0))),
            "defaultInCue": float(row[10]),
            "defaultOutCue": float(row[11]),
            "introEndSec": float(struct.get("introEndSec", row[10])),
            "dropSec": float(struct.get("dropSec", row[10])),
            "outroStartSec": float(struct.get("outroStartSec", row[11])),
            "manualBpm": bool(struct.get("manualBpm", False)),
        }

    def put(self, data: dict[str, Any]) -> None:
        blob = _pack_waveform(data.get("waveform") or [])
        bands_blob = b""
        if data.get("waveformLow") and data.get("waveformMid") and data.get("waveformHigh"):
            bands_blob = _pack_bands(data["waveformLow"], data["waveformMid"], data["waveformHigh"])
        struct_json = json.dumps({
            "introEndSec": float(data.get("introEndSec", data.get("defaultInCue", 0.0))),
            "dropSec": float(data.get("dropSec", data.get("defaultInCue", 0.0))),
            "outroStartSec": float(data.get("outroStartSec", data.get("defaultOutCue", 0.0))),
            "firstActiveSec": float(data.get("firstActiveSec", 0.0)),
            "lastActiveSec": float(data.get("lastActiveSec", max(0.0, float(data.get("duration") or 180.0) - 1.0))),
            "energyIn": float(data.get("energyIn", data.get("energyAvg", 0.5))),
            "introProfile": data.get("introProfile"),
            "outroProfile": data.get("outroProfile"),
            "energyOut": float(data.get("energyOut", data.get("energyAvg", 0.5))),
            "edges": data.get("edges"),
            "energyCurve": data.get("energyCurve") or [],
            "energyProfilePerBar": data.get("energyProfilePerBar") or [],
            "vocalPresencePerBar": data.get("vocalPresencePerBar") or [],
            "phraseBoundaries": data.get("phraseBoundaries") or [],
            "downbeatIndex": int(data.get("downbeatIndex", 0)),
            "manualBpm": bool(data.get("manualBpm", False)),
        })
        if data.get("lufs") is not None:
            self.put_level(data["videoId"], data["lufs"], data.get("peakDb") or 0.0)
        with self._lock:
            self._conn.execute(
                """
                INSERT OR REPLACE INTO track_analysis (
                    video_id, schema_version, duration, bpm, camelot, musical_key,
                    key_confidence, loudness_db, gain_db, energy_avg,
                    default_in_cue, default_out_cue, structure_json, beats_json, downbeats_json,
                    waveform_blob, bands_blob, waveform_fps, analyzed_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    data["videoId"],
                    SCHEMA_VERSION,
                    float(data["duration"]),
                    float(data["bpm"]),
                    str(data["camelot"]),
                    str(data["musicalKey"]),
                    float(data["keyConfidence"]),
                    float(data["loudnessDb"]),
                    float(data["gainDb"]),
                    float(data["energyAvg"]),
                    float(data["defaultInCue"]),
                    float(data["defaultOutCue"]),
                    struct_json,
                    json.dumps(data.get("beats") or []),
                    json.dumps(data.get("downbeats") or []),
                    blob,
                    bands_blob,
                    float(data.get("waveformFps") or WAVEFORM_FPS),
                    time.time(),
                ),
            )
            self._conn.commit()


# Songs of the playing queue kept downloaded and analyzed ahead of the listener.
QUEUE_LOOKAHEAD = 12
# How many songs of a playlist are downloading or waiting at once; as each is done, the next joins.
BATCH_WINDOW = 60


class AnalysisWorker:
    """Single-worker low-priority async analyzer with queue prioritization and instant fallbacks.

    Priority tiers:
      0 -> Currently playing track
      1 -> Next 2 tracks in playback queue
      2 -> Top of opened playlist / urgent editor fetch
     10 -> Background playlist re-indexing (older analyses or new tracks)
    """

    def __init__(
        self,
        cache: AudioCache,
        store: AnalysisStore,
        on_event: Callable[[dict], None] | None = None,
    ):
        self.cache = cache
        self.store = store
        self.on_event = on_event
        self._pq: queue.PriorityQueue = queue.PriorityQueue()
        self._seq = 0
        self._lock = threading.Lock()
        self._queued_prio: dict[str, int] = {}
        self._batches: dict[str, dict[str, Any]] = {}
        self._stop = threading.Event()
        # Strictly 1 low-priority worker thread so re-indexing never starves real-time audio!
        self._thread = threading.Thread(target=self._run, name="mix-analyzer", daemon=True)
        self._thread.start()

    def close(self) -> None:
        self._stop.set()
        self._pq.put((0, -1, None))
        self._thread.join(timeout=2.0)

    def _emit(self, payload: dict) -> None:
        if self.on_event:
            try:
                self.on_event(payload)
            except Exception:
                pass

    def ensure_level(self, video_id: str, audio_path: Path) -> None:
        """Measure how loud a song is, once (about half a second), so it does not start louder
        than it goes on: its analysis may take a while to come."""
        if self.store.level(video_id) is None:
            level = measure_loudness(audio_path)
            if level:
                self.store.put_level(video_id, *level)

    def get_or_fast_fallback(
        self,
        video_id: str,
        local_path: str | None = None,
        duration: float = 180.0,
        priority: int = 1,
    ) -> dict[str, Any]:
        """Non-blocking lookup: returns the current analysis if cached, else older row or safe fallback immediately,
        while enqueueing high-priority background upgrade to SCHEMA_VERSION!
        """
        cached = self.store.get(video_id, include_waveform=False)
        if cached:
            return cached
        older = self.store.get(video_id, include_waveform=False, allow_older=True)
        self.enqueue_track(video_id, local_path=local_path, priority=priority)
        if older:
            older["isFallback"] = True
            return older
        return self._unknown(video_id, duration)

    def _unknown(self, video_id: str, duration: float) -> dict[str, Any]:
        """What the engine plays a song by when there is no analysis of it."""
        dur = max(10.0, float(duration or 180.0))
        level = self.store.level(video_id)
        return {
            "videoId": str(video_id),
            "schemaVersion": 0,
            "isFallback": True,
            "duration": dur,
            "bpm": 120.0,
            "camelot": "",
            "camelotKey": "",
            "musicalKey": "",
            "keyConfidence": 0.0,
            "loudnessDb": -14.0,
            "gainDb": level_gain_db(video_id, *level) if level
                else UNMEASURED_GAIN_DB if is_youtube_id(video_id) else 0.0,
            "energyAvg": 0.5,
            "energyIn": 0.5,
            "energyOut": 0.5,
            "firstActiveSec": 0.0,
            "lastActiveSec": dur,
            "defaultInCue": 0.0,
            "defaultOutCue": max(0.0, dur - 16.0),
            "introEndSec": 0.0,
            "dropSec": 0.0,
            "outroStartSec": max(0.0, dur - 16.0),
            "energyProfilePerBar": [],
            "vocalPresencePerBar": [],
            "phraseBoundaries": [],
            "beats": [],
            "downbeats": [],
        }

    def _store_keeping_bpm(self, data: dict[str, Any], manual_bpm: float) -> dict[str, Any]:
        """Save an analysis with the BPM the user corrected, with no moment in between without it."""
        with self.store._lock:
            self.store.put(data)
            if manual_bpm > 0.0:
                data = self.store.override_bpm(data["videoId"], manual_bpm) or data
        return data

    def ensure_sync(self, video_id: str, local_path: str | None = None, include_waveform: bool = True) -> dict[str, Any]:
        """Synchronously get or compute the current analysis for a single track (editor/export/urgent)."""
        cached = self.store.get(video_id, include_waveform=include_waveform)
        if cached:
            return cached
        # Preserve any user manual BPM override during re-indexing.
        prev = self.store.get_summary(video_id, allow_older=True)
        manual_bpm = float(prev["bpm"]) if (prev and prev.get("manualBpm")) else 0.0

        audio_path = self.cache.ensure(video_id, local_path)
        try:
            data = analyze_audio_file(video_id, audio_path, low_priority=False)
        except TooLong as exc:
            return self._unknown(video_id, exc.duration)
        data = self._store_keeping_bpm(data, manual_bpm)
        self._emit({"event": "analysisReady", "videoId": video_id, "summary": self._strip_heavy(data)})
        if not include_waveform:
            out = dict(data)
            for k in ("waveform", "waveformLow", "waveformMid", "waveformHigh"):
                out.pop(k, None)
            return out
        return data

    def prioritize_queue(self, tracks: list[dict[str, Any]], current_index: int) -> None:
        """Follow the queue: the current song, then the next ones in order, ahead of batch work."""
        if not tracks or current_index < 0:
            return
        for offset, prio in ((0, 0), (1, 1), (2, 1), *((n, 3) for n in range(3, QUEUE_LOOKAHEAD))):
            idx = current_index + offset
            if 0 <= idx < len(tracks):
                t = tracks[idx]
                vid = str(t.get("videoId") or "")
                if vid:
                    self.enqueue_track(vid, local_path=t.get("localPath") or t.get("path"), priority=prio)

    def enqueue_track(
        self,
        video_id: str,
        local_path: str | None = None,
        priority: int = 10,
        playlist_id: str | None = None,
    ) -> dict[str, Any] | None:
        """Enqueue a track for low-priority async analysis (supports priority promotion!)."""
        existing = self.store.get_summary(video_id)
        if existing:
            return existing
        with self._lock:
            prev_prio = self._queued_prio.get(video_id)
            if prev_prio is None or priority < prev_prio:
                self._queued_prio[video_id] = priority
            else:
                return None
        # Downloads happen side by side, so one slow song never holds back the
        # analysis of those that already arrived.
        fut = self.cache.prefetch(video_id, local_path, priority)
        if prev_prio is None:
            fut.add_done_callback(lambda f: self._downloaded(f, video_id, local_path, playlist_id))
        elif fut.done():
            self._put(video_id, local_path, playlist_id)
        return None

    def _put(self, video_id: str, local_path: str | None, playlist_id: str | None) -> None:
        with self._lock:
            self._seq += 1
            self._pq.put((self._queued_prio.get(video_id, 10), self._seq, (video_id, local_path, playlist_id)))

    def _downloaded(self, fut, video_id: str, local_path: str | None, playlist_id: str | None) -> None:
        if self._stop.is_set() or fut.cancelled():
            return
        exc = fut.exception()
        if exc is None:
            self._put(video_id, local_path, playlist_id)
            return
        self._emit({"event": "analysisError", "videoId": video_id, "error": str(exc)[:120]})
        self._mark_done(video_id)

    def drop_batches(self, keep: set[str], wanted: set[str] = frozenset()) -> None:
        """Stop downloading for playlists nobody looks at or plays any more."""
        with self._lock:
            old = {pid: b for pid, b in self._batches.items() if pid not in keep}
            still = set(wanted).union(*(b["remaining"] for pid, b in self._batches.items() if pid in keep))
            songs = set().union(*(b["remaining"] for b in old.values())) - still
        if not old:
            return
        dropped = self.cache.cancel(songs)
        updates = []
        with self._lock:
            for vid in dropped:
                self._queued_prio.pop(vid, None)
            for pid, batch in old.items():
                batch["remaining"] -= dropped
                batch["later"].clear()
                if not batch["remaining"] and self._batches.pop(pid, None):
                    updates.append({"event": "analysisProgress", "playlistId": pid, "active": False,
                                    "done": batch["total"], "total": batch["total"]})
        for ev in updates:
            self._emit(ev)

    def enqueue_playlist(self, playlist_id: str, tracks: list[dict[str, Any]]) -> dict[str, Any]:
        """Queue the unanalyzed (or older-schema) tracks in a playlist, BATCH_WINDOW at a time.
        While it plays, prioritize_queue stays ahead of it.

        Returns already-cached v7 summaries AND legacy fallback summaries immediately so UI badges
        stay populated while background v7 re-indexing runs at low priority!
        """
        cached_map: dict[str, dict[str, Any]] = {}
        pending: list[tuple[str, str | None]] = []
        seen: set[str] = set()
        for t in tracks:
            vid = str(t.get("videoId") or "")
            if not vid or vid in seen:
                continue
            seen.add(vid)
            local_path = t.get("localPath") or t.get("path") or None
            summary = self.store.get_summary(vid)
            if summary:
                cached_map[vid] = summary
            else:
                older = self.store.get_summary(vid, allow_older=True)
                if older:
                    older["isFallback"] = True
                    cached_map[vid] = older
                pending.append((vid, local_path))

        total = len(seen)
        later = pending[BATCH_WINDOW:]
        done = total - len(pending)
        pending = pending[:BATCH_WINDOW]
        with self._lock:
            running = self._batches.get(playlist_id)
            if running and total < running["total"]:
                # One song asked again (a retry): the rest of the playlist goes on.
                running["remaining"].update(vid for vid, _ in pending)
                total = running["total"]
                done = total - len(running["remaining"]) - len(running["later"])
            elif pending:
                self._batches[playlist_id] = {
                    "total": total,
                    "done": done,
                    "remaining": {vid for vid, _ in pending},
                    "later": deque(later),
                }
            else:
                self._batches.pop(playlist_id, None)

        for idx, (vid, local_path) in enumerate(pending):
            prio = 5 if idx < 3 else 10
            self.enqueue_track(vid, local_path=local_path, priority=prio, playlist_id=playlist_id)

        self._emit({
            "event": "analysisProgress",
            "playlistId": playlist_id,
            "done": done,
            "total": total,
            "active": len(pending) > 0,
        })
        return {
            "playlistId": playlist_id,
            "cached": cached_map,
            "total": total,
            "done": done,
            "pending": len(pending) + len(later),
        }

    @staticmethod
    def _strip_heavy(data: dict[str, Any]) -> dict[str, Any]:
        return {
            "videoId": data["videoId"],
            "schemaVersion": int(data.get("schemaVersion", SCHEMA_VERSION)),
            "duration": data["duration"],
            "bpm": data["bpm"],
            "camelot": data["camelot"],
            "camelotKey": data.get("camelotKey", data["camelot"]),
            "musicalKey": data["musicalKey"],
            "keyConfidence": data["keyConfidence"],
            "loudnessDb": data["loudnessDb"],
            "gainDb": data["gainDb"],
            "energyAvg": data["energyAvg"],
            "energyIn": data.get("energyIn", data["energyAvg"]),
            "introProfile": data.get("introProfile"),
            "outroProfile": data.get("outroProfile"),
            "energyOut": data.get("energyOut", data["energyAvg"]),
            "firstActiveSec": data.get("firstActiveSec", 0.0),
            "lastActiveSec": data.get("lastActiveSec", data["duration"]),
            "defaultInCue": data["defaultInCue"],
            "defaultOutCue": data["defaultOutCue"],
            "introEndSec": data.get("introEndSec", data["defaultInCue"]),
            "dropSec": data.get("dropSec", data["defaultInCue"]),
            "outroStartSec": data.get("outroStartSec", data["defaultOutCue"]),
            "manualBpm": bool(data.get("manualBpm", False)),
        }

    def _mark_done(self, video_id: str) -> None:
        updates, joining = [], []
        with self._lock:
            self._queued_prio.pop(video_id, None)
            finished_keys = []
            for pid, batch in self._batches.items():
                if video_id in batch["remaining"]:
                    batch["remaining"].discard(video_id)
                    if batch["later"]:
                        joining.append((pid, *batch["later"].popleft()))
                        batch["remaining"].add(joining[-1][1])
                    batch["done"] = batch["total"] - len(batch["remaining"]) - len(batch["later"])
                    active = len(batch["remaining"]) > 0
                    updates.append({
                        "event": "analysisProgress",
                        "playlistId": pid,
                        "done": batch["done"],
                        "total": batch["total"],
                        "active": active,
                    })
                    if not active:
                        finished_keys.append(pid)
            for pid in finished_keys:
                self._batches.pop(pid, None)
        for ev in updates:
            self._emit(ev)
        for pid, vid, local_path in joining:
            # Analysed meanwhile for the queue: its place goes to the next one.
            if self.enqueue_track(vid, local_path, 10, pid):
                self._mark_done(vid)

    def _run(self) -> None:
        # Lower ONLY this analyzer thread's Linux priority so real-time audio never drops a frame!
        _lower_current_thread_priority(10)
        while not self._stop.is_set():
            try:
                _prio, _seq, item = self._pq.get(timeout=0.5)
            except queue.Empty:
                continue
            if item is None or self._stop.is_set():
                break
            video_id, local_path, _playlist_id = item
            try:
                existing = self.store.get_summary(video_id)
                if existing:
                    self._emit({"event": "analysisReady", "videoId": video_id, "summary": existing})
                    continue
                prev = self.store.get_summary(video_id, allow_older=True)
                manual_bpm = float(prev["bpm"]) if (prev and prev.get("manualBpm")) else 0.0

                audio_path = self.cache.ensure(video_id, local_path, timeout=60.0)
                if self._stop.is_set():
                    break
                data = analyze_audio_file(video_id, audio_path, low_priority=True)
                data = self._store_keeping_bpm(data, manual_bpm)
                self._emit({
                    "event": "analysisReady",
                    "videoId": video_id,
                    "summary": self._strip_heavy(data),
                })
                # Tiny cooperative yield between background tracks
                time.sleep(0.01)
            except Exception as exc:
                self._emit({
                    "event": "analysisError",
                    "videoId": video_id,
                    "error": str(exc)[:120],
                })
            finally:
                self._mark_done(video_id)
