"""Real-time Vectorized Dual-Deck Club DJ DSP Engine (Spotify Mix 2026 spec).

Per-deck DSP signal chain (strict order):
  [Async Decoder + Ring Buffer]
    -> [Time-Stretcher Pitch-Lock (librubberband RealTime + Formant Preserved)]
    -> [Beat Loop Buffer (4 / 8 / 16 beats, auto-stop + 10 ms micro-fade at t=1.0)]
    -> [EQ 3-Band Isolator (LR4 250 Hz / 2500 Hz, centered at Y=0.5, tau=5 ms)]
    -> [Bipolar Cytomic TPT SVF Filter (LPF <-> Bypass <-> HPF, tau=5 ms, vectorized C)]
    -> [Send FX 1 -> Send FX 2 (Reverb / Tempo-Synced Echo / Flanger / Noise Sweep / Roll / Vinyl Brake + Live DJ Pads)]
    -> [Volume Fader (tau=2.5 ms exponential smoothing)]
    -> [Sum Deck A + Deck B]
    -> [Master Limiter (-0.5 dBFS ceiling)]
    -> [PipeWire/PulseAudio Output ("ii-music")]

ZERO pure-Python per-sample loops: all smoothing, LR4 EQ, Cytomic TPT SVF, Beat Loop,
Send FX, and Master Limiter run 100% vectorized via NumPy + SciPy C routines in
64-sample sub-blocks (1.33 ms resolution at 48 kHz).
"""

from __future__ import annotations

import ctypes
import math
import os
import subprocess
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Callable

import numpy as np
from scipy import signal
try:
    from scipy.signal._sosfilt import _sosfilt as _c_sosfilt
except Exception:
    _c_sosfilt = None

from mix_analyzer import AnalysisWorker
from mix_cache import AudioCache, pin, unpin
from mix_fx import EXTRA_FX, WET_FX, ExtraFX
from mix_presets import (
    beatmatch_ramp_curve,
    beatmatch_ramp_integral,
    build_curves_from_macro,
    clamp,
    clamp_bars,
    default_fx_curve,
    default_transition,
    effective_bpm_with_multiplier,
    evaluate_transition,
    evaluate_spec,
    resolve_transition_spec,
    filter_norm_to_params,
    is_bypass_transition,
    migrate_transition,
    normalize_soft_entry_beats,
    transition_duration_sec,
)

SAMPLE_RATE = 48000
CHANNELS = 2
BLOCK_SIZE = 512                # 10.67 ms per master render block
SUB_BLOCK = 64                  # 1.33 ms per vectorized DSP sub-block (razor-sharp automation, zero Python loops)
AUTO_BEATMATCH_MAX_DIFF = 0.15  # +-15% max tempo difference for Auto-Sync beatmatching
MAX_STRETCH_RATIO_DELTA = 0.28  # safety clamp for combined beatmatch + manual speed + live tempo
MASTER_CEILING_DB = -0.5
MASTER_CEILING_LIN = 10.0 ** (MASTER_CEILING_DB / 20.0)  # ~0.944061 (-0.5 dBFS)
PREBUFFER_LEAD_SEC = 5.5        # Pre-buffer Deck B >= 5 s before out_start_sec
HAND_GLIDE_SEC = 4.0             # The crossfader goes to B by itself when this much of A is left
HOLD_A_POST_RAMP_SEC = 3.0      # Smooth 3.0 s return ramp to 1.0x after hold_a transition
LOOP_STOP_FADE_MS = 10.0        # 10 ms anti-bleed micro-fade for Beat Loop at t=1.0
LOOP_SEAM_MS = 4.0              # 4 ms (3-5 ms) C1 raised-cosine seam & release crossfade for clickless Beat Loop
DECK_B_ENTRY_FADE_MS = 8.0      # Legacy constant preserved for test compatibility (direct DeckDSP.prewarm checks)
BOUNDARY_MICRO_RAMP_MS = 20.0   # 20 ms C1 raised-cosine anti-thump micro-ramp at Deck B entry (t=0.0) & Deck A cut (t=1.0)
SEEK_PREROLL_SEC = 0.5          # ~0.5 s pre-decode lead-in discarded for sample-accurate MP3/Opus seeks


# ── Vectorized Exact Exponential Parameter Smoother ──────────────────────────

def post_ramp_sec(start_speed: float, target_speed: float) -> float:
    """How long a song takes back to its own tempo after a blend held at the other one's. A wide
    gap closed in three seconds is heard as the song slowing down."""
    return max(HOLD_A_POST_RAMP_SEC, min(16.0, 250.0 * abs(start_speed - target_speed)))


class ExpSmoother:
    """Exact per-sample exponential parameter smoother running 100% vectorized (zero Python loops).

    Difference equation:
      alpha = 1.0 - exp(-1.0 / (tau * sample_rate))
      s[n] = alpha * target[n] + (1.0 - alpha) * s[n - 1]

    - For a scalar target over n samples: closed-form s[k] = target + (s0 - target) * (1 - alpha)^(k+1)
      (bit-for-bit identical to the per-sample loop, single NumPy vectorized op!).
    - For a sample-varying target array: compiled C via scipy.signal.lfilter!
    """

    def __init__(self, tau_sec: float, rate: int = SAMPLE_RATE, initial: float = 0.0, max_block: int = BLOCK_SIZE):
        self.tau = max(1e-5, float(tau_sec))
        self.rate = int(rate)
        self.alpha = 1.0 - math.exp(-1.0 / (self.tau * self.rate))
        self.decay_base = 1.0 - self.alpha
        self._b = np.array([self.alpha], dtype=np.float64)
        self._a = np.array([1.0, -self.decay_base], dtype=np.float64)
        self._decay_lut = self.decay_base ** np.arange(1, max_block + 1, dtype=np.float64)
        self._initial = float(initial)
        self.state = float(initial)

    def reset(self, value: float | None = None) -> None:
        self.state = self._initial if value is None else float(value)

    def step_scalar(self, target: float, n: int) -> np.ndarray:
        t = float(target)
        if abs(t - self.state) < 1e-7:
            self.state = t
            return np.full(n, t, dtype=np.float64)
        if n <= len(self._decay_lut):
            dec = self._decay_lut[:n]
        else:
            dec = self.decay_base ** np.arange(1, n + 1, dtype=np.float64)
        out = t + (self.state - t) * dec
        self.state = float(out[-1])
        return out

    def step_array(self, targets: np.ndarray) -> np.ndarray:
        arr = np.asarray(targets, dtype=np.float64)
        if arr.size == 0:
            return arr
        zi = np.array([self.state * self.decay_base], dtype=np.float64)
        out, _ = signal.lfilter(self._b, self._a, arr, zi=zi)
        self.state = float(out[-1])
        return out


# ── Audio Output (libpulse-simple -> PipeWire node "ii-music") ────────────────

class _PaSampleSpec(ctypes.Structure):
    _fields_ = [
        ("format", ctypes.c_int),
        ("rate", ctypes.c_uint32),
        ("channels", ctypes.c_uint8),
    ]


class _PaBufferAttr(ctypes.Structure):
    _fields_ = [
        ("maxlength", ctypes.c_uint32),
        ("tlength", ctypes.c_uint32),
        ("prebuf", ctypes.c_uint32),
        ("minreq", ctypes.c_uint32),
        ("fragsize", ctypes.c_uint32),
    ]


class PulseAudioOut:
    """Zero-dependency PipeWire/PulseAudio float32 stereo sink named 'ii-music' with latency query."""

    PA_SAMPLE_FLOAT32LE = 5
    PA_STREAM_PLAYBACK = 1

    def __init__(self, rate: int = SAMPLE_RATE, channels: int = CHANNELS, latency_ms: float = 45.0):
        self.rate = rate
        self.channels = channels
        self._cached_latency = latency_ms / 1000.0
        self._last_lat_query = 0.0

        self._lib = ctypes.CDLL("libpulse-simple.so.0")
        self._lib.pa_simple_new.restype = ctypes.c_void_p
        self._lib.pa_simple_new.argtypes = [
            ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p,
            ctypes.c_char_p, ctypes.POINTER(_PaSampleSpec), ctypes.c_void_p,
            ctypes.POINTER(_PaBufferAttr), ctypes.POINTER(ctypes.c_int),
        ]
        self._lib.pa_simple_write.restype = ctypes.c_int
        self._lib.pa_simple_write.argtypes = [
            ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_int),
        ]
        self._lib.pa_simple_flush.restype = ctypes.c_int
        self._lib.pa_simple_flush.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
        self._lib.pa_simple_get_latency.restype = ctypes.c_uint64
        self._lib.pa_simple_get_latency.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
        self._lib.pa_simple_free.restype = None
        self._lib.pa_simple_free.argtypes = [ctypes.c_void_p]

        ss = _PaSampleSpec(self.PA_SAMPLE_FLOAT32LE, rate, channels)
        bytes_per_sec = rate * channels * 4
        tlen = max(BLOCK_SIZE * channels * 4 * 2, int(bytes_per_sec * (latency_ms / 1000.0)))
        minreq = BLOCK_SIZE * channels * 4
        attr = _PaBufferAttr(
            maxlength=0xFFFFFFFF,
            tlength=tlen,
            prebuf=0xFFFFFFFF,
            minreq=minreq,
            fragsize=0xFFFFFFFF,
        )
        # Its own node name, so the spectrum (MusicSpectrum.qml) taps this stream and not mpv's,
        # which stays open and silent. The app id is mpv's, so both share one remembered volume.
        os.environ["PULSE_PROP"] = "node.name=ii-music-mix application.id=ii-music"
        err = ctypes.c_int(0)
        self._handle = self._lib.pa_simple_new(
            None,
            b"ii-music",
            self.PA_STREAM_PLAYBACK,
            None,
            b"ii Music",
            ctypes.byref(ss),
            None,
            ctypes.byref(attr),
            ctypes.byref(err),
        )
        if not self._handle:
            raise RuntimeError(f"pa_simple_new_failed:{err.value}")

    def latency_sec(self) -> float:
        if not self._handle:
            return 0.0
        now = time.monotonic()
        if now - self._last_lat_query >= 0.15:
            self._last_lat_query = now
            err = ctypes.c_int(0)
            us = int(self._lib.pa_simple_get_latency(self._handle, ctypes.byref(err)))
            if err.value == 0 and 0 <= us < 2_000_000:
                self._cached_latency = us / 1_000_000.0
        return self._cached_latency

    def write(self, stereo_f32: np.ndarray) -> None:
        if not self._handle:
            return
        buf = np.ascontiguousarray(stereo_f32, dtype=np.float32)
        err = ctypes.c_int(0)
        rc = self._lib.pa_simple_write(self._handle, buf.ctypes.data, buf.nbytes, ctypes.byref(err))
        if rc < 0:
            raise RuntimeError(f"pa_simple_write_failed:{err.value}")

    def flush(self) -> None:
        if self._handle:
            err = ctypes.c_int(0)
            self._lib.pa_simple_flush(self._handle, ctypes.byref(err))

    def close(self) -> None:
        if self._handle:
            self._lib.pa_simple_free(self._handle)
            self._handle = None


class NullAudioOut:
    """Silent sink for headless/automated DSP testing (optionally captures rendered PCM)."""

    def __init__(self, rate: int = SAMPLE_RATE, realtime: bool = False, capture: bool = False):
        self.rate = rate
        self.realtime = realtime
        self.capture = capture
        self.frames: list[np.ndarray] = []

    def latency_sec(self) -> float:
        return 0.0

    def write(self, stereo_f32: np.ndarray) -> None:
        if self.capture:
            self.frames.append(stereo_f32.copy())
        if self.realtime:
            time.sleep(len(stereo_f32) / float(self.rate))

    def flush(self) -> None:
        pass

    def close(self) -> None:
        pass


# ── Pitch-Preserving Time Stretcher (librubberband R3 Finer + Formant, clean R2 fallback) ──

class RubberBandStretcher:
    """Real-time stereo pitch- & formant-preserving time stretcher backed by librubberband.

    Automatically uses the RubberBand R3 (OptionEngineFiner) full multi-resolution engine
    with OptionWindowStandard + OptionFormantPreserved + OptionChannelsTogether for pop and
    electronic music (crisp transients + clean vocals + phase-coherent stereo bass), while
    falling back cleanly to R2 (OptionEngineFaster) on hosts without R3 support.
    """

    OPT_REALTIME = 0x00000001
    OPT_TRANSIENTS_CRISP = 0x00000000
    OPT_TRANSIENTS_MIXED = 0x00000100
    OPT_DETECTOR_COMPOUND = 0x00000000
    OPT_PHASE_LAMINAR = 0x00000000
    OPT_WINDOW_STANDARD = 0x00000000
    OPT_WINDOW_SHORT = 0x00100000
    OPT_FORMANT_PRESERVED = 0x01000000
    OPT_PITCH_HIGH_SPEED = 0x00000000
    OPT_PITCH_HIGH_QUALITY = 0x02000000
    OPT_PITCH_HIGH_CONSISTENCY = 0x04000000
    OPT_CHANNELS_TOGETHER = 0x10000000
    OPT_ENGINE_FASTER = 0x00000000
    OPT_ENGINE_FINER = 0x20000000

    _C_FLOAT_P = ctypes.POINTER(ctypes.c_float)
    _PTR_ARR_2 = _C_FLOAT_P * 2
    _MAX_PROCESS_SIZE = 4096

    _lib: ctypes.CDLL | None = None
    _lib_init_done = False

    @classmethod
    def _load_lib(cls) -> ctypes.CDLL | None:
        if cls._lib_init_done:
            return cls._lib
        cls._lib_init_done = True
        lib = None
        for soname in ("librubberband.so.3", "librubberband.so.2", "librubberband.so"):
            try:
                lib = ctypes.CDLL(soname)
                break
            except Exception:
                continue
        if lib is None:
            cls._lib = None
            return None
        try:
            lib.rubberband_new.restype = ctypes.c_void_p
            lib.rubberband_new.argtypes = [
                ctypes.c_uint, ctypes.c_uint, ctypes.c_int, ctypes.c_double, ctypes.c_double,
            ]
            lib.rubberband_delete.restype = None
            lib.rubberband_delete.argtypes = [ctypes.c_void_p]
            lib.rubberband_reset.restype = None
            lib.rubberband_reset.argtypes = [ctypes.c_void_p]
            if hasattr(lib, "rubberband_get_engine_version"):
                lib.rubberband_get_engine_version.restype = ctypes.c_int
                lib.rubberband_get_engine_version.argtypes = [ctypes.c_void_p]
            lib.rubberband_set_time_ratio.restype = None
            lib.rubberband_set_time_ratio.argtypes = [ctypes.c_void_p, ctypes.c_double]
            lib.rubberband_set_pitch_scale.restype = None
            lib.rubberband_set_pitch_scale.argtypes = [ctypes.c_void_p, ctypes.c_double]
            lib.rubberband_get_start_delay.restype = ctypes.c_uint
            lib.rubberband_get_start_delay.argtypes = [ctypes.c_void_p]
            if hasattr(lib, "rubberband_get_preferred_start_pad"):
                lib.rubberband_get_preferred_start_pad.restype = ctypes.c_uint
                lib.rubberband_get_preferred_start_pad.argtypes = [ctypes.c_void_p]
            lib.rubberband_get_samples_required.restype = ctypes.c_uint
            lib.rubberband_get_samples_required.argtypes = [ctypes.c_void_p]
            lib.rubberband_set_max_process_size.restype = None
            lib.rubberband_set_max_process_size.argtypes = [ctypes.c_void_p, ctypes.c_uint]
            c_float_pp = ctypes.POINTER(cls._C_FLOAT_P)
            lib.rubberband_process.restype = None
            lib.rubberband_process.argtypes = [ctypes.c_void_p, c_float_pp, ctypes.c_uint, ctypes.c_int]
            lib.rubberband_available.restype = ctypes.c_int
            lib.rubberband_available.argtypes = [ctypes.c_void_p]
            lib.rubberband_retrieve.restype = ctypes.c_uint
            lib.rubberband_retrieve.argtypes = [ctypes.c_void_p, c_float_pp, ctypes.c_uint]
            cls._lib = lib
        except Exception:
            cls._lib = None
        return cls._lib

    # Tiny 2e-5 offset around exact 1.0 prevents librubberband from entering its internal
    # timeRatio==1.0 non-vocoder fast-path, keeping phase accumulators 100% warm across t=0.0!
    _UNITY_GUARD_EPS = 2e-5

    @classmethod
    def _effective_rb_ratio(cls, clamped: float) -> float:
        if abs(clamped - 1.0) < cls._UNITY_GUARD_EPS:
            return 1.0 - cls._UNITY_GUARD_EPS
        return clamped

    @classmethod
    def _r3_options(cls) -> int:
        # R3 Finer multi-resolution (WindowStandard) + FormantPreserved + ChannelsTogether + PitchHighSpeed
        # (pitchScale is always 1.0 in time-stretch-only DJ mode; WindowStandard enables R3's full
        # multi-resolution scheme for simultaneous sharp percussive transients & clean vocals/bass).
        return (
            cls.OPT_REALTIME
            | cls.OPT_ENGINE_FINER
            | cls.OPT_WINDOW_STANDARD
            | cls.OPT_FORMANT_PRESERVED
            | cls.OPT_PITCH_HIGH_SPEED
            | cls.OPT_CHANNELS_TOGETHER
        )

    @classmethod
    def _r2_options(cls) -> int:
        # Clean R2 fallback: Crisp transients + Compound detector + Laminar phase + Standard window + FormantPreserved
        return (
            cls.OPT_REALTIME
            | cls.OPT_ENGINE_FASTER
            | cls.OPT_TRANSIENTS_CRISP
            | cls.OPT_DETECTOR_COMPOUND
            | cls.OPT_PHASE_LAMINAR
            | cls.OPT_WINDOW_STANDARD
            | cls.OPT_FORMANT_PRESERVED
            | cls.OPT_PITCH_HIGH_SPEED
            | cls.OPT_CHANNELS_TOGETHER
        )

    def __init__(self, rate: int = SAMPLE_RATE, channels: int = CHANNELS, prefer_r3: bool = True):
        self.rate = rate
        self.channels = channels
        self._state = None
        self._engine_version = 0
        self._options_used = 0
        self._ratio = 1.0
        self._eff_ratio = self._effective_rb_ratio(1.0)
        self._delay_to_drop = 0
        self._start_delay = 0
        self._pad_fed = False
        self._primed = False
        self._finalized = False
        self._in_fed = 0
        self._in_emitted = 0.0
        self.semitones = 0.0
        self._lib_ref = self._load_lib()
        if self._lib_ref is not None:
            lib = self._lib_ref
            has_ver_fn = hasattr(lib, "rubberband_get_engine_version")
            if prefer_r3 and has_ver_fn:
                opts_r3 = self._r3_options()
                st = lib.rubberband_new(rate, channels, opts_r3, self._eff_ratio, 1.0)
                if st:
                    ver = int(lib.rubberband_get_engine_version(st))
                    if ver >= 3:
                        self._state = st
                        self._engine_version = ver
                        self._options_used = opts_r3
                    else:
                        lib.rubberband_delete(st)
            if not self._state:
                opts_r2 = self._r2_options()
                st = lib.rubberband_new(rate, channels, opts_r2, self._eff_ratio, 1.0)
                if st:
                    self._state = st
                    self._engine_version = int(lib.rubberband_get_engine_version(st)) if has_ver_fn else 2
                    self._options_used = opts_r2
            if self._state:
                lib.rubberband_set_max_process_size(self._state, self._MAX_PROCESS_SIZE)
                self._start_delay = int(lib.rubberband_get_start_delay(self._state))
                self._delay_to_drop = self._start_delay

    def _feed_start_pad(self) -> None:
        """Feed RubberBand v3+ preferred_start_pad silent samples before sample 0 so discarding
        getStartDelay() yields exact 0-sample alignment (0 samples dropped or duplicated!)."""
        if self._pad_fed or not self._state or not self._lib_ref:
            return
        self._pad_fed = True
        lib = self._lib_ref
        if not hasattr(lib, "rubberband_get_preferred_start_pad"):
            return
        pad = int(lib.rubberband_get_preferred_start_pad(self._state))
        if pad <= 0:
            return
        chunk_max = min(self._MAX_PROCESS_SIZE, pad)
        z = np.zeros(chunk_max, dtype=np.float32)
        in_ptrs = self._PTR_ARR_2(z.ctypes.data_as(self._C_FLOAT_P), z.ctypes.data_as(self._C_FLOAT_P))
        rem = pad
        while rem > 0:
            step = min(chunk_max, rem)
            lib.rubberband_process(self._state, in_ptrs, step, 0)
            rem -= step

    @property
    def available_lib(self) -> bool:
        return self._state is not None

    @property
    def engine_version(self) -> int:
        return self._engine_version

    @property
    def engine_name(self) -> str:
        if self._engine_version >= 3:
            return "R3"
        if self._engine_version == 2:
            return "R2"
        return "fallback"

    @property
    def options_used(self) -> int:
        return self._options_used

    @property
    def is_primed(self) -> bool:
        return self._primed

    def get_start_delay(self) -> int:
        if self._state and self._lib_ref:
            return int(self._lib_ref.rubberband_get_start_delay(self._state))
        return 0

    getStartDelay = get_start_delay

    @property
    def ratio_lookahead_samples(self) -> int:
        """Exact output-domain pipeline delay (start_delay + queued available samples) before
        a newly set time_ratio takes effect at retrieve(). Used for zero-drift ramp phase lock."""
        if not self._state or not self._lib_ref:
            return 0
        avail = max(0, int(self._lib_ref.rubberband_available(self._state)))
        return self._start_delay + avail

    @property
    def buffered_input_sec(self) -> float:
        if not self._state or not self._primed:
            return 0.0
        return max(0.0, float(self._in_fed) - self._in_emitted) / float(self.rate)

    @property
    def latency_sec(self) -> float:
        if not self._state:
            return 0.0
        return self.buffered_input_sec if self._primed else (self._start_delay / float(self.rate))

    def set_semitones(self, semitones: float) -> None:
        """Move the key without touching the tempo."""
        if abs(semitones - self.semitones) < 1e-4:
            return
        self.semitones = float(semitones)
        if self._state and self._lib_ref:
            self._lib_ref.rubberband_set_pitch_scale(self._state, 2.0 ** (self.semitones / 12.0))
            if not self._primed:
                self._start_delay = int(self._lib_ref.rubberband_get_start_delay(self._state))
                self._delay_to_drop = self._start_delay

    def reset(self, initial_ratio: float = 1.0) -> None:
        clamped = clamp(float(initial_ratio), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        eff = self._effective_rb_ratio(clamped)
        self._ratio = clamped
        self._eff_ratio = eff
        self._pad_fed = False
        self._primed = False
        self._finalized = False
        self._in_fed = 0
        self._in_emitted = 0.0
        if self._state and self._lib_ref:
            self._lib_ref.rubberband_reset(self._state)
            self._lib_ref.rubberband_set_time_ratio(self._state, eff)
            self._start_delay = int(self._lib_ref.rubberband_get_start_delay(self._state))
            self._delay_to_drop = self._start_delay
        else:
            self._start_delay = 0
            self._delay_to_drop = 0

    def set_time_ratio(self, ratio: float) -> None:
        clamped = clamp(float(ratio), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        eff = self._effective_rb_ratio(clamped)
        if not self._primed:
            self._ratio = clamped
            self._eff_ratio = eff
            if self._state and self._lib_ref:
                self._lib_ref.rubberband_set_time_ratio(self._state, eff)
                self._start_delay = int(self._lib_ref.rubberband_get_start_delay(self._state))
                self._delay_to_drop = self._start_delay
            return
        self._ratio = clamped
        if abs(eff - self._eff_ratio) < 1e-5:
            return
        self._eff_ratio = eff
        if self._state and self._lib_ref:
            self._lib_ref.rubberband_set_time_ratio(self._state, eff)

    def prewarm(
        self,
        initial_ratio: float,
        read_source_fn: Callable[[int], np.ndarray],
        min_ready: int = SUB_BLOCK,
    ) -> int:
        """Configure initial_ratio BEFORE feeding the first block and discard exact getStartDelay() samples."""
        self.reset(initial_ratio=initial_ratio)
        if not self._state or not self._lib_ref:
            self._primed = True
            return 0

        lib = self._lib_ref
        self._feed_start_pad()
        c_float_p = self._C_FLOAT_P
        ptr_arr_t = self._PTR_ARR_2
        want_ready = max(0, int(min_ready))
        dropped_total = 0
        guard = 0

        while (self._delay_to_drop > 0 or int(lib.rubberband_available(self._state)) < want_ready) and guard < 128:
            guard += 1
            avail = int(lib.rubberband_available(self._state))
            if self._delay_to_drop > 0 and avail > 0:
                drop = min(avail, self._delay_to_drop)
                dl = np.empty(drop, dtype=np.float32)
                dr = np.empty(drop, dtype=np.float32)
                out_ptrs = ptr_arr_t(dl.ctypes.data_as(c_float_p), dr.ctypes.data_as(c_float_p))
                got = int(lib.rubberband_retrieve(self._state, out_ptrs, drop))
                if got <= 0:
                    break
                self._delay_to_drop -= got
                dropped_total += got
                continue
            if self._delay_to_drop == 0 and avail >= want_ready:
                break
            req = int(lib.rubberband_get_samples_required(self._state))
            req = max(256, min(self._MAX_PROCESS_SIZE, req if req > 0 else max(256, want_ready)))
            chunk = read_source_fn(req)
            if len(chunk) == 0:
                self._delay_to_drop = 0
                break
            in_l = np.ascontiguousarray(chunk[:, 0], dtype=np.float32)
            in_r = np.ascontiguousarray(chunk[:, 1], dtype=np.float32)
            in_ptrs = ptr_arr_t(in_l.ctypes.data_as(c_float_p), in_r.ctypes.data_as(c_float_p))
            lib.rubberband_process(self._state, in_ptrs, len(chunk), 0)
            self._primed = True
            self._in_fed += len(chunk)

        return dropped_total

    def pull(self, n_out: int, read_source_fn: Callable[[int], np.ndarray]) -> np.ndarray:
        if not self._state or not self._lib_ref:
            self._primed = True
            if abs(self._ratio - 1.0) < 1e-6:
                src = read_source_fn(n_out)
                if len(src) < n_out:
                    out = np.zeros((n_out, 2), dtype=np.float32)
                    if len(src) > 0:
                        out[: len(src)] = src
                    return out
                return src
            need = max(1, int(round(n_out / max(self._ratio, 0.5))))
            src = read_source_fn(need)
            if len(src) == 0:
                return np.zeros((n_out, 2), dtype=np.float32)
            idx = np.linspace(0, len(src) - 1, n_out)
            out = np.empty((n_out, 2), dtype=np.float32)
            out[:, 0] = np.interp(idx, np.arange(len(src)), src[:, 0])
            out[:, 1] = np.interp(idx, np.arange(len(src)), src[:, 1])
            return out

        lib = self._lib_ref
        self._feed_start_pad()
        c_float_p = self._C_FLOAT_P
        ptr_arr_t = self._PTR_ARR_2

        guard = 0
        while self._delay_to_drop > 0 and not self._finalized and guard < 96:
            guard += 1
            avail = int(lib.rubberband_available(self._state))
            if avail > 0:
                drop = min(avail, self._delay_to_drop)
                dl = np.empty(drop, dtype=np.float32)
                dr = np.empty(drop, dtype=np.float32)
                out_ptrs = ptr_arr_t(dl.ctypes.data_as(c_float_p), dr.ctypes.data_as(c_float_p))
                got = int(lib.rubberband_retrieve(self._state, out_ptrs, drop))
                if got <= 0:
                    break
                self._delay_to_drop -= got
                continue
            req = max(256, min(self._MAX_PROCESS_SIZE, int(lib.rubberband_get_samples_required(self._state))))
            chunk = read_source_fn(req)
            if len(chunk) == 0:
                self._delay_to_drop = 0
                break
            in_l = np.ascontiguousarray(chunk[:, 0], dtype=np.float32)
            in_r = np.ascontiguousarray(chunk[:, 1], dtype=np.float32)
            in_ptrs = ptr_arr_t(in_l.ctypes.data_as(c_float_p), in_r.ctypes.data_as(c_float_p))
            lib.rubberband_process(self._state, in_ptrs, len(chunk), 0)
            self._primed = True
            self._in_fed += len(chunk)

        guard = 0
        while int(lib.rubberband_available(self._state)) < n_out and not self._finalized and guard < 48:
            guard += 1
            req = int(lib.rubberband_get_samples_required(self._state))
            req = max(256, min(self._MAX_PROCESS_SIZE, req if req > 0 else n_out))
            chunk = read_source_fn(req)
            if len(chunk) == 0:
                self._finalized = True
                if self._primed:
                    z = np.zeros(256, dtype=np.float32)
                    in_ptrs = ptr_arr_t(z.ctypes.data_as(c_float_p), z.ctypes.data_as(c_float_p))
                    lib.rubberband_process(self._state, in_ptrs, 256, 1)
                break
            in_l = np.ascontiguousarray(chunk[:, 0], dtype=np.float32)
            in_r = np.ascontiguousarray(chunk[:, 1], dtype=np.float32)
            in_ptrs = ptr_arr_t(in_l.ctypes.data_as(c_float_p), in_r.ctypes.data_as(c_float_p))
            lib.rubberband_process(self._state, in_ptrs, len(chunk), 0)
            self._primed = True
            self._in_fed += len(chunk)

        avail = max(0, int(lib.rubberband_available(self._state)))
        take = min(n_out, avail)
        out = np.zeros((n_out, 2), dtype=np.float32)
        if take > 0:
            ol = np.empty(take, dtype=np.float32)
            or_ = np.empty(take, dtype=np.float32)
            out_ptrs = ptr_arr_t(ol.ctypes.data_as(c_float_p), or_.ctypes.data_as(c_float_p))
            got = int(lib.rubberband_retrieve(self._state, out_ptrs, take))
            out[:got, 0] = ol[:got]
            out[:got, 1] = or_[:got]
            self._in_emitted += got / max(self._eff_ratio, 0.25)
        return out

    def close(self) -> None:
        if self._state and self._lib_ref:
            self._lib_ref.rubberband_delete(self._state)
            self._state = None


# ── Beat Loop Buffer (1/8..16 beats, float64 phase accumulator, 4 ms C1 seam) ─

class BeatLoopBuffer:
    """Beatgrid-locked transition loop buffer placed directly after the Time-Stretcher.

    - Captures exact `loop_beats` beats at the start of the loop window (plus a causal 4 ms
      continuation tail) and repeats with a float64 beat-phase accumulator (zero phase drift
      across 32..128+ repetitions, even at fractional or ramping BPMs) and a 4 ms C1
      raised-cosine seam micro-crossfade for zero clicks.
    - While repeating (`freeze_upstream=True`), stops pulling from the upstream Time-Stretcher
      so Deck B preserves its exact post-slice continuation in memory.
    - At t = 1.0:
        * Deck A (`fade_to_silence=True`): executes a 10 ms micro-fade to 0.0 and latches silent
          so Deck A's loop can NEVER bleed outside the transition window.
        * Deck B (`fade_to_silence=False` / `loop_beats=0`): releases without jumps directly into
          the saved post-slice continuation tail and resumes live Time-Stretcher audio seamlessly.
    """

    def __init__(self, rate: int = SAMPLE_RATE):
        self.rate = int(rate)
        self._fade_samples = max(64, int(round((LOOP_STOP_FADE_MS / 1000.0) * self.rate)))  # 480 @ 48kHz
        self._default_seam = max(32, int(round((LOOP_SEAM_MS / 1000.0) * self.rate)))       # 192 @ 48kHz (4.0 ms)
        self.reset()

    def reset(self) -> None:
        self._active = False
        self._beats = 0.0
        self._target_len = 0
        self._slice_len_f = 0.0
        self._slice_int = 0
        self._slice_locked = False
        self._seam_len = self._default_seam
        self._need_raw = 0
        self._filled = 0
        self._sample_count = 0
        self._rep_count = 0
        self._phase_beats = 0.0
        self._last_u_samp = 0.0
        self._freeze_upstream = False
        self._raw_buf = np.zeros((0, CHANNELS), dtype=np.float32)
        self._releasing = False
        self._rel_buf = np.zeros((0, CHANNELS), dtype=np.float32)
        self._rel_pos = 0
        self._stopping = False
        self._stop_to_silence = True
        self._stop_pos = 0
        self._latched_done = False

    def _interp_raw(self, pos_arr: np.ndarray) -> np.ndarray:
        if self._filled <= 0:
            return np.zeros((len(pos_arr), CHANNELS), dtype=np.float32)
        max_idx = self._filled - 1
        i0 = np.clip(np.floor(pos_arr).astype(np.int64), 0, max_idx)
        i1 = np.minimum(i0 + 1, max_idx)
        frac = np.clip(pos_arr - i0, 0.0, 1.0).astype(np.float32)[:, None]
        return self._raw_buf[i0] * (1.0 - frac) + self._raw_buf[i1] * frac

    def _eval_loop_at(self, u_samp: np.ndarray) -> np.ndarray:
        out = self._interp_raw(u_samp)
        seam = self._seam_len
        if seam > 4 and self._slice_len_f > seam * 1.5:
            mask = u_samp < float(seam)
            if np.any(mask):
                u_m = u_samp[mask]
                tail_cont = self._interp_raw(self._slice_len_f + u_m)
                w = (0.5 * (1.0 - np.cos(np.pi * ((u_m + 1.0) / (float(seam) + 1.0))))).astype(np.float32)[:, None]
                out[mask] = tail_cont * (1.0 - w) + out[mask] * w
        return out

    def _step_loop_samples(self, n: int, bpm_eff: float) -> np.ndarray:
        if n <= 0:
            return np.zeros((0, CHANNELS), dtype=np.float32)
        if not self._slice_locked or self._filled <= 0 or self._beats <= 0.0:
            return np.zeros((n, CHANNELS), dtype=np.float32)
        bpm_c = max(45.0, float(bpm_eff))
        d_beats = bpm_c / (60.0 * self.rate)
        b_vec = self._phase_beats + np.arange(n, dtype=np.float64) * d_beats
        u_beats = np.mod(b_vec, self._beats)
        u_samp = (u_beats / self._beats) * self._slice_len_f
        out = self._eval_loop_at(u_samp)

        new_phase = self._phase_beats + n * d_beats
        wraps = int(math.floor(new_phase / self._beats))
        if wraps > 0:
            self._rep_count += wraps
            new_phase -= wraps * self._beats
        self._phase_beats = new_phase
        self._sample_count += n
        self._last_u_samp = (self._phase_beats / self._beats) * self._slice_len_f
        return out

    def _append_raw(self, chunk: np.ndarray) -> None:
        m = len(chunk)
        if m <= 0:
            return
        if self._filled + m > len(self._raw_buf):
            grow = max(len(self._raw_buf) * 2, self._filled + m + 256)
            grown = np.zeros((grow, CHANNELS), dtype=np.float32)
            if self._filled > 0:
                grown[: self._filled] = self._raw_buf[: self._filled]
            self._raw_buf = grown
        self._raw_buf[self._filled: self._filled + m] = chunk
        self._filled += m

    def _arm_seamless_release(self, pull_live_fn: Callable[[int], np.ndarray]) -> bool:
        """Prepare zero-jump continuation from looped slice into saved post-slice tail + live audio."""
        if not self._slice_locked or self._rep_count == 0 and self._phase_beats < self._beats:
            # Never wrapped once -> every sample emitted so far was sequential live audio!
            rem_buffered = self._filled - self._sample_count
            if rem_buffered > 0:
                self._rel_buf = self._raw_buf[self._sample_count: self._filled].copy()
                self._rel_pos = 0
                self._releasing = True
                return True
            self.reset()
            return False

        if self._filled < self._need_raw:
            miss = self._need_raw - self._filled
            extra = pull_live_fn(miss)
            if len(extra) > 0:
                self._append_raw(extra)

        l_int = min(self._slice_int, max(0, self._filled - 1))
        rel_total = max(0, self._filled - l_int)
        if rel_total <= 0:
            self.reset()
            return False

        cont_tail = self._raw_buf[l_int: l_int + rel_total].copy()
        k_vec = np.arange(rel_total, dtype=np.float64)
        u0 = self._last_u_samp
        half_s = 0.5 * float(self._seam_len)
        if u0 <= half_s or u0 >= (self._slice_len_f - half_s):
            # Near beat wrap (standard t=1.0 exit after integer repetitions): continue unwrapped without re-wrapping!
            u_unwrapped = (self._slice_len_f + u0) if (u0 <= half_s) else u0
            loop_tail = self._interp_raw(u_unwrapped + k_vec)
        else:
            # Mid-slice exit (e.g. after mid-transition seek): crossfade from active loop phase into continuation tail
            u_mid = np.mod(u0 + k_vec, max(1.0, self._slice_len_f))
            loop_tail = self._eval_loop_at(u_mid)

        w = (0.5 * (1.0 - np.cos(np.pi * ((k_vec + 1.0) / (float(rel_total) + 1.0))))).astype(np.float32)[:, None]
        self._rel_buf = loop_tail * (1.0 - w) + cont_tail * w
        self._rel_pos = 0
        self._releasing = True
        self._stopping = False
        return True

    def trigger_stop_fade(self, fade_to_silence: bool = True) -> None:
        """Arm the 10 ms anti-bleed fade (Deck A) or seamless continuation release (Deck B)."""
        if self._latched_done or self._releasing:
            return
        if self._active and not self._stopping:
            self._stopping = True
            self._stop_to_silence = bool(fade_to_silence)
            self._stop_pos = 0

    def pull_process(
        self,
        n: int,
        pull_live_fn: Callable[[int], np.ndarray],
        loop_beats: float,
        bpm_eff: float,
        freeze_upstream: bool = True,
    ) -> np.ndarray:
        if n <= 0:
            return np.zeros((0, CHANNELS), dtype=np.float32)

        # Stay cleanly latched after t = 1.0 stop fade-to-silence so Deck A NEVER bleeds!
        if self._latched_done:
            if self._stop_to_silence:
                return np.zeros((n, CHANNELS), dtype=np.float32)
            return pull_live_fn(n)

        # Drain seamless post-loop continuation buffer into live upstream audio (Deck B at t = 1.0)
        if self._releasing:
            rem_rel = len(self._rel_buf) - self._rel_pos
            if rem_rel <= 0:
                self.reset()
                return pull_live_fn(n)
            take = min(n, rem_rel)
            part = self._rel_buf[self._rel_pos: self._rel_pos + take]
            self._rel_pos += take
            if take == n:
                if self._rel_pos >= len(self._rel_buf):
                    self.reset()
                return part
            self.reset()
            rest_live = pull_live_fn(n - take)
            out = np.zeros((n, CHANNELS), dtype=np.float32)
            out[:take] = part
            if len(rest_live) > 0:
                out[take: take + len(rest_live)] = rest_live[: n - take]
            return out

        # Handle active 10 ms micro-fade stop (or convert Deck B release to seamless continuation)
        if self._stopping:
            if not self._stop_to_silence and self._freeze_upstream:
                if self._arm_seamless_release(pull_live_fn):
                    return self.pull_process(n, pull_live_fn, 0.0, bpm_eff, freeze_upstream=freeze_upstream)
                return pull_live_fn(n)

            live_blk: np.ndarray | None = None
            if not self._stop_to_silence or not self._slice_locked:
                live_blk = pull_live_fn(n)
                if len(live_blk) < n:
                    pad = np.zeros((n, CHANNELS), dtype=np.float32)
                    if len(live_blk) > 0:
                        pad[: len(live_blk)] = live_blk
                    live_blk = pad

            if not self._slice_locked or self._filled <= 0:
                loop_blk = live_blk if live_blk is not None else np.zeros((n, CHANNELS), dtype=np.float32)
            else:
                loop_blk = self._step_loop_samples(n, bpm_eff)

            rem = self._fade_samples - self._stop_pos
            if rem <= 0:
                if self._stop_to_silence:
                    self._active = False
                    self._stopping = False
                    self._latched_done = True
                    return np.zeros((n, CHANNELS), dtype=np.float32)
                self.reset()
                return live_blk if live_blk is not None else pull_live_fn(n)

            take = min(n, rem)
            ramp = np.linspace(
                1.0 - self._stop_pos / float(self._fade_samples),
                1.0 - (self._stop_pos + take) / float(self._fade_samples),
                take,
                dtype=np.float32,
            )[:, None]
            out = np.zeros((n, CHANNELS), dtype=np.float32)
            if self._stop_to_silence:
                out[:take] = loop_blk[:take] * ramp
            else:
                assert live_blk is not None
                out[:take] = loop_blk[:take] * ramp + live_blk[:take] * (1.0 - ramp)
                if take < n:
                    out[take:] = live_blk[take:]
            self._stop_pos += take
            if self._stop_pos >= self._fade_samples:
                if self._stop_to_silence:
                    self._active = False
                    self._stopping = False
                    self._latched_done = True
                else:
                    self.reset()
            return out

        lb_val = float(loop_beats or 0.0)
        matched_beats = 0.0
        for allowed in (0.125, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0):
            if abs(lb_val - allowed) <= 1e-3:
                matched_beats = allowed
                break

        if matched_beats <= 0.0:
            if self._active:
                if self._freeze_upstream:
                    if self._arm_seamless_release(pull_live_fn):
                        return self.pull_process(n, pull_live_fn, 0.0, bpm_eff, freeze_upstream=freeze_upstream)
                    return pull_live_fn(n)
                self.trigger_stop_fade(fade_to_silence=False)
                return self.pull_process(n, pull_live_fn, 0.0, bpm_eff, freeze_upstream=False)
            return pull_live_fn(n)

        bpm_c = max(45.0, float(bpm_eff))
        beat_samples = (60.0 / bpm_c) * self.rate
        est_len_f = max(128.0, min(float(self.rate * 16), beat_samples * matched_beats))
        desired_len = int(round(est_len_f))

        if not self._active or abs(float(self._beats) - matched_beats) > 1e-4:
            self._active = True
            self._beats = matched_beats
            self._target_len = desired_len
            self._slice_len_f = est_len_f
            self._slice_int = desired_len
            self._slice_locked = False
            self._seam_len = min(self._default_seam, max(8, desired_len // 4))
            self._need_raw = int(math.ceil(est_len_f)) + self._seam_len + 4
            alloc_len = int(math.ceil(est_len_f * 1.25)) + self._seam_len + 16
            self._raw_buf = np.zeros((alloc_len, CHANNELS), dtype=np.float32)
            self._filled = 0
            self._sample_count = 0
            self._rep_count = 0
            self._phase_beats = 0.0
            self._last_u_samp = 0.0
            self._freeze_upstream = bool(freeze_upstream)

        d_beats = bpm_c / (60.0 * self.rate)

        # Fast path during initial N-beat slice capture (before first beat wrap)
        if not self._slice_locked:
            end_beats = self._phase_beats + n * d_beats
            if end_beats < matched_beats - 1e-12:
                live = pull_live_fn(n)
                if len(live) < n:
                    pad = np.zeros((n, CHANNELS), dtype=np.float32)
                    if len(live) > 0:
                        pad[: len(live)] = live
                    live = pad
                self._append_raw(live)
                self._sample_count += n
                self._phase_beats = end_beats
                self._last_u_samp = float(self._sample_count)
                return live

            # Exact sub-sample crossing where N beats completed (locks identical slice length on A & B!)
            k_cross_f = max(0.0, (matched_beats - self._phase_beats) / d_beats)
            exact_slice_f = max(128.0, min(float(self.rate * 16), float(self._sample_count) + k_cross_f))
            self._slice_len_f = exact_slice_f
            self._slice_int = int(round(exact_slice_f))
            self._seam_len = min(self._default_seam, max(8, self._slice_int // 4))
            self._need_raw = int(math.ceil(exact_slice_f)) + self._seam_len + 4
            self._slice_locked = True

        # Pull ONLY the remaining causal seam tail samples needed (then freeze upstream stretcher!)
        if not self._freeze_upstream:
            live_chunk = pull_live_fn(n)
            if self._filled < self._need_raw and len(live_chunk) > 0:
                take_raw = min(len(live_chunk), self._need_raw - self._filled)
                self._append_raw(live_chunk[:take_raw])
        elif self._filled < self._need_raw:
            rem_need = self._need_raw - self._filled
            live_chunk = pull_live_fn(rem_need)
            if len(live_chunk) > 0:
                self._append_raw(live_chunk)

        # Vectorized output generation across Repetition 0 tail (if crossing mid-block) & Repetition >= 1
        g_beats = (self._rep_count * matched_beats + self._phase_beats) + np.arange(n, dtype=np.float64) * d_beats
        u_beats = np.mod(g_beats, matched_beats)
        u_samp = (u_beats / matched_beats) * self._slice_len_f

        if self._rep_count == 0 and g_beats[0] < matched_beats:
            out = np.empty((n, CHANNELS), dtype=np.float32)
            rep0_mask = g_beats < matched_beats
            n_rep0 = int(np.sum(rep0_mask))
            s0 = self._sample_count
            avail0 = max(0, min(n_rep0, self._filled - s0))
            if avail0 > 0:
                out[:avail0] = self._raw_buf[s0: s0 + avail0]
            if avail0 < n_rep0:
                out[avail0:n_rep0] = 0.0
            if n_rep0 < n:
                out[n_rep0:] = self._eval_loop_at(u_samp[n_rep0:])
        else:
            out = self._eval_loop_at(u_samp)

        new_phase = self._phase_beats + n * d_beats
        wraps = int(math.floor(new_phase / matched_beats))
        if wraps > 0:
            self._rep_count += wraps
            new_phase -= wraps * matched_beats
        self._phase_beats = new_phase
        self._sample_count += n
        self._last_u_samp = (self._phase_beats / matched_beats) * self._slice_len_f
        return out

    def process(self, block: np.ndarray, loop_beats: float, bpm_eff: float) -> np.ndarray:
        n = len(block)
        if n == 0:
            return block
        return self.pull_process(n, lambda k: block[:k], loop_beats, bpm_eff, freeze_upstream=False)


# ── Per-Deck 3-Band Linkwitz-Riley Isolator EQ (250 / 2500 Hz, tau=5ms) ──────

class Isolator3Band:
    """True 4th-order Linkwitz-Riley (LR4) 3-band DJ Isolator EQ (250 Hz & 2500 Hz).

    Band gains are smoothed per-sample via vectorized ExpSmoother(tau=5 ms).
    Supports full kill (G=0.0, -inf dB) and subtle boost up to +6 dB (G~2.0).
    """

    def __init__(self, rate: int = SAMPLE_RATE, f_low: float = 250.0, f_high: float = 2500.0):
        nyq = rate * 0.5
        lp1 = signal.butter(2, f_low / nyq, btype="low", output="sos")
        hp1 = signal.butter(2, f_low / nyq, btype="high", output="sos")
        lp2 = signal.butter(2, f_high / nyq, btype="low", output="sos")
        hp2 = signal.butter(2, f_high / nyq, btype="high", output="sos")

        self._sos_low = np.ascontiguousarray(np.vstack([lp1, lp1]), dtype=np.float64)
        self._sos_mh = np.ascontiguousarray(np.vstack([hp1, hp1]), dtype=np.float64)
        self._sos_mid = np.ascontiguousarray(np.vstack([lp2, lp2]), dtype=np.float64)
        self._sos_high = np.ascontiguousarray(np.vstack([hp2, hp2]), dtype=np.float64)

        # Phase-matching 2nd-order allpass on the low band at f_high for flat magnitude sum
        w0 = 2.0 * math.pi * f_high / rate
        cos_w0 = math.cos(w0)
        alpha = math.sin(w0) / math.sqrt(2.0)
        a0 = 1.0 + alpha
        self._sos_ap = np.ascontiguousarray(
            np.array(
                [[(1.0 - alpha) / a0, (-2.0 * cos_w0) / a0, (1.0 + alpha) / a0,
                  1.0, (-2.0 * cos_w0) / a0, (1.0 - alpha) / a0]],
                dtype=np.float64,
            )
        )
        self._sm_low = ExpSmoother(0.005, rate, initial=1.0)
        self._sm_mid = ExpSmoother(0.005, rate, initial=1.0)
        self._sm_high = ExpSmoother(0.005, rate, initial=1.0)
        self.reset()

    def reset(self, initial_gains: tuple[float, float, float] = (1.0, 1.0, 1.0)) -> None:
        if _c_sosfilt is not None:
            self._zi_low = np.zeros((CHANNELS, self._sos_low.shape[0], 2), dtype=np.float64)
            self._zi_ap = np.zeros((CHANNELS, self._sos_ap.shape[0], 2), dtype=np.float64)
            self._zi_mh = np.zeros((CHANNELS, self._sos_mh.shape[0], 2), dtype=np.float64)
            self._zi_mid = np.zeros((CHANNELS, self._sos_mid.shape[0], 2), dtype=np.float64)
            self._zi_high = np.zeros((CHANNELS, self._sos_high.shape[0], 2), dtype=np.float64)
        else:
            self._zi_low = np.zeros((self._sos_low.shape[0], 2, 2), dtype=np.float64)
            self._zi_ap = np.zeros((self._sos_ap.shape[0], 2, 2), dtype=np.float64)
            self._zi_mh = np.zeros((self._sos_mh.shape[0], 2, 2), dtype=np.float64)
            self._zi_mid = np.zeros((self._sos_mid.shape[0], 2, 2), dtype=np.float64)
            self._zi_high = np.zeros((self._sos_high.shape[0], 2, 2), dtype=np.float64)
        self.set_smoother_state(initial_gains)

    def set_smoother_state(self, gains: tuple[float, float, float]) -> None:
        self._sm_low.reset(float(gains[0]))
        self._sm_mid.reset(float(gains[1]))
        self._sm_high.reset(float(gains[2]))

    def process(self, block: np.ndarray, target_gains: tuple[float, float, float]) -> np.ndarray:
        n = len(block)
        g_l = self._sm_low.step_scalar(float(target_gains[0]), n)
        g_m = self._sm_mid.step_scalar(float(target_gains[1]), n)
        g_h = self._sm_high.step_scalar(float(target_gains[2]), n)
        is_flat = (
            abs(self._sm_low.state - 1.0) < 1e-4 and abs(g_l[0] - 1.0) < 1e-4
            and abs(self._sm_mid.state - 1.0) < 1e-4 and abs(g_m[0] - 1.0) < 1e-4
            and abs(self._sm_high.state - 1.0) < 1e-4 and abs(g_h[0] - 1.0) < 1e-4
        )
        if _c_sosfilt is not None and block.ndim == 2 and block.shape[1] == CHANNELS:
            xt = np.ascontiguousarray(block.T, dtype=np.float64)
            low = xt.copy()
            _c_sosfilt(self._sos_low, low, self._zi_low)
            _c_sosfilt(self._sos_ap, low, self._zi_ap)
            mh = xt.copy()
            _c_sosfilt(self._sos_mh, mh, self._zi_mh)
            mid = mh.copy()
            _c_sosfilt(self._sos_mid, mid, self._zi_mid)
            high = mh
            _c_sosfilt(self._sos_high, high, self._zi_high)
            if is_flat:
                return (low + mid + high).T.astype(np.float32)
            return (low * g_l + mid * g_m + high * g_h).T.astype(np.float32)

        x = block.astype(np.float64, copy=False)
        low, self._zi_low = signal.sosfilt(self._sos_low, x, axis=0, zi=self._zi_low)
        low, self._zi_ap = signal.sosfilt(self._sos_ap, low, axis=0, zi=self._zi_ap)
        mh, self._zi_mh = signal.sosfilt(self._sos_mh, x, axis=0, zi=self._zi_mh)
        mid, self._zi_mid = signal.sosfilt(self._sos_mid, mh, axis=0, zi=self._zi_mid)
        high, self._zi_high = signal.sosfilt(self._sos_high, mh, axis=0, zi=self._zi_high)

        if is_flat:
            return (low + mid + high).astype(np.float32)

        return (low * g_l[:, None] + mid * g_m[:, None] + high * g_h[:, None]).astype(np.float32)


# ── Vectorized Cytomic TPT SVF Bipolar Filter (LPF <-> Bypass <-> HPF) ───────

class BipolarSVFFilter:
    """Exact Cytomic TPT (Topology-Preserving Transform) State-Variable Filter — 100% C-vectorized!

    Uses exact algebraic mapping between Cytomic physical integrator states (ic1eq, ic2eq)
    and SciPy C `lfilter` across 64-sample sub-blocks:
      - Zero Python per-sample loops!
      - Bit-for-bit equivalent (to ~1e-12) to sample-by-sample Cytomic TPT SVF!
      - Unconditionally stable under fast LPF <-> HPF zig-zags because physical states
        (ic1eq, ic2eq) are preserved across cutoff & Q changes!
    """

    def __init__(self, rate: int = SAMPLE_RATE):
        self.rate = int(rate)
        self._sm_d = ExpSmoother(0.005, rate, initial=0.0)     # 5 ms bipolar position smoother
        self._sm_wet = ExpSmoother(0.005, rate, initial=0.0)   # 5 ms clickless bypass crossfade
        self.reset()

    def reset(self, initial_y: float = 0.5) -> None:
        self._ic1eq = np.zeros(CHANNELS, dtype=np.float64)
        self._ic2eq = np.zeros(CHANNELS, dtype=np.float64)
        self.set_smoother_state(initial_y)

    def set_smoother_state(self, target_y: float) -> None:
        d0 = 2.0 * clamp(float(target_y), 0.0, 1.0) - 1.0
        wet0 = 0.0 if abs(d0) <= 0.02 + 1e-9 else clamp((abs(d0) - 0.02) / 0.06, 0.0, 1.0)
        self._sm_d.reset(d0)
        self._sm_wet.reset(wet0)

    def _run_svf_c(self, x: np.ndarray, freq: float, q: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """Run Cytomic TPT SVF on stereo block x (N, 2) entirely in compiled C via scipy.signal.lfilter.

        Returns (low, band, high) and updates physical integrator states (self._ic1eq, self._ic2eq).
        """
        fc = max(18.0, min(self.rate * 0.44, float(freq)))
        qv = max(0.5, min(6.0, float(q)))
        g = math.tan(math.pi * fc / self.rate)
        k = 1.0 / qv
        a1 = 1.0 / (1.0 + g * (g + k))
        a2 = g * a1
        a3 = g * a2

        # Exact denominator & numerators of TPT SVF transfer functions
        a_den = np.array([1.0, -2.0 * (1.0 - g * g) * a1, (1.0 - g * k + g * g) * a1], dtype=np.float64)
        b_lpf = np.array([a3, 2.0 * a3, a3], dtype=np.float64)
        b_bpf = np.array([a2, 0.0, -a2], dtype=np.float64)

        # Exact 2-step zero-input response from physical states (ic1eq, ic2eq) -> lfilter zi
        s1_0 = self._ic1eq
        s2_0 = self._ic2eq
        v3_0 = -s2_0
        v1_0 = a1 * s1_0 + a2 * v3_0
        v2_0 = s2_0 + a2 * s1_0 + a3 * v3_0
        s1_1 = 2.0 * v1_0 - s1_0
        s2_1 = 2.0 * v2_0 - s2_0
        v3_1 = -s2_1
        v1_1 = a1 * s1_1 + a2 * v3_1
        v2_1 = s2_1 + a2 * s1_1 + a3 * v3_1

        a1_den = a_den[1]
        zi_lpf = np.vstack([v2_0, v2_1 + a1_den * v2_0])
        zi_bpf = np.vstack([v1_0, v1_1 + a1_den * v1_0])

        v2, _ = signal.lfilter(b_lpf, a_den, x, axis=0, zi=zi_lpf)
        v1, _ = signal.lfilter(b_bpf, a_den, x, axis=0, zi=zi_bpf)
        high = x - k * v1 - v2

        # Exact algebraic recovery of end-of-block physical Cytomic TPT integrator states!
        # Proof: v2 = ic2eq + g*v1 -> ic2eq_new = 2*v2 - ic2eq = v2 + g*v1
        #        v1 = ic1eq + g*high -> ic1eq_new = 2*v1 - ic1eq = v1 + g*high
        self._ic1eq = v1[-1] + g * high[-1]
        self._ic2eq = v2[-1] + g * v1[-1]
        return v2, v1, high

    def process_bipolar(self, block: np.ndarray, target_y: float) -> np.ndarray:
        """Process stereo block with normalized bipolar filter Y in [0.0, 1.0].

        - d = 2*Y - 1 in [-1, +1], smoothed with tau = 5 ms
        - |d| <= 0.02 -> bypass (wet = 0.0)
        - wet = clamp((|d| - 0.02) / 0.06, 0.0, 1.0)
        - d < -0.02 -> LPF: f = 20000 * (120 / 20000)^|d|
        - d > +0.02 -> HPF: f = 20 * (6500 / 20)^d
        - Q = 0.707 + 1.5 * sin(pi * |d|)
        """
        n = len(block)
        if n == 0:
            return block

        d_target = 2.0 * clamp(float(target_y), 0.0, 1.0) - 1.0
        d_vec = self._sm_d.step_scalar(d_target, n)
        d_mid = float(d_vec[n // 2])
        ad_mid = abs(d_mid)

        wet_target = 0.0 if ad_mid <= 0.02 + 1e-9 else clamp((ad_mid - 0.02) / 0.06, 0.0, 1.0)
        wet_vec = self._sm_wet.step_scalar(wet_target, n)

        if float(np.max(wet_vec)) < 1e-4:
            # Fully bypassed: gently bleed state to zero to stay silent on next engage
            self._ic1eq *= 0.25
            self._ic2eq *= 0.25
            return block

        x = block.astype(np.float64, copy=False)
        mode, freq, q, _ = filter_norm_to_params(0.5 * (d_mid + 1.0))
        if mode == "none":
            # Wet is fading out across the deadzone: keep neutral wideband state
            mode = "lpf" if d_mid <= 0.0 else "hpf"
            freq = 19500.0 if mode == "lpf" else 22.0
            q = 0.707
        elif mode == "hpf":
            # Extend live HPF sweep ceiling to ~7.8 kHz to match Spotify Rise spectral sweep
            # while keeping exact bypass at Y=0.50 (|d|<=0.02) and filter_norm_to_params() contract intact.
            freq = 20.0 * ((7800.0 / 20.0) ** ad_mid)

        low, _band, high = self._run_svf_c(x, freq, q)
        filtered = low if mode == "lpf" else high
        w = wet_vec[:, None]
        return (x * (1.0 - w) + filtered * w).astype(np.float32)

    def process(self, block: np.ndarray, mode: str, freq: float, q: float, wet: float) -> np.ndarray:
        """Direct mode/freq/q/wet entry point (used by tests and standalone filter checks)."""
        n = len(block)
        if n == 0:
            return block
        wet_c = clamp(float(wet), 0.0, 1.0)
        wet_vec = self._sm_wet.step_scalar(0.0 if mode == "none" else wet_c, n)
        if mode == "none" or float(np.max(wet_vec)) < 1e-4:
            self._ic1eq *= 0.25
            self._ic2eq *= 0.25
            return block
        x = block.astype(np.float64, copy=False)
        low, band, high = self._run_svf_c(x, freq, q)
        if mode == "lpf":
            filtered = low
        elif mode == "bpf":
            filtered = band
        else:
            filtered = high
        w = wet_vec[:, None]
        return (x * (1.0 - w) + filtered * w).astype(np.float32)


# Backwards-compatible alias for tests importing ResonantFilter
ResonantFilter = BipolarSVFFilter


# ── Tempo-Synced Send FX Unit (Reverb, Echo, Flanger, Noise Sweep + Live Pads) ──

class SpecialFXUnit:
    """Vectorized per-deck Send FX & Live DJ Pad processor (zero Python per-sample loops)."""

    def __init__(self, rate: int = SAMPLE_RATE, noise_seed: int = 2026):
        self.rate = rate
        # Echo delay line (2.5 s stereo ring, supports dynamic BPM(t) glide via linear fractional read)
        self._echo_len = int(rate * 2.5)
        self._echo_buf = np.zeros((self._echo_len, 2), dtype=np.float32)
        self._echo_pos = 0
        self._echo_tail_energy = 0.0
        self._echo_lp_sos = signal.butter(2, 2500.0 / (rate * 0.5), btype="low", output="sos")
        self._echo_lp_zi = np.zeros((self._echo_lp_sos.shape[0], 2, 2), dtype=np.float64)
        self._delay_lp_sos = signal.butter(1, 7800.0 / (rate * 0.5), btype="low", output="sos")
        self._delay_lp_zi = np.zeros((self._delay_lp_sos.shape[0], 2, 2), dtype=np.float64)
        self._echo_delay_sm = ExpSmoother(0.025, rate, initial=0.375 * rate)
        self._last_echo_sub = 0.75
        self._last_echo_clean = False

        # Reverb: 4 stereo Schroeder comb tanks (delays > 1400 >> SUB_BLOCK=64 -> 100% vectorized)
        # with batched 8-channel in-loop HF damping LPF + warm wet-bus LPF (calibrated to Spotify Mix)
        self._comb_delays_l = (1429, 1783, 1973, 2111)
        self._comb_delays_r = (1453, 1801, 1999, 2137)
        self._comb_bufs_l = [np.zeros(d, dtype=np.float32) for d in self._comb_delays_l]
        self._comb_bufs_r = [np.zeros(d, dtype=np.float32) for d in self._comb_delays_r]
        self._comb_pos_l = [0] * 4
        self._comb_pos_r = [0] * 4
        self._rev_comb_lp_sos = signal.butter(1, 4200.0 / (rate * 0.5), btype="low", output="sos")
        self._rev_comb_zi = np.zeros((self._rev_comb_lp_sos.shape[0], 2, 8), dtype=np.float64)
        self._rev_out_lp_sos = signal.butter(1, 3600.0 / (rate * 0.5), btype="low", output="sos")
        self._rev_out_lp_zi = np.zeros((self._rev_out_lp_sos.shape[0], 2, 2), dtype=np.float64)
        self._rev_tail_energy = 0.0

        # Flanger (2048-sample stereo delay ring)
        self._flg_len = 2048
        self._flg_buf = np.zeros((self._flg_len, 2), dtype=np.float32)
        self._flg_pos = 0
        self._flg_phase = 0.0

        # Noise Sweep / Noise Out End riser (deterministic fast RNG + dedicated Cytomic SVF + 5 ms smoother)
        self._noise_rng = np.random.default_rng(noise_seed)
        self._noise_svf = BipolarSVFFilter(rate)
        self._noise_sm = ExpSmoother(0.005, rate, initial=0.0)
        self._noise_out_mode = False

        # BPM-synced Volume Pump / Sube y Baja (1/8, 1/16, 1 beat + inverted 180-deg counter-phase variants)
        self._pump_phase = 0.0
        self._pump_depth_sm = ExpSmoother(0.004, rate, initial=0.0)
        self._last_pump_div = 0.5
        self._last_pump_inv = False

        # Cut-End dry gate state (true pre-fader/post-gate wet tail on reverb_cut_end & echo_*_cut_end!)
        self._cut_end_armed = False
        self._cut_end_triggered = False
        self._cut_end_gate_sm = ExpSmoother(0.004, rate, initial=1.0)

        # Capture ring buffer for Live DJ Deck pads & automated Roll / Vinyl Brake
        self._cap_len = rate * 2
        self._cap_buf = np.zeros((self._cap_len, 2), dtype=np.float32)
        self._cap_pos = 0

        self._roll_active = False
        self._roll_div = 0.0
        self._roll_slice = np.zeros((0, 2), dtype=np.float32)
        self._roll_target_len = 0
        self._roll_filled = 0
        self._roll_cursor = 0

        self._brake_active = False
        self._brake_buf = np.zeros((0, 2), dtype=np.float32)
        self._brake_cursor = 0.0
        self._brake_elapsed_samples = 0
        self.extra = ExtraFX(rate, noise_seed)

    def reset(self) -> None:
        self._echo_buf.fill(0.0)
        self._echo_pos = 0
        self._echo_tail_energy = 0.0
        self._echo_lp_zi.fill(0.0)
        self._delay_lp_zi.fill(0.0)
        self._echo_delay_sm.reset(0.375 * self.rate)
        self._last_echo_sub = 0.75
        self._last_echo_clean = False
        for b in self._comb_bufs_l:
            b.fill(0.0)
        for b in self._comb_bufs_r:
            b.fill(0.0)
        self._comb_pos_l = [0] * 4
        self._comb_pos_r = [0] * 4
        self._rev_comb_zi.fill(0.0)
        self._rev_out_lp_zi.fill(0.0)
        self._rev_tail_energy = 0.0
        self._flg_buf.fill(0.0)
        self._flg_pos = 0
        self._flg_phase = 0.0
        self._noise_svf.reset()
        self._noise_sm.reset(0.0)
        self._noise_out_mode = False
        self._pump_phase = 0.0
        self._pump_depth_sm.reset(0.0)
        self._last_pump_div = 0.5
        self._last_pump_inv = False
        self._cut_end_armed = False
        self._cut_end_triggered = False
        self._cut_end_gate_sm.reset(1.0)
        self._cap_buf.fill(0.0)
        self._cap_pos = 0
        self._roll_active = False
        self._roll_div = 0.0
        self._roll_target_len = 0
        self._roll_filled = 0
        self._roll_cursor = 0
        self._brake_active = False
        self._brake_cursor = 0.0
        self._brake_elapsed_samples = 0
        self.extra.reset()

    @property
    def tail_active(self) -> bool:
        return self._echo_tail_energy > 1e-4 or self._rev_tail_energy > 1e-4 or self.extra.tail_active

    def has_active_state(self) -> bool:
        """True when any internal wet tail, smoother, roll, or brake state is still active."""
        return (
            self.tail_active
            or self._noise_sm.state > 1e-4
            or self._pump_depth_sm.state > 1e-4
            or self._cut_end_gate_sm.state < 0.999
            or self._roll_active
            or self._brake_active
        )

    def _push_capture(self, block: np.ndarray) -> None:
        n = len(block)
        end = self._cap_pos + n
        if end <= self._cap_len:
            self._cap_buf[self._cap_pos:end] = block
        else:
            first = self._cap_len - self._cap_pos
            self._cap_buf[self._cap_pos:] = block[:first]
            self._cap_buf[: n - first] = block[first:]
        self._cap_pos = end % self._cap_len

    def _read_recent_capture(self, n_samples: int) -> np.ndarray:
        n = max(64, min(self._cap_len - 1, int(n_samples)))
        start = (self._cap_pos - n) % self._cap_len
        if start + n <= self._cap_len:
            return self._cap_buf[start: start + n].copy()
        first = self._cap_len - start
        return np.vstack([self._cap_buf[start:], self._cap_buf[: n - first]])

    def _process_echo(
        self,
        block: np.ndarray,
        bpm: float,
        wet: float,
        subdivision: float = 0.75,
        clean_delay: bool = False,
        send_source: np.ndarray | None = None,
    ) -> tuple[np.ndarray, np.ndarray]:
        """Tempo-synced ping-pong dub echo / stereo delay: delay_ms = (60000 / BPM(t)) * subdivision.

        Returns (dry_plus_wet, wet_return_only) so pre-fader / post-cut tails ring out cleanly!
        """
        n = len(block)
        sub = clamp(float(subdivision or 0.75), 0.125, 2.0)
        delay_ms = (60000.0 / max(45.0, float(bpm))) * sub
        target_delay = clamp((delay_ms / 1000.0) * self.rate, float(n + 16), float(self._echo_len - n - 32))
        delay_vec = self._echo_delay_sm.step_scalar(target_delay, n)

        base_idx = (np.arange(n, dtype=np.float64) + self._echo_pos - delay_vec) % self._echo_len
        i0 = base_idx.astype(np.int32)
        i1 = (i0 + 1) % self._echo_len
        frac = (base_idx - i0).astype(np.float32)[:, None]
        delayed = self._echo_buf[i0] * (1.0 - frac) + self._echo_buf[i1] * frac

        if clean_delay:
            damped, self._delay_lp_zi = signal.sosfilt(
                self._delay_lp_sos, delayed.astype(np.float64), axis=0, zi=self._delay_lp_zi
            )
            damped = damped.astype(np.float32)
            fb = 0.48 if wet > 0.01 else 0.42
            fb_sig = damped * np.float32(fb)
        else:
            damped, self._echo_lp_zi = signal.sosfilt(
                self._echo_lp_sos, delayed.astype(np.float64), axis=0, zi=self._echo_lp_zi
            )
            damped = damped.astype(np.float32)
            fb = 0.65 if wet > 0.01 else 0.63
            fb_sig = np.empty_like(damped)
            fb_sig[:, 0] = damped[:, 1] * fb
            fb_sig[:, 1] = damped[:, 0] * fb

        send_level = clamp(wet, 0.0, 1.0)
        src = block if send_source is None else send_source
        write_sig = src * np.float32(send_level) + fb_sig
        w_idx = (np.arange(n) + self._echo_pos) % self._echo_len
        self._echo_buf[w_idx] = write_sig
        self._echo_pos = (self._echo_pos + n) % self._echo_len

        self._echo_tail_energy = float(np.max(np.abs(damped)))
        ret_gain = 0.85 if (wet > 0.01 or self._echo_tail_energy > 1e-4) else 0.0
        wet_out = damped * np.float32(ret_gain)
        return block + wet_out, wet_out

    @staticmethod
    def _filter_taps(sos, block, state):
        # Same fast path as the isolator. Keep state in scipy's public layout
        # so either implementation can continue from the previous block.
        if _c_sosfilt is None:
            return signal.sosfilt(sos, block, axis=0, zi=state)
        channels = np.array(block.T, dtype=np.float64, order="C", copy=True)
        zi = np.ascontiguousarray(state.transpose(2, 0, 1))
        _c_sosfilt(sos, channels, zi)
        return channels.T, zi.transpose(1, 2, 0)

    def _process_reverb(
        self,
        block: np.ndarray,
        amount: float,
        return_separate: bool = False,
        send_source: np.ndarray | None = None,
        long_tail: bool = False,
    ) -> np.ndarray | tuple[np.ndarray, np.ndarray]:
        n = len(block)
        if long_tail:
            fb = 0.946 if amount > 0.01 else 0.944
        else:
            fb = 0.905 if amount > 0.01 else 0.885
        send = np.float32(clamp(amount, 0.0, 1.0))
        src = block if send_source is None else send_source
        inp_l = src[:, 0] * send
        inp_r = src[:, 1] * send

        arange_n = np.arange(n)
        raw_taps = np.empty((n, 8), dtype=np.float64)
        idxs_l = []
        idxs_r = []
        for i in range(4):
            idx_l = (arange_n + self._comb_pos_l[i]) % self._comb_delays_l[i]
            idx_r = (arange_n + self._comb_pos_r[i]) % self._comb_delays_r[i]
            idxs_l.append(idx_l)
            idxs_r.append(idx_r)
            raw_taps[:, i] = self._comb_bufs_l[i][idx_l]
            raw_taps[:, 4 + i] = self._comb_bufs_r[i][idx_r]

        # Single batched C sosfilt across all 8 comb lines (zero Python loop filter overhead!)
        damped_all, self._rev_comb_zi = self._filter_taps(
            self._rev_comb_lp_sos, raw_taps, self._rev_comb_zi
        )
        damped_f32 = damped_all.astype(np.float32)

        for i in range(4):
            self._comb_bufs_l[i][idxs_l[i]] = inp_l + damped_f32[:, i] * fb
            self._comb_pos_l[i] = (self._comb_pos_l[i] + n) % self._comb_delays_l[i]
            self._comb_bufs_r[i][idxs_r[i]] = inp_r + damped_f32[:, 4 + i] * fb
            self._comb_pos_r[i] = (self._comb_pos_r[i] + n) % self._comb_delays_r[i]

        wet_l = np.sum(raw_taps[:, :4], axis=1)
        wet_r = np.sum(raw_taps[:, 4:], axis=1)
        wet = np.column_stack([wet_l, wet_r]) * (0.22 if long_tail else 0.21)
        wet_f, self._rev_out_lp_zi = self._filter_taps(
            self._rev_out_lp_sos, wet, self._rev_out_lp_zi
        )
        wet = wet_f.astype(np.float32)
        self._rev_tail_energy = float(np.max(np.abs(wet)))
        dry = 1.0 - clamp(amount, 0.0, 1.0) * 0.35
        dry_part = block * np.float32(dry)
        if return_separate:
            return dry_part, wet
        return dry_part + wet

    def _process_flanger(self, block: np.ndarray, bpm: float, amount: float) -> np.ndarray:
        n = len(block)
        lfo_hz = float(bpm) / (60.0 * 8.0)
        phases = self._flg_phase + (2.0 * math.pi * lfo_hz / self.rate) * np.arange(n, dtype=np.float64)
        self._flg_phase = float((phases[-1] + 2.0 * math.pi * lfo_hz / self.rate) % (2.0 * math.pi))

        d_l = 160.0 + 130.0 * np.sin(phases)
        d_r = 160.0 + 130.0 * np.sin(phases + math.pi * 0.5)

        w_idx = (np.arange(n) + self._flg_pos) % self._flg_len
        r_l = (w_idx - d_l) % self._flg_len
        r_r = (w_idx - d_r) % self._flg_len

        i0_l = r_l.astype(np.int32)
        f_l = (r_l - i0_l).astype(np.float32)
        del_l = self._flg_buf[i0_l, 0] * (1.0 - f_l) + self._flg_buf[(i0_l + 1) % self._flg_len, 0] * f_l

        i0_r = r_r.astype(np.int32)
        f_r = (r_r - i0_r).astype(np.float32)
        del_r = self._flg_buf[i0_r, 1] * (1.0 - f_r) + self._flg_buf[(i0_r + 1) % self._flg_len, 1] * f_r

        delayed = np.column_stack([del_l, del_r])
        self._flg_buf[w_idx] = block + delayed * np.float32(0.46)
        self._flg_pos = (self._flg_pos + n) % self._flg_len
        amt = clamp(amount, 0.0, 1.0)
        return (block * np.float32(1.0 - 0.35 * amt) + delayed * np.float32(0.65 * amt)).astype(np.float32)

    def _process_noise_sweep(self, block: np.ndarray, amount: float, out_end_mode: bool = False) -> np.ndarray:
        """Vectorized resonant stereo noise sweep riser / outro white-noise whoosh shaped by fx_wet."""
        n = len(block)
        env = self._noise_sm.step_scalar(clamp(amount, 0.0, 1.0), n)
        if float(np.max(env)) < 1e-4:
            return block
        raw = self._noise_rng.uniform(-1.0, 1.0, size=(n, CHANNELS)).astype(np.float32)
        e_mid = float(env[n // 2])
        if out_end_mode:
            # Controlled white-noise out-end sweep (bright rising HPF/BPF whoosh toward track close)
            freq = 620.0 * ((9200.0 / 620.0) ** e_mid)
            q = 1.15 + 1.6 * math.sin(math.pi * e_mid)
            shaped = self._noise_svf.process(raw, "bpf", freq, q, 1.0)
            return block + shaped * (env * 0.34).astype(np.float32)[:, None]
        # Band-pass sweep from 320 Hz up to 7800 Hz with musical resonance
        freq = 320.0 * ((7800.0 / 320.0) ** e_mid)
        q = 1.4 + 1.8 * math.sin(math.pi * e_mid)
        shaped = self._noise_svf.process(raw, "bpf", freq, q, 1.0)
        return block + shaped * (env * 0.28).astype(np.float32)[:, None]

    def _process_volume_pump(
        self,
        block: np.ndarray,
        bpm: float,
        amount: float,
        div_beats: float,
        inverted: bool = False,
        beat_phase: float | None = None,
    ) -> np.ndarray:
        """BPM-synced rhythmic Volume Pump / Sube y Baja (1/16, 1/8=1/2 beat, 1 beat, normal or 180-deg inverted)
        locked to shared beat_phase with C-inf anti-click ramps."""
        n = len(block)
        depth_vec = self._pump_depth_sm.step_scalar(clamp(amount, 0.0, 1.0), n)
        if float(np.max(depth_vec)) < 1e-4:
            return block
        div_c = max(0.0625, float(div_beats))
        cycle_hz = (max(45.0, float(bpm)) / 60.0) / div_c
        phase_inc = cycle_hz / float(self.rate)
        if beat_phase is not None:
            start_phase = (float(beat_phase) / div_c) % 1.0
        else:
            start_phase = self._pump_phase
        phases = start_phase + phase_inc * np.arange(n, dtype=np.float64)
        self._pump_phase = float((phases[-1] + phase_inc) % 1.0)
        # Punchy soft-square rhythmic gate locked to beat grid (0.0 .. 1.0, zero clicks!).
        # Inverted mode shifts by exactly +0.5 cycle (180 deg) so pulse_normal + pulse_inv == 1.0 everywhere!
        shift = 0.5 if inverted else 0.0
        pulse = 0.5 * (1.0 + np.tanh(3.2 * np.cos(2.0 * math.pi * (phases + shift))))
        gain = (1.0 - depth_vec * (1.0 - pulse)).astype(np.float32)[:, None]
        return block * gain

    def _process_beat_roll(self, block: np.ndarray, bpm: float, amount: float, div: float) -> np.ndarray:
        n = len(block)
        if amount <= 0.01 or div <= 0.0:
            self._roll_active = False
            self._roll_div = 0.0
            self._roll_filled = 0
            return block

        beat_samp = int(round((60.0 / max(50.0, float(bpm))) * self.rate))
        loop_len = max(256, min(self._cap_len - 256, int(round(beat_samp * div))))

        if not self._roll_active:
            self._roll_slice = np.zeros((loop_len, 2), dtype=np.float32)
            self._roll_target_len = loop_len
            self._roll_filled = 0
            self._roll_cursor = 0
            self._roll_div = div
            self._roll_active = True
        elif abs(div - self._roll_div) > 1e-3:
            self._roll_div = div
            self._roll_target_len = loop_len
            if self._roll_filled >= loop_len:
                sl = self._roll_slice[:loop_len].copy()
                seam = min(48, len(sl) // 4)
                if seam > 4:
                    fade = np.linspace(0.0, 1.0, seam, dtype=np.float32)[:, None]
                    sl[-seam:] = sl[-seam:] * (1.0 - fade) + sl[:seam] * fade
                self._roll_slice = sl
                self._roll_filled = loop_len
                self._roll_cursor %= loop_len
            else:
                new_sl = np.zeros((loop_len, 2), dtype=np.float32)
                take = min(self._roll_filled, loop_len)
                if take > 0:
                    new_sl[:take] = self._roll_slice[:take]
                self._roll_slice = new_sl
                self._roll_filled = take

        if self._roll_filled < self._roll_target_len:
            rem = self._roll_target_len - self._roll_filled
            take = min(n, rem)
            self._roll_slice[self._roll_filled: self._roll_filled + take] = block[:take]
            self._roll_filled += take
            if self._roll_filled >= self._roll_target_len:
                seam = min(48, self._roll_target_len // 4)
                if seam > 4:
                    fade = np.linspace(0.0, 1.0, seam, dtype=np.float32)[:, None]
                    self._roll_slice[-seam:] = self._roll_slice[-seam:] * (1.0 - fade) + self._roll_slice[:seam] * fade
                self._roll_cursor = 0
            return block

        L = self._roll_target_len
        if L == 0:
            return block
        idxs = (np.arange(n) + self._roll_cursor) % L
        rolled = self._roll_slice[idxs]
        self._roll_cursor = (self._roll_cursor + n) % L
        return block * np.float32(1.0 - amount) + rolled * np.float32(amount)

    def _process_vinyl_brake(self, block: np.ndarray, amount: float, brake_prog: float | None) -> np.ndarray:
        n = len(block)
        if amount <= 0.01:
            self._brake_active = False
            self._brake_elapsed_samples = 0
            return block

        if not self._brake_active:
            hist = self._read_recent_capture(int(self.rate * 0.65))
            self._brake_buf = np.vstack([hist, block])
            self._brake_cursor = float(len(hist))
            self._brake_elapsed_samples = 0
            self._brake_active = True
        else:
            if len(self._brake_buf) < self.rate * 3:
                self._brake_buf = np.vstack([self._brake_buf, block])

        if brake_prog is None:
            prog = clamp(self._brake_elapsed_samples / (0.85 * float(self.rate)), 0.0, 1.0)
            self._brake_elapsed_samples += n
        else:
            prog = clamp(float(brake_prog), 0.0, 1.0)

        speed = max(0.0, (1.0 - prog) ** 1.65)
        positions = self._brake_cursor + np.arange(n, dtype=np.float64) * speed
        self._brake_cursor = float(positions[-1] + speed)

        max_i = len(self._brake_buf) - 1
        if max_i <= 1:
            return block * np.float32(speed)
        pos_c = np.clip(positions, 0.0, float(max_i - 1))
        idx0 = pos_c.astype(np.int32)
        frac = (pos_c - idx0).astype(np.float32)[:, None]
        braked = self._brake_buf[idx0] * (1.0 - frac) + self._brake_buf[idx0 + 1] * frac
        amp = min(1.0, speed * 5.0)
        return (block * np.float32(1.0 - amount) + braked * np.float32(amount * amp)).astype(np.float32)

    def process(
        self,
        block: np.ndarray,
        fx_name: str,
        amount: float,
        param: float,
        bpm: float,
        return_echo_tail_separate: bool = False,
        return_wet_separate: bool = False,
        send_gate_vec: np.ndarray | None = None,
        auto_brake_timing: bool = False,
        beat_phase: float | None = None,
    ) -> np.ndarray | tuple[np.ndarray, np.ndarray]:
        self._push_capture(block)
        out = block
        wet_bus = np.zeros_like(block)
        name = str(fx_name or "none").lower()
        split_wet = bool(return_echo_tail_separate or return_wet_separate)

        is_cut_end = name in ("reverb_cut_end", "echo_12_cut_end", "echo_34_cut_end", "echo_1_cut_end")
        if is_cut_end:
            if amount > 0.12:
                self._cut_end_armed = True
                self._cut_end_triggered = False
            elif self._cut_end_armed and amount <= 0.05:
                self._cut_end_triggered = True
        else:
            self._cut_end_armed = False
            self._cut_end_triggered = False

        # Beat Roll (Live DJ Pad or automated Send FX: roll_14 / roll_18)
        if name in ("beat_roll", "roll_14", "roll_18", "roll_build") and amount > 0.01:
            div = 0.25 if name == "roll_14" else (0.125 if name == "roll_18" else param)
            if name == "roll_build":
                # The curve sets the speed: half a beat, then twice as fast at every step.
                div = 0.5 if amount < 0.4 else 0.25 if amount < 0.65 else 0.125 if amount < 0.88 else 0.0625
                amount = 1.0
            out = self._process_beat_roll(out, bpm, amount, div)
        else:
            self._roll_active = False

        # Vinyl Brake (Live DJ Pad with explicit progress, or automated Send FX with deterministic 0.85s stop)
        if name == "vinyl_brake" and amount > 0.01:
            prog_arg = None if auto_brake_timing else param
            out = self._process_vinyl_brake(out, amount, prog_arg)
        else:
            self._brake_active = False
            self._brake_elapsed_samples = 0

        # BPM-synced Volume Pump / Sube y Baja (1/8=1/2 beat, 1/16, 1 beat + 180-deg counter-phase inverted variants)
        if name in ("volume_pump_18", "volume_pump_116", "volume_pump_1", "volume_pump_12_inv", "volume_pump_1_inv") and amount > 0.01:
            if name == "volume_pump_116":
                pump_div, pump_inv = 0.25, False
            elif name == "volume_pump_1":
                pump_div, pump_inv = 1.0, False
            elif name == "volume_pump_12_inv":
                pump_div, pump_inv = 0.5, True
            elif name == "volume_pump_1_inv":
                pump_div, pump_inv = 1.0, True
            else:
                pump_div, pump_inv = 0.5, False
            self._last_pump_div = pump_div
            self._last_pump_inv = pump_inv
            out = self._process_volume_pump(out, bpm, amount, pump_div, inverted=pump_inv, beat_phase=beat_phase)
        elif self._pump_depth_sm.state > 1e-4:
            out = self._process_volume_pump(
                out, bpm, 0.0, self._last_pump_div, inverted=self._last_pump_inv, beat_phase=beat_phase
            )

        if name == "flanger" and amount > 0.01:
            out = self._process_flanger(out, bpm, amount)

        if name in ("noise_sweep", "noise_out_end") and amount > 0.01:
            self._noise_out_mode = (name == "noise_out_end")
            out = self._process_noise_sweep(out, amount, out_end_mode=self._noise_out_mode)
        elif self._noise_sm.state > 1e-4:
            out = self._process_noise_sweep(out, 0.0, out_end_mode=self._noise_out_mode)

        if name in EXTRA_FX or self.extra._name != "none" or self.extra.tail_active:
            out, sound = self.extra.process(name, out, amount, bpm, beat_phase, self._read_recent_capture)
            if sound is not None:
                if split_wet:
                    wet_bus = wet_bus + sound
                else:
                    out = out + sound

        # Compute pre-fader / post-gate send source for wet tanks (so dry cut stops feeding tank cleanly!)
        cut_gate_target = 0.0 if self._cut_end_triggered else 1.0
        cut_gate_vec = self._cut_end_gate_sm.step_scalar(cut_gate_target, len(block)).astype(np.float32)[:, None]
        if is_cut_end:
            if send_gate_vec is not None:
                send_src = out * (send_gate_vec * cut_gate_vec)
            else:
                send_src = out * cut_gate_vec
        else:
            send_src = out

        # Echo / Delay family (ping-pong dub echo & clean stereo delay 1/2, 3/4 or 1 beat)
        is_echo_fx = name in (
            "echo", "echo_out",
            "echo_12_cut_end", "echo_12_out_end",
            "echo_34_cut_end", "echo_34_out_end",
            "echo_1_cut_end", "echo_1_out_end",
            "delay_12", "delay_34",
        )
        if is_echo_fx and amount > 0.01:
            if name in ("echo_12_cut_end", "echo_12_out_end", "delay_12"):
                sub = 0.5
            elif name in ("echo_34_cut_end", "echo_34_out_end", "delay_34"):
                sub = 0.75
            elif name in ("echo_1_cut_end", "echo_1_out_end"):
                sub = 1.0
            else:
                sub = param if (name == "echo" and param > 0.05) else 0.75
            clean_del = name in ("delay_12", "delay_34")
            self._last_echo_sub = sub
            self._last_echo_clean = clean_del
            mixed_echo, echo_tail = self._process_echo(
                out, bpm, amount, sub, clean_delay=clean_del, send_source=send_src
            )
            if split_wet:
                wet_bus = wet_bus + echo_tail
            else:
                out = mixed_echo
        elif self._echo_tail_energy > 1e-4:
            mixed_echo, echo_tail = self._process_echo(
                out, bpm, 0.0, self._last_echo_sub, clean_delay=self._last_echo_clean, send_source=send_src
            )
            if split_wet:
                wet_bus = wet_bus + echo_tail
            else:
                out = mixed_echo

        # Reverb family (standard, out center, cut end with true post-cut wet tail, out end)
        is_rev_fx = name in ("reverb", "reverb_wash", "reverb_out_center", "reverb_cut_end", "reverb_out_end")
        long_rev = name in ("reverb_cut_end", "reverb_out_end")
        if is_rev_fx and amount > 0.01:
            if split_wet:
                dry_r, rev_wet = self._process_reverb(
                    out, amount, return_separate=True, send_source=send_src, long_tail=long_rev
                )
                out = dry_r
                wet_bus = wet_bus + rev_wet
            else:
                out = self._process_reverb(out, amount, return_separate=False, send_source=send_src, long_tail=long_rev)
        elif self._rev_tail_energy > 1e-4:
            if split_wet:
                dry_r, rev_wet = self._process_reverb(
                    out, 0.0, return_separate=True, send_source=send_src, long_tail=True
                )
                out = dry_r
                wet_bus = wet_bus + rev_wet
            else:
                out = self._process_reverb(out, 0.0, return_separate=False, send_source=send_src, long_tail=True)

        # Apply clean dry gate when cut_end drops at the end of its ramp (while wet_bus rings naturally!)
        if is_cut_end and (self._cut_end_triggered or self._cut_end_gate_sm.state < 0.999):
            out = out * cut_gate_vec

        if split_wet:
            return out, wet_bus
        return out


# ── Complete Per-Deck DSP Signal Chain ───────────────────────────────────────

_WET_TAIL_FX_TYPES = frozenset((
    "echo", "echo_out",
    "echo_12_cut_end", "echo_12_out_end",
    "echo_34_cut_end", "echo_34_out_end",
    "echo_1_cut_end", "echo_1_out_end",
    "delay_12", "delay_34",
    "reverb", "reverb_wash", "reverb_out_center", "reverb_cut_end", "reverb_out_end",
) + WET_FX)


class WetTail:
    """What still rings of a deck that has left: echoes, reverb and one-shots, with no song behind."""

    LENGTH = 4 * SAMPLE_RATE

    def __init__(self, units: list[SpecialFXUnit], bpm: float):
        self._units = units
        self._bpm = bpm
        self._pos = 0

    @property
    def done(self) -> bool:
        return self._pos >= self.LENGTH or not any(u.tail_active for u in self._units)

    def add_to(self, block: np.ndarray) -> None:
        for start in range(0, len(block), SUB_BLOCK):
            if self.done:
                return
            part = block[start:start + SUB_BLOCK]
            n = len(part)
            silence = np.zeros((n, CHANNELS), dtype=np.float32)
            u = np.minimum(1.0, (self._pos + np.arange(n)) / self.LENGTH)
            fade = (0.5 + 0.5 * np.cos(np.pi * u)).astype(np.float32)[:, None]
            for unit in self._units:
                _, wet = unit.process(silence, "none", 0.0, 0.75, self._bpm, return_wet_separate=True)
                part += wet * fade
            self._pos += n


class SourceTap:
    """Remembers recent source frames, so the direct path and the stretcher can read the
    same song at different points and hand over without a gap."""

    KEEP = 24000    # 0.5 s behind the slowest reader
    ROOM = KEEP * 6

    def __init__(self):
        self._data = np.zeros((self.ROOM, CHANNELS), dtype=np.float32)
        self.clear()

    def clear(self) -> None:
        self.start = self.end = self._low = 0

    def read(self, cursor: int, n: int, read_raw: Callable[[int], np.ndarray]) -> np.ndarray:
        missing = cursor + n - self.end
        if missing > 0:
            fresh = read_raw(missing)
            if len(fresh):
                self._append(fresh)
        return self.slice(cursor, cursor + n)

    def slice(self, a: int, b: int) -> np.ndarray:
        """The frames from a to b that are known. A view: use it before reading again."""
        return self._data[max(0, a - self.start): max(0, min(b, self.end) - self.start)]

    def _append(self, fresh: np.ndarray) -> None:
        if self.end - self.start + len(fresh) > len(self._data):
            kept = self._data[max(0, self._low - self.start): self.end - self.start].copy()
            if len(kept) + len(fresh) > len(self._data):
                self._data = np.zeros((2 * (len(kept) + len(fresh)), CHANNELS), dtype=np.float32)
            self._data[: len(kept)] = kept
            self.start = self.end - len(kept)
        at = self.end - self.start
        self._data[at: at + len(fresh)] = fresh
        self.end += len(fresh)

    def trim(self, cursor: int) -> None:
        self._low = max(self._low, cursor - self.KEEP)


class DeckDSP:
    """Exact per-deck DSP chain:
    [Stretcher Pitch-Lock] -> [Beat Loop Buffer] -> [LR4 3-Band EQ]
      -> [Bipolar Cytomic SVF] -> [Send FX 1] -> [Send FX 2] -> [Volume Fader (tau=2.5ms)].
    """

    def __init__(self, rate: int = SAMPLE_RATE):
        self.rate = int(rate)
        self.stretcher = RubberBandStretcher(rate, CHANNELS)
        self.beat_loop = BeatLoopBuffer(rate)
        self.eq = Isolator3Band(rate)
        self.flt = BipolarSVFFilter(rate)
        self.special = SpecialFXUnit(rate, noise_seed=2026)
        self.special_2 = SpecialFXUnit(rate, noise_seed=2027)
        self.vol_smoother = ExpSmoother(0.0025, rate, initial=1.0)  # 2.5 ms anti-click fader
        self._stretcher_active = False
        self._entry_fade_total = 0
        self._entry_fade_pos = 0
        self._tap = SourceTap()
        self._fed = 0               # next source frame for the stretcher
        self._cursor = 0            # next source frame of the direct path
        self._direct_mix = 0.0      # 0 = processed, 1 = straight from the source
        self.last_wet: np.ndarray | None = None     # part of the last block that is after the fader
        self._bpm = 120.0
        self._heard = np.zeros(0, dtype=np.float32)
        self._idle_frames = 0       # how long the chain has had nothing to do
        self._key_home = False      # returning to the song's own key

    @property
    def stretcher_latency_sec(self) -> float:
        if self._direct_mix > 0.5:
            return (self._tap.end - self._cursor) / float(self.rate)
        return self.stretcher.latency_sec + (self._tap.end - self._fed) / float(self.rate) if self._stretcher_active else 0.0

    # ── Key matching ──
    # The incoming song is moved to a key that goes with the outgoing one, and after the
    # transition it slides back to its own, too slowly to be noticed.

    KEY_HOME_SEC_PER_SEMITONE = 12.0

    def set_key_shift(self, semitones: float) -> None:
        self._key_home = False
        self.stretcher.set_semitones(semitones)

    def release_key(self) -> None:
        self._key_home = self.stretcher.semitones != 0.0

    def _step_key(self, n: int) -> None:
        now = self.stretcher.semitones
        step = n / (self.KEY_HOME_SEC_PER_SEMITONE * self.rate)
        self.stretcher.set_semitones(0.0 if abs(now) <= step else now - math.copysign(step, now))
        self._key_home = self.stretcher.semitones != 0.0

    # ── Untouched playback ──
    # Between transitions a song plays at its own speed. The stretcher changes the sound even
    # at 100%, so then the source skips it. The EQ stays in the path: flat, it only turns the
    # phase, and taking it in and out would be heard.

    _DIRECT_FADE = 960
    _DIRECT_AFTER = 24000
    _WARMUP = 4096
    _ALIGN = 4096

    def _read_stretch(self, read_raw_fn):
        def read(n: int) -> np.ndarray:
            chunk = self._tap.read(self._fed, n, read_raw_fn)
            self._fed += len(chunk)
            return chunk
        return read

    def _read_direct(self, n: int, read_raw_fn) -> np.ndarray:
        chunk = self._tap.read(self._cursor, n, read_raw_fn)
        self._cursor += len(chunk)
        if len(chunk) < n:
            chunk = np.concatenate((chunk, np.zeros((n - len(chunk), CHANNELS), dtype=np.float32)))
        return chunk

    def _leave_direct(self, time_ratio: float, read) -> None:
        """Start the stretcher a little earlier in the song, so it is settled at the current frame."""
        warm = min(self._WARMUP, self._cursor - self._tap.start)
        self._fed = self._cursor - warm
        self.stretcher.prewarm(1.0, read, min_ready=SUB_BLOCK)
        if warm > 0:
            self.stretcher.pull(warm, read)
        self.stretcher.set_time_ratio(time_ratio)

    def _locate(self) -> int | None:
        """The source frame that comes next, found by comparing what was heard with the source.

        The stretcher's own count drifts by some milliseconds over a tempo ramp."""
        heard = self._heard
        n, slack = len(heard), 960
        guess = self._fed - int(round(self.stretcher.latency_sec * self.rate)) - n
        lo = max(self._tap.start, guess - slack)
        part = self._tap.slice(lo, guess + slack + n)
        if n < self._ALIGN or len(part) < n:
            return None
        source = part.mean(axis=1)
        size = len(source)
        corr = np.fft.irfft(np.fft.rfft(source, size) * np.conj(np.fft.rfft(heard, size)), size)[: size - n + 1]
        energy = np.cumsum(np.concatenate(([0.0], source.astype(np.float64) ** 2)))
        norm = np.sqrt(np.maximum((energy[n:] - energy[:-n])[: size - n + 1], 1e-9) * max(float(heard @ heard), 1e-9))
        score = corr / norm
        best = int(np.argmax(score))
        return lo + best + n if score[best] > 0.6 else None

    def _pull_source(self, n: int, time_ratio: float, read_raw_fn: Callable[[int], np.ndarray]) -> np.ndarray:
        read = self._read_stretch(read_raw_fn)
        if self._key_home:
            self._step_key(n)
        idle = abs(time_ratio - 1.0) < 1e-4 and self.stretcher.semitones == 0.0 and self.stretcher.available_lib
        self._idle_frames = self._idle_frames + n if idle else 0
        if self._direct_mix <= 0.0:
            out = self.stretcher.pull(n, read)
            self._tap.trim(self._fed)
            if idle and self._idle_frames > self._DIRECT_AFTER - self._ALIGN:
                self._heard = np.concatenate((self._heard, out.mean(axis=1)))[-self._ALIGN:]
            elif len(self._heard):
                self._heard = self._heard[:0]
            if self._idle_frames >= self._DIRECT_AFTER:
                cursor = self._locate()
                if cursor is None:
                    self._idle_frames = self._DIRECT_AFTER - self._ALIGN + 1    # quiet moment: try again soon
                else:
                    self._cursor = cursor
                    self._heard = self._heard[:0]
                    self._direct_mix = 1e-6     # both paths run side by side from the next block on
            return out
        if self._direct_mix >= 1.0:
            if idle:
                self._tap.trim(self._cursor)
                return self._read_direct(n, read_raw_fn)
            self._leave_direct(time_ratio, read)
        dry = self._read_direct(n, read_raw_fn)
        end = clamp(self._direct_mix + (n if idle else -n) / float(self._DIRECT_FADE), 0.0, 1.0)
        u = np.linspace(self._direct_mix, end, n + 1, dtype=np.float32)[1:, None]
        w = u * u * (3.0 - 2.0 * u)
        self._direct_mix = end
        return self.stretcher.pull(n, read) * (1.0 - w) + dry * w

    def arm_entry_fade(self, fade_ms: float = DECK_B_ENTRY_FADE_MS) -> None:
        """Arm an anti-pop raised-cosine entry micro-fade (e.g. 8 ms when opening Deck B at t=0.0)."""
        if fade_ms > 0.0:
            self._entry_fade_total = max(1, int(round((float(fade_ms) / 1000.0) * self.rate)))
        else:
            self._entry_fade_total = 0
        self._entry_fade_pos = 0

    def prewarm(
        self,
        read_raw_fn: Callable[[int], np.ndarray],
        initial_ratio: float = 1.0,
        initial_gain: float = 1.0,
        eq_gains: tuple[float, float, float] = (1.0, 1.0, 1.0),
        filter_y: float = 0.5,
        entry_fade_ms: float = 0.0,
        key_shift: float = 0.0,
    ) -> int:
        """Pre-warm RubberBand at initial_ratio (discarding exact getStartDelay() samples) & align smoothers."""
        self.beat_loop.reset()
        self.eq.reset(eq_gains)
        self.flt.reset(filter_y)
        self.special.reset()
        self.special_2.reset()
        self.vol_smoother.reset(initial_gain)
        self.arm_entry_fade(entry_fade_ms)
        self._tap.clear()
        self._fed = self._cursor = self._idle_frames = 0
        self._direct_mix = 0.0
        self.stretcher.reset(initial_ratio=initial_ratio)
        self.set_key_shift(key_shift)
        dropped = self.stretcher.prewarm(initial_ratio, self._read_stretch(read_raw_fn), min_ready=SUB_BLOCK)
        self._stretcher_active = True
        return dropped

    def reset(self, initial_gain: float = 1.0, initial_ratio: float = 1.0) -> None:
        self.stretcher.reset(initial_ratio=initial_ratio)
        self.set_key_shift(0.0)
        self.beat_loop.reset()
        self.eq.reset()
        self.flt.reset()
        self.special.reset()
        self.special_2.reset()
        self.vol_smoother.reset(initial_gain)
        self._stretcher_active = False
        self._entry_fade_total = 0
        self._entry_fade_pos = 0
        self._tap.clear()
        self._fed = self._cursor = self._idle_frames = 0
        self._direct_mix = 0.0

    def close(self) -> None:
        self.stretcher.close()

    def take_tail(self, replace: bool = True) -> WetTail | None:
        """Hand over the effects that still ring, leaving clean ones in their place."""
        units = [u for u in (self.special, self.special_2) if u.tail_active]
        if not units:
            return None
        if not replace:
            return WetTail(units, self._bpm)
        if self.special in units:
            self.special = SpecialFXUnit(self.rate, noise_seed=2026)
        if self.special_2 in units:
            self.special_2 = SpecialFXUnit(self.rate, noise_seed=2027)
        return WetTail(units, self._bpm)

    def _apply_entry_fade(self, block: np.ndarray) -> np.ndarray:
        if self._entry_fade_pos >= self._entry_fade_total or self._entry_fade_total <= 0:
            return block
        n = len(block)
        if n == 0:
            return block
        rem = self._entry_fade_total - self._entry_fade_pos
        take = min(n, rem)
        u = (np.arange(take, dtype=np.float32) + float(self._entry_fade_pos)) / float(self._entry_fade_total)
        ramp = (0.5 * (1.0 - np.cos(np.pi * u))).astype(np.float32)[:, None]
        out = block.copy()
        out[:take] *= ramp
        self._entry_fade_pos += take
        return out

    def pull_and_process(
        self,
        n_frames: int,
        read_raw_fn: Callable[[int], np.ndarray],
        time_ratio: float,
        loudness_gain: float,
        target_gain: float,
        eq_gains: tuple[float, float, float],
        filter_y: float = 0.5,
        special_fx: str = "none",
        special_amount: float = 0.0,
        special_param: float = 0.75,
        bpm: float = 120.0,
        loop_beats: int = 0,
        live_fx_pad: tuple[str, float, float] | None = None,
        special_fx_2: str = "none",
        special_amount_2: float = 0.0,
        special_param_2: float = 0.75,
        beat_phase: float | None = None,
    ) -> np.ndarray:
        # 1. Continuous Time-Stretcher Pitch-Lock + 2. Beat Loop Buffer (freezes upstream stretcher while looping!)
        self._stretcher_active = True
        self.last_wet = None
        self._bpm = bpm
        self.stretcher.set_time_ratio(time_ratio)
        lg_apply = abs(loudness_gain - 1.0) > 1e-3
        lg_f32 = np.float32(loudness_gain)

        def _pull_stretched(k: int) -> np.ndarray:
            pulled = self._pull_source(k, time_ratio, read_raw_fn)
            return (pulled * lg_f32) if lg_apply else pulled

        block = self.beat_loop.pull_process(n_frames, _pull_stretched, loop_beats, bpm, freeze_upstream=True)

        # 3. 3-Band LR4 Isolator EQ (250 Hz / 2500 Hz, tau=5 ms)
        block = self.eq.process(block, eq_gains)

        # 4. Cytomic TPT SVF Bipolar Filter (tau=5 ms)
        block = self.flt.process_bipolar(block, filter_y)

        # 5. Send FX 1 (Spotify 2026 + Live DJ Deck + Volume Pump) + Live DJ Pad overlay
        fx_type = str(special_fx or "none").lower()
        fx_amt = float(special_amount)
        fx_par = float(special_param)
        from_live_pad = False
        if live_fx_pad is not None and live_fx_pad[0] != "none" and live_fx_pad[1] > 0.01:
            # Non-destructive Live DJ Pad overlay on top of automated Send FX 1
            fx_type, fx_amt, fx_par = live_fx_pad
            from_live_pad = True

        # Optional serial Send FX 2 (independent SpecialFXUnit; zero-overhead bypass when inactive)
        fx2_type = str(special_fx_2 or "none").lower()
        fx2_amt = float(special_amount_2)
        fx2_par = float(special_param_2)
        fx2_active = (fx2_type != "none") or self.special_2.has_active_state()

        # 6. Volume Fader (tau = 2.5 ms exact vectorized exponential smoothing)
        gain_vec = self.vol_smoother.step_scalar(float(target_gain), n_frames).astype(np.float32)[:, None]

        # Pre-fader / post-gate wet tail bus for Echo, Delay & Reverb (especially *_cut_end true wet tails!)
        uses_wet_tail_bus = fx_type in _WET_TAIL_FX_TYPES or self.special.tail_active
        if uses_wet_tail_bus:
            dry_proc, wet_tail = self.special.process(
                block,
                fx_type,
                fx_amt,
                fx_par,
                bpm,
                return_wet_separate=True,
                send_gate_vec=gain_vec,
                auto_brake_timing=(not from_live_pad),
                beat_phase=beat_phase,
            )
            stage1_out = dry_proc * gain_vec + wet_tail
            if not fx2_active:
                self.last_wet = wet_tail
                return self._apply_entry_fade(stage1_out)
            # FX 1 already applied fader to dry while preserving wet tail -> feed serial FX 2 directly!
            stage2_out, wet_2 = self.special_2.process(
                stage1_out,
                fx2_type,
                fx2_amt,
                fx2_par,
                bpm,
                return_wet_separate=True,
                send_gate_vec=None,
                auto_brake_timing=True,
                beat_phase=beat_phase,
            )
            self.last_wet = wet_2
            return self._apply_entry_fade(stage2_out + wet_2)

        block = self.special.process(
            block,
            fx_type,
            fx_amt,
            fx_par,
            bpm,
            return_wet_separate=False,
            send_gate_vec=gain_vec,
            auto_brake_timing=(not from_live_pad),
            beat_phase=beat_phase,
        )
        if not fx2_active:
            return self._apply_entry_fade(block * gain_vec)

        uses_wet_tail_bus_2 = fx2_type in _WET_TAIL_FX_TYPES or self.special_2.tail_active
        if uses_wet_tail_bus_2:
            dry_proc_2, wet_tail_2 = self.special_2.process(
                block,
                fx2_type,
                fx2_amt,
                fx2_par,
                bpm,
                return_wet_separate=True,
                send_gate_vec=gain_vec,
                auto_brake_timing=True,
                beat_phase=beat_phase,
            )
            self.last_wet = wet_tail_2
            return self._apply_entry_fade(dry_proc_2 * gain_vec + wet_tail_2)

        block = self.special_2.process(
            block,
            fx2_type,
            fx2_amt,
            fx2_par,
            bpm,
            return_wet_separate=False,
            send_gate_vec=gain_vec,
            auto_brake_timing=True,
            beat_phase=beat_phase,
        )
        return self._apply_entry_fade(block * gain_vec)


# ── Master Bus Limiter (-0.5 dBFS Brickwall + Soft-Knee) ─────────────────────

class MasterLimiter:
    """Vectorized soft-knee + brickwall master limiter guaranteeing output <= -0.5 dBFS."""

    def __init__(self, ceiling: float = MASTER_CEILING_LIN, knee_start: float = 0.84):
        self.ceiling = float(ceiling)
        self.knee_start = float(knee_start)

    def process(self, stereo: np.ndarray, master_gain: float = 1.0) -> np.ndarray:
        if master_gain <= 1e-5 or stereo.size == 0:
            return np.zeros_like(stereo)
        x = stereo.astype(np.float32, copy=False) * np.float32(master_gain)
        peak = float(np.max(np.abs(x)))
        if peak <= self.knee_start:
            return x
        # Smooth soft-knee compression above knee_start asymptotically approaching ceiling
        headroom = self.ceiling - self.knee_start
        ax = np.abs(x)
        over = np.maximum(0.0, ax - self.knee_start)
        compressed = self.knee_start + headroom * np.tanh(over / max(headroom, 1e-4))
        out = np.where(ax > self.knee_start, np.sign(x) * compressed, x)
        # Strict brickwall safety guarantee at -0.5 dBFS
        return np.clip(out, -self.ceiling, self.ceiling).astype(np.float32)


# ── Async Ring-Buffer PCM Decoder + In-Memory Preview Buffer ─────────────────

class StreamDeckSource:
    """Asynchronous ffmpeg decoder feeding a bounded stereo float32 ring buffer.

    The real-time audio loop reads straight out of RAM without ever blocking on ffmpeg I/O!
    """

    def __init__(
        self,
        audio_path: Path,
        start_sec: float = 0.0,
        rate: int = SAMPLE_RATE,
        ring_seconds: float = 2.5,
        seek_preroll_sec: float = SEEK_PREROLL_SEC,
    ):
        self.audio_path = Path(audio_path)
        pin(self.audio_path)        # until close(): a seek opens the file again
        self.rate = int(rate)
        target_samples = int(round(max(0.0, float(start_sec)) * self.rate))
        preroll_samples = min(target_samples, max(0, int(round(float(seek_preroll_sec) * self.rate))))
        decode_start_samples = target_samples - preroll_samples
        self._discard_remaining = preroll_samples
        self.position_samples = target_samples
        self.eof = False

        self._cap = max(BLOCK_SIZE * 16, int(round(ring_seconds * rate)))
        self._ring = np.zeros((self._cap, CHANNELS), dtype=np.float32)
        self._rpos = 0
        self._wpos = 0
        self._avail = 0
        self._decoder_eof = False
        self._closed = False
        self._cond = threading.Condition()
        self._proc: subprocess.Popen | None = None

        self._start_pipe(decode_start_samples / float(self.rate))
        self._reader_thread = threading.Thread(target=self._decode_loop, name="mix-ring-dec", daemon=True)
        self._reader_thread.start()

    def _start_pipe(self, start_sec: float) -> None:
        cmd = ["ffmpeg", "-v", "error"]
        if start_sec > 0.0001:
            cmd += ["-ss", f"{start_sec:.6f}"]
        cmd += [
            "-i", str(self.audio_path),
            "-vn",
            "-ac", str(CHANNELS),
            "-ar", str(self.rate),
            "-f", "f32le",
            "pipe:1",
        ]
        self._proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            bufsize=BLOCK_SIZE * CHANNELS * 4 * 16,
        )

    def _decode_loop(self) -> None:
        chunk_frames = 2048
        chunk_bytes = chunk_frames * CHANNELS * 4
        leftover = b""
        try:
            while not self._closed:
                proc = self._proc
                if not proc or not proc.stdout:
                    break
                raw = proc.stdout.read(chunk_bytes)
                if not raw:
                    break
                data = leftover + raw
                usable = (len(data) // (CHANNELS * 4)) * (CHANNELS * 4)
                leftover = data[usable:]
                if usable == 0:
                    continue
                arr = np.frombuffer(data[:usable], dtype=np.float32).reshape(-1, CHANNELS)
                if self._discard_remaining > 0:
                    if len(arr) <= self._discard_remaining:
                        self._discard_remaining -= len(arr)
                        continue
                    arr = arr[self._discard_remaining:]
                    self._discard_remaining = 0
                offset = 0
                total = len(arr)
                while offset < total and not self._closed:
                    with self._cond:
                        while self._avail >= self._cap and not self._closed:
                            self._cond.wait(timeout=0.05)
                        if self._closed:
                            break
                        free = self._cap - self._avail
                        take = min(free, total - offset)
                        end = self._wpos + take
                        if end <= self._cap:
                            self._ring[self._wpos:end] = arr[offset: offset + take]
                        else:
                            first = self._cap - self._wpos
                            self._ring[self._wpos:] = arr[offset: offset + first]
                            self._ring[: take - first] = arr[offset + first: offset + take]
                        self._wpos = end % self._cap
                        self._avail += take
                        offset += take
                        self._cond.notify_all()
        except Exception:
            pass
        finally:
            with self._cond:
                self._decoder_eof = True
                self._cond.notify_all()

    def prebuffer(self, min_sec: float = 0.4, timeout: float = 3.0) -> None:
        """Wait (on background arm thread) until ring buffer holds at least min_sec of PCM."""
        want = min(self._cap - BLOCK_SIZE, max(BLOCK_SIZE * 2, int(round(min_sec * self.rate))))
        deadline = time.monotonic() + timeout
        with self._cond:
            while self._avail < want and not self._decoder_eof and not self._closed:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    break
                self._cond.wait(timeout=rem)

    @property
    def position_sec(self) -> float:
        return self.position_samples / float(self.rate)

    def read(self, n_frames: int) -> np.ndarray:
        if self.eof or self._closed or n_frames <= 0:
            return np.zeros((0, CHANNELS), dtype=np.float32)

        with self._cond:
            # Wait briefly only if buffer is momentarily empty before EOF (e.g. during 0.5s seek preroll discard)
            deadline = time.monotonic() + 0.35
            while self._avail == 0 and not self._decoder_eof and not self._closed:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    break
                self._cond.wait(timeout=rem)
            if self._avail == 0:
                if self._decoder_eof or self._closed:
                    self.eof = True
                return np.zeros((0, CHANNELS), dtype=np.float32)

            take = min(n_frames, self._avail)
            end = self._rpos + take
            if end <= self._cap:
                out = self._ring[self._rpos:end].copy()
            else:
                first = self._cap - self._rpos
                out = np.vstack([self._ring[self._rpos:], self._ring[: take - first]])
            self._rpos = end % self._cap
            self._avail -= take
            self.position_samples += take
            if self._avail == 0 and self._decoder_eof:
                self.eof = True
            self._cond.notify_all()
            return out

    def close(self) -> None:
        with self._cond:
            if not self._closed:
                unpin(self.audio_path)
            self._closed = True
            self._cond.notify_all()
        proc = self._proc
        self._proc = None
        if proc:
            try:
                if proc.stdout:
                    proc.stdout.close()
            except Exception:
                pass
            try:
                proc.terminate()
                proc.wait(timeout=0.4)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass


def decode_window_stereo(audio_path: Path, start_sec: float, duration_sec: float, rate: int = SAMPLE_RATE) -> np.ndarray:
    start_sec = max(0.0, float(start_sec))
    duration_sec = max(1.0, float(duration_sec))
    target_samples = int(round(start_sec * rate))
    want_samples = int(round(duration_sec * rate))
    preroll_samples = min(target_samples, max(0, int(round(SEEK_PREROLL_SEC * rate))))
    decode_start_samples = target_samples - preroll_samples
    decode_start_sec = decode_start_samples / float(rate)
    decode_dur_sec = duration_sec + (preroll_samples / float(rate)) + 0.1

    cmd = ["ffmpeg", "-v", "error"]
    if decode_start_samples > 0:
        cmd += ["-ss", f"{decode_start_sec:.6f}"]
    cmd += [
        "-i", str(audio_path),
        "-t", f"{decode_dur_sec:.6f}",
        "-vn",
        "-ac", str(CHANNELS),
        "-ar", str(rate),
        "-f", "f32le",
        "pipe:1",
    ]
    proc = subprocess.run(cmd, capture_output=True, timeout=30, check=False)
    if proc.returncode != 0 or not proc.stdout:
        return np.zeros((want_samples, CHANNELS), dtype=np.float32)
    usable = (len(proc.stdout) // (CHANNELS * 4)) * (CHANNELS * 4)
    arr = np.frombuffer(proc.stdout[:usable], dtype=np.float32).reshape(-1, CHANNELS)
    if preroll_samples > 0:
        if len(arr) <= preroll_samples:
            return np.zeros((want_samples, CHANNELS), dtype=np.float32)
        arr = arr[preroll_samples:]
    if len(arr) > want_samples:
        arr = arr[:want_samples]
    return arr.copy()


class MemoryDeckSource:
    """Sample-accurate cursor over an in-memory stereo float32 buffer."""

    def __init__(self, pcm: np.ndarray, window_start_sec: float, rate: int = SAMPLE_RATE):
        self.pcm = pcm
        self.window_start_sec = float(window_start_sec)
        self.rate = rate
        self.cursor = 0

    def seek_sec(self, abs_sec: float) -> None:
        rel = int(round((abs_sec - self.window_start_sec) * self.rate))
        self.cursor = max(0, min(len(self.pcm), rel))

    @property
    def position_sec(self) -> float:
        return self.window_start_sec + (self.cursor / float(self.rate))

    def read(self, n_frames: int) -> np.ndarray:
        end = min(len(self.pcm), self.cursor + n_frames)
        if end <= self.cursor:
            return np.zeros((n_frames, CHANNELS), dtype=np.float32)
        chunk = self.pcm[self.cursor:end]
        self.cursor = end
        if len(chunk) < n_frames:
            out = np.zeros((n_frames, CHANNELS), dtype=np.float32)
            out[: len(chunk)] = chunk
            return out
        return chunk


# ── Dual-Deck Engine (Playlist Mode + Live DJ Deck + Live Loop Preview) ──────

def deck_gain_db(meta: dict[str, Any]) -> float:
    """Level matching, the same as in the normal player (level_gain_db)."""
    return clamp(float(meta.get("gainDb") or 0.0), -20.0, 12.0)


def volume_to_gain(volume: float) -> float:
    """The volume curve of mpv, so the slider sounds the same with and without Mix."""
    return clamp(float(volume), 0.0, 1.0) ** 3


class LiveDeck:
    """What a hand does to one deck, on top of whatever the transition does."""

    # pad: (effect, strongest amount, parameter)
    PADS = {
        "echo_34": ("echo", 0.85, 0.75), "dub_echo": ("dub_echo", 0.9, 0.75), "reverb_wash": ("reverb", 0.82, 0.75),
        "freeze": ("freeze", 1.0, 0.0), "roll_14": ("beat_roll", 1.0, 0.25), "roll_18": ("beat_roll", 1.0, 0.125),
        "gate_116": ("gate_116", 1.0, 0.0), "phaser": ("phaser", 1.0, 0.0), "flanger": ("flanger", 0.90, 0.5),
        "bitcrush": ("bitcrush", 0.9, 0.0), "radio": ("radio", 1.0, 0.0), "vinyl_brake": ("vinyl_brake", 1.0, 0.0),
    }
    __slots__ = ("eq", "filter", "pad", "amount", "started")

    def __init__(self):
        self.eq = [1.0, 1.0, 1.0]   # low, mid, high: 0 to 1.45
        self.filter = 0.0           # -1 muffled, 0 open, 1 no bass
        self.pad = "none"
        self.amount = 1.0
        self.started = 0.0

    def update(self, params: dict[str, Any]) -> None:
        for i, key in enumerate(("eqLow", "eqMid", "eqHigh")):
            if key in params:
                self.eq[i] = clamp(float(params[key]), 0.0, 1.45)
        if "filter" in params:
            self.filter = clamp(float(params["filter"]), -1.0, 1.0)
        if "fxAmount" in params:
            self.amount = clamp(float(params["fxAmount"]), 0.0, 1.0)
        if "fxPad" in params:
            pad = str(params["fxPad"] or "none").lower()
            if pad != self.pad:
                self.pad, self.started = pad, time.monotonic()

    def fx(self) -> tuple[str, float, float]:
        kind, amount, param = self.PADS.get(self.pad, ("none", 0.0, 0.0))
        if kind == "vinyl_brake":   # half a stop is not a stop
            return kind, amount, clamp((time.monotonic() - self.started) / 0.85, 0.0, 1.0)
        return kind, amount * self.amount, param

    def state(self) -> dict[str, Any]:
        return {"eqLow": self.eq[0], "eqMid": self.eq[1], "eqHigh": self.eq[2],
                "filter": self.filter, "fxPad": self.pad, "fxAmount": self.amount}


class DualDeckEngine:
    """Master Dual-Deck DSP Engine driving seamless DJ transitions, Live Remixing & Loop Preview."""

    def __init__(
        self,
        cache: AudioCache,
        analyzer: AnalysisWorker,
        on_event: Callable[[dict], None] | None = None,
        audio_out: Any = None,
        silent: bool = False,
    ):
        self.cache = cache
        self.analyzer = analyzer
        self.on_event = on_event
        self.silent = silent
        self._injected_out = audio_out
        self._out: Any = None
        self._limiter = MasterLimiter(MASTER_CEILING_LIN)

        self._lock = threading.RLock()
        self._stop_event = threading.Event()
        self._wake_event = threading.Event()

        # Playback state
        self._session = None
        self._generation = 0
        self._pause_override = None
        self._preview_generation = 0
        self._arm_token = None
        self._repeat_one = False
        self.normalize = True       # "Level the volume" of the app
        self._tail: np.ndarray | None = None    # last moment of a song that was skipped, fading out
        self.style: str | None = None     # taste for automatic transitions, see MIX_STYLES
        self._plan_metas: dict[str, dict[str, Any]] = {}
        self._fx_tail: WetTail | None = None
        self._pv_tail: WetTail | None = None
        self._auto_cache: dict[tuple[str, str], tuple[Any, dict[str, Any]]] = {}
        self._mode = "idle"  # "idle" | "playlist" | "preview"
        self._paused = False
        self._volume = 0.85
        self._muted = False

        # Playlist queue & transitions
        self._playlist_id = ""
        self._tracks: list[dict[str, Any]] = []
        self._transitions: dict[str, dict[str, Any]] = {}
        self._current_index = -1

        # Active Deck A & Deck B (Playlist Mode)
        self._deck_a_dsp = DeckDSP(SAMPLE_RATE)
        self._deck_b_dsp = DeckDSP(SAMPLE_RATE)
        self._src_a: StreamDeckSource | None = None
        self._src_b: StreamDeckSource | None = None
        self._meta_a: dict[str, Any] = {}
        self._meta_b: dict[str, Any] = {}
        self._armed_index: int = -1
        self._arming_index: int = -1
        self._armed_in_cue: float = -1.0
        self._in_transition = False
        self._trans_cfg: dict[str, Any] = {}
        self._trans_elapsed_samples = 0
        self._trans_total_samples = 1
        self._trans_pre_speed_a = 1.0
        self._skip_transition_for_idx: int = -1
        self._deck_b_gain_db = 0.0
        self._deck_a_gain_db = 0.0

        # Post-transition smooth 3.0 s tempo return ramp for `hold_a` mode!
        self._post_ramp_active = False
        self._post_ramp_elapsed = 0
        self._post_ramp_total = int(round(HOLD_A_POST_RAMP_SEC * SAMPLE_RATE))
        self._post_ramp_start_speed = 1.0
        self._post_ramp_target_speed = 1.0

        # Live Performance DJ Deck Controls (multiplicative/offset overlay — never fights automation!)
        self._live = [LiveDeck(), LiveDeck()]
        self._fader = self._fader_now = 0.0    # 0 = A, 1 = B. Only a transition made by hand listens to it.
        self._live_tempo_scale = 1.0           # 0.92 .. 1.08 (pitch-locked!)
        self._mix_now_requested = False
        self._mix_now_target_sec = -1.0
        self._mix_now_preset: str | None = None

        # Live VU & Telemetry
        self._vu_a = 0.0
        self._vu_b = 0.0
        self._vu_l = 0.0
        self._vu_r = 0.0
        self._cur_playback_rate = 1.0

        # Live Loop Preview state
        self._pv_dsp_a = DeckDSP(SAMPLE_RATE)
        self._pv_dsp_b = DeckDSP(SAMPLE_RATE)
        self._pv_src_a: MemoryDeckSource | None = None
        self._pv_src_b: MemoryDeckSource | None = None
        self._pv_meta_a: dict[str, Any] = {}
        self._pv_meta_b: dict[str, Any] = {}
        self._pv_trans: dict[str, Any] = {}
        self._pv_path_a: Path | None = None
        self._pv_path_b: Path | None = None
        self._pv_phase_sample = 0
        self._pv_preroll_samples = 0
        self._pv_trans_samples = 1
        self._pv_postroll_samples = 0
        self._pv_paused = False
        self._pv_prev_mode = "idle"
        self._pv_prev_paused = False
        self._pv_loop_stopped_a = False
        self._pv_has_wrapped = False

        self._last_status_emit = 0.0
        # The audio thread has some 40 ms before the sound breaks, so what may take longer
        # (planning, the database, closing a decoder) is done here and picked up when ready.
        self._ahead = ThreadPoolExecutor(max_workers=1, thread_name_prefix="mix-ahead")
        self._planning: set = set()
        self._plan_epoch = 0
        self._plan_read_at = 0.0
        self._spare_dsp: DeckDSP | None = None      # clean chain for the deck a hand-over empties
        self._thread = threading.Thread(target=self._audio_loop, name="mix-dsp", daemon=True)
        self._thread.start()

    def _emit(self, payload: dict) -> None:
        if self.on_event:
            try:
                self.on_event(payload)
            except Exception:
                pass

    def _ensure_audio_out(self) -> Any:
        if self._out is not None:
            return self._out
        if self._injected_out is not None:
            self._out = self._injected_out
        elif self.silent:
            self._out = NullAudioOut(SAMPLE_RATE, realtime=True)
        else:
            self._out = PulseAudioOut(SAMPLE_RATE, CHANNELS, latency_ms=45.0)
        return self._out

    def _audible_pos_a(self) -> float:
        if not self._src_a:
            return 0.0
        out_lat = self._out.latency_sec() if self._out is not None and hasattr(self._out, "latency_sec") else 0.0
        rb_lat = self._deck_a_dsp.stretcher_latency_sec
        return max(0.0, self._src_a.position_sec - out_lat - rb_lat)

    def _audible_pos_b(self) -> float:
        """Where the song coming in is; -1 when there is none."""
        if not self._in_transition or not self._src_b:
            return -1.0
        out_lat = self._out.latency_sec() if self._out is not None and hasattr(self._out, "latency_sec") else 0.0
        return max(0.0, self._src_b.position_sec - out_lat - self._deck_b_dsp.stretcher_latency_sec)

    def refresh_track_meta(self, video_id: str, meta: dict[str, Any]) -> dict[str, Any]:
        """Hot-apply a corrected BPM/beatgrid or completed analysis to loaded decks & live preview."""
        if not video_id or not isinstance(meta, dict):
            return {"ok": False, "updated": 0}
        keys = (
            "bpm", "beats", "downbeats", "downbeatIndex", "manualBpm", "camelot", "gainDb",
            "introProfile", "outroProfile", "edges", "bassHits", "keyConfidence",
            "energyAvg", "energyIn", "energyOut", "firstActiveSec", "lastActiveSec",
            "defaultInCue", "defaultOutCue", "outroStartSec", "dropSec", "introEndSec",
            "energyProfilePerBar", "vocalPresencePerBar", "phraseBoundaries", "schemaVersion",
        )
        patch = {k: meta[k] for k in keys if k in meta}
        patch["isFallback"] = False
        updated = 0
        preview_hit = False
        with self._lock:
            self._plan_metas.pop(video_id, None)
            for attr in ("_meta_a", "_meta_b", "_pv_meta_a", "_pv_meta_b"):
                cur = getattr(self, attr, None)
                if isinstance(cur, dict) and str(cur.get("videoId") or "") == video_id:
                    nxt = dict(cur)
                    nxt.update(patch)
                    setattr(self, attr, nxt)
                    updated += 1
                    if attr.startswith("_pv_"):
                        preview_hit = True
            # A new per-bar contour can change the exit even if the edge
            # summaries, tempo and beat count have stayed the same.
            # The old plan stays until the new one is there.
            if updated:
                self._stale_plans_locked(video_id)
            # Deck B was cued with a guess. Cue it again while there is still time.
            if self._armed_index >= 0 and not self._in_transition and not preview_hit and updated and self._src_a:
                left = self._next_mix_info_locked()[0] - self._src_a.position_sec
                if left > 2.0:
                    self._discard_b()
            pv_trans = dict(self._pv_trans) if (preview_hit and self._mode == "preview") else None
        if pv_trans is not None:
            self.update_preview(pv_trans)
        return {"ok": True, "updated": updated}

    def close(self) -> None:
        self._stop_event.set()
        self._wake_event.set()
        self._thread.join(timeout=2.5)
        self._ahead.shutdown(wait=False, cancel_futures=True)
        for src in (self._src_a, self._src_b):
            if src:
                src.close()
        self._src_a = self._src_b = None
        self._close_decks()
        if self._spare_dsp is not None:
            self._spare_dsp.close()
        self._deck_a_dsp.close()
        self._deck_b_dsp.close()
        self._pv_dsp_a.close()
        self._pv_dsp_b.close()
        if self._out is not None and self._out is not self._injected_out:
            self._out.close()
            self._out = None

    def reserve_transport(self) -> int:
        """Order commands at receipt, before handing blocking work to the pool."""
        with self._lock:
            self._generation += 1
            self._preview_generation += 1
            self._pause_override = None
            return self._generation

    def reserve_preview(self) -> int:
        with self._lock:
            self._preview_generation += 1
            return self._preview_generation

    def _current(self, generation: int) -> bool:
        return generation == self._generation and not self._stop_event.is_set()

    @staticmethod
    def _retire(*things: Any) -> None:
        """Close decoders and chains without waiting: ffmpeg may take a while to leave."""
        def close() -> None:
            for thing in things:
                thing.close()
        threading.Thread(target=close, name="mix-retire", daemon=True).start()

    def _on_audio_thread(self) -> bool:
        return threading.current_thread() is self._thread

    def _stale_plans_locked(self, video_id: str) -> None:
        self._plan_epoch += 1
        for key, (_state, plan) in list(self._auto_cache.items()):
            if video_id in key:
                self._auto_cache[key] = (None, plan)

    def _in_background(self, key: Any, job: Callable[[], None]) -> None:
        if key in self._planning or self._stop_event.is_set():
            return
        self._planning.add(key)

        def run() -> None:
            try:
                job()
            except Exception as exc:
                self._emit({"event": "warn", "detail": f"plan_failed:{exc}"})
            finally:
                self._planning.discard(key)
        try:
            self._ahead.submit(run)
        except RuntimeError:        # closing
            self._planning.discard(key)

    def _upcoming(self, next_idx: int) -> tuple[dict[str, Any], dict[str, Any]] | None:
        """The next song's analysis and the transition to it; None while they are worked out."""
        if self._armed_index == next_idx or self._in_transition:
            meta_b = self._meta_b
        else:
            meta_b = self._plan_meta(str(self._tracks[next_idx].get("videoId") or ""))
            if meta_b is None:
                return None
        tr = self._transition_for(self._current_index, next_idx, self._meta_a, meta_b)
        return None if tr is None else (meta_b, tr)

    def _discard_b(self) -> None:
        self._arm_token = None
        if self._src_b:
            self._retire(self._src_b)
            self._src_b = None
        self._meta_b = {}
        self._armed_index = self._arming_index = -1
        self._armed_in_cue = -1.0
        self._in_transition = self._mix_now_requested = False
        self._fader = self._fader_now = 0.0

    def _close_decks(self) -> None:
        self._fx_tail = None
        if self._src_a:
            self._retire(self._src_a)
            self._src_a = None
        self._discard_b()
        self._mix_now_target_sec = -1.0
        self._post_ramp_active = False

    @staticmethod
    def _pair_key(from_id: str, to_id: str) -> str:
        return f"{from_id}->{to_id}"

    @staticmethod
    def _out_cue(tr: dict[str, Any]) -> float:
        return max(0.0, float(tr.get("out_start_sec") if "out_start_sec" in tr else tr.get("outCueSec", 0.0)))

    @staticmethod
    def _in_cue(tr: dict[str, Any]) -> float:
        return max(-120.0, float(tr.get("in_start_sec") if "in_start_sec" in tr else tr.get("inCueSec", 0.0)))

    def _transition_for(self, idx_a: int, idx_b: int, meta_a: dict, meta_b: dict) -> dict[str, Any] | None:
        """The audio thread never waits for a plan: it gets the last one, or None before the first."""
        if idx_a < 0 or idx_b < 0 or idx_a >= len(self._tracks) or idx_b >= len(self._tracks):
            return default_transition("", "", meta_a, meta_b)
        fa = str(self._tracks[idx_a].get("videoId") or "")
        fb = str(self._tracks[idx_b].get("videoId") or "")
        saved = self._transitions.get(self._pair_key(fa, fb))
        if saved:
            migrated = migrate_transition(saved)
            # An automatic one is worked out again: the taste or the analysis may have changed.
            if migrated and migrated["mode"] != "auto":
                return migrated
        # On-the-fly Auto fallback. The audio loop asks for this on every block.
        def stamp(meta):
            return (meta.get("schemaVersion"), meta.get("isFallback"), meta.get("bpm"), meta.get("camelot"),
                    meta.get("duration"), meta.get("firstActiveSec"), meta.get("lastActiveSec"), meta.get("defaultInCue"),
                    meta.get("introProfile"), meta.get("outroProfile"), meta.get("gainDb"),
                    bool(meta.get("edges")), len(meta.get("downbeats") or ()),
                    len(meta.get("energyProfilePerBar") or ()))

        key, state = (fa, fb), (stamp(meta_a), stamp(meta_b))
        hit = self._auto_cache.get(key)
        if hit is None or hit[0] != state:
            style, epoch = self.style, self._plan_epoch

            def work_out() -> None:
                plan = default_transition(fa, fb, meta_a, meta_b, style=style)
                with self._lock:
                    if style != self.style or epoch != self._plan_epoch:
                        return
                    if len(self._auto_cache) > 64:
                        self._auto_cache.clear()
                    self._auto_cache[key] = (state, plan)
            if self._on_audio_thread():
                self._in_background(("plan", key, epoch), work_out)
                return hit[1] if hit else None
            plan = default_transition(fa, fb, meta_a, meta_b, style=style)
            with self._lock:
                if style == self.style and epoch == self._plan_epoch:
                    if len(self._auto_cache) > 64:
                        self._auto_cache.clear()
                    self._auto_cache[key] = (state, plan)
            return plan
        return hit[1]

    def _plan_meta(self, video_id: str) -> dict[str, Any] | None:
        """The whole analysis of a song that is not loaded yet. A summary has neither the beat grid
        nor the edge maps, so it would announce one exit and play another. {} = not analysed;
        None = being read (only the audio thread gets it)."""
        meta = self._plan_metas.get(video_id)
        if meta:
            return meta

        def read() -> dict[str, Any]:
            epoch = self._plan_epoch
            found = self.analyzer.store.get(video_id, include_waveform=False) or {}
            with self._lock:
                if epoch == self._plan_epoch:
                    if len(self._plan_metas) > 16:
                        self._plan_metas.clear()
                    self._plan_metas[video_id] = found
                    self._plan_read_at = time.monotonic()
            return found
        if not self._on_audio_thread():
            return read()
        # Not analysed yet: look again now and then.
        if meta is None or time.monotonic() - self._plan_read_at > 1.0:
            self._in_background(("meta", video_id), read)
        return meta

    def set_style(self, style: str) -> None:
        with self._lock:
            if style == self.style:
                return
            self.style = style
            self._plan_epoch += 1
            self._auto_cache.clear()
            if not self._in_transition:
                self._discard_b()

    def _prefetch_ahead(self, start_idx: int) -> None:
        # Always prioritize analyzing currently playing track (prio 0) + next 2 tracks (prio 1)!
        # Some 15 database and file look-ups, so never on the caller's time.
        tracks = self._tracks

        def look() -> None:
            if hasattr(self.analyzer, "prioritize_queue"):
                self.analyzer.prioritize_queue(tracks, start_idx)
            for t in tracks[max(0, start_idx): start_idx + 3]:
                vid = str(t.get("videoId") or "")
                if vid:
                    self.cache.prefetch(vid, t.get("localPath") or t.get("path"))
        self._in_background(("fetch", id(tracks), start_idx), look)

    # ── Public Control & Live DJ Performance API ─────────────────────────────

    def set_volume(self, volume: float) -> None:
        with self._lock:
            self._volume = clamp(float(volume), 0.0, 1.0)

    def _level_db(self, meta: dict[str, Any]) -> float:
        return deck_gain_db(meta) if self.normalize else 0.0

    def _measure_level(self, video_id: str, audio_path: Path) -> None:
        if self.normalize and hasattr(self.analyzer, "ensure_level"):
            self.analyzer.ensure_level(video_id, audio_path)

    def set_muted(self, muted: bool) -> None:
        with self._lock:
            self._muted = bool(muted)

    def set_live_control(self, params: dict[str, Any]) -> dict[str, Any]:
        """Turn the knobs of deck "a", "b" or, with no `deck`, of both."""
        with self._lock:
            if params.get("resetAll"):
                self._live = [LiveDeck(), LiveDeck()]
                self._live_tempo_scale = 1.0
            deck = params.get("deck")
            for i, live in enumerate(self._live):
                if deck not in ("a", "b") or "ab"[i] == deck:
                    live.update(params)
            if "tempoScale" in params:
                self._live_tempo_scale = clamp(float(params["tempoScale"]), 0.92, 1.08)
            if "fader" in params:
                self._fader = clamp(float(params["fader"]), 0.0, 1.0)
            return {**self._live[1 if deck == "b" else 0].state(), **self._live_state_locked()}

    def _live_state_locked(self) -> dict[str, Any]:
        return {"decks": [d.state() for d in self._live], "tempoScale": self._live_tempo_scale, "fader": self._fader}

    def _by_hand_locked(self) -> bool:
        return self._in_transition and bool(self._trans_cfg.get("by_hand"))

    def _progress_locked(self) -> float:
        if not self._in_transition:
            return 0.0
        if self._by_hand_locked():
            return round(self._fader_now, 4)
        return round(self._trans_elapsed_samples / float(max(1, self._trans_total_samples)), 4)

    def _mix_now_target_locked(self, next_idx: int) -> float:
        """The next bar of A. By hand, the moment that makes the first bar of B fall on a bar of A."""
        pos = self._src_a.position_sec
        lead = 0.0
        if self._mix_now_preset == "by_hand":
            meta_b, tr = self._upcoming(next_idx) or ({}, {})
            if self._can_lock(self._meta_a, meta_b, pos):
                start = max(0.0, self._in_cue(tr))
                bar_b = next((t for t in meta_b.get("downbeats") or [] if t >= start - 0.01), start)
                ratio_b = self.compute_beatmatch_state(self._meta_a["bpm"], meta_b["bpm"], 0.0, "hold_a")[1]
                lead = max(0.0, bar_b - start) * ratio_b
        return float(next((t - lead for t in self._meta_a.get("downbeats") or [] if t - lead >= pos + 0.35), pos + 0.5))

    @staticmethod
    def _can_lock(meta_a: dict[str, Any], meta_b: dict[str, Any], pos: float) -> bool:
        if not (meta_a.get("bpm") and meta_b.get("bpm") and meta_a.get("beats") and meta_b.get("beats")):
            return False
        from mix_planner import GRID_SLIP, _slip
        cue = float(meta_b.get("defaultInCue") or 0.0)
        return (effective_bpm_with_multiplier(float(meta_a["bpm"]), float(meta_b["bpm"]))[2] <= AUTO_BEATMATCH_MAX_DIFF
                and _slip(meta_a, pos - 20, pos + 8) < GRID_SLIP and _slip(meta_b, cue, cue + 24) < GRID_SLIP)

    def trigger_mix_now(self, preset_override: str | None = None) -> dict[str, Any]:
        """Start the next song on the next bar. `by_hand` leaves the way to it to the crossfader."""
        with self._lock:
            if self._mode != "playlist" or self._src_a is None or self._in_transition:
                return {"ok": False, "reason": "not_mixable"}
            next_idx = self._current_index + 1
            if next_idx >= len(self._tracks):
                return {"ok": False, "reason": "no_next_track"}
            self._mix_now_requested = True
            self._mix_now_preset = preset_override
            self._mix_now_target_sec = target = self._mix_now_target_locked(next_idx)
            pos_a = self._src_a.position_sec
            if self._armed_index != next_idx:
                self._arm_next_deck_async(next_idx)
            return {"ok": True, "scheduledAt": round(target, 3), "inSeconds": round(max(0.0, target - pos_a), 2)}

    def hand_back(self) -> dict[str, Any]:
        """Drop a transition by hand, or one still waiting for its bar. A goes on alone."""
        with self._lock:
            waiting = self._mix_now_requested and self._mix_now_preset == "by_hand"
            if not waiting and not self._by_hand_locked():
                return {"ok": False}
            if self._in_transition:
                pos = self._audible_pos_a()
                nxt = self._current_index + 1
                if pos >= self._out_cue(self._transition_for(self._current_index, nxt, self._meta_a, self._meta_b)) - 1.0:
                    self._skip_transition_for_idx = self._current_index   # or Auto would start it again at once
                self._discard_b()
                self._deck_b_dsp.reset(initial_gain=0.0)
            self._mix_now_requested, self._mix_now_preset = False, None
            self._fader = self._fader_now = 0.0
        self._emit({"event": "transitionState", "active": False, "progress": 0.0})
        return {"ok": True}

    def update_transitions(self, transitions, *, playlist_id=None, replace=False):
        with self._lock:
            if playlist_id is not None and playlist_id != self._playlist_id:
                return
            previous = self._transitions
            updated = {} if replace else dict(previous)
            for tr in transitions:
                mig = migrate_transition(tr)
                if mig:
                    updated[self._pair_key(mig["from_track_id"], mig["to_track_id"])] = mig
            self._transitions = updated
            idx = self._current_index
            if 0 <= idx < len(self._tracks) - 1 and not self._in_transition:
                key = self._pair_key(self._tracks[idx]["videoId"], self._tracks[idx + 1]["videoId"])
                if previous.get(key) != updated.get(key):
                    self._discard_b()

    def set_repeat_one(self, enabled: bool) -> None:
        with self._lock:
            self._repeat_one = enabled
            if enabled and not self._in_transition:
                self._discard_b()

    def update_queue(self, tracks, current_index, transitions=None):
        """Keep A playing. Cancel a blend if its destination was removed or moved."""
        with self._lock:
            idx = int(current_index)
            old = self._current_index
            if not (0 <= idx < len(tracks) and 0 <= old < len(self._tracks)):
                return {"ok": False}
            def identity(row):
                return row.get("uid") or row["videoId"]

            playing = identity(self._tracks[old])
            if identity(tracks[idx]) != playing:
                # The caller was a moment behind (a transition just ended). What sounds is right.
                idx = next((i for i, row in enumerate(tracks) if identity(row) == playing), -1)
                if idx < 0:
                    return {"ok": False}
            old_next = identity(self._tracks[old + 1]) if old + 1 < len(self._tracks) else ""
            new_next = identity(tracks[idx + 1]) if idx + 1 < len(tracks) else ""
            self._tracks = [dict(t) for t in tracks]
            self._current_index = idx
            if old_next != new_next:
                blending = self._in_transition
                self._discard_b()
                if blending:
                    self._deck_a_dsp.beat_loop.reset()
                    self._emit({"event": "transitionState", "active": False, "progress": 0.0})
            elif old != idx:
                if self._armed_index >= 0:
                    self._armed_index = idx + 1
                self._arm_token = None
                self._arming_index = -1
            if transitions is not None:
                self.update_transitions(transitions, replace=True)
        self._prefetch_ahead(idx)
        return {"ok": True, "currentIndex": idx, "nextVideoId": tracks[idx + 1]["videoId"] if new_next else ""}

    def play_queue(
        self,
        playlist_id: str,
        tracks: list[dict[str, Any]],
        start_index: int = 0,
        transitions: list[dict[str, Any]] | None = None,
        start_sec: float = 0.0,
        generation: int | None = None,
        paused: bool = False,
        session=None,
        repeat_one=None,
        keep: bool = False,
    ) -> dict[str, Any]:
        """Play a queue from a song. With `keep`, what is playing goes on until the new song is
        ready, and a song that is already coming in through a transition is not started again."""
        if generation is None:
            generation = self.reserve_transport()
        if not tracks:
            raise ValueError("empty_tracks")
        idx = max(0, min(len(tracks) - 1, int(start_index)))
        track = tracks[idx]
        vid = str(track.get("videoId") or "")
        local_path = track.get("localPath") or track.get("path")
        with self._lock:
            before = self._playing_identity_locked()
        if keep and start_sec <= 0.0:
            result = self._take_over(tracks, idx, transitions, generation, session, repeat_one, paused, None)
            if result:
                return result

        audio_path = self.cache.ensure(vid, local_path, timeout=90.0)
        if not self._current(generation):
            raise RuntimeError("superseded")
        self._measure_level(vid, audio_path)
        meta = self.analyzer.get_or_fast_fallback(
            vid, local_path=local_path, duration=float(track.get("duration") or 180.0), priority=0
        ) if hasattr(self.analyzer, "get_or_fast_fallback") else self.analyzer.ensure_sync(vid, local_path, include_waveform=False)

        src_a_new = StreamDeckSource(audio_path, start_sec=start_sec, rate=SAMPLE_RATE)
        src_a_new.prebuffer(min_sec=0.15, timeout=2.0)

        if keep and start_sec <= 0.0:
            # The old queue may have moved on by itself while this song was loading.
            result = self._take_over(tracks, idx, transitions, generation, session, repeat_one, paused, before)
            if result:
                src_a_new.close()
                return result

        with self._lock:
            if not self._current(generation):
                src_a_new.close()
                raise RuntimeError("superseded")
            tail = self._capture_tail_locked()
            self._close_decks()
            if session is not None:
                self._session = session
            if repeat_one is not None:
                self._repeat_one = repeat_one
            self._playlist_id = playlist_id
            self._tracks = [dict(t) for t in tracks]
            self._transitions = {}
            for tr in transitions or []:
                mig = migrate_transition(tr)
                if mig:
                    self._transitions[self._pair_key(mig["from_track_id"], mig["to_track_id"])] = mig
            self._current_index = idx
            self._skip_transition_for_idx = -1
            self._meta_a = meta
            self._deck_a_gain_db = self._level_db(meta)
            init_ratio_a = clamp(1.0 / max(0.70, self._live_tempo_scale), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            init_eq_a = (self._live[0].eq[0], self._live[0].eq[1], self._live[0].eq[2])
            init_flt_a = clamp(0.5 + 0.5 * self._live[0].filter, 0.0, 1.0)
            self._deck_a_dsp.prewarm(
                src_a_new.read,
                initial_ratio=init_ratio_a,
                initial_gain=1.0,
                eq_gains=init_eq_a,
                filter_y=init_flt_a,
                entry_fade_ms=0.0,
            )
            self._deck_b_dsp.reset(initial_gain=0.0)
            self._src_a = src_a_new
            self._mode = "playlist"
            self._paused = paused if self._pause_override is None else self._pause_override
            session = self._session
            self._tail = None if self._paused else tail
            if self._out is not None and tail is None:
                self._out.flush()
            self._wake_event.set()

        self._prefetch_ahead(idx)
        self._emit({"event": "transitionState", "session": session, "active": False, "progress": 0.0})
        self._emit({
            "event": "trackChanged",
            "session": session,
            "playlistId": playlist_id,
            "index": idx,
            "videoId": vid,
            "uid": track.get("uid"),
            "position": round(max(0.0, float(start_sec)), 3),
            "duration": float(meta.get("duration") or track.get("duration") or 0.0),
            "bpm": meta.get("bpm"),
            "camelot": meta.get("camelot"),
        })
        return {"ok": True, "index": idx, "videoId": vid, "position": round(max(0.0, float(start_sec)), 3), "duration": meta.get("duration", 0.0)}

    @staticmethod
    def _identity(row: dict[str, Any]) -> str:
        return str(row.get("uid") or row.get("videoId") or "")

    def _playing_identity_locked(self) -> str:
        if self._mode != "playlist" or self._src_a is None or not 0 <= self._current_index < len(self._tracks):
            return ""
        return self._identity(self._tracks[self._current_index])

    def _capture_tail_locked(self) -> np.ndarray | None:
        """The next 0.12 s of what is playing, fading out, so a skip never clicks or leaves a hole."""
        if self._mode != "playlist" or self._paused or self._src_a is None or self._src_a.eof:
            return None
        dsp = self._deck_a_dsp
        n = int(0.12 * SAMPLE_RATE) // SUB_BLOCK * SUB_BLOCK
        eq = (dsp.eq._sm_low.state, dsp.eq._sm_mid.state, dsp.eq._sm_high.state)
        ratio = 1.0 / max(0.5, self._cur_playback_rate or 1.0)
        gain = 10.0 ** (self._deck_a_gain_db / 20.0)
        level = float(dsp.vol_smoother.state)
        blocks = [
            dsp.pull_and_process(SUB_BLOCK, self._src_a.read, ratio, gain, level, eq,
                                 0.5 * (float(dsp.flt._sm_d.state) + 1.0))
            for _ in range(n // SUB_BLOCK)
        ]
        fade = 0.5 * (1.0 + np.cos(np.pi * np.arange(n, dtype=np.float32) / n))
        return np.vstack(blocks) * fade.astype(np.float32)[:, None]

    def _take_over(self, tracks, idx, transitions, generation, session, repeat_one, paused, before):
        """Adopt a new queue without restarting a song that is already sounding.

        `before` is None when the request arrives: only a song coming in through a transition
        counts. Later it is what was playing then: a song reached on its own also counts.
        """
        with self._lock:
            if not self._current(generation) or not self._playing_identity_locked():
                return None
            target = self._identity(tracks[idx])
            nxt = self._current_index + 1
            coming = self._in_transition and self._src_b is not None and nxt < len(self._tracks) \
                and self._identity(self._tracks[nxt]) == target
            arrived = before is not None and before != target and self._playing_identity_locked() == target
            if not coming and not arrived:
                return None
            tail = None
            speed = 1.0
            if coming:
                tail = self._capture_tail_locked()
                cfg = self._trans_cfg
                _ra, ratio_b, _bpm, _sync, _ = self.compute_beatmatch_state(
                    float(self._meta_a.get("bpm") or 120.0), float(self._meta_b.get("bpm") or 120.0),
                    self._trans_elapsed_samples / float(max(1, self._trans_total_samples)),
                    str(cfg.get("beatmatch_mode") or "ramp"),
                    float(cfg.get("speed_override_a", 1.0)), float(cfg.get("speed_override_b", 1.0)), 1.0)
                speed = 1.0 / max(0.5, ratio_b)
            if session is not None:
                self._session = session
            if repeat_one is not None:
                self._repeat_one = repeat_one
            self._tracks = [dict(t) for t in tracks]
            if transitions is not None:
                self.update_transitions(transitions, replace=True)
            if coming:
                events = self._promote_deck_b_locked(idx, speed, 1.0)
                self._tail = tail
            else:
                self._current_index = idx
                self._discard_b()
                events = [{"event": "transitionState", "active": False, "progress": 1.0}, self._track_event_locked()]
            self._paused = paused if self._pause_override is None else self._pause_override
            position = self._audible_pos_a()
            session = self._session
            duration = float(self._meta_a.get("duration") or 0.0)
            self._wake_event.set()
        self._prefetch_ahead(idx)
        for ev in events:
            self._emit({**ev, "session": session})
        return {"ok": True, "index": idx, "videoId": str(tracks[idx].get("videoId") or ""),
                "position": round(position, 3), "duration": duration}

    def _track_event_locked(self) -> dict[str, Any]:
        track = self._tracks[self._current_index]
        return {
            "event": "trackChanged",
            "playlistId": self._playlist_id,
            "index": self._current_index,
            "videoId": str(track.get("videoId") or ""),
            "uid": track.get("uid"),
            "position": round(self._audible_pos_a(), 3),
            "duration": float(self._meta_a.get("duration") or 0.0),
            "bpm": self._meta_a.get("bpm"),
            "camelot": self._meta_a.get("camelot"),
        }

    def pause(self) -> None:
        with self._lock:
            if self._mode == "preview":
                self._pv_paused = True
                # Phase 5 #4: pausing resets preview cleanly to the start of pre-roll on next Play!
                self._pv_reset_loop_locked()
            else:
                self._pause_override = self._paused = True
            if self._out is not None:
                self._out.flush()

    def resume(self) -> None:
        with self._lock:
            if self._mode == "preview":
                self._pv_paused = False
            else:
                self._pause_override = self._paused = False
            self._wake_event.set()

    def stop(self) -> None:
        with self._lock:
            self.reserve_transport()
            self._mode = "idle"
            self._paused = False
            self._pv_paused = False
            self._close_decks()
            self._pv_src_a = None
            self._pv_src_b = None
            self._vu_a = self._vu_b = self._vu_l = self._vu_r = 0.0
            if self._out is not None:
                self._out.flush()

    def _next_mix_info_locked(self) -> tuple[float, float, bool]:
        """Return (nextMixStartSec, nextMixDurationSec, nextMixBypass) for the current track -> next track pair."""
        if self._repeat_one or self._mode != "playlist" or self._current_index < 0 or (self._current_index + 1) >= len(self._tracks):
            return (-1.0, 0.0, False)
        next_idx = self._current_index + 1
        if self._in_transition:
            meta_b_est, tr = self._meta_b, self._trans_cfg
        else:
            coming = self._upcoming(next_idx)
            if coming is None:
                return (-1.0, 0.0, False)
            meta_b_est, tr = coming
        if is_bypass_transition(tr):
            return (-1.0, 0.0, True)
        bars = int(tr.get("bars") if tr.get("bars") is not None else 8)
        if bars <= 0:
            return (-1.0, 0.0, False)
        out_cue = self._out_cue(tr)
        bpm_a = float(self._meta_a.get("bpm") or 120.0)
        bpm_b = float(meta_b_est.get("bpm") or bpm_a)
        bm_mode = str(tr.get("beatmatch_mode") or "ramp")
        spd_a = clamp(float(tr.get("speed_override_a", 1.0)), 0.75, 1.30)
        spd_b = clamp(float(tr.get("speed_override_b", 1.0)), 0.75, 1.30)
        t_sec = transition_duration_sec(bars, bpm_a, bpm_b, bm_mode, spd_a, spd_b)
        if t_sec <= 0.05:
            return (-1.0, 0.0, False)
        return (round(out_cue, 3), round(t_sec, 3), False)

    def _compute_preview_timeline_locked(self) -> dict[str, Any]:
        """Compute strictly continuous, latency-compensated preview playhead coordinates."""
        pre = self._pv_preroll_samples
        tr = self._pv_trans_samples
        post = self._pv_postroll_samples
        total = max(1, pre + tr + post)
        out_lat = self._out.latency_sec() if (self._out is not None and hasattr(self._out, "latency_sec")) else 0.0
        lat_samp = max(0, int(round(out_lat * SAMPLE_RATE)))
        if self._pv_has_wrapped:
            ph = (self._pv_phase_sample - lat_samp) % total
        else:
            ph = max(0, self._pv_phase_sample - lat_samp)

        bpm_a = float(self._pv_meta_a.get("bpm") or 120.0)
        bpm_b = float(self._pv_meta_b.get("bpm") or 120.0)
        speed_a_pv = clamp(float(self._pv_trans.get("speed_override_a", self._pv_trans.get("speedA", 1.0))), 0.75, 1.30)
        speed_b_pv = clamp(float(self._pv_trans.get("speed_override_b", self._pv_trans.get("speedB", 1.0))), 0.75, 1.30)
        bm_mode = str(self._pv_trans.get("beatmatch_mode") or ("ramp" if self._pv_trans.get("beatmatch", True) else "off"))
        bars_raw = int(self._pv_trans.get("bars") if self._pv_trans.get("bars") is not None else 8)
        bars_vis = bars_raw if bars_raw > 0 and tr > 0 else 2      # the editor draws 2 bars around a cut
        bar_a = (60.0 / max(bpm_a * speed_a_pv, 40.0)) * 4.0
        trans_a_vis = max(0.5, bars_vis * bar_a)
        trans_b_vis = max(0.5, bars_vis * self._preview_bar_b(bpm_a, bpm_b, bm_mode, speed_a_pv, speed_b_pv))

        if ph < pre:
            p_name = "preroll"
            tp = 0.0
            phase_prog = ph / float(max(1, pre))
            rem_pre_sec = (pre - ph) / float(SAMPLE_RATE)
            timeline_t = -(rem_pre_sec / trans_a_vis)
        elif tr > 0 and ph < pre + tr:
            p_name = "transition"
            tp = (ph - pre) / float(max(1, tr))
            phase_prog = tp
            # The waveform is drawn in beats. While the tempo ramps, beats do not advance
            # evenly in time, and the playhead has to follow them.
            tr_sec = tr / float(SAMPLE_RATE)
            beats = [self.compute_beat_phase(bpm_a, bpm_b, x, tr_sec, bm_mode, speed_a_pv, speed_b_pv) for x in (tp, 1.0)]
            timeline_t = beats[0] / max(1e-6, beats[1])
        else:
            p_name = "postroll"
            tp = 1.0
            phase_prog = (ph - (pre + tr)) / float(max(1, post))
            post_el_sec = (ph - (pre + tr)) / float(SAMPLE_RATE)
            timeline_t = (1.0 if tr > 0 else 0.0) + (post_el_sec / trans_b_vis)

        return {
            "phase": p_name,
            "loopProgress": round(ph / float(total), 5),
            "phaseProgress": round(clamp(phase_prog, 0.0, 1.0), 5),
            "transitionProgress": round(tp, 5),
            "timelineT": round(timeline_t, 6),
            "prerollSec": round(pre / float(SAMPLE_RATE), 3),
            "transitionSec": round(tr / float(SAMPLE_RATE), 3),
            "postrollSec": round(post / float(SAMPLE_RATE), 3),
        }

    def seek(self, sec: float, generation=None) -> dict[str, Any]:
        """Seek Deck A with full Spotify-grade transition awareness:
        1. Before out_cue -> solo Deck A (pre-arms Deck B synchronously if close to out_cue!).
        2. Inside [out_cue, out_cue + T_sec) -> sync BOTH Deck A & B at exact progress t.
        3. Past out_cue + T_sec (active non-bypass mix) -> cleanly promote to Track B.
        4. Bypass ('Sin mix') -> full Track A timeline without mix window or early promotion.
        """
        with self._lock:
            if generation is None:
                generation = self.reserve_transport()
            if not self._current(generation):
                raise RuntimeError("superseded")
            if self._mode != "playlist" or self._current_index < 0 or self._current_index >= len(self._tracks):
                return {"ok": False}
            cur_idx = self._current_index
            track = self._tracks[cur_idx]
            vid = str(track.get("videoId") or "")
            local_path = track.get("localPath") or track.get("path")
            dur = float(self._meta_a.get("duration") or 0.0)
            target = clamp(float(sec), 0.0, max(0.0, dur - 0.25)) if dur > 0 else max(0.0, float(sec))
            meta_a = dict(self._meta_a)
            has_next = not self._repeat_one and (cur_idx + 1) < len(self._tracks)
            next_track = dict(self._tracks[cur_idx + 1]) if has_next else None
            was_paused = self._paused
            pl_id = self._playlist_id
            tracks_snap = list(self._tracks)
            transitions_snap = list(self._transitions.values())

        audio_path_a = self.cache.ensure(vid, local_path, timeout=45.0)

        enter_trans = False
        promote_next = False
        prearm_b_sync = False
        trans_cfg: dict[str, Any] = {}
        meta_b: dict[str, Any] = {}
        audio_path_b: Path | None = None
        elapsed_samples = 0
        total_samples = 1
        pos_b_sec = 0.0
        t_prog = 0.0

        if has_next and next_track is not None:
            next_vid = str(next_track.get("videoId") or "")
            next_local = next_track.get("localPath") or next_track.get("path")
            with self._lock:
                meta_b_hint = self._meta_b if self._armed_index == (cur_idx + 1) else None
            if meta_b_hint is None:
                meta_b_hint = self._plan_meta(next_vid)
            tr_cand = self._transition_for(cur_idx, cur_idx + 1, meta_a, meta_b_hint)
            if not is_bypass_transition(tr_cand):
                out_est = self._out_cue(tr_cand)
                bars_est = int(tr_cand.get("bars") if tr_cand.get("bars") is not None else 8)
                # Resolve exact Deck B metadata whenever target is near, inside, or past out_cue!
                if bars_est > 0 and target >= max(0.0, out_est - PREBUFFER_LEAD_SEC):
                    meta_b = self.analyzer.ensure_sync(next_vid, next_local, include_waveform=False)
                    trans_cfg = self._transition_for(cur_idx, cur_idx + 1, meta_a, meta_b)
                    if not is_bypass_transition(trans_cfg):
                        out_start = self._out_cue(trans_cfg)
                        in_start = self._in_cue(trans_cfg)
                        bars = int(trans_cfg.get("bars") if trans_cfg.get("bars") is not None else 8)
                        spd_a = float(trans_cfg.get("speed_override_a", 1.0))
                        spd_b = float(trans_cfg.get("speed_override_b", 1.0))
                        bpm_a = float(meta_a.get("bpm") or 120.0)
                        bpm_b = float(meta_b.get("bpm") or 120.0)
                        st_seek_ref = evaluate_transition(
                            trans_cfg, 0.0, bpm_a * spd_a, bpm_b * spd_b,
                            meta_a.get("camelot"), meta_b.get("camelot"),
                            float(meta_a.get("energyAvg") or 0.5), float(meta_b.get("energyAvg") or 0.5),
                            0.0, float(meta_a.get("duration") or 180.0), float(meta_b.get("duration") or 180.0),
                        )
                        bm_mode = str(st_seek_ref.get("beatmatchMode") or trans_cfg.get("beatmatch_mode") or "ramp")
                        t_sec = transition_duration_sec(bars, bpm_a, bpm_b, bm_mode, spd_a, spd_b)
                        ea = bpm_a * spd_a
                        _, eb_matched, rel, mult = effective_bpm_with_multiplier(ea, bpm_b * spd_b)
                        is_ramp_sync = bm_mode in ("ramp", "half_double_smart") and rel <= AUTO_BEATMATCH_MAX_DIFF
                        span_a_src = (
                            (t_sec / max(40.0, bpm_a)) * (0.5 * (ea + eb_matched))
                            if is_ramp_sync
                            else (t_sec * spd_a)
                        )

                        if bars > 0 and t_sec > 0.05:
                            if out_start <= target < (out_start + span_a_src):
                                delta_a_src = target - out_start
                                if is_ramp_sync:
                                    # Invert exact cumulative Track A source integral for zero-phase-error seek!
                                    lo_p, hi_p = 0.0, 1.0
                                    for _ in range(28):
                                        mid_p = 0.5 * (lo_p + hi_p)
                                        src_a_mid = (t_sec / max(40.0, bpm_a)) * (
                                            ea * mid_p + (eb_matched - ea) * beatmatch_ramp_integral(mid_p)
                                        )
                                        if src_a_mid < delta_a_src:
                                            lo_p = mid_p
                                        else:
                                            hi_p = mid_p
                                    t_prog = clamp(0.5 * (lo_p + hi_p), 0.0, 0.999)
                                else:
                                    t_prog = clamp(delta_a_src / max(0.05, span_a_src), 0.0, 0.999)

                                elapsed_samples = int(round(t_prog * t_sec * SAMPLE_RATE))
                                total_samples = max(BLOCK_SIZE, int(round(t_sec * SAMPLE_RATE)))

                                delay_b_sec = max(0.0, -in_start)
                                trans_sec_elapsed = t_prog * t_sec
                                active_b_window_sec = max(0.0, trans_sec_elapsed - delay_b_sec)
                                if is_ramp_sync:
                                    t_delay = clamp(delay_b_sec / max(0.05, t_sec), 0.0, 1.0)
                                    if t_prog <= t_delay:
                                        elapsed_b = 0.0
                                    else:
                                        int_bpm = (
                                            ea * (t_prog - t_delay)
                                            + (eb_matched - ea) * (beatmatch_ramp_integral(t_prog) - beatmatch_ramp_integral(t_delay))
                                        )
                                        elapsed_b = (t_sec / max(40.0, bpm_b * mult)) * int_bpm
                                elif bm_mode == "hold_a" and rel <= AUTO_BEATMATCH_MAX_DIFF:
                                    elapsed_b = active_b_window_sec * (ea / max(40.0, bpm_b * mult))
                                else:
                                    elapsed_b = active_b_window_sec * spd_b
                                pos_b_sec = max(0.0, max(0.0, in_start) + elapsed_b)
                                audio_path_b = self.cache.ensure(next_vid, next_local, timeout=45.0)
                                enter_trans = True
                            elif target >= (out_start + span_a_src):
                                # Past active mix window -> cleanly promote to Track B instead of trapping in dead tail!
                                promote_next = True
                            elif (out_start - target) <= 3.5:
                                # Close before out_cue -> pre-arm Deck B synchronously so transition NEVER misses near EOF!
                                pos_b_sec = max(0.0, in_start)
                                audio_path_b = self.cache.ensure(next_vid, next_local, timeout=45.0)
                                prearm_b_sync = True

        if promote_next and has_next:
            with self._lock:
                was_in_tr = self._in_transition
            if was_in_tr:
                self._emit({"event": "transitionState", "active": False, "progress": 1.0})
            res_next = self.play_queue(pl_id, tracks_snap, cur_idx + 1, transitions_snap, start_sec=0.0, generation=generation, paused=was_paused)
            return {
                "ok": bool(res_next.get("ok")),
                "promoted": True,
                "index": cur_idx + 1,
                "videoId": str(next_track.get("videoId") or "") if next_track else "",
                "position": 0.0,
                "inTransition": False,
                "transitionProgress": 0.0,
                "deckBPosition": 0.0,
            }

        src_a_new = StreamDeckSource(audio_path_a, start_sec=target, rate=SAMPLE_RATE)
        src_a_new.prebuffer(min_sec=0.15, timeout=1.5)
        src_b_new: StreamDeckSource | None = None
        if (enter_trans or prearm_b_sync) and audio_path_b is not None:
            src_b_new = StreamDeckSource(audio_path_b, start_sec=pos_b_sec, rate=SAMPLE_RATE)
            src_b_new.prebuffer(min_sec=0.25, timeout=1.5)

        ev_trans: dict | None = None
        with self._lock:
            self._fx_tail = None
            if not self._current(generation) or self._mode != "playlist" or self._current_index != cur_idx or self._tracks != tracks_snap:
                src_a_new.close()
                if src_b_new:
                    src_b_new.close()
                return {"ok": False}
            if self._src_a:
                self._src_a.close()
            if self._src_b:
                self._src_b.close()
                self._src_b = None

            self._arm_token = None
            self._src_a = src_a_new
            self._mix_now_requested = False
            self._post_ramp_active = False
            self._skip_transition_for_idx = -1

            if enter_trans and src_b_new is not None:
                bpm_a_s = float(meta_a.get("bpm") or 120.0)
                bpm_b_s = float(meta_b.get("bpm") or 120.0)
                spd_a_s = clamp(float(trans_cfg.get("speed_override_a", 1.0)), 0.75, 1.30)
                spd_b_s = clamp(float(trans_cfg.get("speed_override_b", 1.0)), 0.75, 1.30)
                st_p = evaluate_transition(
                    trans_cfg, t_prog, bpm_a_s * spd_a_s, bpm_b_s * spd_b_s,
                    meta_a.get("camelot"), meta_b.get("camelot"),
                    float(meta_a.get("energyAvg") or 0.5), float(meta_b.get("energyAvg") or 0.5),
                    0.0, float(meta_a.get("duration") or 180.0), float(meta_b.get("duration") or 180.0),
                )
                bm_s = str(st_p.get("beatmatchMode") or trans_cfg.get("beatmatch_mode") or "ramp")
                ra_s, rb_s, _, _, _ = self.compute_beatmatch_state(
                    bpm_a_s, bpm_b_s, t_prog, bm_s, spd_a_s, spd_b_s, self._live_tempo_scale
                )
                eq_a_s = (st_p["eqA"][0] * self._live[0].eq[0], st_p["eqA"][1] * self._live[0].eq[1], st_p["eqA"][2] * self._live[0].eq[2])
                eq_b_s = (st_p["eqB"][0] * self._live[1].eq[0], st_p["eqB"][1] * self._live[1].eq[1], st_p["eqB"][2] * self._live[1].eq[2])
                flt_a_s = clamp(float(st_p["filterYA"]) + 0.5 * float(self._live[0].filter), 0.0, 1.0)
                flt_b_s = clamp(float(st_p["filterYB"]) + 0.5 * float(self._live[1].filter), 0.0, 1.0)
                self._deck_a_dsp.prewarm(
                    src_a_new.read, initial_ratio=ra_s, initial_gain=float(st_p["gainA"]),
                    eq_gains=eq_a_s, filter_y=flt_a_s, entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                )
                self._deck_b_dsp.prewarm(
                    src_b_new.read, initial_ratio=rb_s, initial_gain=float(st_p["gainB"]),
                    eq_gains=eq_b_s, filter_y=flt_b_s, entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                    key_shift=float(trans_cfg.get("key_shift_b") or 0.0),
                )
                self._src_b = src_b_new
                self._meta_b = meta_b
                self._deck_b_gain_db = self._level_db(meta_b)
                self._armed_index = cur_idx + 1
                self._arming_index = -1
                self._armed_in_cue = self._in_cue(trans_cfg)
                self._in_transition = True
                self._trans_cfg = trans_cfg
                self._trans_pre_speed_a = spd_a_s
                self._trans_elapsed_samples = elapsed_samples
                self._trans_total_samples = total_samples
                ev_trans = {
                    "event": "transitionState",
                    "active": True,
                    "progress": round(t_prog, 4),
                    "fromVideoId": vid,
                    "toVideoId": str(next_track.get("videoId") or "") if next_track else "",
                    "presetName": trans_cfg.get("preset_name", "auto"),
                }
            else:
                init_ratio_a = clamp(1.0 / max(0.70, self._live_tempo_scale), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                init_eq_a = (self._live[0].eq[0], self._live[0].eq[1], self._live[0].eq[2])
                init_flt_a = clamp(0.5 + 0.5 * self._live[0].filter, 0.0, 1.0)
                self._deck_a_dsp.prewarm(
                    src_a_new.read, initial_ratio=init_ratio_a, initial_gain=1.0,
                    eq_gains=init_eq_a, filter_y=init_flt_a, entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                )
                was_in = self._in_transition
                self._in_transition = False
                if prearm_b_sync and src_b_new is not None:
                    bpm_a_p = float(meta_a.get("bpm") or 120.0)
                    bpm_b_p = float(meta_b.get("bpm") or 120.0)
                    spd_a_p = clamp(float(trans_cfg.get("speed_override_a", 1.0)), 0.75, 1.30)
                    spd_b_p = clamp(float(trans_cfg.get("speed_override_b", 1.0)), 0.75, 1.30)
                    st0_p = evaluate_transition(
                        trans_cfg, 0.0, bpm_a_p * spd_a_p, bpm_b_p * spd_b_p,
                        meta_a.get("camelot"), meta_b.get("camelot"),
                        float(meta_a.get("energyAvg") or 0.5), float(meta_b.get("energyAvg") or 0.5),
                        0.0, float(meta_a.get("duration") or 180.0), float(meta_b.get("duration") or 180.0),
                    )
                    bm_p = str(st0_p.get("beatmatchMode") or trans_cfg.get("beatmatch_mode") or "ramp")
                    _, rb0_p, _, _, _ = self.compute_beatmatch_state(
                        bpm_a_p, bpm_b_p, 0.0, bm_p, spd_a_p, spd_b_p, self._live_tempo_scale
                    )
                    soft_p = normalize_soft_entry_beats(trans_cfg.get("soft_entry_beats", 0.0))
                    entry_ms_p = 0.0 if soft_p > 0.0 else (BOUNDARY_MICRO_RAMP_MS if float(st0_p["gainB"]) > 1e-4 else DECK_B_ENTRY_FADE_MS)
                    eq_b_p = (st0_p["eqB"][0] * self._live[1].eq[0], st0_p["eqB"][1] * self._live[1].eq[1], st0_p["eqB"][2] * self._live[1].eq[2])
                    flt_b_p = clamp(float(st0_p["filterYB"]) + 0.5 * float(self._live[1].filter), 0.0, 1.0)
                    self._deck_b_dsp.prewarm(
                        src_b_new.read, initial_ratio=rb0_p, initial_gain=float(st0_p["gainB"]),
                        eq_gains=eq_b_p, filter_y=flt_b_p, entry_fade_ms=entry_ms_p,
                        key_shift=float(trans_cfg.get("key_shift_b") or 0.0),
                    )
                    self._src_b = src_b_new
                    self._meta_b = meta_b
                    self._deck_b_gain_db = self._level_db(meta_b)
                    self._armed_index = cur_idx + 1
                    self._arming_index = -1
                    self._armed_in_cue = self._in_cue(trans_cfg)
                else:
                    if src_b_new:
                        src_b_new.close()
                    self._deck_b_dsp.reset(initial_gain=0.0)
                    self._armed_index = -1
                    self._arming_index = -1
                    self._armed_in_cue = -1.0
                if was_in:
                    ev_trans = {"event": "transitionState", "active": False, "progress": 0.0}

            if self._out is not None:
                self._out.flush()
            self._wake_event.set()

        if ev_trans:
            self._emit(ev_trans)
        return {
            "ok": True,
            "promoted": False,
            "position": round(target, 3),
            "inTransition": enter_trans,
            "transitionProgress": round(t_prog, 4) if enter_trans else 0.0,
            "deckBPosition": round(pos_b_sec, 3) if enter_trans else 0.0,
        }

    def next_track(self, generation=None, keep: bool = True) -> dict[str, Any]:
        with self._lock:
            if generation is None:
                generation = self.reserve_transport()
            if not self._current(generation):
                raise RuntimeError("superseded")
            if not self._tracks:
                return {"ok": False}
            nxt = self._current_index + 1
            if nxt >= len(self._tracks):
                self.stop()
                self._emit({"event": "ended"})
                return {"ok": True, "ended": True}
            pl_id = self._playlist_id
            tracks = list(self._tracks)
            transitions = list(self._transitions.values())
        return self.play_queue(pl_id, tracks, nxt, transitions, start_sec=0.0, generation=generation, keep=keep)

    def previous_track(self, generation=None) -> dict[str, Any]:
        with self._lock:
            if generation is None:
                generation = self.reserve_transport()
            if not self._current(generation):
                raise RuntimeError("superseded")
            if not self._tracks:
                return {"ok": False}
            pos = self._audible_pos_a()
            rewind = pos > 3.0 or self._current_index <= 0
            prev = self._current_index - 1
            pl_id = self._playlist_id
            tracks = list(self._tracks)
            transitions = list(self._transitions.values())
        if rewind:
            return self.seek(0.0, generation)
        return self.play_queue(pl_id, tracks, prev, transitions, start_sec=0.0, generation=generation)

    def status(self) -> dict[str, Any]:
        with self._lock:
            if self._mode == "idle":
                return {"mode": "idle", "idle": True, "paused": False, "position": 0.0, "duration": 0.0, "playbackRate": 1.0}
            if self._mode == "preview":
                total = max(1, self._pv_preroll_samples + self._pv_trans_samples + self._pv_postroll_samples)
                return {
                    "mode": "preview",
                    "idle": False,
                    "paused": self._pv_paused,
                    "loopProgress": round(self._pv_phase_sample / float(total), 4),
                    "inTransition": self._pv_preroll_samples <= self._pv_phase_sample < (self._pv_preroll_samples + self._pv_trans_samples),
                }
            vid = str(self._tracks[self._current_index].get("videoId") or "") if 0 <= self._current_index < len(self._tracks) else ""
            pos = self._audible_pos_a()
            dur = float(self._meta_a.get("duration") or 0.0)
            mix_start_s, mix_dur_s, mix_bypass = self._next_mix_info_locked()
            return {
                "mode": "playlist",
                "idle": False,
                "paused": self._paused,
                "playlistId": self._playlist_id,
                "index": self._current_index,
                "videoId": vid,
                "position": round(pos, 3),
                "duration": round(dur, 3),
                "volume": self._volume,
                "muted": self._muted,
                "playbackRate": round(self._cur_playback_rate, 4),
                "inTransition": self._in_transition,
                "transitionProgress": self._progress_locked(),
                "byHand": self._by_hand_locked(),
                "nextMixStartSec": mix_start_s,
                "nextMixDurationSec": mix_dur_s,
                "nextMixBypass": mix_bypass,
                "vuA": round(self._vu_a, 3),
                "vuB": round(self._vu_b, 3),
                "vuL": round(self._vu_l, 3),
                "vuR": round(self._vu_r, 3),
            }

    # ── Live Loop Preview API ────────────────────────────────────────────────

    @staticmethod
    def _preview_bar_b(bpm_a: float, bpm_b: float, mode: str, speed_a: float, speed_b: float) -> float:
        """Seconds of the incoming song in one bar of the mix, as the editor draws it: its own
        bar (counted in half or double time when that is how it is matched), or as much as
        plays during a bar of the outgoing song when the two are not synchronized."""
        a, b, rel, _ = effective_bpm_with_multiplier(max(40.0, bpm_a * speed_a), max(40.0, bpm_b * speed_b))
        return 240.0 / (b if mode != "off" and rel <= AUTO_BEATMATCH_MAX_DIFF else a)

    def _compute_preview_timings(self, tr: dict[str, Any], meta_a: dict, meta_b: dict) -> tuple[float, float, float, float, float]:
        trans = migrate_transition(tr) or tr
        bpm_a = float(meta_a.get("bpm") or 120.0)
        bpm_b = float(meta_b.get("bpm") or 120.0)
        speed_a = clamp(float(trans.get("speed_override_a", trans.get("speedA", 1.0))), 0.75, 1.30)
        speed_b = clamp(float(trans.get("speed_override_b", trans.get("speedB", 1.0))), 0.75, 1.30)
        bm_mode = str(trans.get("beatmatch_mode") or ("ramp" if trans.get("beatmatch", True) else "off"))

        bar_a = (60.0 / max(bpm_a * speed_a, 40.0)) * 4.0
        bar_b = (60.0 / max(bpm_b * speed_b, 40.0)) * 4.0

        if is_bypass_transition(trans):
            dur_a = max(1.0, float(meta_a.get("duration") or 180.0))
            out_cue = max(0.0, dur_a - 0.05)
            in_cue = 0.0
            trans_sec = 0.0
            max_pre = out_cue / max(0.5, speed_a)
            preroll = min(max_pre, 2.0 * bar_a)
            postroll = 2.0 * bar_b
            return out_cue, in_cue, preroll, trans_sec, postroll

        bars = clamp_bars(int(trans.get("bars") if trans.get("bars") is not None else 8))

        trans_sec = transition_duration_sec(bars, bpm_a, bpm_b, bm_mode, speed_a, speed_b)
        out_cue = self._out_cue(trans)
        in_cue = self._in_cue(trans)
        # The editor shows half an overlap on each side. Play only what it shows, so the
        # playhead is never waiting out of view.
        around = min(2.0, 0.5 * bars) if bars > 0 else 2.0
        max_pre = out_cue / max(0.5, speed_a)
        preroll = min(max_pre, around * bar_a)
        if preroll < 0.35 and max_pre > 0.0:
            preroll = min(max_pre, 0.35)
        postroll = around * self._preview_bar_b(bpm_a, bpm_b, bm_mode if bars > 0 else "off", speed_a, speed_b)
        return out_cue, in_cue, preroll, trans_sec, postroll

    def start_preview(
        self,
        from_video_id: str,
        to_video_id: str,
        transition: dict[str, Any],
        from_local: str | None = None,
        to_local: str | None = None,
        generation=None,
    ) -> dict[str, Any]:
        if generation is None:
            generation = self.reserve_preview()
        path_a = self.cache.ensure(from_video_id, from_local, timeout=60.0)
        path_b = self.cache.ensure(to_video_id, to_local, timeout=60.0)
        meta_a = self.analyzer.ensure_sync(from_video_id, from_local, include_waveform=False)
        meta_b = self.analyzer.ensure_sync(to_video_id, to_local, include_waveform=False)

        tr = migrate_transition(transition) or default_transition(from_video_id, to_video_id, meta_a, meta_b, style=self.style)
        out_cue, in_cue, preroll, trans_sec, postroll = self._compute_preview_timings(tr, meta_a, meta_b)

        pad = 10.0
        a_start = max(0.0, out_cue - preroll - pad)
        a_dur = preroll + trans_sec + pad * 2.0 + 4.0
        b_start = max(0.0, in_cue - pad)
        b_dur = trans_sec + postroll + pad * 2.0 + 4.0

        pcm_a = decode_window_stereo(path_a, a_start, a_dur, SAMPLE_RATE)
        pcm_b = decode_window_stereo(path_b, b_start, b_dur, SAMPLE_RATE)

        with self._lock:
            if generation != self._preview_generation or self._stop_event.is_set():
                raise RuntimeError("superseded")
            if self._mode != "preview":
                self._pv_prev_mode = self._mode
                self._pv_prev_paused = self._paused
            self._paused = True
            self._pv_meta_a = meta_a
            self._pv_meta_b = meta_b
            self._pv_trans = tr
            self._pv_path_a = path_a
            self._pv_path_b = path_b
            self._pv_src_a = MemoryDeckSource(pcm_a, a_start, SAMPLE_RATE)
            self._pv_src_b = MemoryDeckSource(pcm_b, b_start, SAMPLE_RATE)
            self._pv_preroll_samples = max(BLOCK_SIZE, int(round(preroll * SAMPLE_RATE))) if preroll > 0.02 else 0
            self._pv_trans_samples = int(round(trans_sec * SAMPLE_RATE)) if trans_sec > 0.01 else 0
            self._pv_postroll_samples = max(BLOCK_SIZE, int(round(postroll * SAMPLE_RATE)))
            self._pv_reset_loop_locked()
            self._pv_paused = False
            self._mode = "preview"
            if self._out is not None:
                self._out.flush()
            self._wake_event.set()

        return {
            "ok": True,
            "prerollSec": round(preroll, 3),
            "transitionSec": round(trans_sec, 3),
            "postrollSec": round(postroll, 3),
        }

    def _pv_reset_loop_locked(self, clear_wrap: bool = True) -> None:
        if not self._pv_src_a or not self._pv_src_b:
            return
        out_cue, in_cue, _preroll, _tr, _post = self._compute_preview_timings(
            self._pv_trans, self._pv_meta_a, self._pv_meta_b
        )
        bpm_a = float(self._pv_meta_a.get("bpm") or 120.0)
        bpm_b = float(self._pv_meta_b.get("bpm") or 120.0)
        speed_a_pv = clamp(float(self._pv_trans.get("speed_override_a", self._pv_trans.get("speedA", 1.0))), 0.75, 1.30)
        speed_b_pv = clamp(float(self._pv_trans.get("speed_override_b", self._pv_trans.get("speedB", 1.0))), 0.75, 1.30)
        ratio_pre = clamp(1.0 / speed_a_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        actual_preroll_src_sec = (self._pv_preroll_samples / float(SAMPLE_RATE)) * speed_a_pv

        st0 = evaluate_transition(
            self._pv_trans, 0.0, bpm_a * speed_a_pv, bpm_b * speed_b_pv,
            self._pv_meta_a.get("camelot"), self._pv_meta_b.get("camelot"),
            float(self._pv_meta_a.get("energyAvg") or 0.5), float(self._pv_meta_b.get("energyAvg") or 0.5),
            0.0, float(self._pv_meta_a.get("duration") or 180.0), float(self._pv_meta_b.get("duration") or 180.0),
        )
        bm_mode = str(st0.get("beatmatchMode") or self._pv_trans.get("beatmatch_mode") or "ramp")
        _ra0, ratio_b_0, _bpm0, _sync0, _ = self.compute_beatmatch_state(
            bpm_a, bpm_b, 0.0, bm_mode, speed_a_pv, speed_b_pv, 1.0
        )
        soft_b = normalize_soft_entry_beats(self._pv_trans.get("soft_entry_beats", 0.0))
        if self._pv_trans_samples <= 0:
            ratio_b_0 = clamp(1.0 / speed_b_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            gain_b_0 = 1.0
            eq_b_0 = (1.0, 1.0, 1.0)
            flt_b_0 = 0.5
            entry_ms_b = BOUNDARY_MICRO_RAMP_MS
        else:
            gain_b_0 = float(st0["gainB"])
            eq_b_0 = st0["eqB"]
            flt_b_0 = float(st0["filterYB"])
            entry_ms_b = 0.0 if soft_b > 0.0 else (BOUNDARY_MICRO_RAMP_MS if gain_b_0 > 1e-4 else DECK_B_ENTRY_FADE_MS)

        self._pv_src_a.seek_sec(max(0.0, out_cue - actual_preroll_src_sec))
        self._pv_src_b.seek_sec(max(0.0, in_cue))
        self._pv_dsp_a.prewarm(
            self._pv_src_a.read,
            initial_ratio=ratio_pre,
            initial_gain=1.0,
            eq_gains=(1.0, 1.0, 1.0),
            filter_y=0.5,
            entry_fade_ms=0.0,
        )
        self._pv_dsp_b.prewarm(
            self._pv_src_b.read,
            initial_ratio=ratio_b_0,
            initial_gain=gain_b_0,
            eq_gains=eq_b_0,
            filter_y=flt_b_0,
            entry_fade_ms=entry_ms_b,
            key_shift=float(self._pv_trans.get("key_shift_b") or 0.0),
        )
        self._pv_phase_sample = 0
        self._pv_tail = None
        self._pv_loop_stopped_a = False
        if clear_wrap:
            self._pv_has_wrapped = False

    def update_preview(self, transition: dict[str, Any]) -> dict[str, Any]:
        with self._lock:
            if self._mode != "preview" or not self._pv_src_a or not self._pv_src_b:
                return {"ok": False}
            revision = self.reserve_preview()
            old_out = self._out_cue(self._pv_trans)
            old_in = self._in_cue(self._pv_trans)
            old_bars = int(self._pv_trans.get("bars") or 0)

            mig = migrate_transition(transition) or dict(transition)
            self._pv_trans = mig
            out_cue, in_cue, preroll, trans_sec, postroll = self._compute_preview_timings(
                self._pv_trans, self._pv_meta_a, self._pv_meta_b
            )
            self._pv_preroll_samples = max(BLOCK_SIZE, int(round(preroll * SAMPLE_RATE))) if preroll > 0.02 else 0
            self._pv_trans_samples = int(round(trans_sec * SAMPLE_RATE)) if trans_sec > 0.01 else 0
            self._pv_postroll_samples = max(BLOCK_SIZE, int(round(postroll * SAMPLE_RATE)))

            a_win_end = self._pv_src_a.window_start_sec + len(self._pv_src_a.pcm) / float(SAMPLE_RATE)
            b_win_end = self._pv_src_b.window_start_sec + len(self._pv_src_b.pcm) / float(SAMPLE_RATE)
            dur_a = float(self._pv_meta_a.get("duration") or a_win_end)
            dur_b = float(self._pv_meta_b.get("duration") or b_win_end)
            need_a_lo = self._pv_src_a.window_start_sec > 0.01 and (out_cue - preroll) < self._pv_src_a.window_start_sec + 0.25
            need_a_hi = a_win_end < dur_a - 0.15 and (out_cue + trans_sec) > a_win_end - 0.25
            need_b_lo = self._pv_src_b.window_start_sec > 0.01 and max(0.0, in_cue) < self._pv_src_b.window_start_sec + 0.25
            need_b_hi = b_win_end < dur_b - 0.15 and (max(0.0, in_cue) + trans_sec + postroll) > b_win_end - 0.25
            need_reload = need_a_lo or need_a_hi or need_b_lo or need_b_hi
            cue_changed = abs(out_cue - old_out) > 0.005 or abs(in_cue - old_in) > 0.005 or int(mig.get("bars") or 0) != old_bars

            path_a, path_b = self._pv_path_a, self._pv_path_b
            if not need_reload:
                if cue_changed:
                    self._pv_reset_loop_locked()
                return {"ok": True, "reloaded": False}

        if path_a and path_b:
            pad = 10.0
            a_start = max(0.0, out_cue - preroll - pad)
            a_dur = preroll + trans_sec + pad * 2.0 + 4.0
            b_start = max(0.0, in_cue - pad)
            b_dur = trans_sec + postroll + pad * 2.0 + 4.0
            pcm_a = decode_window_stereo(path_a, a_start, a_dur, SAMPLE_RATE)
            pcm_b = decode_window_stereo(path_b, b_start, b_dur, SAMPLE_RATE)
            with self._lock:
                if self._mode == "preview" and revision == self._preview_generation:
                    self._pv_src_a = MemoryDeckSource(pcm_a, a_start, SAMPLE_RATE)
                    self._pv_src_b = MemoryDeckSource(pcm_b, b_start, SAMPLE_RATE)
                    self._pv_reset_loop_locked()
        return {"ok": True, "reloaded": True}

    def seek_preview(self, timeline_t: float) -> dict[str, Any]:
        """Seek the active editor preview loop to a timelineT coordinate (in-RAM, instant)."""
        with self._lock:
            if self._mode != "preview" or not self._pv_src_a or not self._pv_src_b:
                return {"ok": False}

            pre = self._pv_preroll_samples
            tr = self._pv_trans_samples
            post = self._pv_postroll_samples
            total = max(BLOCK_SIZE, pre + tr + post)

            out_cue, in_cue, _preroll_s, _tr_s, _post_s = self._compute_preview_timings(
                self._pv_trans, self._pv_meta_a, self._pv_meta_b
            )
            bpm_a = float(self._pv_meta_a.get("bpm") or 120.0)
            bpm_b = float(self._pv_meta_b.get("bpm") or 120.0)
            speed_a_pv = clamp(float(self._pv_trans.get("speed_override_a", self._pv_trans.get("speedA", 1.0))), 0.75, 1.30)
            speed_b_pv = clamp(float(self._pv_trans.get("speed_override_b", self._pv_trans.get("speedB", 1.0))), 0.75, 1.30)
            bm_mode = str(self._pv_trans.get("beatmatch_mode") or ("ramp" if self._pv_trans.get("beatmatch", True) else "off"))
            bars_raw = int(self._pv_trans.get("bars") if self._pv_trans.get("bars") is not None else 8)
            bars_vis = bars_raw if bars_raw > 0 and tr > 0 else 2
            bar_a = (60.0 / max(bpm_a * speed_a_pv, 40.0)) * 4.0
            trans_a_vis = max(0.5, bars_vis * bar_a)
            trans_b_vis = max(0.5, bars_vis * self._preview_bar_b(bpm_a, bpm_b, bm_mode, speed_a_pv, speed_b_pv))

            t_val = float(timeline_t)
            if t_val < 0.0:
                rem_pre_sec = -t_val * trans_a_vis
                target_phase = int(round(clamp(pre - rem_pre_sec * SAMPLE_RATE, 0.0, float(pre))))
            elif tr > 0 and t_val < 1.0:
                tr_sec_inv = tr / float(SAMPLE_RATE)
                total_beats = max(1e-6, self.compute_beat_phase(bpm_a, bpm_b, 1.0, tr_sec_inv, bm_mode, speed_a_pv, speed_b_pv))
                lo, hi = 0.0, 1.0
                for _ in range(20):
                    mid = 0.5 * (lo + hi)
                    b_mid = self.compute_beat_phase(bpm_a, bpm_b, mid, tr_sec_inv, bm_mode, speed_a_pv, speed_b_pv) / total_beats
                    if b_mid < t_val:
                        lo = mid
                    else:
                        hi = mid
                tp = 0.5 * (lo + hi)
                target_phase = pre + int(round(tp * tr))
            else:
                base = 1.0 if tr > 0 else 0.0
                post_el_sec = max(0.0, (t_val - base) * trans_b_vis)
                target_phase = pre + tr + int(round(clamp(post_el_sec * SAMPLE_RATE, 0.0, float(max(0, post - BLOCK_SIZE)))))

            target_phase = int(clamp(target_phase, 0, max(0, total - BLOCK_SIZE)))

            ratio_pre = clamp(1.0 / speed_a_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            actual_preroll_src_sec = (pre / float(SAMPLE_RATE)) * speed_a_pv
            ea = bpm_a * speed_a_pv
            _, eb_matched, rel, mult = effective_bpm_with_multiplier(ea, bpm_b * speed_b_pv)
            is_ramp_sync = bm_mode in ("ramp", "half_double_smart") and rel <= AUTO_BEATMATCH_MAX_DIFF
            tr_sec = tr / float(SAMPLE_RATE) if tr > 0 else 0.0

            def _source_offsets_at(t_prog: float) -> tuple[float, float]:
                if tr <= 0 or tr_sec <= 1e-6:
                    return 0.0, 0.0
                tp_c = clamp(t_prog, 0.0, 1.0)
                if is_ramp_sync:
                    delta_a = (tr_sec / max(40.0, bpm_a)) * (
                        ea * tp_c + (eb_matched - ea) * beatmatch_ramp_integral(tp_c)
                    )
                else:
                    delta_a = tp_c * tr_sec * speed_a_pv
                delay_b_sec = max(0.0, -in_cue)
                active_b_sec = max(0.0, tp_c * tr_sec - delay_b_sec)
                if is_ramp_sync:
                    t_delay = clamp(delay_b_sec / max(0.05, tr_sec), 0.0, 1.0)
                    if tp_c <= t_delay:
                        delta_b = 0.0
                    else:
                        int_bpm = (
                            ea * (tp_c - t_delay)
                            + (eb_matched - ea) * (beatmatch_ramp_integral(tp_c) - beatmatch_ramp_integral(t_delay))
                        )
                        delta_b = (tr_sec / max(40.0, bpm_b * mult)) * int_bpm
                elif bm_mode == "hold_a" and rel <= AUTO_BEATMATCH_MAX_DIFF:
                    delta_b = active_b_sec * (ea / max(40.0, bpm_b * mult))
                else:
                    delta_b = active_b_sec * speed_b_pv
                return delta_a, delta_b

            if target_phase < pre:
                elapsed_pre_src = (target_phase / float(SAMPLE_RATE)) * speed_a_pv
                pos_a = max(0.0, out_cue - actual_preroll_src_sec + elapsed_pre_src)
                pos_b = max(0.0, in_cue)
                st0 = evaluate_transition(
                    self._pv_trans, 0.0, ea, bpm_b * speed_b_pv,
                    self._pv_meta_a.get("camelot"), self._pv_meta_b.get("camelot"),
                    float(self._pv_meta_a.get("energyAvg") or 0.5), float(self._pv_meta_b.get("energyAvg") or 0.5),
                    0.0, float(self._pv_meta_a.get("duration") or 180.0), float(self._pv_meta_b.get("duration") or 180.0),
                )
                _, ratio_b_0, _, _, _ = self.compute_beatmatch_state(bpm_a, bpm_b, 0.0, bm_mode, speed_a_pv, speed_b_pv, 1.0)
                soft_b = normalize_soft_entry_beats(self._pv_trans.get("soft_entry_beats", 0.0))
                if tr <= 0:
                    ratio_b_0 = clamp(1.0 / speed_b_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                    gain_b_0, eq_b_0, flt_b_0 = 1.0, (1.0, 1.0, 1.0), 0.5
                    entry_ms_b = BOUNDARY_MICRO_RAMP_MS
                else:
                    gain_b_0, eq_b_0, flt_b_0 = float(st0["gainB"]), st0["eqB"], float(st0["filterYB"])
                    entry_ms_b = 0.0 if soft_b > 0.0 else (BOUNDARY_MICRO_RAMP_MS if gain_b_0 > 1e-4 else DECK_B_ENTRY_FADE_MS)
                self._pv_src_a.seek_sec(pos_a)
                self._pv_src_b.seek_sec(pos_b)
                self._pv_dsp_a.prewarm(
                    self._pv_src_a.read, initial_ratio=ratio_pre, initial_gain=1.0,
                    eq_gains=(1.0, 1.0, 1.0), filter_y=0.5, entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                )
                self._pv_dsp_b.prewarm(
                    self._pv_src_b.read, initial_ratio=ratio_b_0, initial_gain=gain_b_0,
                    eq_gains=eq_b_0, filter_y=flt_b_0, entry_fade_ms=entry_ms_b,
                    key_shift=float(self._pv_trans.get("key_shift_b") or 0.0),
                )
                self._pv_loop_stopped_a = False
            elif tr > 0 and target_phase < pre + tr:
                t_prog = clamp((target_phase - pre) / float(max(1, tr)), 0.0, 0.999)
                delta_a, delta_b = _source_offsets_at(t_prog)
                pos_a = max(0.0, out_cue + delta_a)
                pos_b = max(0.0, max(0.0, in_cue) + delta_b)
                st = evaluate_transition(
                    self._pv_trans, t_prog, ea, bpm_b * speed_b_pv,
                    self._pv_meta_a.get("camelot"), self._pv_meta_b.get("camelot"),
                    float(self._pv_meta_a.get("energyAvg") or 0.5), float(self._pv_meta_b.get("energyAvg") or 0.5),
                    0.0, float(self._pv_meta_a.get("duration") or 180.0), float(self._pv_meta_b.get("duration") or 180.0),
                )
                ra, rb, _, _, _ = self.compute_beatmatch_state(bpm_a, bpm_b, t_prog, bm_mode, speed_a_pv, speed_b_pv, 1.0)
                self._pv_src_a.seek_sec(pos_a)
                self._pv_src_b.seek_sec(pos_b)
                self._pv_dsp_a.prewarm(
                    self._pv_src_a.read, initial_ratio=ra, initial_gain=float(st["gainA"]),
                    eq_gains=st["eqA"], filter_y=float(st["filterYA"]), entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                )
                self._pv_dsp_b.prewarm(
                    self._pv_src_b.read, initial_ratio=rb, initial_gain=float(st["gainB"]),
                    eq_gains=st["eqB"], filter_y=float(st["filterYB"]), entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                    key_shift=float(self._pv_trans.get("key_shift_b") or 0.0),
                )
                self._pv_loop_stopped_a = False
            else:
                post_elapsed_sec = max(0.0, (target_phase - (pre + tr)) / float(SAMPLE_RATE))
                _, delta_b_tr = _source_offsets_at(1.0)
                ratio_post = clamp(1.0 / speed_b_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                if bm_mode == "hold_a" and tr > 0:
                    _, _, _, _, handoff_spd = self.compute_beatmatch_state(bpm_a, bpm_b, 1.0, "hold_a", speed_a_pv, speed_b_pv, 1.0)
                    ramp = post_ramp_sec(handoff_spd, speed_b_pv)
                    u_end = clamp(post_elapsed_sec / ramp, 0.0, 1.0)
                    s_int = (u_end ** 3 - 0.5 * (u_end ** 4)) * ramp + max(0.0, post_elapsed_sec - ramp)
                    delta_b_post = handoff_spd * min(post_elapsed_sec, ramp) + (speed_b_pv - handoff_spd) * s_int
                    cur_spd = handoff_spd + (speed_b_pv - handoff_spd) * (u_end * u_end * (3.0 - 2.0 * u_end))
                    ratio_post = clamp(1.0 / max(0.65, cur_spd), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                else:
                    delta_b_post = post_elapsed_sec * speed_b_pv
                pos_b = max(0.0, max(0.0, in_cue) + delta_b_tr + delta_b_post)
                self._pv_src_b.seek_sec(pos_b)
                self._pv_dsp_a.beat_loop.reset()
                self._pv_dsp_b.beat_loop.reset()
                self._pv_dsp_b.release_key()
                self._pv_dsp_b.prewarm(
                    self._pv_src_b.read, initial_ratio=ratio_post, initial_gain=1.0,
                    eq_gains=(1.0, 1.0, 1.0), filter_y=0.5, entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                )
                self._pv_loop_stopped_a = True

            self._pv_phase_sample = target_phase
            self._pv_tail = None
            self._pv_has_wrapped = False
            if self._out is not None:
                self._out.flush()
            self._wake_event.set()
            return {"ok": True, **self._compute_preview_timeline_locked()}

    def stop_preview(self) -> dict[str, Any]:
        with self._lock:
            self.reserve_preview()
            if self._mode == "preview":
                self._pv_paused = True
                self._pv_src_a = None
                self._pv_src_b = None
                if self._pv_prev_mode == "playlist" and self._src_a is not None:
                    self._mode = "playlist"
                    self._paused = self._pv_prev_paused
                else:
                    self._mode = "idle"
                if self._out is not None:
                    self._out.flush()
                self._wake_event.set()
        return {"ok": True}

    # ── Background Deck B Pre-Buffering (5s before out_start_sec) ────────────

    def _arm_next_deck_async(self, next_idx: int) -> None:
        with self._lock:
            if self._arming_index == next_idx or self._armed_index == next_idx:
                return
            if next_idx < 0 or next_idx >= len(self._tracks):
                return
            self._arm_token = token = object()
            self._arming_index = next_idx
            track = dict(self._tracks[next_idx])
            cur_idx = self._current_index
            meta_a = dict(self._meta_a)
            tempo_scale_snap = float(self._live_tempo_scale)

        def _worker() -> None:
            staged_dsp_b: DeckDSP | None = None
            old_dsp_b: DeckDSP | None = None
            try:
                vid = str(track.get("videoId") or "")
                local_path = track.get("localPath") or track.get("path")
                audio_path = self.cache.ensure(vid, local_path, timeout=45.0)
                self._measure_level(vid, audio_path)
                meta_b = self.analyzer.get_or_fast_fallback(
                    vid, local_path=local_path, duration=float(track.get("duration") or 180.0), priority=1
                ) if hasattr(self.analyzer, "get_or_fast_fallback") else self.analyzer.ensure_sync(vid, local_path, include_waveform=False)
                # Outside the lock, which the audio thread needs for every block.
                tr = self._transition_for(cur_idx, next_idx, meta_a, meta_b)
                with self._lock:
                    tempo_scale_snap_cur = float(self._live_tempo_scale)
                    live_eq_cur = (self._live[1].eq[0], self._live[1].eq[1], self._live[1].eq[2])
                    live_flt_cur = float(self._live[1].filter)
                # Respect exact in_start_sec (or 0.0s when pair is set to 'Sin mix' / bypass!)
                bypass_tr = is_bypass_transition(tr)
                in_cue = 0.0 if bypass_tr else self._in_cue(tr)
                src_b = StreamDeckSource(audio_path, start_sec=max(0.0, in_cue), rate=SAMPLE_RATE, seek_preroll_sec=SEEK_PREROLL_SEC)
                # Pre-fill Deck B ring buffer in background (after ~0.5 s accurate seek discard) -> 0 ms startup silence!
                src_b.prebuffer(min_sec=0.6, timeout=3.0)

                # Pre-warm Deck B RubberBand stretcher with ratio_B(0.0) BEFORE feeding block 0 & drop exact getStartDelay()!
                bpm_a = float(meta_a.get("bpm") or 120.0)
                bpm_b = float(meta_b.get("bpm") or 120.0)
                spd_a = clamp(float(tr.get("speed_override_a", tr.get("speedA", 1.0))), 0.75, 1.30)
                spd_b = clamp(float(tr.get("speed_override_b", tr.get("speedB", 1.0))), 0.75, 1.30)
                bars = 0 if bypass_tr else int(tr.get("bars") if tr.get("bars") is not None else 8)
                soft_b = 0.0 if bypass_tr else normalize_soft_entry_beats(tr.get("soft_entry_beats", 0.0))
                if bars > 0:
                    st0 = evaluate_transition(
                        tr, 0.0, bpm_a * spd_a, bpm_b * spd_b,
                        meta_a.get("camelot"), meta_b.get("camelot"),
                        float(meta_a.get("energyAvg") or 0.5), float(meta_b.get("energyAvg") or 0.5),
                        0.0, float(meta_a.get("duration") or 180.0), float(meta_b.get("duration") or 180.0),
                    )
                    bm_mode = str(st0.get("beatmatchMode") or tr.get("beatmatch_mode") or "ramp")
                    _ra0, ratio_b_0, _bpm0, _sync0, _ = self.compute_beatmatch_state(
                        bpm_a, bpm_b, 0.0, bm_mode, spd_a, spd_b, tempo_scale_snap_cur
                    )
                    gain_b_0 = float(st0["gainB"])
                    eq_b_0 = (
                        st0["eqB"][0] * live_eq_cur[0],
                        st0["eqB"][1] * live_eq_cur[1],
                        st0["eqB"][2] * live_eq_cur[2],
                    )
                    flt_y_b_0 = clamp(float(st0["filterYB"]) + 0.5 * live_flt_cur, 0.0, 1.0)
                    entry_ms_b = 0.0 if soft_b > 0.0 else (BOUNDARY_MICRO_RAMP_MS if gain_b_0 > 1e-4 else DECK_B_ENTRY_FADE_MS)
                else:
                    ratio_b_0 = clamp(
                        1.0 / max(0.65, (1.0 if bypass_tr else spd_b) * tempo_scale_snap_cur),
                        1.0 - MAX_STRETCH_RATIO_DELTA,
                        1.0 + MAX_STRETCH_RATIO_DELTA,
                    )
                    gain_b_0 = 1.0
                    eq_b_0 = live_eq_cur
                    flt_y_b_0 = clamp(0.5 + 0.5 * live_flt_cur, 0.0, 1.0)
                    entry_ms_b = 0.0 if bypass_tr else BOUNDARY_MICRO_RAMP_MS

                staged_dsp_b = DeckDSP(SAMPLE_RATE)
                staged_dsp_b.prewarm(
                    src_b.read,
                    initial_ratio=ratio_b_0,
                    initial_gain=gain_b_0,
                    eq_gains=eq_b_0,
                    filter_y=flt_y_b_0,
                    entry_fade_ms=entry_ms_b,
                    key_shift=0.0 if bypass_tr else float(tr.get("key_shift_b") or 0.0),
                )

                with self._lock:
                    if self._arm_token is token and self._mode == "playlist" and self._current_index == cur_idx and self._arming_index == next_idx and not self._in_transition:
                        if self._src_b:
                            self._retire(self._src_b)
                        self._src_b = src_b
                        old_dsp_b = self._deck_b_dsp
                        self._deck_b_dsp = staged_dsp_b
                        staged_dsp_b = None
                        self._meta_b = meta_b
                        self._deck_b_gain_db = self._level_db(meta_b)
                        self._armed_index = next_idx
                        self._armed_in_cue = in_cue
                    else:
                        self._retire(src_b)
                if self._spare_dsp is None:
                    self._spare_dsp = DeckDSP(SAMPLE_RATE)
                # And the plan after this one, asked for as soon as this song takes over.
                if self._armed_index == next_idx and next_idx + 1 < len(self._tracks):
                    after = self._plan_meta(str(self._tracks[next_idx + 1].get("videoId") or ""))
                    self._transition_for(next_idx, next_idx + 1, meta_b, after or {})
            except Exception as exc:
                self._emit({"event": "warn", "detail": f"arm_deck_b_failed:{exc}"})
            finally:
                if staged_dsp_b is not None:
                    staged_dsp_b.close()
                if old_dsp_b is not None:
                    old_dsp_b.close()
                with self._lock:
                    if self._arm_token is token:
                        self._arming_index = -1

        threading.Thread(target=_worker, name="mix-arm-b", daemon=True).start()

    # ── DSP Beatmatching & Transition Rendering (Shared with Exporter!) ──────

    @staticmethod
    def compute_beatmatch_state(
        bpm_a: float,
        bpm_b: float,
        p: float,
        beatmatch_mode: str = "ramp",
        speed_a: float = 1.0,
        speed_b: float = 1.0,
        tempo_scale: float = 1.0,
    ) -> tuple[float, float, float, bool, float]:
        """Compute exact RubberBand time_ratios for Deck A & B + current BPM(t).

        Returns: (rb_ratio_a, rb_ratio_b, bpm_t, is_synced, deck_b_handoff_speed)
        where RubberBand time_ratio = 1.0 / playback_speed_multiplier.
        """
        ba = max(40.0, float(bpm_a or 120.0))
        bb = max(40.0, float(bpm_b or 120.0))
        sa = clamp(float(speed_a or 1.0), 0.75, 1.30)
        sb = clamp(float(speed_b or 1.0), 0.75, 1.30)
        ts = clamp(float(tempo_scale or 1.0), 0.85, 1.15)
        bm = str(beatmatch_mode or "ramp").lower()

        eff_a = ba * sa
        eff_b_raw = bb * sb

        if bm == "off":
            ra = clamp(1.0 / max(0.65, sa * ts), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            rb = clamp(1.0 / max(0.65, sb * ts), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            return (ra, rb, eff_a * ts, False, sb)

        _, eb_matched, rel, mult = effective_bpm_with_multiplier(eff_a, eff_b_raw)
        if rel > AUTO_BEATMATCH_MAX_DIFF:
            # Exceeds +-15% Auto-Sync window -> fall back cleanly without artifacts
            ra = clamp(1.0 / max(0.65, sa * ts), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            rb = clamp(1.0 / max(0.65, sb * ts), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
            return (ra, rb, eff_a * ts, False, sb)

        if bm == "hold_a":
            # Both decks locked at BPM_A during t in [0, 1]; Deck B ramps smoothly back to 1.0x over 3s after t=1!
            bpm_t = eff_a * ts
            speed_a_actual = (eff_a / ba) * ts
            speed_b_actual = (eff_a / (bb * mult)) * ts
            handoff_speed_b = eff_a / (bb * mult)
        else:
            # "ramp" or "half_double_smart": natural Spotify-style C1 raised-cosine ramp
            # BPM(t) = BPM_A + (BPM_B_eff - BPM_A) * 0.5 * (1 - cos(pi * t))
            # Smooth C1 slope (s'(0) = s'(1) = 0) with exact half/double octave normalization!
            bpm_no_live = eff_a + (eb_matched - eff_a) * beatmatch_ramp_curve(p)
            bpm_t = bpm_no_live * ts
            speed_a_actual = (bpm_no_live / ba) * ts
            speed_b_actual = (bpm_no_live / (bb * mult)) * ts
            handoff_speed_b = sb  # Naturally arrives at 1.0x (or speed_b) with zero velocity jump at t=1.0!

        ra = clamp(1.0 / max(0.65, speed_a_actual), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        rb = clamp(1.0 / max(0.65, speed_b_actual), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        return (ra, rb, bpm_t, True, handoff_speed_b)

    @staticmethod
    def compute_beat_phase(
        bpm_a: float,
        bpm_b: float,
        p: float,
        trans_sec: float,
        beatmatch_mode: str = "ramp",
        speed_a: float = 1.0,
        speed_b: float = 1.0,
        tempo_scale: float = 1.0,
    ) -> float:
        """Exact closed-form cumulative beat count integral_0^(p*T) BPM(u)/60 du across the transition."""
        ba = max(40.0, float(bpm_a or 120.0))
        bb = max(40.0, float(bpm_b or 120.0))
        sa = clamp(float(speed_a or 1.0), 0.75, 1.30)
        sb = clamp(float(speed_b or 1.0), 0.75, 1.30)
        ts = clamp(float(tempo_scale or 1.0), 0.85, 1.15)
        bm = str(beatmatch_mode or "ramp").lower()
        pc = clamp(float(p), 0.0, 1.0)
        eff_a = ba * sa
        if bm in ("ramp", "half_double_smart"):
            _, eb_matched, rel, _ = effective_bpm_with_multiplier(eff_a, bb * sb)
            if rel <= AUTO_BEATMATCH_MAX_DIFF:
                return (trans_sec * ts / 60.0) * (eff_a * pc + (eb_matched - eff_a) * beatmatch_ramp_integral(pc))
        return (trans_sec * ts / 60.0) * (eff_a * pc)

    @staticmethod
    def compute_beatmatch_ratios(
        bpm_a: float,
        bpm_b: float,
        p: float,
        tempo_scale: float = 1.0,
        beatmatch: bool = True,
        speed_a: float = 1.0,
        speed_b: float = 1.0,
        beatmatch_mode: str | None = None,
    ) -> tuple[float, float]:
        """Backwards-compatible wrapper returning (rb_ratio_a, rb_ratio_b)."""
        bm = beatmatch_mode if beatmatch_mode is not None else ("ramp" if beatmatch else "off")
        ra, rb, _, _, _ = DualDeckEngine.compute_beatmatch_state(bpm_a, bpm_b, p, bm, speed_a, speed_b, tempo_scale)
        return (ra, rb)

    @staticmethod
    def render_transition_block(
        dsp_a: DeckDSP,
        dsp_b: DeckDSP,
        read_a: Callable[[int], np.ndarray],
        read_b: Callable[[int], np.ndarray],
        trans: dict[str, Any],
        meta_a: dict[str, Any],
        meta_b: dict[str, Any],
        elapsed_samples: int,
        total_samples: int,
        n_frames: int,
        tempo_scale: float = 1.0,
        live_eq: tuple[float, float, float] = (1.0, 1.0, 1.0),
        live_filter_offset: float = 0.0,
        live_fx_pad: tuple[str, float, float] | None = None,
        pre_speed_a: float | None = None,
        gain_db: tuple[float, float] | None = None,
        live_b: tuple[tuple[float, float, float], float, tuple[str, float, float] | None] | None = None,
        fader: tuple[float, float] | None = None,
    ) -> tuple[np.ndarray, float, float, float]:
        """Render one 512-sample block split into 64-sample vectorized sub-blocks.

        Applies:
        - Live DJ Deck controls as a non-destructive multiplicative/offset overlay.
        - Shared analytical beat_phase across Deck A & Deck B (for 180-deg counter-phase Sube y Baja).
        - Independent C1 S-curve soft_entry_beats envelope on Deck B without touching Volume/FX curves.
        - 20 ms C1 raised-cosine anti-thump micro-ramps at Deck B entry (t=0.0) & Deck A cut (t=1.0).
        Returns (stereo, vuA, vuB, rateA).
        """
        bpm_a = float(meta_a.get("bpm") or 120.0)
        bpm_b = float(meta_b.get("bpm") or 120.0)
        speed_a = clamp(float(trans.get("speed_override_a", trans.get("speedA", 1.0))), 0.75, 1.30)
        speed_b = clamp(float(trans.get("speed_override_b", trans.get("speedB", 1.0))), 0.75, 1.30)
        cam_a = meta_a.get("camelot")
        cam_b = meta_b.get("camelot")
        en_a = float(meta_a.get("energyAvg") or 0.5)
        en_b = float(meta_b.get("energyAvg") or 0.5)
        dur_a = float(meta_a.get("duration") or 180.0)
        dur_b = float(meta_b.get("duration") or 180.0)
        db_a, db_b = gain_db or (deck_gain_db(meta_a), deck_gain_db(meta_b))
        lg_a = 10.0 ** (db_a / 20.0)
        lg_b = 10.0 ** (db_b / 20.0)

        out = np.empty((n_frames, CHANNELS), dtype=np.float32)
        rms_a_acc = 0.0
        rms_b_acc = 0.0
        last_rate_a = 1.0
        fade_tail_samples = int(round((LOOP_STOP_FADE_MS / 1000.0) * SAMPLE_RATE))
        exit_ramp_samples = min(max(1, total_samples // 4), int(round((BOUNDARY_MICRO_RAMP_MS / 1000.0) * SAMPLE_RATE)))
        exit_start = max(0, total_samples - exit_ramp_samples)
        speed_glide_samples = int(round(0.15 * SAMPLE_RATE))
        in_cue_val = float(trans.get("in_start_sec") if "in_start_sec" in trans else trans.get("inCueSec", 0.0))
        # Negative in_start_sec delays Deck B's sample 0 inside the transition window with clean silence!
        delay_b_samples = max(0, min(max(0, total_samples - SUB_BLOCK), int(round(max(0.0, -in_cue_val) * SAMPLE_RATE))))
        soft_beats = normalize_soft_entry_beats(trans.get("soft_entry_beats", 0.0))
        # Without `live_b` the knobs hold both decks, except the pad.
        live_eq_b, live_filter_b, live_pad_b = live_b or (live_eq, live_filter_offset, None)
        pos = 0

        trans_sec_total = float(max(1, total_samples)) / float(SAMPLE_RATE)
        bpm_0_base = max(40.0, bpm_a * speed_a * clamp(float(tempo_scale or 1.0), 0.85, 1.15))

        spec = resolve_transition_spec(
            trans, bpm_a * speed_a, bpm_b * speed_b, cam_a, cam_b, en_a, en_b, 0.0, dur_a, dur_b
        )
        while pos < n_frames:
            sub = min(SUB_BLOCK, n_frames - pos)
            cur_samp = elapsed_samples + pos
            p = clamp((cur_samp + sub * 0.5) / float(max(1, total_samples)), 0.0, 1.0)
            st = evaluate_spec(spec, p)
            if fader is not None:
                x = (fader[0] + (fader[1] - fader[0]) * (pos + sub) / n_frames) * math.pi / 2
                st = {**st, "gainA": math.cos(x), "gainB": math.sin(x)}
            bm_mode = str(st.get("beatmatchMode") or trans.get("beatmatch_mode") or "ramp")
            eff_speed_a = speed_a
            if pre_speed_a is not None and abs(pre_speed_a - speed_a) > 1e-3 and cur_samp < speed_glide_samples:
                ug = clamp((cur_samp + sub * 0.5) / float(speed_glide_samples), 0.0, 1.0)
                sg = 0.5 * (1.0 - math.cos(math.pi * ug))
                eff_speed_a = pre_speed_a + (speed_a - pre_speed_a) * sg

            # Per-deck RubberBand pipeline lookahead (start_delay + available) keeps Deck A & B
            # phase-locked sample-for-sample across the C1 tempo ramp with zero accumulated drift!
            if bm_mode in ("ramp", "half_double_smart"):
                la_a = dsp_a.stretcher.ratio_lookahead_samples
                la_b = dsp_b.stretcher.ratio_lookahead_samples
                p_rb_a = clamp((cur_samp + sub * 0.5 + la_a) / float(max(1, total_samples)), 0.0, 1.0)
                p_rb_b = clamp((cur_samp + sub * 0.5 + la_b) / float(max(1, total_samples)), 0.0, 1.0)
                ratio_a, _, _, _, _ = DualDeckEngine.compute_beatmatch_state(
                    bpm_a, bpm_b, p_rb_a, bm_mode, eff_speed_a, speed_b, tempo_scale
                )
                _, ratio_b, _, _, _ = DualDeckEngine.compute_beatmatch_state(
                    bpm_a, bpm_b, p_rb_b, bm_mode, speed_a, speed_b, tempo_scale
                )
                _, _, bpm_t, _, _ = DualDeckEngine.compute_beatmatch_state(
                    bpm_a, bpm_b, p, bm_mode, eff_speed_a, speed_b, tempo_scale
                )
            else:
                ratio_a, ratio_b, bpm_t, _, _ = DualDeckEngine.compute_beatmatch_state(
                    bpm_a, bpm_b, p, bm_mode, eff_speed_a, speed_b, tempo_scale
                )

            # Exact closed-form analytical shared beat phase at cur_samp (for Sube y Baja & synced FX)
            p_edge = clamp(cur_samp / float(max(1, total_samples)), 0.0, 1.0)
            beat_phase_cur = DualDeckEngine.compute_beat_phase(
                bpm_a, bpm_b, p_edge, trans_sec_total, bm_mode, speed_a, speed_b, tempo_scale
            )

            last_rate_a = 1.0 / max(0.5, ratio_a)
            fx = st["fx"]

            # Automatic 10 ms micro-fade stop on Deck A Loop-Out right before t = 1.0 so it NEVER bleeds!
            # Deck B Loop-In stays locked on the grid all the way to t = 1.0 and releases seamlessly into Track B continuation.
            loop_a = float(st.get("loopABeats") or 0.0)
            loop_b = float(st.get("loopBBeats") or 0.0)
            if cur_samp + sub >= max(0, total_samples - fade_tail_samples):
                if loop_a > 0.0:
                    dsp_a.beat_loop.trigger_stop_fade(fade_to_silence=True)

            # Multiplicative Live DJ Deck EQ overlay + additive Live Filter offset!
            eq_a = (st["eqA"][0] * live_eq[0], st["eqA"][1] * live_eq[1], st["eqA"][2] * live_eq[2])
            eq_b = (st["eqB"][0] * live_eq_b[0], st["eqB"][1] * live_eq_b[1], st["eqB"][2] * live_eq_b[2])
            flt_y_a = clamp(float(st["filterYA"]) + 0.5 * float(live_filter_offset), 0.0, 1.0)
            flt_y_b = clamp(float(st["filterYB"]) + 0.5 * float(live_filter_b), 0.0, 1.0)

            blk_a = dsp_a.pull_and_process(
                sub, read_a, ratio_a, lg_a, st["gainA"], eq_a, flt_y_a,
                fx.get("aSpecial", "none"), fx.get("aSpecialAmount", 0.0), fx.get("aSpecialParam", 0.75),
                bpm_t, loop_beats=loop_a, live_fx_pad=live_fx_pad,
                special_fx_2=fx.get("aSpecial2", "none"),
                special_amount_2=fx.get("aSpecialAmount2", 0.0),
                special_param_2=fx.get("aSpecialParam2", 0.75),
                beat_phase=beat_phase_cur,
            )

            # Smooth C1 raised-cosine anti-thump exit micro-ramp on Deck A right before t = 1.0
            if exit_ramp_samples > 0 and (cur_samp + sub) > exit_start:
                s_idx = cur_samp + np.arange(sub, dtype=np.float64)
                u_out = np.clip((s_idx - float(exit_start)) / float(max(1, total_samples - exit_start)), 0.0, 1.0)
                ramp_out = (0.5 * (1.0 + np.cos(np.pi * u_out))).astype(np.float32)[:, None]
                # Echoes and reverb are not cut with the song: WetTail lets them ring out.
                wet_a = dsp_a.last_wet
                blk_a = blk_a * ramp_out if wet_a is None else (blk_a - wet_a) * ramp_out + wet_a

            # Compute independent C1 S-curve soft_entry_beats duration (0.0 = bit-exact no-op!)
            soft_samples = 0
            if soft_beats > 0.0:
                soft_samples = min(
                    max(1, total_samples - delay_b_samples),
                    max(1, int(round(soft_beats * (60.0 / max(40.0, bpm_0_base)) * SAMPLE_RATE))),
                )

            def _apply_soft_entry_b(chunk_b: np.ndarray, abs_start_samp: int) -> np.ndarray:
                if soft_samples <= 0 or len(chunk_b) == 0:
                    return chunk_b
                rel_start = abs_start_samp - delay_b_samples
                if rel_start >= soft_samples:
                    return chunk_b
                k_rel = np.clip(rel_start + np.arange(len(chunk_b), dtype=np.float64), 0.0, float(soft_samples))
                u_se = k_rel / float(soft_samples)
                env_se = (0.5 * (1.0 - np.cos(np.pi * u_se))).astype(np.float32)[:, None]
                return chunk_b * env_se

            # Deck B with optional negative-offset clean silence delay + C1 entry micro-ramp / soft entry!
            if cur_samp + sub <= delay_b_samples:
                blk_b = np.zeros((sub, CHANNELS), dtype=np.float32)
            elif cur_samp < delay_b_samples:
                pad_n = delay_b_samples - cur_samp
                act_n = sub - pad_n
                if soft_samples > 0:
                    dsp_b.arm_entry_fade(0.0)
                elif dsp_b._entry_fade_total == 0:
                    if not dsp_b.stretcher.is_primed:
                        dsp_b.vol_smoother.reset(float(st["gainB"]))
                        dsp_b.eq.set_smoother_state(eq_b)
                        dsp_b.flt.set_smoother_state(flt_y_b)
                    dsp_b.arm_entry_fade(BOUNDARY_MICRO_RAMP_MS if float(st["gainB"]) > 1e-4 else DECK_B_ENTRY_FADE_MS)
                part_b = dsp_b.pull_and_process(
                    act_n, read_b, ratio_b, lg_b, st["gainB"], eq_b, flt_y_b,
                    fx.get("bSpecial", "none"), fx.get("bSpecialAmount", 0.0), fx.get("bSpecialParam", 0.75),
                    bpm_t, loop_beats=loop_b, live_fx_pad=live_pad_b,
                    special_fx_2=fx.get("bSpecial2", "none"),
                    special_amount_2=fx.get("bSpecialAmount2", 0.0),
                    special_param_2=fx.get("bSpecialParam2", 0.75),
                    beat_phase=beat_phase_cur + (pad_n / float(SAMPLE_RATE)) * (bpm_t / 60.0),
                )
                part_b = _apply_soft_entry_b(part_b, delay_b_samples)
                blk_b = np.zeros((sub, CHANNELS), dtype=np.float32)
                blk_b[pad_n:] = part_b
            else:
                if cur_samp == delay_b_samples:
                    if soft_samples > 0:
                        dsp_b.arm_entry_fade(0.0)
                    elif dsp_b._entry_fade_total == 0:
                        if not dsp_b.stretcher.is_primed:
                            dsp_b.vol_smoother.reset(float(st["gainB"]))
                            dsp_b.eq.set_smoother_state(eq_b)
                            dsp_b.flt.set_smoother_state(flt_y_b)
                        dsp_b.arm_entry_fade(BOUNDARY_MICRO_RAMP_MS if float(st["gainB"]) > 1e-4 else DECK_B_ENTRY_FADE_MS)
                blk_b = dsp_b.pull_and_process(
                    sub, read_b, ratio_b, lg_b, st["gainB"], eq_b, flt_y_b,
                    fx.get("bSpecial", "none"), fx.get("bSpecialAmount", 0.0), fx.get("bSpecialParam", 0.75),
                    bpm_t, loop_beats=loop_b, live_fx_pad=live_pad_b,
                    special_fx_2=fx.get("bSpecial2", "none"),
                    special_amount_2=fx.get("bSpecialAmount2", 0.0),
                    special_param_2=fx.get("bSpecialParam2", 0.75),
                    beat_phase=beat_phase_cur,
                )
                blk_b = _apply_soft_entry_b(blk_b, cur_samp)
            rms_a_acc += float(np.vdot(blk_a, blk_a)) / blk_a.size
            rms_b_acc += float(np.vdot(blk_b, blk_b)) / blk_b.size
            out[pos: pos + sub] = blk_a + blk_b
            pos += sub

        sub_cnt = max(1.0, n_frames / float(SUB_BLOCK))
        vu_a = min(1.0, math.sqrt(rms_a_acc / sub_cnt) * 2.4)
        vu_b = min(1.0, math.sqrt(rms_b_acc / sub_cnt) * 2.4)
        return out, vu_a, vu_b, last_rate_a

    @staticmethod
    def soft_limit(stereo: np.ndarray, master_gain: float = 1.0) -> np.ndarray:
        """Master bus limiter guaranteeing peak <= -0.5 dBFS (~0.94406)."""
        return MasterLimiter(MASTER_CEILING_LIN).process(stereo, master_gain)

    def _promote_deck_b_locked(self, next_idx: int, post_ramp_start_speed: float = 1.0, post_ramp_target_speed: float = 1.0) -> list[dict]:
        old_a = self._src_a
        self._src_a = self._src_b
        self._src_b = None
        if old_a:
            self._retire(old_a)
        # Ensure Deck A loop is disarmed with zero bleed, and promote Deck B cleanly!
        self._deck_a_dsp.beat_loop.reset()
        self._deck_a_dsp, self._deck_b_dsp = self._deck_b_dsp, self._deck_a_dsp
        self._deck_a_dsp.release_key()
        # Clearing the old chain takes longer than a block: a clean one was made in advance.
        spare, self._spare_dsp = self._spare_dsp, None
        self._fx_tail = self._deck_b_dsp.take_tail(replace=spare is None)
        if spare is not None:
            self._retire(self._deck_b_dsp)
            self._deck_b_dsp = spare
            spare.vol_smoother.reset(0.0)
        else:
            self._deck_b_dsp.reset(initial_gain=0.0)
        self._meta_a = self._meta_b
        self._meta_b = {}
        self._deck_a_gain_db = self._deck_b_gain_db
        self._current_index = next_idx
        self._skip_transition_for_idx = -1
        self._armed_index = -1
        self._armed_in_cue = -1.0
        self._in_transition = False
        # What was done to B goes with it, and the next song comes in untouched.
        self._live = [self._live[1], LiveDeck()]
        self._fader = self._fader_now = 0.0

        # Start smooth 3.0 s post-transition return ramp if `hold_a` left Deck B off 1.0x!
        if abs(post_ramp_start_speed - post_ramp_target_speed) > 0.003:
            self._post_ramp_active = True
            self._post_ramp_elapsed = 0
            self._post_ramp_total = int(round(post_ramp_sec(post_ramp_start_speed, post_ramp_target_speed) * SAMPLE_RATE))
            self._post_ramp_start_speed = float(post_ramp_start_speed)
            self._post_ramp_target_speed = float(post_ramp_target_speed)
        else:
            self._post_ramp_active = False

        self._prefetch_ahead(self._current_index)
        return [{"event": "transitionState", "active": False, "progress": 1.0}, self._track_event_locked(),
                {"event": "liveState", **self._live_state_locked()}]

    def _render_solo_a_frames_locked(self, n_frames: int) -> np.ndarray:
        """Render n_frames of solo Deck A playback with Live DJ overlay + smooth hold_a post-ramp."""
        if n_frames <= 0 or self._src_a is None:
            return np.zeros((0, CHANNELS), dtype=np.float32)
        # The level is known only after the analysis: glide to it (4 dB/s) instead of jumping.
        gap = self._level_db(self._meta_a) - self._deck_a_gain_db
        step = 4.0 * n_frames / SAMPLE_RATE
        self._deck_a_gain_db += clamp(gap, -step, step)
        lg_a = 10.0 ** (self._deck_a_gain_db / 20.0)
        bpm_a = float(self._meta_a.get("bpm") or 120.0)
        base_speed = 1.0
        if self._post_ramp_active:
            u = clamp(self._post_ramp_elapsed / float(max(1, self._post_ramp_total)), 0.0, 1.0)
            s = u * u * (3.0 - 2.0 * u)
            base_speed = self._post_ramp_start_speed + (self._post_ramp_target_speed - self._post_ramp_start_speed) * s
            self._post_ramp_elapsed += n_frames
            if self._post_ramp_elapsed >= self._post_ramp_total:
                self._post_ramp_active = False

        speed_total = max(0.70, base_speed * self._live_tempo_scale)
        time_ratio = clamp(1.0 / speed_total, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        self._cur_playback_rate = 1.0 / time_ratio
        eq_t = (self._live[0].eq[0], self._live[0].eq[1], self._live[0].eq[2])
        flt_y_live = clamp(0.5 + 0.5 * self._live[0].filter, 0.0, 1.0)
        sp_fx, sp_amt, sp_param = self._live[0].fx()

        blk = np.empty((n_frames, CHANNELS), dtype=np.float32)
        pos = 0
        while pos < n_frames:
            sub = min(SUB_BLOCK, n_frames - pos)
            blk[pos: pos + sub] = self._deck_a_dsp.pull_and_process(
                sub, self._src_a.read, time_ratio, lg_a, 1.0, eq_t, flt_y_live,
                sp_fx, sp_amt, sp_param, bpm_a * speed_total,
            )
            pos += sub
        if self._fx_tail is not None:
            self._fx_tail.add_to(blk)
            if self._fx_tail.done:
                self._fx_tail = None
        return blk

    @staticmethod
    def resolve_live_mix_override(base_cfg: dict[str, Any], preset_override: str) -> dict[str, Any]:
        """Materialize a live 'Join with' preset override with full volume/EQ/filter/FX/bars curves."""
        raw = str(preset_override or "").strip().lower()
        if not raw or raw == "auto":
            return base_cfg
        macro = build_curves_from_macro(raw)
        curves = dict(macro["curves"])
        patched = dict(base_cfg)
        patched["schema_version"] = 2
        patched["mode"] = "custom"
        patched["preset_name"] = macro["preset_name"]
        patched["bars"] = macro["bars"]
        patched["beatmatch_mode"] = macro["beatmatch_mode"]
        patched["bypass"] = macro["bypass"]
        patched["loop_a_beats"] = macro["loop_a_beats"]
        patched["loop_b_beats"] = macro["loop_b_beats"]
        patched["soft_entry_beats"] = macro["soft_entry_beats"]
        patched["volume_preset"] = macro["volume_preset"]
        patched["eq_preset"] = macro["eq_preset"]
        patched["filter_preset"] = macro["filter_preset"]
        patched["fx_a"] = dict(macro["fx_a"])
        patched["fx_b"] = dict(macro["fx_b"])
        patched["fx_a_2"] = dict(macro["fx_a_2"])
        patched["fx_b_2"] = dict(macro["fx_b_2"])
        # "vinyl_brake" / "brake" live override actually brakes Deck A down to a stop before Deck B drops in.
        if raw in ("vinyl_brake", "brake"):
            patched["preset_name"] = "vinyl_brake"
            patched["bars"] = 1
            patched["beatmatch_mode"] = "off"
            patched["fx_a"] = {"type": "vinyl_brake", "subdivision": 0.75}
            patched["volume_preset"] = "custom"
            curves["vol_a"] = [[0.0, 1.0], [0.94, 1.0], [1.0, 0.0]]
            curves["vol_b"] = [[0.0, 0.0], [0.90, 0.0], [1.0, 1.0]]
            curves["fx_a"] = [[0.0, 0.0], [0.05, 0.0], [0.08, 1.0], [1.0, 1.0]]
        patched["curves"] = curves
        return migrate_transition(patched) or base_cfg

    @staticmethod
    def _hand_config(base: dict[str, Any], locked: bool) -> dict[str, Any]:
        """Both songs as they are, side by side. The crossfader and the knobs do the rest."""
        flat = DualDeckEngine.resolve_live_mix_override(base, "fade")
        curves = {k: (v if k == "vol_interp" else [[0.0, 0.5 if k[:2] in ("a_", "b_") or k.startswith("filter") else 0.0],
                                                  [1.0, 0.5 if k[:2] in ("a_", "b_") or k.startswith("filter") else 0.0]])
                  for k, v in flat["curves"].items()}
        curves.update(vol_a=[[0.0, 1.0], [1.0, 1.0]], vol_b=[[0.0, 1.0], [1.0, 1.0]], vol_interp="linear")
        none = {"type": "none", "subdivision": 0.75}
        return {**flat, "preset_name": "by_hand", "by_hand": True, "beatmatch_mode": "hold_a" if locked else "off",
                "volume_preset": "custom", "eq_preset": "custom", "filter_preset": "custom", "curves": curves,
                "in_start_sec": max(0.0, float(base.get("in_start_sec") or 0.0)), "soft_entry_beats": 0.0,
                "key_shift_b": base.get("key_shift_b") if locked else 0.0, "speed_override_a": 1.0, "speed_override_b": 1.0,
                "loop_a_beats": 0, "loop_b_beats": 0, "fx_a": none, "fx_b": none, "fx_a_2": none, "fx_b_2": none}

    def _step_fader_locked(self, n: int) -> tuple[float, float]:
        """Follow the hand without zipper noise. When A runs out the fader goes to B by itself."""
        left = (self._trans_total_samples - self._trans_elapsed_samples - n) / SAMPLE_RATE
        goal = max(self._fader, 1.0 - left / HAND_GLIDE_SEC)
        was = self._fader_now
        now = was + (goal - was) * (1.0 - math.exp(-n / (0.02 * SAMPLE_RATE)))
        self._fader_now = goal if abs(goal - now) < 0.002 else now
        return was, self._fader_now

    def _activate_transition_locked(self, next_idx: int) -> list[dict]:
        """Enter transition at exact t = 0.0 without resetting Deck A or pre-warmed Deck B stretcher."""
        self._in_transition = True
        self._trans_cfg = (self._transition_for(self._current_index, next_idx, self._meta_a, self._meta_b)
                           or default_transition("", "", self._meta_a, self._meta_b, style=self.style))
        preset_overridden = False
        if self._mix_now_requested and self._mix_now_preset:
            raw_preset = str(self._mix_now_preset).strip().lower()
            if raw_preset == "by_hand":
                self._trans_cfg = self._hand_config(self._trans_cfg, self._can_lock(self._meta_a, self._meta_b, self._audible_pos_a()))
                self._fader_now = 0.0
                preset_overridden = True
            elif raw_preset and raw_preset != "auto":
                self._trans_cfg = self.resolve_live_mix_override(self._trans_cfg, raw_preset)
                preset_overridden = True
        self._mix_now_requested = False
        self._mix_now_preset = None

        bpm_a = float(self._meta_a.get("bpm") or 120.0)
        bpm_b = float(self._meta_b.get("bpm") or 120.0)
        spd_a = clamp(float(self._trans_cfg.get("speed_override_a", 1.0)), 0.75, 1.30)
        spd_b = clamp(float(self._trans_cfg.get("speed_override_b", 1.0)), 0.75, 1.30)
        st0 = evaluate_transition(
            self._trans_cfg, 0.0, bpm_a * spd_a, bpm_b * spd_b,
            self._meta_a.get("camelot"), self._meta_b.get("camelot"),
            float(self._meta_a.get("energyAvg") or 0.5),
            float(self._meta_b.get("energyAvg") or 0.5),
            0.0,
            float(self._meta_a.get("duration") or 180.0),
            float(self._meta_b.get("duration") or 180.0),
        )
        bars = int(self._trans_cfg.get("bars") or 8)
        bm_mode = str(st0.get("beatmatchMode") or self._trans_cfg.get("beatmatch_mode") or "ramp")
        trans_sec = transition_duration_sec(bars, bpm_a, bpm_b, bm_mode, spd_a, spd_b)
        self._trans_elapsed_samples = 0
        self._trans_total_samples = max(BLOCK_SIZE, int(round(trans_sec * SAMPLE_RATE)))
        if self._trans_cfg.get("by_hand"):
            # It lasts as long as A does.
            end = float(self._meta_a.get("lastActiveSec") or self._meta_a.get("duration") or 180.0)
            left = (end - self._audible_pos_a()) / max(0.5, self._cur_playback_rate)
            self._trans_total_samples = int(max(HAND_GLIDE_SEC, left) * SAMPLE_RATE)
            st0 = {**st0, "gainB": 0.0}
        self._trans_pre_speed_a = clamp(
            self._cur_playback_rate / max(0.5, self._live_tempo_scale), 0.75, 1.30
        )

        # Keep pre-warmed Deck B stretcher aligned at sample 0; align smoothers & C1 entry micro-ramp!
        _ra0, ratio_b_0, _bpm0, _sync0, _ = self.compute_beatmatch_state(
            bpm_a, bpm_b, 0.0, bm_mode, spd_a, spd_b, self._live_tempo_scale
        )
        self._deck_b_dsp.stretcher.set_time_ratio(ratio_b_0)
        self._deck_b_dsp.set_key_shift(float(self._trans_cfg.get("key_shift_b") or 0.0))
        if preset_overridden or not self._deck_b_dsp.stretcher.is_primed:
            eq_b_0 = (
                st0["eqB"][0] * self._live[1].eq[0],
                st0["eqB"][1] * self._live[1].eq[1],
                st0["eqB"][2] * self._live[1].eq[2],
            )
            flt_b_0 = clamp(float(st0["filterYB"]) + 0.5 * float(self._live[1].filter), 0.0, 1.0)
            self._deck_b_dsp.vol_smoother.reset(float(st0["gainB"]))
            self._deck_b_dsp.eq.set_smoother_state(eq_b_0)
            self._deck_b_dsp.flt.set_smoother_state(flt_b_0)
        soft_b = normalize_soft_entry_beats(self._trans_cfg.get("soft_entry_beats", 0.0))
        entry_ms_b = 0.0 if soft_b > 0.0 else (BOUNDARY_MICRO_RAMP_MS if float(st0["gainB"]) > 1e-4 else DECK_B_ENTRY_FADE_MS)
        self._deck_b_dsp.arm_entry_fade(entry_ms_b)
        return [{
            "event": "transitionState",
            "active": True,
            "progress": 0.0,
            "fromVideoId": str(self._tracks[self._current_index].get("videoId") or ""),
            "toVideoId": str(self._tracks[next_idx].get("videoId") or ""),
            "presetName": self._trans_cfg.get("preset_name", "auto"),
        }]

    def _step_playlist_locked(self) -> tuple[np.ndarray | None, list[dict]]:
        events: list[dict] = []
        if self._paused or self._src_a is None:
            self._vu_a *= 0.8
            self._vu_b *= 0.8
            return None, events

        has_next = not self._repeat_one and (self._current_index + 1) < len(self._tracks)
        next_idx = self._current_index + 1
        pre_frames = 0
        pre_blk: np.ndarray | None = None

        coming = (self._upcoming(next_idx) if not self._in_transition and has_next
                  and self._skip_transition_for_idx != self._current_index else None)
        if coming is not None:
            pos_a = max(0.0, self._src_a.position_sec - self._deck_a_dsp.stretcher_latency_sec)
            _meta_b_est, tr_preview = coming
            bypass_pair = is_bypass_transition(tr_preview)
            out_cue = self._out_cue(tr_preview)
            bars_est = 0 if bypass_pair else int(tr_preview.get("bars") if tr_preview.get("bars") is not None else 8)
            dur_a = float(self._meta_a.get("duration") or 0.0)
            arm_anchor = max(0.0, dur_a - 1.0) if bypass_pair else out_cue

            # Pre-buffer & pre-warm Deck B asynchronously >= 5 s before out_start_sec (or EOF for 'Sin mix')!
            if (self._mix_now_requested or pos_a >= max(0.0, arm_anchor - PREBUFFER_LEAD_SEC)) and self._armed_index != next_idx:
                self._arm_next_deck_async(next_idx)

            if self._armed_index == next_idx and self._src_b is not None and (not bypass_pair or self._mix_now_requested):
                trigger_sec: float | None = None
                if self._mix_now_requested and self._mix_now_target_sec >= 0.0:
                    if pos_a > self._mix_now_target_sec + 0.1:
                        # B was not ready in time: take the next bar instead of starting anywhere.
                        self._mix_now_target_sec = self._mix_now_target_locked(next_idx)
                    trigger_sec = self._mix_now_target_sec
                elif not bypass_pair:
                    trigger_sec = out_cue

                if trigger_sec is not None:
                    cur_speed = max(0.5, self._cur_playback_rate if self._cur_playback_rate > 0.1 else self._live_tempo_scale)
                    rem_out_samples = int(round(((trigger_sec - pos_a) / cur_speed) * SAMPLE_RATE))
                    if rem_out_samples < BLOCK_SIZE:
                        if rem_out_samples > 0:
                            pre_blk = self._render_solo_a_frames_locked(rem_out_samples)
                            pre_frames = rem_out_samples
                        if bars_est == 0 and not self._mix_now_requested:
                            # Zero-bar clean cut (`no_transition`): sample-accurate handoff with C1 micro-ramp!
                            self._deck_b_dsp.vol_smoother.reset(1.0)
                            self._deck_b_dsp.arm_entry_fade(BOUNDARY_MICRO_RAMP_MS)
                            events.extend(self._promote_deck_b_locked(next_idx))
                            rest_frames = BLOCK_SIZE - pre_frames
                            if rest_frames <= 0:
                                return pre_blk, events
                            post_blk = self._render_solo_a_frames_locked(rest_frames)
                            full_blk = np.vstack([pre_blk, post_blk]) if pre_blk is not None else post_blk
                            self._vu_a = 0.7 * self._vu_a + 0.3 * min(1.0, math.sqrt(float(np.mean(full_blk * full_blk))) * 2.4)
                            self._vu_b *= 0.75
                            return full_blk, events
                        events.extend(self._activate_transition_locked(next_idx))

        if self._in_transition and self._src_b is not None:
            avail_frames = BLOCK_SIZE - pre_frames
            rem_trans = max(1, self._trans_total_samples - self._trans_elapsed_samples)
            trans_frames = min(avail_frames, rem_trans)
            live_a, live_b = self._live
            pads = [pad if pad[0] != "none" else None for pad in (live_a.fx(), live_b.fx())]
            by_hand = self._by_hand_locked()
            mixed, vu_a, vu_b, rate_a = self.render_transition_block(
                self._deck_a_dsp,
                self._deck_b_dsp,
                self._src_a.read,
                self._src_b.read,
                self._trans_cfg,
                self._meta_a,
                self._meta_b,
                self._trans_elapsed_samples,
                self._trans_total_samples,
                trans_frames,
                tempo_scale=self._live_tempo_scale,
                live_eq=tuple(live_a.eq),
                live_filter_offset=live_a.filter,
                live_fx_pad=pads[0],
                live_b=(tuple(live_b.eq), live_b.filter, pads[1]),
                fader=self._step_fader_locked(trans_frames) if by_hand else None,
                pre_speed_a=self._trans_pre_speed_a,
                gain_db=(self._deck_a_gain_db, self._deck_b_gain_db),
            )
            self._vu_a = 0.7 * self._vu_a + 0.3 * vu_a
            self._vu_b = 0.7 * self._vu_b + 0.3 * vu_b
            self._cur_playback_rate = rate_a
            self._trans_elapsed_samples += trans_frames
            if by_hand and self._fader_now >= 1.0:
                self._trans_total_samples = self._trans_elapsed_samples
            parts = [p for p in (pre_blk, mixed) if p is not None and len(p) > 0]

            # Extended cue support: when out_start_sec + T_sec > dur_A, Deck A pads clean silence
            # until the full transition window finishes instead of truncating Deck B's entry!
            if self._trans_elapsed_samples >= self._trans_total_samples or (self._src_a.eof and self._src_b.eof):
                bpm_a = float(self._meta_a.get("bpm") or 120.0)
                bpm_b = float(self._meta_b.get("bpm") or 120.0)
                spd_a = float(self._trans_cfg.get("speed_override_a", 1.0))
                spd_b = float(self._trans_cfg.get("speed_override_b", 1.0))
                st_end = evaluate_transition(
                    self._trans_cfg, 1.0, bpm_a * spd_a, bpm_b * spd_b,
                    self._meta_a.get("camelot"), self._meta_b.get("camelot"),
                    float(self._meta_a.get("energyAvg") or 0.5), float(self._meta_b.get("energyAvg") or 0.5),
                    0.0, float(self._meta_a.get("duration") or 180.0), float(self._meta_b.get("duration") or 180.0),
                )
                bm_mode = str(st_end.get("beatmatchMode") or self._trans_cfg.get("beatmatch_mode") or "ramp")
                _, _, _, _, handoff_spd_b = self.compute_beatmatch_state(
                    bpm_a, bpm_b, 1.0, bm_mode, spd_a, spd_b, 1.0
                )
                events.extend(self._promote_deck_b_locked(next_idx, handoff_spd_b, 1.0))
                post_frames = avail_frames - trans_frames
                if post_frames > 0 and self._src_a is not None:
                    post_blk = self._render_solo_a_frames_locked(post_frames)
                    if len(post_blk) > 0:
                        parts.append(post_blk)
            out_blk = np.vstack(parts) if len(parts) > 1 else parts[0]
            return out_blk, events

        # Solo Deck A playback with Live DJ Deck overlay + smooth 3s post-transition return ramp (hold_a)!
        blk = self._render_solo_a_frames_locked(BLOCK_SIZE)

        vu_a = min(1.0, math.sqrt(float(np.mean(blk * blk))) * 2.4)
        self._vu_a = 0.7 * self._vu_a + 0.3 * vu_a
        self._vu_b *= 0.75

        if self._src_a.eof:
            if has_next and self._armed_index == next_idx and self._src_b is not None:
                self._deck_b_dsp.vol_smoother.reset(1.0)
                self._deck_b_dsp.arm_entry_fade(DECK_B_ENTRY_FADE_MS)
                events.extend(self._promote_deck_b_locked(next_idx))
            elif has_next:
                self._paused = True
                threading.Thread(target=self._advance_after_eof, args=(self._generation, self._session), daemon=True).start()
            else:
                self._mode = "idle"
                self._close_decks()
                events.append({"event": "ended"})
        return blk, events

    def _step_preview_locked(self) -> tuple[np.ndarray | None, list[dict]]:
        events: list[dict] = []
        if self._pv_paused or not self._pv_src_a or not self._pv_src_b:
            return None, events

        pre = self._pv_preroll_samples
        tr = self._pv_trans_samples
        post = self._pv_postroll_samples
        total = max(BLOCK_SIZE, pre + tr + post)
        phase = self._pv_phase_sample

        lg_a = 10.0 ** (self._level_db(self._pv_meta_a) / 20.0)
        lg_b = 10.0 ** (self._level_db(self._pv_meta_b) / 20.0)
        speed_a_pv = clamp(float(self._pv_trans.get("speed_override_a", self._pv_trans.get("speedA", 1.0))), 0.75, 1.30)
        speed_b_pv = clamp(float(self._pv_trans.get("speed_override_b", self._pv_trans.get("speedB", 1.0))), 0.75, 1.30)
        ratio_pre = clamp(1.0 / speed_a_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
        bpm_a = float(self._pv_meta_a.get("bpm") or 120.0) * speed_a_pv
        bpm_b = float(self._pv_meta_b.get("bpm") or 120.0) * speed_b_pv

        blk = np.empty((BLOCK_SIZE, CHANNELS), dtype=np.float32)
        written = 0
        cur_phase = phase
        wrap_pos = -1
        zero_tr_fade = min(pre, int(round((BOUNDARY_MICRO_RAMP_MS / 1000.0) * SAMPLE_RATE))) if (tr <= 0 and pre > 0) else 0

        while written < BLOCK_SIZE:
            rem = BLOCK_SIZE - written
            if cur_phase < pre:
                take = min(rem, pre - cur_phase)
                pos = 0
                while pos < take:
                    sub = min(SUB_BLOCK, take - pos)
                    part_a = self._pv_dsp_a.pull_and_process(
                        sub, self._pv_src_a.read, ratio_pre, lg_a, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_a,
                    )
                    if zero_tr_fade > 0 and (cur_phase + pos + sub) > (pre - zero_tr_fade):
                        s_i = (cur_phase + pos) + np.arange(sub, dtype=np.float64)
                        u_z = np.clip((s_i - float(pre - zero_tr_fade)) / float(zero_tr_fade), 0.0, 1.0)
                        part_a = part_a * (0.5 * (1.0 + np.cos(np.pi * u_z))).astype(np.float32)[:, None]
                    blk[written + pos: written + pos + sub] = part_a
                    pos += sub
            elif tr > 0 and cur_phase < pre + tr:
                take = min(rem, (pre + tr) - cur_phase)
                elapsed = cur_phase - pre
                part, _va, _vb, _ra = self.render_transition_block(
                    self._pv_dsp_a,
                    self._pv_dsp_b,
                    self._pv_src_a.read,
                    self._pv_src_b.read,
                    self._pv_trans,
                    self._pv_meta_a,
                    self._pv_meta_b,
                    elapsed,
                    tr,
                    take,
                    gain_db=(self._level_db(self._pv_meta_a), self._level_db(self._pv_meta_b)),
                )
                blk[written: written + take] = part
            else:
                # Post-roll: ensure Deck A loop never bleeds & Deck B plays smoothly (with hold_a 3s glide!)
                if not self._pv_loop_stopped_a:
                    self._pv_dsp_a.beat_loop.reset()
                    self._pv_tail = self._pv_dsp_a.take_tail()
                    self._pv_dsp_b.beat_loop.trigger_stop_fade(fade_to_silence=False)
                    self._pv_dsp_b.release_key()
                    self._pv_loop_stopped_a = True
                take = min(rem, max(1, total - cur_phase))
                post_elapsed = max(0, cur_phase - (pre + tr))
                st_pv_end = evaluate_transition(
                    self._pv_trans, 1.0, bpm_a, bpm_b,
                    self._pv_meta_a.get("camelot"), self._pv_meta_b.get("camelot"),
                    float(self._pv_meta_a.get("energyAvg") or 0.5), float(self._pv_meta_b.get("energyAvg") or 0.5),
                    0.0, float(self._pv_meta_a.get("duration") or 180.0), float(self._pv_meta_b.get("duration") or 180.0),
                )
                bm_mode = str(st_pv_end.get("beatmatchMode") or self._pv_trans.get("beatmatch_mode") or "ramp")
                ratio_post = clamp(1.0 / speed_b_pv, 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                if bm_mode == "hold_a":
                    _, _, _, _, handoff_spd = self.compute_beatmatch_state(
                        float(self._pv_meta_a.get("bpm") or 120.0),
                        float(self._pv_meta_b.get("bpm") or 120.0),
                        1.0, "hold_a", speed_a_pv, speed_b_pv, 1.0,
                    )
                    u = clamp(post_elapsed / float(post_ramp_sec(handoff_spd, speed_b_pv) * SAMPLE_RATE), 0.0, 1.0)
                    s = u * u * (3.0 - 2.0 * u)
                    cur_spd = handoff_spd + (speed_b_pv - handoff_spd) * s
                    ratio_post = clamp(1.0 / max(0.65, cur_spd), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                pos = 0
                while pos < take:
                    sub = min(SUB_BLOCK, take - pos)
                    blk[written + pos: written + pos + sub] = self._pv_dsp_b.pull_and_process(
                        sub, self._pv_src_b.read, ratio_post, lg_b, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_b,
                    )
                    pos += sub
                if self._pv_tail is not None:
                    self._pv_tail.add_to(blk[written:written + take])

            written += take
            cur_phase += take
            if cur_phase >= total:
                self._pv_has_wrapped = True
                self._pv_reset_loop_locked(clear_wrap=False)
                cur_phase = 0
                wrap_pos = written
                fade_len = min(64, written)
                if fade_len > 0:
                    u_ft = np.linspace(0.0, 1.0, fade_len, dtype=np.float32)[:, None]
                    blk[written - fade_len: written] *= 0.5 * (1.0 + np.cos(np.pi * u_ft))

        self._pv_phase_sample = cur_phase
        if wrap_pos >= 0 and wrap_pos < BLOCK_SIZE:
            fade_in_len = min(64, BLOCK_SIZE - wrap_pos)
            u_fi = np.linspace(0.0, 1.0, fade_in_len, dtype=np.float32)[:, None]
            blk[wrap_pos: wrap_pos + fade_in_len] *= 0.5 * (1.0 - np.cos(np.pi * u_fi))

        return blk, events

    def _audio_loop(self) -> None:
        # A bad decoder or render error must not leave a responsive daemon
        # with a dead audio thread. Stop that session and let the player recover.
        while not self._stop_event.is_set():
            try:
                self._render_loop()
            except Exception as exc:
                with self._lock:
                    session = self._session
                    self.stop()
                self._emit({"event": "error", "session": session,
                            "error": "render_failed", "detail": type(exc).__name__})

    def _advance_after_eof(self, generation, session):
        try:
            self.next_track(generation)
        except Exception as exc:
            if self._current(generation):
                self._emit({"event": "error", "session": session,
                            "error": "advance_failed", "detail": type(exc).__name__})

    def _render_loop(self) -> None:
        while not self._stop_event.is_set():
            events: list[dict] = []
            block: np.ndarray | None = None
            master_gain = 0.0
            status_payload: dict | None = None

            with self._lock:
                session = self._session
                mode_snap = self._mode
                master_gain = 0.0 if self._muted else volume_to_gain(self._volume)
                if mode_snap == "playlist":
                    block, events = self._step_playlist_locked()
                elif mode_snap == "preview":
                    block, events = self._step_preview_locked()

                if block is not None and mode_snap == "playlist" and self._tail is not None:
                    n = min(len(block), len(self._tail))
                    block = block.copy()
                    block[:n] += self._tail[:n]
                    self._tail = self._tail[n:] if n < len(self._tail) else None

                if block is not None:
                    vl = min(1.0, math.sqrt(float(np.mean(block[:, 0] ** 2))) * 2.4 * master_gain)
                    vr = min(1.0, math.sqrt(float(np.mean(block[:, 1] ** 2))) * 2.4 * master_gain)
                    self._vu_l = 0.65 * self._vu_l + 0.35 * vl
                    self._vu_r = 0.65 * self._vu_r + 0.35 * vr

                now = time.monotonic()
                if mode_snap == "preview" and not self._pv_paused and now - self._last_status_emit >= 0.016:
                    self._last_status_emit = now
                    tl = self._compute_preview_timeline_locked()
                    status_payload = {
                        "event": "previewStatus",
                        **tl,
                        "posASec": round(self._pv_src_a.position_sec if self._pv_src_a else 0.0, 3),
                        "posBSec": round(self._pv_src_b.position_sec if self._pv_src_b else 0.0, 3),
                    }
                elif mode_snap == "playlist" and not self._paused and now - self._last_status_emit >= 0.06:
                    self._last_status_emit = now
                    mix_start_s, mix_dur_s, mix_bypass = self._next_mix_info_locked()
                    status_payload = {
                        "event": "status",
                        "videoId": self._tracks[self._current_index]["videoId"],
                        "uid": self._tracks[self._current_index].get("uid"),
                        "position": round(self._audible_pos_a(), 3),
                        "duration": round(float(self._meta_a.get("duration") or 0.0), 3),
                        "index": self._current_index,
                        "playbackRate": round(self._cur_playback_rate, 4),
                        "inTransition": self._in_transition,
                        "transitionProgress": self._progress_locked(),
                        "incomingPosition": round(self._audible_pos_b(), 3),
                        "byHand": self._by_hand_locked(),
                        "nextMixStartSec": mix_start_s,
                        "nextMixDurationSec": mix_dur_s,
                        "nextMixBypass": mix_bypass,
                        "vuA": round(self._vu_a, 3),
                        "vuB": round(self._vu_b, 3),
                        "vuL": round(self._vu_l, 3),
                        "vuR": round(self._vu_r, 3),
                    }

            for ev in events:
                self._emit({**ev, "session": session})
            if status_payload:
                self._emit({**status_payload, "session": session})

            if block is None:
                self._wake_event.wait(timeout=0.05)
                self._wake_event.clear()
                continue

            try:
                out = self._ensure_audio_out()
                limited = self._limiter.process(block, master_gain)
                out.write(limited)
            except Exception as exc:
                self._emit({"event": "error", "session": session, "error": "audio_output_failed", "detail": str(exc)[:120]})
                time.sleep(0.1)
