"""Spotify Mix 2026-grade transition data model (schema v2), exact preset catalog,
normalized curve engine (Volume, Bipolar Filter, 3-Band Centered EQ, Independent Send FX),
Camelot harmonic math, and 100% idempotent v1 -> v2 migration.

Normalized curve conventions (t in [0.0, 1.0] across the transition window):
- Volume (vol_a, vol_b): Y in [0.0, 1.0] -> 0.0 = silence, 1.0 = 0 dB.
- Bipolar Filter (filter_a, filter_b):
    * Y = 0.5 -> Bypass / No filter.
    * Y in (0.5, 1.0] -> High-Pass Filter (HPF).
    * Y in [0.0, 0.5) -> Low-Pass Filter (LPF).
- 3-Band EQ (a_low, a_mid, a_high, b_low, b_mid, b_high):
    * Y = 0.5 -> Flat (0 dB).
    * Y in [0.0, 0.5) -> Cut down to full kill (-inf dB at 0.0).
    * Y in (0.5, 1.0] -> Subtle boost up to +6 dB.
- Independent Send FX (fx_a, fx_b, plus optional serial fx_a_2, fx_b_2):
    * Each deck supports up to 2 serial FX slots (FX 1 -> FX 2) from ALLOWED_FX_TYPES,
      each with its own independent wet curve Y in [0.0, 1.0].
"""

from __future__ import annotations

import copy
import ctypes
import importlib.util
import functools
import math
import os
import re
import shutil
import time
from typing import Any

from mix_install import install_plan

TRANSITION_SCHEMA_VERSION = 2

ALLOWED_BARS = (0, 1, 2, 4, 8, 16, 32)
ALLOWED_BEATMATCH_MODES = ("ramp", "hold_a", "half_double_smart", "off")
ALLOWED_LOOP_BEATS = (0, 0.125, 0.25, 0.5, 1, 2, 4, 8, 16)
ALLOWED_SOFT_ENTRY_BEATS = (0.0, 0.25, 0.5, 1.0, 2.0)
ALLOWED_MODES = ("auto", "custom", "none")
ALLOWED_INTERP = ("linear", "smooth", "cosine", "step")
ALLOWED_FX_TYPES = (
    "none",
    "reverb",
    "reverb_out_center",
    "reverb_cut_end",
    "reverb_out_end",
    "echo",
    "echo_12_cut_end",
    "echo_12_out_end",
    "echo_34_cut_end",
    "echo_34_out_end",
    "echo_1_cut_end",
    "echo_1_out_end",
    "delay_12",
    "delay_34",
    "noise_sweep",
    "noise_out_end",
    "volume_pump_18",
    "volume_pump_116",
    "volume_pump_1",
    "volume_pump_12_inv",
    "volume_pump_1_inv",
    "roll_14",
    "roll_18",
    "flanger",
    "vinyl_brake",
    # mix_fx.py
    "roll_build",
    "phaser",
    "bitcrush",
    "gate_116",
    "spinback",
    "radio",
    "dub_echo",
    "freeze",
    "impact",
    "downlifter",
    "swell",
    "snare_build",
)

# Default subdivision metadata per Send FX ID
FX_DEFAULT_SUBDIV: dict[str, float] = {
    "echo_12_cut_end": 0.5,
    "echo_12_out_end": 0.5,
    "delay_12": 0.5,
    "echo_34_cut_end": 0.75,
    "echo_34_out_end": 0.75,
    "echo_1_cut_end": 1.0,
    "echo_1_out_end": 1.0,
    "delay_34": 0.75,
    "volume_pump_18": 0.5,
    "volume_pump_116": 0.25,
    "volume_pump_1": 1.0,
    "volume_pump_12_inv": 0.5,
    "volume_pump_1_inv": 1.0,
    "roll_14": 0.25,
    "roll_18": 0.125,
    "gate_116": 0.25,
}

# Default Send FX curves calibrated to real Spotify Mix references
FX_DEFAULT_CURVES: dict[str, list[list[Any]]] = {
    "none": [[0.0, 0.0], [1.0, 0.0]],
    "reverb_out_center": [[0.0, 0.0], [0.5, 0.72], [1.0, 0.0]],
    "reverb_cut_end": [[0.0, 0.0, "linear"], [0.5, 0.0, "linear"], [1.0, 0.5]],
    "echo_12_cut_end": [[0.0, 0.0, "linear"], [0.5, 0.0, "linear"], [1.0, 0.5]],
    "echo_34_cut_end": [[0.0, 0.0, "linear"], [0.5, 0.0, "linear"], [1.0, 0.5]],
    "echo_1_cut_end": [[0.0, 0.0, "linear"], [0.5, 0.0, "linear"], [1.0, 0.5]],
    "reverb_out_end": [[0.0, 0.0], [0.58, 0.36], [1.0, 0.78]],
    "echo_12_out_end": [[0.0, 0.0], [0.58, 0.36], [1.0, 0.78]],
    "echo_34_out_end": [[0.0, 0.0], [0.58, 0.36], [1.0, 0.78]],
    "echo_1_out_end": [[0.0, 0.0], [0.58, 0.36], [1.0, 0.78]],
    "roll_build": [[0.0, 0.0], [0.24, 0.0], [0.25, 0.3], [0.5, 0.5], [0.75, 0.8], [0.97, 1.0], [1.0, 0.0]],
    "phaser": [[0.0, 0.0], [0.4, 0.7], [0.9, 0.9], [1.0, 0.0]],
    "bitcrush": [[0.0, 0.0], [0.6, 0.45], [1.0, 1.0]],
    "gate_116": [[0.0, 0.0], [0.2, 0.9], [0.94, 1.0], [1.0, 0.0]],
    "spinback": [[0.0, 0.0], [0.7, 0.0], [0.71, 1.0], [1.0, 1.0]],
    "dub_echo": [[0.0, 0.0], [0.4, 0.5], [0.8, 0.85], [1.0, 0.0]],
    "freeze": [[0.0, 0.0], [0.45, 0.0], [0.5, 0.7], [1.0, 0.6]],
    "impact": [[0.0, 0.0], [0.485, 0.0], [0.5, 0.9], [0.6, 0.0], [1.0, 0.0]],
    "downlifter": [[0.0, 0.8], [0.8, 0.1], [1.0, 0.0]],
    "swell": [[0.0, 0.0], [0.6, 0.25], [0.96, 1.0], [0.98, 0.0], [1.0, 0.0]],
    "snare_build": [[0.0, 0.0], [0.05, 0.2], [0.5, 0.5], [0.96, 1.0], [0.98, 0.0], [1.0, 0.0]],
}


def default_fx_curve(fx_id: str, is_deck_a: bool = True) -> list[list[Any]]:
    """Return the canonical default send curve for an FX type."""
    key = str(fx_id or "none").lower()
    if key in FX_DEFAULT_CURVES:
        return copy.deepcopy(FX_DEFAULT_CURVES[key])
    if key in ("delay_12", "delay_34"):
        return (
            [[0.0, 0.0], [0.45, 0.55], [0.92, 0.65], [1.0, 0.0]]
            if is_deck_a
            else [[0.0, 0.55], [0.45, 0.25], [0.85, 0.0], [1.0, 0.0]]
        )
    if key in ("noise_out_end", "noise_sweep"):
        return [[0.0, 0.0], [0.55, 0.18], [0.92, 0.82], [1.0, 0.0]]
    if key in ("volume_pump_18", "volume_pump_116", "volume_pump_1", "volume_pump_12_inv", "volume_pump_1_inv"):
        return [[0.0, 0.0], [0.125, 1.0], [0.875, 1.0], [1.0, 0.0]]
    if key in ("roll_14", "roll_18"):
        return [[0.0, 0.0], [0.5, 1.0], [0.94, 1.0], [1.0, 0.0]]
    if key == "radio":
        return ([[0.0, 0.0], [0.35, 1.0], [1.0, 1.0]] if is_deck_a
                else [[0.0, 1.0], [0.6, 0.9], [0.8, 0.0], [1.0, 0.0]])
    if key == "vinyl_brake":
        return [[0.0, 0.0], [0.74, 0.0], [0.76, 1.0], [1.0, 1.0]]
    if key == "flanger":
        return [[0.0, 0.0], [0.5, 0.65], [0.94, 0.80], [1.0, 0.0]]
    return (
        [[0.0, 0.0], [0.55, 0.38], [0.92, 0.62], [1.0, 0.0]]
        if is_deck_a
        else [[0.0, 0.45], [0.45, 0.20], [0.85, 0.0], [1.0, 0.0]]
    )


def normalize_loop_beats(val: Any) -> int | float:
    """Normalize loop beats into ALLOWED_LOOP_BEATS (0, 1/8, 1/4, 1/2, 1, 2, 4, 8, 16)."""
    try:
        fv = float(val or 0.0)
    except (TypeError, ValueError):
        return 0
    if fv <= 0.0:
        return 0
    for allowed in ALLOWED_LOOP_BEATS:
        if abs(fv - float(allowed)) <= 1e-3:
            return int(allowed) if float(allowed).is_integer() else float(allowed)
    return 0


def normalize_soft_entry_beats(val: Any) -> float:
    """Normalize independent Track B soft-entry envelope duration in beats (default 0.0 = Off)."""
    try:
        fv = float(val or 0.0)
    except (TypeError, ValueError):
        return 0.0
    if not math.isfinite(fv) or fv <= 0.0:
        return 0.0
    for allowed in ALLOWED_SOFT_ENTRY_BEATS:
        if abs(fv - float(allowed)) <= 1e-3:
            return float(allowed)
    return round(clamp(fv, 0.0, 4.0), 3)


def is_bypass_transition(tr: Any) -> bool:
    """True when a transition pair is explicitly set to 'Sin mix' (bypass=True / preset_name='no_mix')."""
    if not isinstance(tr, dict):
        return False
    if bool(tr.get("bypass")):
        return True
    pname = str(tr.get("preset_name") or tr.get("presetName") or "").strip().lower()
    return pname == "no_mix"


def check_mixer_dependencies(
    check_audio_sink: bool = False,
    override_missing: list[str] | set[str] | None = None,
) -> dict[str, Any]:
    """Pure-stdlib runtime dependency probe for graceful Mixer degradation when optional packages are missing."""
    sim_missing: set[str] = set()
    if override_missing is not None:
        sim_missing.update(str(x).strip().lower() for x in override_missing if str(x).strip())
    env_sim = os.environ.get("II_MIX_SIMULATE_MISSING_DEPS", "").strip()
    if env_sim:
        sim_missing.update(p.strip().lower() for p in env_sim.split(",") if p.strip())

    def _has_py(mod: str) -> bool:
        if mod in sim_missing:
            return False
        try:
            return importlib.util.find_spec(mod) is not None
        except Exception:
            return False

    def _has_bin(exe: str) -> bool:
        if exe in sim_missing:
            return False
        return shutil.which(exe) is not None

    def _has_lib(key: str, names: tuple[str, ...]) -> bool:
        if key in sim_missing:
            return False
        for nm in names:
            try:
                ctypes.CDLL(nm)
                return True
            except Exception:
                continue
        return False

    has_numpy = _has_py("numpy")
    has_scipy = _has_py("scipy")
    has_ffmpeg = _has_bin("ffmpeg")
    has_rubberband = _has_lib("rubberband", ("librubberband.so.3", "librubberband.so.2"))
    has_pulse = True if not check_audio_sink else _has_lib("libpulse", ("libpulse-simple.so.0",))

    req_checks = [
        ("numpy", has_numpy, "python-numpy"),
        ("scipy", has_scipy, "python-scipy"),
        ("ffmpeg", has_ffmpeg, "ffmpeg"),
    ]
    if check_audio_sink:
        req_checks.append(("libpulse", has_pulse, "libpulse"))

    missing_required: list[str] = [name for name, ok, _pkg in req_checks if not ok]
    missing_pkgs: list[str] = [pkg for _name, ok, pkg in req_checks if not ok]
    missing_optional: list[str] = [] if has_rubberband else ["rubberband"]

    available = len(missing_required) == 0
    install = {} if available else install_plan(missing_required, missing_optional)
    install_hint = next((o["command"] for o in install.get("options", []) if o["id"] == install["distro"]), "")
    message = "" if available else f"ii Music Mix requires {', '.join(missing_required)}."

    return {
        "available": available,
        "missingRequired": missing_required,
        "missingPackages": missing_pkgs,
        "missingOptional": missing_optional,
        "installHint": install_hint,
        "install": install,
        "message": message,
        "details": {
            "numpy": has_numpy,
            "scipy": has_scipy,
            "ffmpeg": has_ffmpeg,
            "rubberband": has_rubberband,
            "libpulse": has_pulse,
        },
    }

# ── Phase 6 Exact Preset & Sub-Preset Catalog ────────────────────────────────

VOLUME_SUBPRESETS: dict[str, dict[str, Any]] = {
    "smooth_crossfade": {
        "interp": "cosine",
        "vol_a": [[0.0, 1.0], [0.5, 0.707], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.5, 0.707], [1.0, 1.0]],
    },
    "crossfade": {
        "interp": "linear",
        "vol_a": [[0.0, 1.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [1.0, 1.0]],
    },
    "overlap": {
        "interp": "smooth",
        "vol_a": [[0.0, 1.0], [0.78, 1.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.22, 1.0], [1.0, 1.0]],
    },
    "fade_in_fade_out": {
        "interp": "smooth",
        "vol_a": [[0.0, 1.0], [0.5, 0.45], [0.85, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.15, 0.0], [0.5, 0.45], [1.0, 1.0]],
    },
    "cut_in_fade_out": {
        "interp": "smooth",
        "vol_a": [[0.0, 1.0], [0.35, 0.75], [1.0, 0.0]],
        "vol_b": [[0.0, 1.0], [1.0, 1.0]],
    },
    "fade_in_cut_out": {
        "interp": "smooth",
        "vol_a": [[0.0, 1.0], [0.96, 1.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.68, 1.0], [1.0, 1.0]],
    },
    "fade_in_fast_out": {
        "interp": "smooth",
        "vol_a": [[0.0, 1.0], [0.70, 0.95], [0.88, 0.15], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.65, 1.0], [1.0, 1.0]],
    },
    "center_cut": {
        "interp": "step",
        "vol_a": [[0.0, 1.0], [0.5, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.5, 1.0], [1.0, 1.0]],
    },
}

EQ_SUBPRESETS: dict[str, dict[str, list[list[float]]]] = {
    "none": {
        "a_low": [[0.0, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_low": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "center_bass": {
        "a_low": [[0.0, 0.5], [0.47, 0.5], [0.53, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.47, 0.0], [0.53, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [0.60, 0.42], [1.0, 0.22]],
        "b_mid": [[0.0, 0.22], [0.40, 0.42], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "start_bass_swap": {
        "a_low": [[0.0, 0.5], [0.12, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.12, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [1.0, 0.3]],
        "b_mid": [[0.0, 0.35], [0.4, 0.5], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "end_bass_swap": {
        "a_low": [[0.0, 0.5], [0.85, 0.5], [0.92, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.85, 0.0], [0.92, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [0.85, 0.4], [1.0, 0.25]],
        "b_mid": [[0.0, 0.25], [0.6, 0.45], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "quick_bass_cut": {
        "a_low": [[0.0, 0.5], [0.24, 0.5], [0.26, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.24, 0.0], [0.26, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "3_band_fade": {
        "a_high": [[0.0, 0.5], [0.55, 0.38], [1.0, 0.0]],
        "b_high": [[0.0, 0.0], [0.40, 0.48], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [0.45, 0.28], [0.82, 0.0], [1.0, 0.0]],
        "b_mid": [[0.0, 0.0], [0.20, 0.08], [0.55, 0.30], [1.0, 0.5]],
        "a_low": [[0.0, 0.5], [0.46, 0.50], [0.54, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.46, 0.00], [0.54, 0.5], [1.0, 0.5]],
    },
}

# Entrega B extended EQ sub-presets (kept separate so core EQ_SUBPRESETS stays at 6 for test_1 compatibility)
EXTRA_EQ_SUBPRESETS: dict[str, dict[str, list[list[float]]]] = {
    "long_bass_cut": {
        "a_low": [[0.0, 0.5], [0.15, 0.44], [0.75, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.25, 0.0], [0.75, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [0.70, 0.45], [1.0, 0.30]],
        "b_mid": [[0.0, 0.30], [0.35, 0.46], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "bass_fade_out": {
        "a_low": [[0.0, 0.5], [0.85, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    # The bass of A stops right before the strike that B plays in its place
    "bass_takeover": {
        "a_low": [[0.0, 0.5], [0.465, 0.5], [0.485, 0.0], [1.0, 0.0]],
        "a_mid": [[0.0, 0.5], [0.5, 0.45], [1.0, 0.25]],
        "a_high": [[0.0, 0.5], [0.5, 0.45], [1.0, 0.25]],
        "b_low": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    # The two basses take turns, a bar each
    "bass_trade": {
        "a_low": [[0, 0.5], [0.245, 0.5], [0.255, 0], [0.495, 0], [0.505, 0.5], [0.745, 0.5], [0.755, 0], [1, 0]],
        "b_low": [[0, 0], [0.245, 0], [0.255, 0.5], [0.495, 0.5], [0.505, 0], [0.745, 0], [0.755, 0.5], [1, 0.5]],
        "a_mid": [[0.0, 0.5], [0.6, 0.42], [1.0, 0.2]],
        "b_mid": [[0.0, 0.3], [0.4, 0.42], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    # A loses its bass well before B brings one
    "bass_tease": {
        "a_low": [[0.0, 0.5], [0.44, 0.5], [0.46, 0.0], [1.0, 0.0]],
"a_mid": [[0.0, 0.5], [1.0, 0.5]],
        "a_high": [[0.0, 0.5], [1.0, 0.5]],
        "b_low": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
    "air_first": {
        "a_high": [[0.0, 0.5], [0.3, 0.5], [0.75, 0.3], [1.0, 0.15]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
        "a_mid": [[0.0, 0.5], [0.45, 0.5], [0.85, 0.32], [1.0, 0.2]],
        "b_mid": [[0.0, 0.3], [0.35, 0.44], [0.55, 0.5], [1.0, 0.5]],
        "a_low": [[0.0, 0.5], [0.45, 0.5], [0.65, 0.0], [1.0, 0.0]],
        "b_low": [[0.0, 0.0], [0.45, 0.0], [0.65, 0.5], [1.0, 0.5]],
    },
    "start_fade_out": {
        "a_low": [[0.0, 0.5], [0.45, 0.15], [0.75, 0.0], [1.0, 0.0]],
        "a_mid": [[0.0, 0.5], [0.55, 0.28], [1.0, 0.0]],
        "a_high": [[0.0, 0.5], [0.65, 0.35], [1.0, 0.05]],
        "b_low": [[0.0, 0.5], [1.0, 0.5]],
        "b_mid": [[0.0, 0.5], [1.0, 0.5]],
        "b_high": [[0.0, 0.5], [1.0, 0.5]],
    },
}

ALL_EQ_SUBPRESETS: dict[str, dict[str, list[list[float]]]] = {
    **EQ_SUBPRESETS,
    **EXTRA_EQ_SUBPRESETS,
}

# Quick bipolar filter presets (Y = 0.5 neutral, < 0.5 LPF, > 0.5 HPF)
FILTER_SUBPRESETS: dict[str, dict[str, list[list[float]]]] = {
    "none": {
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
    },
    "lpf_out": {
        "filter_a": [[0.0, 0.5], [0.35, 0.45], [1.0, 0.08]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
    },
    "lpf_in": {
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.12], [0.52, 0.5], [1.0, 0.5]],
    },
    "hpf_out": {
        "filter_a": [[0.0, 0.5], [0.40, 0.62], [1.0, 0.90]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
    },
    "hpf_in": {
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.85], [0.50, 0.5], [1.0, 0.5]],
    },
    "lpf_in_hpf_out": {
        "filter_a": [[0.0, 0.5, "linear"], [0.5, 0.5, "linear"], [1.0, 0.98]],
        "filter_b": [[0.0, 0.05, "linear"], [0.5, 0.5, "linear"], [1.0, 0.5]],
    },
    "lpf_in_lpf_out": {
        "filter_a": [[0.0, 0.5], [0.45, 0.42], [1.0, 0.10]],
        "filter_b": [[0.0, 0.12], [0.55, 0.5], [1.0, 0.5]],
    },
    "hpf_in_hpf_out": {
        "filter_a": [[0.0, 0.5], [0.45, 0.68], [1.0, 0.92]],
        "filter_b": [[0.0, 0.86], [0.55, 0.5], [1.0, 0.5]],
    },
    "hpf_in_lpf_out": {
        "filter_a": [[0.0, 0.5], [0.45, 0.36], [1.0, 0.08]],
        "filter_b": [[0.0, 0.86], [0.55, 0.5], [1.0, 0.5]],
    },
    "hpf_half_out": {
        "filter_a": [[0.0, 0.5], [0.50, 0.5], [1.0, 0.90]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
    },
    "noise_out_end": {
        "filter_a": [[0.0, 0.5], [0.65, 0.62], [1.0, 0.92]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
    },
}

MACRO_PRESETS: dict[str, dict[str, Any]] = {
    "fade": {
        "bars": 4,
        "beatmatch": "off",
        "volume_preset": "smooth_crossfade",
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "blend": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "overlap",
        "eq_preset": "3_band_fade",
        "filter_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "club_overlap": {
        "bars": 16,
        "beatmatch": "ramp",
        "volume_preset": "overlap",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [0.70, 0.5], [1.0, 0.78]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.75, 0.12], [1.0, 0.35]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "rise": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "overlap",
        "eq_preset": "end_bass_swap",
        "filter_preset": "lpf_in_hpf_out",
        "filter_a": [[0.0, 0.5, "linear"], [0.5, 0.5, "linear"], [1.0, 0.98]],
        "filter_b": [[0.0, 0.05, "linear"], [0.5, 0.5, "linear"], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "wave": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "smooth_crossfade",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [0.35, 0.28], [0.65, 0.38], [1.0, 0.12]],
        "filter_b": [[0.0, 0.12], [0.35, 0.35], [0.65, 0.28], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.5, 0.3], [1.0, 0.2]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "melt": {
        "bars": 16,
        "beatmatch": "ramp",
        # B is open before A sinks, or the middle of the mix has neither.
        "vol_a": [[0.0, 1.0], [0.45, 0.95], [0.8, 0.5], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.2, 0.45], [0.5, 0.95], [1.0, 1.0]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [0.35, 0.46], [0.7, 0.28], [1.0, 0.12]],
        "filter_b": [[0.0, 0.28], [0.4, 0.46], [0.6, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.5, 0.35], [1.0, 0.65]]},
        "fx_b": {"type": "reverb", "curve": [[0.0, 0.35], [0.45, 0.1], [1.0, 0.0]]},
    },
    "slam": {
        "bars": 1,
        "beatmatch": "off",
        "volume_preset": "center_cut",
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0.0, 0.0], [0.45, 0.45], [0.55, 0.35], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "dissolve": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "fade_in_fade_out",
        "eq_preset": "quick_bass_cut",
        "filter_a": [[0.0, 0.5], [0.4, 0.72], [1.0, 0.96]],
        "filter_b": [[0.0, 0.18], [0.6, 0.45], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.35, 0.4], [0.85, 0.8], [1.0, 0.6]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "surge": {
        "bars": 4,
        "beatmatch": "ramp",
        "volume_preset": "cut_in_fade_out",
        "eq_preset": "start_bass_swap",
        "filter_a": [[0.0, 0.58], [0.6, 0.78], [1.0, 0.92]],
        "filter_b": [[0.0, 0.72], [0.25, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0.0, 0.0], [0.5, 0.35], [1.0, 0.1]]},
        "fx_b": {"type": "noise_sweep", "curve": [[0.0, 0.25], [0.2, 0.0], [1.0, 0.0]]},
    },
    "echo_out": {
        "bars": 4,
        "beatmatch": "ramp",
        "volume_preset": "fade_in_fast_out",
        "eq_preset": "quick_bass_cut",
        "filter_a": [[0.0, 0.5], [0.5, 0.68], [1.0, 0.85]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.75, "curve": [[0.0, 0.0], [0.45, 0.6], [0.85, 0.7], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "stutter_tease": {
        "bars": 8,
        "beatmatch": "ramp",
        "eq_preset": "center_bass",
        "vol_a": [[0.0, 1.0], [0.62, 1.0], [0.75, 0.0], [0.81, 0.85], [0.87, 0.0], [0.93, 0.7], [1.0, 0.0]],
        "vol_b": [
            [0.0, 0.0], [0.124, 0.0], [0.125, 1.0], [0.187, 1.0], [0.188, 0.0],
            [0.249, 0.0], [0.25, 1.0], [0.312, 1.0], [0.313, 0.0], [0.499, 0.0],
            [0.5, 1.0], [1.0, 1.0],
        ],
        "filter_a": [[0.0, 0.5], [0.62, 0.5], [0.75, 0.85], [0.81, 0.15], [0.87, 0.85], [0.93, 0.2], [1.0, 0.9]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.6, 0.0], [1.0, 0.4]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "drop_build": {
        "bars": 4,
        "beatmatch": "ramp",
        "volume_preset": "fade_in_cut_out",
        "eq_preset": "end_bass_swap",
        "loop_a_beats": 4,
        "filter_a": [[0.0, 0.5], [0.5, 0.72], [0.95, 0.94], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "flanger", "curve": [[0.0, 0.0], [0.8, 0.55], [0.98, 0.7], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "no_transition": {
        "bars": 0,
        "beatmatch": "off",
        "volume_preset": "center_cut",
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
}

# Extended Spotify Mix macro presets (kept separate so core MACRO_PRESETS stays at 13 for test_1 compatibility)
EXTRA_MACRO_PRESETS: dict[str, dict[str, Any]] = {
    "afterglow": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "smooth_crossfade",
        "eq_preset": "center_bass",
        "filter_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # ── Moves for slow and soft songs ──
    # The air of B first, then its body, and the bass last. A leaves in the same order.
    "drift": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.45, 0.95], [0.8, 0.5], [1, 0]],
        "vol_b": [[0, 0], [0.2, 0.5], [0.55, 0.95], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "air_first",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0, 0], [0.5, 0.15], [0.85, 0.5], [1, 0.3]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # B opens with a bare voice: it is in front from the first word, and A becomes the warm bed under it
    "voice_first": {
        "bars": 8,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.08, 0.98], [0.5, 0.92], [0.78, 0.4], [1, 0]],
        "vol_b": [[0, 0], [0.03, 0.9], [0.08, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "none",
        "filter_a": [[0, 0.5], [0.06, 0.33], [0.5, 0.29], [1, 0.16]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0, 0], [0.08, 0.2], [0.8, 0.45], [1, 0.3]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A chord of A is held while the song leaves, and B grows out of it
    "bridge": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.2, 0.95], [0.5, 0.35], [0.7, 0], [1, 0]],
        "vol_b": [[0, 0], [0.15, 0.2], [0.55, 0.95], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "freeze", "curve": [[0, 0], [0.1, 0], [0.25, 0.7], [0.6, 0.65], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The last phrase of A answers itself, softer and darker each time, behind B
    "trail": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.35, 0.95], [0.65, 0.3], [0.8, 0], [1, 0]],
        "vol_b": [[0, 0], [0.15, 0.4], [0.5, 0.95], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0, 0.5], [0.4, 0.46], [1, 0.3]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "dub_echo", "subdivision": 0.75, "curve": [[0, 0], [0.3, 0.3], [0.65, 0.65], [0.85, 0.3], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # ── Muffle and bass work ──
    # A sinks under water and B takes over the surface
    "muffle_out": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.6, 0.95], [0.85, 0.45], [1, 0]],
        "vol_b": [[0, 0], [0.2, 0.5], [0.5, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0, 0.5], [0.25, 0.3], [0.5, 0.2], [1, 0.12]],
        "filter_b": [[0, 0.82], [0.3, 0.7], [0.5, 0.5], [1, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The door closes on A, and B kicks it open
    "muffle_drop": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.86, 1], [0.895, 0], [1, 0]],
        "vol_b": [[0, 0], [0.89, 0], [0.9, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "none",
        "filter_a": [[0, 0.5], [0.2, 0.34], [0.7, 0.2], [0.89, 0.14], [1, 0.14]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0, 0], [0.55, 0], [0.86, 0.7], [0.9, 0], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The bass of A is pulled out, the rest thins and echoes, and B lands with all of its own
    "bass_tease": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.87, 1], [0.895, 0], [1, 0]],
        "vol_b": [[0, 0], [0.89, 0], [0.9, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "bass_tease",
        "filter_a": [[0, 0.5], [0.45, 0.5], [0.88, 0.72], [1, 0.72]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0, 0], [0.45, 0], [0.86, 0.75], [0.9, 0], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A strike of the bass of A never lands: the first one of B lands in its place, to the hundredth,
    # and what is left of A leaves above it, thin and in echoes
    "bass_takeover": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.495, 1], [0.53, 0.6], [0.75, 0.3], [0.9, 0], [1, 0]],
        "vol_b": [[0, 0], [0.485, 0], [0.495, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "bass_takeover",
        "filter_a": [[0, 0.5], [0.45, 0.5], [0.5, 0.66], [0.9, 0.84], [1, 0.84]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0, 0], [0.3, 0], [0.49, 0.6], [0.6, 0.35], [0.9, 0], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # B is heard from the next room until its bass takes the place of A's
    "door_open": {
        "bars": 8,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.6, 1], [0.85, 0.45], [1, 0]],
        "vol_b": [[0, 0], [0.12, 0.75], [0.46, 0.95], [0.5, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0, 0.5], [0.5, 0.5], [0.8, 0.74], [1, 0.84]],
        "filter_b": [[0, 0.18], [0.42, 0.24], [0.5, 0.5], [1, 0.5]],
        "fx_a": {"type": "echo_34_out_end", "subdivision": 0.75, "curve": [[0, 0], [0.55, 0], [0.8, 0.45], [1, 0.6]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # Both songs run and the bass goes back and forth between them
    "bass_trade": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.74, 1], [0.9, 0.5], [1, 0]],
        "vol_b": [[0, 0], [0.18, 0.85], [0.26, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "bass_trade",
        "filter_a": [[0, 0.5], [0.74, 0.5], [0.85, 0.26], [1, 0.16]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # ── DJ moves ──
    "echo_drop": {
        "bars": 2,
        "beatmatch": "ramp",
        "vol_a": [[0.0, 1.0], [0.49, 1.0], [0.5, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.485, 0.0], [0.495, 1.0], [1.0, 1.0]],
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [0.5, 0.66], [1.0, 0.8]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.75, "curve": [[0.0, 0.0], [0.2, 0.35], [0.48, 0.85], [0.8, 0.5], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "brake_drop": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0.0, 1.0], [0.93, 1.0], [0.985, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.982, 0.0], [0.992, 1.0], [1.0, 1.0]],
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "vinyl_brake", "curve": [[0.0, 0.0], [0.7, 0.0], [0.72, 1.0], [1.0, 1.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "roll_drop": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0.0, 1.0], [0.975, 1.0], [0.99, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.985, 0.0], [0.994, 1.0], [1.0, 1.0]],
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [0.5, 0.56], [0.97, 0.9], [1.0, 0.9]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "roll_14", "subdivision": 0.25, "curve": [[0.0, 0.0], [0.499, 0.0], [0.5, 1.0], [0.749, 1.0], [0.75, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_a_2": {"type": "roll_18", "subdivision": 0.125, "curve": [[0.0, 0.0], [0.749, 0.0], [0.75, 1.0], [0.985, 1.0], [1.0, 0.0]]},
    },
    "riser_drop": {
        "bars": 8,
        "beatmatch": "ramp",
        "vol_a": [[0.0, 1.0], [0.75, 0.92], [0.97, 0.7], [0.99, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.35, 0.6], [0.97, 0.9], [1.0, 1.0]],
        "eq_preset": "end_bass_swap",
        "filter_a": [[0.0, 0.5], [0.5, 0.6], [0.97, 0.92], [1.0, 0.92]],
        "filter_b": [[0.0, 0.8], [0.6, 0.72], [0.96, 0.62], [0.99, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0.0, 0.0], [0.7, 0.0], [0.95, 0.5], [1.0, 0.0]]},
        "fx_b": {"type": "noise_sweep", "curve": [[0.0, 0.0], [0.5, 0.05], [0.95, 0.45], [0.985, 0.0], [1.0, 0.0]]},
    },
    "pump_blend": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "overlap",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [0.6, 0.5], [1.0, 0.8]],
        "filter_b": [[0.0, 0.68], [0.45, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "volume_pump_1", "subdivision": 1.0, "curve": [[0.0, 0.0], [0.4, 0.6], [1.0, 0.85]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "loop_out": {
        "bars": 8,
        "beatmatch": "ramp",
        "volume_preset": "overlap",
        "eq_preset": "center_bass",
        "loop_a_beats": 4,
        "filter_a": [[0.0, 0.5], [0.35, 0.6], [1.0, 0.92]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb", "curve": [[0.0, 0.0], [0.5, 0.15], [1.0, 0.55]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    "loop_tease": {
        "bars": 8,
        "beatmatch": "ramp",
        "vol_a": [[0.0, 1.0], [0.8, 1.0], [0.97, 0.75], [0.99, 0.0], [1.0, 0.0]],
        "vol_b": [[0.0, 0.0], [0.25, 0.65], [0.95, 0.9], [1.0, 1.0]],
        "eq_preset": "end_bass_swap",
        "loop_b_beats": 4,
        "filter_a": [[0.0, 0.5], [0.7, 0.5], [0.98, 0.82], [1.0, 0.82]],
        "filter_b": [[0.0, 0.86], [0.7, 0.66], [0.97, 0.56], [1.0, 0.5]],
        "fx_a": {"type": "echo", "subdivision": 0.5, "curve": [[0.0, 0.0], [0.75, 0.0], [0.96, 0.5], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # Both songs stay up and only the low end changes hands
    "bass_swap": {
        "bars": 8,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.6, 1], [1, 0]],
        "vol_b": [[0, 0], [0.3, 0.9], [0.45, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A darkens and leaves in echoes while B comes in without bass
    "handoff": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.36, 0.98], [0.5, 0.75], [0.82, 0.28], [1, 0]],
        "vol_b": [[0, 0], [0.12, 0.4], [0.32, 0.6], [0.5, 0.9], [0.66, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_preset": "hpf_in_lpf_out",
        "filter_a": [[0, 0.5], [0.45, 0.4], [1, 0.12]],
        "filter_b": [[0, 0.86], [0.5, 0.5], [1, 0.5]],
        "fx_a": {"type": "echo_34_out_end", "subdivision": 0.75, "curve": [[0, 0], [0.58, 0.3], [1, 0.6]]},
        "fx_b": {"type": "echo_12_cut_end", "subdivision": 0.5, "curve": [[0, 0], [0.5, 0], [1, 0.3]]},
    },
    # A dissolves in tape echo while B takes the groove
    "dub_out": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.4, 0.95], [0.62, 0.3], [0.8, 0], [1, 0]],
        "vol_b": [[0, 0], [0.35, 0.6], [0.6, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "quick_bass_cut",
        "filter_a": [[0, 0.5], [0.6, 0.62], [1, 0.7]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "dub_echo", "subdivision": 0.75, "curve": [[0, 0], [0.3, 0.35], [0.6, 0.75], [0.85, 0.3], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A sweeps through a phaser as the bass changes hands
    "phase_ride": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.6, 0.95], [1, 0]],
        "vol_b": [[0, 0], [0.35, 0.8], [0.5, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0, 0.5], [0.6, 0.56], [1, 0.8]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "phaser", "curve": [[0, 0], [0.35, 0.8], [1, 1]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A is chopped in time with the beat of B
    "gate_out": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.7, 0.85], [1, 0]],
        "vol_b": [[0, 0], [0.3, 0.75], [0.5, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "center_bass",
        "filter_a": [[0, 0.5], [0.5, 0.58], [1, 0.8]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "gate_116", "subdivision": 0.25, "curve": [[0, 0], [0.25, 0.85], [1, 1]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_a_2": {"type": "reverb_out_center", "curve": [[0, 0], [0.6, 0.2], [1, 0.3]]},
    },
    # B is heard through a small radio and opens up at the end
    "radio_in": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.7, 0.9], [0.92, 0.2], [1, 0]],
        "vol_b": [[0, 0], [0.12, 0.55], [0.7, 0.7], [0.8, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "end_bass_swap",
        "filter_a": [[0, 0.5], [0.6, 0.5], [1, 0.3]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "radio", "curve": [[0, 1], [0.68, 1], [0.84, 0], [1, 0]]},
    },
    # A breaks up into an old sampler
    "crush_out": {
        "bars": 4,
        "beatmatch": "ramp",
        "vol_a": [[0, 1], [0.55, 0.9], [1, 0]],
        "vol_b": [[0, 0], [0.4, 0.75], [0.55, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "quick_bass_cut",
        "filter_a": [[0, 0.5], [0.5, 0.45], [1, 0.26]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "bitcrush", "curve": [[0, 0], [0.5, 0.6], [1, 1]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The last notes of A fill the room and B starts dry
    "wash_out": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.3, 0.9], [0.6, 0.15], [0.75, 0], [1, 0]],
        "vol_b": [[0, 0], [0.3, 0.55], [0.55, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "start_bass_swap",
        "filter_a": [[0, 0.5], [0.4, 0.56], [1, 0.64]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb_out_end", "curve": [[0, 0], [0.25, 0.55], [0.6, 0.8], [1, 0.2]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The last chord of A hangs in the air under B
    "freeze_out": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.12, 1], [0.3, 0], [1, 0]],
        "vol_b": [[0, 0], [0.12, 0.3], [0.4, 1], [1, 1]],
        "vol_interp": "smooth",
        "eq_preset": "start_bass_swap",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "freeze", "curve": [[0, 0], [0.06, 0], [0.1, 0.85], [0.5, 0.6], [1, 0.15]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # The record is thrown back and B drops
    "spinback_drop": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.92, 1], [0.93, 0], [1, 0]],
        "vol_b": [[0, 0], [0.915, 0], [0.925, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "spinback", "curve": [[0, 0], [0.7, 0], [0.705, 1], [1, 1]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
    # A snare roll builds up to the first beat of B
    "snare_drop": {
        "bars": 4,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.89, 1], [0.9, 0], [1, 0]],
        "vol_b": [[0, 0], [0.885, 0], [0.895, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "none",
        "filter_a": [[0, 0.5], [0.4, 0.55], [0.89, 0.84], [1, 0.84]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "snare_build", "curve": [[0, 0], [0.02, 0.15], [0.45, 0.4], [0.7, 0.6], [0.88, 1], [0.9, 0], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_a_2": {"type": "reverb_out_end", "curve": [[0, 0], [0.6, 0.15], [0.89, 0.45], [0.91, 0], [1, 0]]},
    },
    # A is cut, a deep hit lands and B takes over
    "impact_drop": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.49, 1], [0.5, 0], [1, 0]],
        "vol_b": [[0, 0], [0.485, 0], [0.495, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "none",
        "filter_a": [[0, 0.5], [0.45, 0.62], [1, 0.62]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "reverb_out_end", "curve": [[0, 0], [0.35, 0.2], [0.49, 0.7], [0.52, 0], [1, 0]]},
        "fx_b": {"type": "impact", "curve": [[0, 0], [0.49, 0], [0.5, 0.8], [0.6, 0.8], [0.65, 0], [1, 0]]},
    },
    # A reversed cymbal swells out of a quiet ending into B
    "swell_in": {
        "bars": 2,
        "beatmatch": "off",
        "vol_a": [[0, 1], [0.6, 0.85], [0.88, 0.4], [0.91, 0], [1, 0]],
        "vol_b": [[0, 0], [0.885, 0], [0.895, 1], [1, 1]],
        "vol_interp": "linear",
        "eq_preset": "none",
        "filter_a": [[0, 0.5], [0.88, 0.6], [1, 0.6]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "swell", "curve": [[0, 0], [0.5, 0.25], [0.88, 1], [0.895, 0], [1, 0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_a_2": {"type": "reverb_out_end", "curve": [[0, 0], [0.3, 0.3], [0.88, 0.6], [0.9, 0], [1, 0]]},
    },
    "no_mix": {
        "bars": 0,
        "beatmatch": "off",
        "bypass": True,
        "volume_preset": "center_cut",
        "eq_preset": "none",
        "filter_preset": "none",
        "filter_a": [[0.0, 0.5], [1.0, 0.5]],
        "filter_b": [[0.0, 0.5], [1.0, 0.5]],
        "fx_a": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
        "fx_b": {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]},
    },
}

ALL_MACRO_PRESETS: dict[str, dict[str, Any]] = {
    **MACRO_PRESETS,
    **EXTRA_MACRO_PRESETS,
}

PRESET_CATALOG: dict[str, Any] = {
    "volume_subpresets": VOLUME_SUBPRESETS,
    "eq_subpresets": EQ_SUBPRESETS,
    "extra_eq_subpresets": EXTRA_EQ_SUBPRESETS,
    "filter_subpresets": FILTER_SUBPRESETS,
    "macro_presets": MACRO_PRESETS,
    "extra_macro_presets": EXTRA_MACRO_PRESETS,
    "loop_beats": list(ALLOWED_LOOP_BEATS),
    "soft_entry_beats": list(ALLOWED_SOFT_ENTRY_BEATS),
    "fx_types": list(ALLOWED_FX_TYPES),
}

PRESET_IDS = ("auto",) + tuple(ALL_MACRO_PRESETS.keys()) + ("custom",)

PRESET_META: dict[str, dict[str, str]] = {
    "auto":          {"label": "Auto",          "description": "Chosen from tempo, key, energy and vocals"},
    "no_mix":        {"label": "No mix",       "description": "No mixing for this pair: A plays to its end and B follows"},
    "club_overlap":  {"label": "Club Overlap",  "description": "Long overlap, bass swaps halfway, a touch of reverb"},
    "blend":         {"label": "Blend",         "description": "Soft three-band blend, no filter"},
    "rise":          {"label": "Rise",          "description": "B opens up while A thins out, bass swaps at the end"},
    "afterglow":     {"label": "Afterglow",     "description": "Even crossfade, bass swaps halfway"},
    "echo_out":      {"label": "Echo Out",      "description": "A leaves in an echo on the beat, bass cut fast"},
    "drop_build":    {"label": "Drop Build",    "description": "A loops, thins out and builds up to the drop"},
    "stutter_tease": {"label": "Stutter Tease", "description": "Chopped volume with a zigzagging filter"},
    "surge":         {"label": "Surge",         "description": "Punchy entrance with echo and a noise sweep"},
    "wave":          {"label": "Wave",          "description": "The filter sways, with airy reverb"},
    "melt":          {"label": "Melt",          "description": "16 bars, A sinks into a deep filter and reverb"},
    "dissolve":      {"label": "Dissolve",      "description": "A thins out and washes away in reverb"},
    "slam":          {"label": "Slam",          "description": "One-bar cut with an echo tail"},
    "echo_drop":     {"label": "Echo Drop",     "description": "The song leaves in an echo and the next one hits on the beat"},
    "brake_drop":    {"label": "Vinyl Brake",   "description": "The record is stopped by hand and the next one starts"},
    "roll_drop":     {"label": "Beat Roll",     "description": "The beat repeats faster and faster until the next song drops"},
    "riser_drop":    {"label": "Riser",         "description": "Tension rises with noise until the bass of the next song arrives"},
    "pump_blend":    {"label": "Pump",          "description": "The outgoing song pumps with the beat of the incoming one"},
    "loop_out":      {"label": "Loop Out",      "description": "The last bar loops and fades while the next song comes in"},
    "loop_tease":    {"label": "Loop Tease",    "description": "A loop of the next song teases before it is let go"},
    "bass_swap": {"label": "Bass Swap", "description": "Both songs stay up and only the bass changes hands"},
    "drift": {"label": "Drift", "description": "The air of B comes first, its bass last, with time to change places"},
    "voice_first": {"label": "Voice First", "description": "The voice of B in front, A muffled under it"},
    "bridge": {"label": "Bridge", "description": "A held chord of A carries over into B"},
    "trail": {"label": "Trail", "description": "The last phrase of A answers itself behind B"},
    "muffle_out": {"label": "Undertow", "description": "A sinks under water while B takes the surface"},
    "muffle_drop": {"label": "Muffle Drop", "description": "A is muffled more and more until B hits"},
    "bass_tease": {"label": "Bass Tease", "description": "The bass of A is pulled out and comes back with B"},
    "door_open": {"label": "Next Room", "description": "B is heard muffled under A, then opens with its bass"},
    "bass_takeover": {"label": "Bass Takeover", "description": "The first bass of B hits in place of a bass of A"},
    "bass_trade": {"label": "Bass Trade", "description": "The two songs take turns on the bass"},
    "handoff": {"label": "Handoff", "description": "A darkens and leaves in echoes while B comes in without bass"},
    "dub_out": {"label": "Dub Out", "description": "A dissolves in tape echo while B takes the groove"},
    "phase_ride": {"label": "Phaser", "description": "A sweeps through a phaser as the bass changes hands"},
    "gate_out": {"label": "Gate", "description": "A is chopped in time with the beat of B"},
    "radio_in": {"label": "Radio In", "description": "B is heard through a small radio, then opens up"},
    "crush_out": {"label": "Crush", "description": "A breaks up into an old sampler"},
    "wash_out": {"label": "Wash Out", "description": "The last notes of A fill the room and B starts dry"},
    "freeze_out": {"label": "Freeze", "description": "The last chord of A hangs in the air under B"},
    "spinback_drop": {"label": "Spinback", "description": "The record is thrown back and B drops"},
    "snare_drop": {"label": "Snare Build", "description": "A snare roll builds up to the first beat of B"},
    "impact_drop": {"label": "Impact", "description": "A is cut, a deep hit lands and B takes over"},
    "swell_in": {"label": "Swell", "description": "A reversed cymbal swells into B"},
    "fade":          {"label": "Fade",          "description": "Plain fade, no beat matching"},
    "no_transition": {"label": "No transition","description": "Clean cut, no overlap"},
}

# Legacy aliases & exports for backwards compatibility with callers/tests
_V1_PRESET_MAP = {
    "sonic": "club_overlap",
    "echo": "echo_out",
    "buildup": "drop_build",
    "brake": "slam",
}
VOLUME_CURVES = tuple(VOLUME_SUBPRESETS.keys()) + ("cut_in", "custom_points")
EQ_CURVES = tuple(ALL_EQ_SUBPRESETS.keys()) + ("3band_fade", "custom_points")
FILTER_PATTERNS = tuple(FILTER_SUBPRESETS.keys()) + ("custom_points",)
DECK_A_EFFECTS = ALLOWED_FX_TYPES + ("echo_out", "reverb_wash", "beat_roll", "vinyl_brake", "band_pass")
DECK_B_EFFECTS = ALLOWED_FX_TYPES + ("reverb_in", "echo_in", "roll_in", "band_pass_in")
EFFECT_TYPES = ALLOWED_FX_TYPES + (
    "low_pass", "high_pass", "band_pass", "filter_sweep",
    "echo_out", "reverb_wash", "vinyl_brake", "beat_roll",
)

_CAMELOT_RE = re.compile(r"^(1[0-2]|[1-9])([AB])$")


# ── Core Math Helpers ────────────────────────────────────────────────────────

def clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else hi if v > hi else v


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge1 <= edge0:
        return 1.0 if x >= edge1 else 0.0
    t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def eq_norm_to_gain(y: float) -> float:
    """Exact Phase 2 #4 EQ Isolator gain curve centered at Y = 0.5.

    - y <= 0.5: G = (y / 0.5)^1.5   (0.0 -> 0.0 = -inf dB, 0.5 -> 1.0 = 0 dB)
    - y >  0.5: G = 10^(6*(2y-1)/20) (0.5 -> 1.0 = 0 dB, 1.0 -> +6 dB)
    """
    yc = clamp(float(y), 0.0, 1.0)
    if yc <= 0.5:
        return (yc / 0.5) ** 1.5
    return 10.0 ** ((6.0 * (2.0 * yc - 1.0)) / 20.0)


def filter_norm_to_params(y: float) -> tuple[str, float, float, float]:
    """Exact Phase 2 #3 Bipolar Cytomic SVF mapping from normalized Y in [0, 1].

    Returns (mode, freq_hz, q, wet):
    - d = 2*y - 1 in [-1, +1]
    - |d| <= 0.02 -> ("none", 18500.0, 0.707, 0.0)
    - wet = clamp((|d| - 0.02) / 0.06, 0.0, 1.0)
    - d < -0.02 -> LPF: f = 20000 * (120 / 20000)^|d|
    - d > +0.02 -> HPF: f = 20 * (6500 / 20)^d
    - Q = 0.707 + 1.5 * sin(pi * |d|)
    """
    d = 2.0 * clamp(float(y), 0.0, 1.0) - 1.0
    ad = abs(d)
    if ad <= 0.02 + 1e-9:
        return ("none", 18500.0, 0.707, 0.0)
    wet = clamp((ad - 0.02) / 0.06, 0.0, 1.0)
    q = 0.707 + 1.5 * math.sin(math.pi * ad)
    if d < -0.02:
        freq = 20000.0 * ((120.0 / 20000.0) ** ad)
        return ("lpf", freq, q, wet)
    freq = 20.0 * ((6500.0 / 20.0) ** ad)
    return ("hpf", freq, q, wet)


def normalize_curve_points(points: Any, fallback_y: float = 0.5) -> list[list[Any]]:
    """Sanitize a curve point list into sorted [[t, y], ...] or [[t, y, seg_interp], ...]."""
    if not isinstance(points, list) or not points:
        return [[0.0, round(clamp(fallback_y), 4)], [1.0, round(clamp(fallback_y), 4)]]
    parsed: list[list[Any]] = []
    for pt in points[:1025]:
        seg = None
        if isinstance(pt, (list, tuple)) and len(pt) >= 2:
            try:
                tx = round(clamp(float(pt[0]), 0.0, 1.0), 4)
                ty = round(clamp(float(pt[1]), 0.0, 1.0), 4)
                if len(pt) >= 3 and str(pt[2]).lower() in ALLOWED_INTERP:
                    seg = str(pt[2]).lower()
            except (TypeError, ValueError):
                continue
        elif isinstance(pt, dict) and "t" in pt and "y" in pt:
            try:
                tx = round(clamp(float(pt["t"]), 0.0, 1.0), 4)
                ty = round(clamp(float(pt["y"]), 0.0, 1.0), 4)
                if "interp" in pt and str(pt["interp"]).lower() in ALLOWED_INTERP:
                    seg = str(pt["interp"]).lower()
            except (TypeError, ValueError):
                continue
        elif isinstance(pt, dict) and "x" in pt and "y" in pt:
            try:
                tx = round(clamp(float(pt["x"]), 0.0, 1.0), 4)
                ty = round(clamp(float(pt["y"]), 0.0, 1.0), 4)
            except (TypeError, ValueError):
                continue
        else:
            continue
        parsed.append([tx, ty, seg] if seg else [tx, ty])

    if not parsed:
        return [[0.0, round(clamp(fallback_y), 4)], [1.0, round(clamp(fallback_y), 4)]]
    # Stable sort by t so vertical step pairs like [0.5, 1.0], [0.5, 0.0] keep their order!
    parsed.sort(key=lambda item: item[0])
    if len(parsed) == 1:
        y0 = parsed[0][1]
        return [[0.0, y0], [1.0, y0]]
    return parsed


def _is_canonical_equal_power(pts: list[list[Any]], rising: bool) -> bool:
    if len(pts) != 3:
        return False
    p0, p1, p2 = pts
    if abs(p0[0] - 0.0) > 1e-3 or abs(p1[0] - 0.5) > 1e-3 or abs(p2[0] - 1.0) > 1e-3:
        return False
    if abs(p1[1] - 0.707) > 0.005:
        return False
    if rising:
        return abs(p0[1] - 0.0) <= 1e-3 and abs(p2[1] - 1.0) <= 1e-3
    return abs(p0[1] - 1.0) <= 1e-3 and abs(p2[1] - 0.0) <= 1e-3


def eval_curve(
    points: Any,
    t: float,
    default_interp: str = "smooth",
    fallback: float = 0.5,
) -> float:
    """Evaluate a normalized curve [[t, y(, seg_interp)], ...] at t in [0.0, 1.0].

    Interpolation modes:
    - linear: y0 + (y1 - y0) * u
    - smooth: u*u*(3 - 2*u)
    - cosine: exact equal-power cos((pi/2)*t) / sin((pi/2)*t) for canonical smooth_crossfade,
              and 0.5*(1 - cos(pi*u)) for arbitrary custom cosine segments.
    - step:   holds y0 until the next node t1, jumping vertically right at t >= t1.
    """
    if not isinstance(points, list) or not points:
        return fallback
    t = clamp(float(t), 0.0, 1.0)

    # Exact equal-power crossfade fast path for canonical smooth_crossfade curves
    if default_interp == "cosine" and len(points) == 3:
        if _is_canonical_equal_power(points, rising=False):
            return math.cos((math.pi * 0.5) * t)
        if _is_canonical_equal_power(points, rising=True):
            return math.sin((math.pi * 0.5) * t)

    if t <= float(points[0][0]):
        return clamp(float(points[0][1]), 0.0, 1.0)
    if t >= float(points[-1][0]):
        return clamp(float(points[-1][1]), 0.0, 1.0)

    n_pts = len(points)
    if n_pts > 12:
        # O(log N) binary search preserving exact linear-scan behavior including vertical step walls
        lo_i = 0
        hi_i = n_pts - 1
        while lo_i < hi_i:
            mid = (lo_i + hi_i) // 2
            if float(points[mid][0]) < t:
                lo_i = mid + 1
            else:
                hi_i = mid
        if lo_i + 1 < n_pts and float(points[lo_i + 1][0]) <= float(points[lo_i][0]) + 1e-9:
            start_i = lo_i
        else:
            start_i = max(0, lo_i - 1)
        end_i = min(n_pts - 1, start_i + 2)
    else:
        start_i = 0
        end_i = n_pts - 1

    for i in range(start_i, end_i):
        t0 = float(points[i][0])
        t1 = float(points[i + 1][0])
        if t < t0:
            continue
        if t > t1:
            continue
        y0 = float(points[i][1])
        y1 = float(points[i + 1][1])
        seg_interp = str(points[i][2]).lower() if len(points[i]) >= 3 else default_interp

        # Vertical wall (t0 == t1): jump immediately to post-wall y1 at t >= t1
        if t1 <= t0 + 1e-9:
            return clamp(y1, 0.0, 1.0)

        if seg_interp == "step":
            return clamp(y1 if t >= t1 - 1e-9 else y0, 0.0, 1.0)

        u = clamp((t - t0) / (t1 - t0), 0.0, 1.0)
        if seg_interp == "linear":
            val = y0 + (y1 - y0) * u
        elif seg_interp == "cosine":
            val = y0 + (y1 - y0) * (0.5 * (1.0 - math.cos(math.pi * u)))
        else:  # smooth (S-curve)
            s = u * u * (3.0 - 2.0 * u)
            val = y0 + (y1 - y0) * s
        return clamp(val, 0.0, 1.0)

    return clamp(float(points[-1][1]), 0.0, 1.0)


# Legacy helper alias
def eval_polyline(points: Any, p: float, fallback: float = 1.0) -> float:
    return eval_curve(points, p, default_interp="linear", fallback=fallback)


# ── Camelot Wheel & Tempo Compatibility Math ─────────────────────────────────

def parse_camelot(code: str | None) -> tuple[int, str] | None:
    if not code:
        return None
    m = _CAMELOT_RE.match(str(code).strip().upper())
    if not m:
        return None
    return int(m.group(1)), m.group(2)


def camelot_distance(code_a: str | None, code_b: str | None) -> int:
    """Exact Phase 3/4 Camelot distance metric:
    0 = same key
    1 = +-1 on wheel same letter, or same number A<->B
    2 = +-2 same letter, or diagonal +-1 switching A<->B
    5 = harmonic clash / other (returns 2 if unknown)
    """
    a = parse_camelot(code_a)
    b = parse_camelot(code_b)
    if not a or not b:
        return 2
    diff = abs(a[0] - b[0])
    circ = min(diff, 12 - diff)
    same_mode = (a[1] == b[1])
    if circ == 0 and same_mode:
        return 0
    if (circ == 1 and same_mode) or (circ == 0 and not same_mode):
        return 1
    if (circ == 2 and same_mode) or (circ == 1 and not same_mode):
        return 2
    return 5


def key_match(meta_a: dict[str, Any], meta_b: dict[str, Any]) -> tuple[int, int]:
    """Semitones that bring B to a key that goes with A, and the distance left after it.

    One semitone is seven steps on the wheel, so two are enough for any pair of keys."""
    a, b = parse_camelot(meta_a.get("camelot")), parse_camelot(meta_b.get("camelot"))
    if not a or not b:
        return 0, 2
    plain = camelot_distance(meta_a.get("camelot"), meta_b.get("camelot"))
    if plain <= 2:
        return 0, plain
    if min(float(m.get("keyConfidence", 1.0) or 0.0) for m in (meta_a, meta_b)) < 0.5:
        return 0, 2     # one of the keys is a guess: moving the song could as well make it worse
    def left(shift):
        return camelot_distance(f"{a[0]}{a[1]}", f"{(b[0] - 1 + 7 * shift) % 12 + 1}{b[1]}")
    best = min((-1, 1, -2, 2), key=lambda k: (left(k) > 2, abs(k), left(k)))
    return best, left(best)


def camelot_compatibility(code_a: str | None, code_b: str | None) -> float:
    a = parse_camelot(code_a)
    b = parse_camelot(code_b)
    if not a or not b:
        return 0.5
    d = camelot_distance(code_a, code_b)
    if d == 0:
        return 1.0
    if d == 1:
        return 0.92 if a[1] == b[1] else 0.88
    if d == 2:
        return 0.68 if a[1] != b[1] else 0.62
    diff = abs(a[0] - b[0])
    circ = min(diff, 12 - diff)
    return max(0.10, 0.40 - 0.05 * circ)


def beatmatch_ramp_curve(p: float) -> float:
    """Natural Spotify-style C1 raised-cosine tempo ramp s(p) = 0.5*(1 - cos(pi*p)).

    Properties:
    - s(0.0) = 0.0, s(0.5) = 0.5, s(1.0) = 1.0
    - s'(0.0) = 0.0, s'(1.0) = 0.0 (zero tempo acceleration jump entering or exiting transition!)
    - Exact integral_0^1 s(p) dp = 0.5 -> preserves exact bars*4 beats in transition_duration_sec!
    """
    pc = clamp(float(p), 0.0, 1.0)
    return 0.5 * (1.0 - math.cos(math.pi * pc))


def beatmatch_ramp_integral(p: float) -> float:
    """Exact closed-form antiderivative S(p) = integral_0^p beatmatch_ramp_curve(u) du.

    S(p) = 0.5*p - sin(pi*p)/(2*pi), with S(0)=0.0 and S(1)=0.5.
    """
    pc = clamp(float(p), 0.0, 1.0)
    return 0.5 * pc - math.sin(math.pi * pc) / (2.0 * math.pi)


def effective_bpm_with_multiplier(bpm_a: float | None, bpm_b: float | None) -> tuple[float, float, float, float]:
    """Normalize half/double-time octave relationship between Track A and Track B.

    Checks multipliers m in {1.0, 2.0, 0.5} and picks the one that strictly minimizes
    the log-tempo stretch ratio |log((bpm_b * m) / bpm_a)| (minimum possible time-stretching,
    symmetric A<->B), returning (bpm_a, best_bpm_b, rel_diff, multiplier).
    Example: (140.0, 71.0) -> (140.0, 142.0, 0.0143, 2.0), never stretching by 2x.
    """
    a = float(bpm_a or 0.0)
    b = float(bpm_b or 0.0)
    if a <= 0.0 or b <= 0.0:
        return (a or 120.0, b or 120.0, 0.0, 1.0)
    best_mult = min((1.0, 2.0, 0.5), key=lambda m: abs(math.log((b * m) / a)))
    best_b = b * best_mult
    # Symmetric max stretch difference: max(best_b / a, a / best_b) - 1.0
    rel = max(best_b / a, a / best_b) - 1.0
    return (a, best_b, rel, best_mult)


def effective_bpm_match(bpm_a: float | None, bpm_b: float | None) -> tuple[float, float, float]:
    """Return (bpm_a, closest_bpm_b_candidate, rel_diff) checking {bpm_b, bpm_b*2, bpm_b*0.5}."""
    a, best_b, rel, _ = effective_bpm_with_multiplier(bpm_a, bpm_b)
    return (a, best_b, rel)


def allowed_bars(_bpm_a: float | None = None, _bpm_b: float | None = None) -> list[int]:
    """All bar durations unlocked regardless of BPM."""
    return list(ALLOWED_BARS)


def clamp_bars(bars: int, _bpm_a: float | None = None, _bpm_b: float | None = None) -> int:
    try:
        b = int(bars)
    except (TypeError, ValueError):
        return 8
    if b in ALLOWED_BARS:
        return b
    return min(ALLOWED_BARS, key=lambda x: abs(x - b))


def transition_duration_sec(
    bars: int,
    bpm_a: float | None,
    bpm_b: float | None = None,
    beatmatch_mode: str = "ramp",
    speed_a: float = 1.0,
    speed_b: float = 1.0,
) -> float:
    """Exact Phase 2 #1 formula: T_sec = bars * 4 * (60.0 / BPM_efectivo)."""
    b = clamp_bars(bars)
    if b <= 0:
        return 0.0
    ea = max(40.0, float(bpm_a or 120.0) * clamp(float(speed_a or 1.0), 0.75, 1.30))
    eb_raw = max(40.0, float(bpm_b or bpm_a or 120.0) * clamp(float(speed_b or 1.0), 0.75, 1.30))
    bm = str(beatmatch_mode or "ramp").lower()
    if bm in ("ramp", "half_double_smart"):
        _, eb, rel = effective_bpm_match(ea, eb_raw)
        bpm_eff = 0.5 * (ea + eb) if rel <= 0.15 else ea
    else:
        bpm_eff = ea
    return float(b) * 4.0 * (60.0 / max(40.0, bpm_eff))


# ── Macro-Preset Builder & Auto Decision Tree ────────────────────────────────

def build_curves_from_macro(preset_name: str) -> dict[str, Any]:
    """Materialize full normalized curves + metadata from a macro preset in ALL_MACRO_PRESETS."""
    key = _V1_PRESET_MAP.get(str(preset_name or "").lower(), str(preset_name or "").lower())
    if key not in ALL_MACRO_PRESETS:
        key = "club_overlap"
    m = ALL_MACRO_PRESETS[key]

    vol_preset = str(m.get("volume_preset") or ("custom" if "vol_a" in m else "smooth_crossfade"))
    if "vol_a" in m and "vol_b" in m:
        vol_a = copy.deepcopy(m["vol_a"])
        vol_b = copy.deepcopy(m["vol_b"])
        vol_interp = str(m.get("vol_interp") or "linear")
    else:
        vp = VOLUME_SUBPRESETS.get(vol_preset, VOLUME_SUBPRESETS["smooth_crossfade"])
        vol_a = copy.deepcopy(vp["vol_a"])
        vol_b = copy.deepcopy(vp["vol_b"])
        vol_interp = str(vp.get("interp") or "smooth")

    eq_preset = str(m.get("eq_preset") or "none")
    eq = copy.deepcopy(ALL_EQ_SUBPRESETS.get(eq_preset, EQ_SUBPRESETS["none"]))

    fx_a_spec = m.get("fx_a") or {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]}
    fx_b_spec = m.get("fx_b") or {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]}
    fx_a_2_spec = m.get("fx_a_2") or {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]}
    fx_b_2_spec = m.get("fx_b_2") or {"type": "none", "curve": [[0.0, 0.0], [1.0, 0.0]]}

    curves = {
        "vol_a": normalize_curve_points(vol_a, 1.0),
        "vol_b": normalize_curve_points(vol_b, 1.0),
        "vol_interp": vol_interp if vol_interp in ALLOWED_INTERP else "smooth",
        "a_low": normalize_curve_points(eq["a_low"], 0.5),
        "a_mid": normalize_curve_points(eq["a_mid"], 0.5),
        "a_high": normalize_curve_points(eq["a_high"], 0.5),
        "b_low": normalize_curve_points(eq["b_low"], 0.5),
        "b_mid": normalize_curve_points(eq["b_mid"], 0.5),
        "b_high": normalize_curve_points(eq["b_high"], 0.5),
        "filter_a": normalize_curve_points(m.get("filter_a"), 0.5),
        "filter_b": normalize_curve_points(m.get("filter_b"), 0.5),
        "fx_a": normalize_curve_points(fx_a_spec.get("curve"), 0.0),
        "fx_b": normalize_curve_points(fx_b_spec.get("curve"), 0.0),
        "fx_a_2": normalize_curve_points(fx_a_2_spec.get("curve"), 0.0),
        "fx_b_2": normalize_curve_points(fx_b_2_spec.get("curve"), 0.0),
    }
    return {
        "preset_name": key,
        "bars": clamp_bars(int(m.get("bars", 8))),
        "beatmatch_mode": str(m.get("beatmatch") or "ramp"),
        "bypass": bool(m.get("bypass", False)),
        "loop_a_beats": normalize_loop_beats(m.get("loop_a_beats", 0)),
        "loop_b_beats": normalize_loop_beats(m.get("loop_b_beats", 0)),
        "soft_entry_beats": normalize_soft_entry_beats(m.get("soft_entry_beats", 0.0)),
        "volume_preset": vol_preset,
        "eq_preset": eq_preset,
        "filter_preset": str(m.get("filter_preset")) if m.get("filter_preset") else (
            "none" if (
                curves["filter_a"] == [[0.0, 0.5], [1.0, 0.5]] and curves["filter_b"] == [[0.0, 0.5], [1.0, 0.5]]
            ) else "custom"
        ),
        "fx_a": {
            "type": str(fx_a_spec.get("type") or "none"),
            "subdivision": float(fx_a_spec.get("subdivision", 0.75)),
        },
        "fx_b": {
            "type": str(fx_b_spec.get("type") or "none"),
            "subdivision": float(fx_b_spec.get("subdivision", 0.75)),
        },
        "fx_a_2": {
            "type": str(fx_a_2_spec.get("type") or "none"),
            "subdivision": float(fx_a_2_spec.get("subdivision", 0.75)),
        },
        "fx_b_2": {
            "type": str(fx_b_2_spec.get("type") or "none"),
            "subdivision": float(fx_b_2_spec.get("subdivision", 0.75)),
        },
        "curves": curves,
    }


def editor_catalog() -> dict[str, Any]:
    """The editor consumes the same materialized curves as playback and export."""
    macros = {}
    for name in ALL_MACRO_PRESETS:
        patch = build_curves_from_macro(name)
        patch.update(
            schema_version=TRANSITION_SCHEMA_VERSION,
            mode="bypass" if patch["bypass"] else "none" if name == "no_transition" else "custom",
            presetName=name,
            beatmatch=patch["beatmatch_mode"] != "off",
        )
        macros[name] = patch
    return {
        **PRESET_CATALOG,
        "schemaVersion": TRANSITION_SCHEMA_VERSION,
        "patches": macros,
        "equalizers": ALL_EQ_SUBPRESETS,
        "options": [{"id": name, "label": data["label"], "desc": data["description"]}
                    for name, data in PRESET_META.items() if name == "auto" or name in macros],
    }


def resolve_auto_preset(
    bpm_a: float | None,
    bpm_b: float | None,
    camelot_a: str | None = None,
    camelot_b: str | None = None,
    energy_a: float = 0.5,
    energy_b: float = 0.5,
    vocal_clash: float = 0.0,
    dur_a: float = 180.0,
    dur_b: float = 180.0,
    avoid_preset: str | None = None,
) -> dict[str, Any]:
    """Phase 3 Auto Mode Decision Tree (used both in live fallback and Phase 3 Auto Engine)."""
    _, _, bpm_diff_pct = effective_bpm_match(bpm_a, bpm_b)
    c_dist = camelot_distance(camelot_a, camelot_b)
    en_a = clamp(float(energy_a), 0.0, 1.0)
    en_b = clamp(float(energy_b), 0.0, 1.0)
    v_clash = clamp(float(vocal_clash), 0.0, 1.0)

    candidates: list[tuple[str, int, str]] = []
    if bpm_diff_pct > 0.15:
        if en_b > 0.72:
            candidates = [("slam", 1, "off"), ("echo_out", 2, "off")]
        else:
            # The beats cannot be locked: keep the overlap short and take the drums out of it.
            candidates = [("dissolve", 2, "off"), ("echo_out", 2, "off")]
    else:
        if c_dist <= 1 and en_a > 0.6 and en_b > 0.6 and v_clash < 0.35:
            bars = 16 if (dur_a > 150.0 and dur_b > 150.0) else 8
            candidates = [("club_overlap", bars, "ramp"), ("blend", 8, "ramp")]
        elif c_dist > 2:
            # Keys that clash: never a long overlap, whatever the energy does.
            candidates = [("echo_out", 2, "ramp"), ("dissolve", 2, "ramp")]
        elif en_b - en_a > 0.25:
            candidates = [("rise", 8, "ramp"), ("surge", 4, "ramp")]
        elif en_a - en_b > 0.25:
            candidates = [("melt", 8, "ramp"), ("dissolve", 8, "ramp")]
        elif v_clash >= 0.45:
            candidates = [("echo_out", 4, "ramp"), ("surge", 4, "ramp")]
        else:
            candidates = [("blend", 8, "ramp"), ("club_overlap", 8, "ramp")]

    preset, bars, bm_mode = candidates[0]
    if avoid_preset and preset == avoid_preset and len(candidates) > 1:
        preset, bars, bm_mode = candidates[1]

    return {
        "resolvedPreset": preset,
        "recommendedBars": clamp_bars(bars),
        "beatmatchMode": bm_mode,
        "bpmDiffPct": round(bpm_diff_pct, 4),
        "camelotDist": c_dist,
    }


MIX_STYLES = ("smooth", "club", "wild")


def default_transition(
    from_id: str,
    to_id: str,
    analysis_a: dict[str, Any] | None = None,
    analysis_b: dict[str, Any] | None = None,
    avoid_preset: str | None = None,
    style: str | None = None,
) -> dict[str, Any]:
    """Create an automatic schema v2 transition."""
    return compute_auto_transition(from_id, to_id, analysis_a, analysis_b, avoid_preset=avoid_preset, style=style)


def compute_auto_transition(
    from_id: str,
    to_id: str,
    analysis_a: dict[str, Any] | None = None,
    analysis_b: dict[str, Any] | None = None,
    avoid_preset: str | None = None,
    style: str | None = None,
) -> dict[str, Any]:
    """Plan from the end of A to the beginning of B, never seeking to a later phrase of B."""
    from mix_planner import plan    # it builds on the presets of this module

    chosen = plan(str(from_id), str(to_id), analysis_a or {}, analysis_b or {}, style)
    return _attach_compat_aliases({
        **chosen["built"],
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": str(from_id),
        "to_track_id": str(to_id),
        "mode": "auto",
        "preset_name": "auto",
        "resolved_preset": chosen["name"],
        "bars": chosen["bars"],
        "out_start_sec": round(chosen["start"], 3),
        "in_start_sec": round(chosen["cue"], 3),
        "key_shift_b": chosen["shift"],
        "beatmatch_mode": chosen["mode"],
        "speed_override_a": 1.0,
        "speed_override_b": 1.0,
        "auto_metrics": chosen["metrics"],
    })


def harmonic_compatibility_label(code_a: str | None, code_b: str | None) -> str:
    """Human-readable badge for harmonic compatibility (Phase 5 UI & Reorder Preview)."""
    if not parse_camelot(code_a) or not parse_camelot(code_b):
        return "Unknown key"
    d = camelot_distance(code_a, code_b)
    if d <= 1:
        return "Harmonic"
    if d == 2:
        return "Energy shift"
    return "Clash"


def recompute_auto_transitions(
    ordered_ids: list[str],
    existing_transitions: list[dict[str, Any]] | None,
    analyses_map: dict[str, dict[str, Any]] | None,
    cancel=None,
    style: str | None = None,
) -> tuple[list[dict[str, Any]], int]:
    """Recompute ONLY 'auto' / new pairs while preserving EVERY consecutive 'custom'/'none' transition untouched!

    Returns (new_transitions_list, preserved_custom_count).
    """
    existing_map: dict[str, dict[str, Any]] = {}
    for raw in existing_transitions or []:
        mig = migrate_transition(raw)
        if mig:
            existing_map[f"{mig['from_track_id']}->{mig['to_track_id']}"] = mig

    amap = analyses_map or {}
    out: list[dict[str, Any]] = []
    preserved_custom = 0
    last_preset: str | None = None

    for i in range(len(ordered_ids) - 1):
        if cancel is not None and cancel.is_set():
            raise RuntimeError("superseded")
        fa = str(ordered_ids[i] or "")
        fb = str(ordered_ids[i + 1] or "")
        if not fa or not fb:
            continue
        key = f"{fa}->{fb}"
        prev = existing_map.get(key)
        if prev and prev.get("mode") in ("custom", "none"):
            out.append(prev)
            preserved_custom += 1
            last_preset = prev.get("preset_name")
        else:
            tr = compute_auto_transition(fa, fb, amap.get(fa), amap.get(fb), avoid_preset=last_preset, style=style)
            out.append(tr)
            last_preset = tr.get("resolved_preset")

    return out, preserved_custom


# ── Phase 4: Smart Reorder (Exact Cost Matrix + Nearest-Neighbor + 2-opt) ────

_troubles: dict[tuple, float] = {}


def _trouble(id_a: str, id_b: str, a: dict[str, Any], b: dict[str, Any], style: str | None) -> float:
    """What the best transition of the planner leaves unsolved, 0 (clean) to about 25."""
    from mix_planner import plan

    key = (id_a, id_b, a.get("bpm"), b.get("bpm"), a.get("camelot"), b.get("camelot"), style)
    if key not in _troubles:
        tried: list[tuple] = []
        plan(id_a, id_b, a, b, style, explain=tried)
        if len(_troubles) > 4000:
            _troubles.clear()
        _troubles[key] = 3.0 * max(0.0, min((t[4] for t in tried), default=5.0))
    return _troubles[key]


@functools.lru_cache(maxsize=4096)
def _key_cost(code_a: str | None, code_b: str | None, sure: bool) -> float:
    """How far apart two keys sound once the mix has moved the second one (key_match)."""
    plain = camelot_distance(code_a, code_b)
    if plain <= 2:
        return float(plain)
    if not sure:
        return 4.0          # nothing gets moved on a guess
    return 2.5 + 0.5 * abs(key_match({"camelot": code_a}, {"camelot": code_b})[0])


def _keys_apart(a: dict[str, Any], b: dict[str, Any]) -> float:
    sure = min(float(m.get("keyConfidence", 1.0) or 0.0) for m in (a, b)) >= 0.5
    return _key_cost(a.get("camelot"), b.get("camelot"), sure)


def _tempo_apart(bpm_a: float, bpm_b: float) -> tuple[float, float]:
    """(What the beats have to stretch, how big the step feels.) At half or double time the beats
    fit, and the step is felt, but not as much as the plain numbers say."""
    if not (bpm_a > 0.0 and bpm_b > 0.0):
        return 12.0, abs(bpm_a - bpm_b)
    plain = abs(bpm_a - bpm_b)
    fitted = min(plain, abs(bpm_a - 2.0 * bpm_b), abs(bpm_a - 0.5 * bpm_b))
    return fitted, min(plain, fitted + 16.0)


INTENSITY_WEIGHT = 30.0


def _intensity_of(meta: dict[str, Any] | None) -> float | None:
    """How hard the whole song hits; None for analyses from before it was measured."""
    value = ((meta or {}).get("introProfile") or {}).get("bodyIntensity")
    return None if value is None else float(value)


def _boundary_cost(outro: dict, intro: dict, bpm_diff: float, distance: float, jump: float) -> float:
    """Directed cost shared with MusicMixLogic.pairReorderCost. Quiet tails lose their pulse."""
    a, b = outro["drive"], intro["drive"]
    calm = max(outro["fade"], 1 - a)
    # Half/double time can align a beat grid but cannot make an 89 BPM song
    # feel like 172 BPM. Prefer several small steps to one abrupt tempo cliff.
    # The edges of a ballad and of a frantic song can both be quiet: the songs still do not go together.
    apart = 0.0
    if outro.get("bodyIntensity") is not None and intro.get("bodyIntensity") is not None:
        apart = abs(outro["bodyIntensity"] - intro["bodyIntensity"])
    body = (0.95 * jump + 0.075 * max(0, jump - 14) ** 2
            + INTENSITY_WEIGHT * (apart + apart ** 2)
            + 20 * abs(outro.get("bodyDensity", 0.5) - intro.get("bodyDensity", 0.5))
            + 26 * abs(outro.get("bodyBass", 0.5) - intro.get("bodyBass", 0.5)))
    return (body + min(36.0, bpm_diff) * (0.20 + 0.8 * a)
            + distance * (3 + 4 * a)
            + 32 * abs(a - b) + 32 * (a - b) ** 2 + 12 * abs(outro["motion"] - intro["motion"])
            + 12 * abs(outro["level"] - intro["level"])
            + 22 * intro["vocal"] * (calm + outro["vocal"])
            + 14 * calm * b)


def pair_reorder_cost(meta_a: dict[str, Any] | None, meta_b: dict[str, Any] | None) -> float:
    """Smooth ordering and statistics, with a fallback for legacy analyses."""
    a = meta_a or {}
    b = meta_b or {}
    bpm_a = float(a.get("bpm") or 0.0)
    bpm_b = float(b.get("bpm") or 0.0)
    bpm_diff, jump = _tempo_apart(bpm_a, bpm_b)
    if a.get("outroProfile") and b.get("introProfile"):
        return _boundary_cost(a["outroProfile"], b["introProfile"], bpm_diff, _keys_apart(a, b), jump)
    c_dist = camelot_distance(a.get("camelot"), b.get("camelot"))
    e_out = float(a.get("energyOut") if a.get("energyOut") is not None else a.get("energyAvg", 0.5))
    e_in = float(b.get("energyIn") if b.get("energyIn") is not None else b.get("energyAvg", 0.5))
    return 1.0 * bpm_diff + 6.0 * c_dist + 8.0 * abs(e_out - e_in)


def _fast_camelot_dist(a: tuple[int, int] | None, b: tuple[int, int] | None) -> int:
    if a is None or b is None:
        return 2
    na, la = a
    nb, lb = b
    if na == nb and la == lb:
        return 0
    if na == nb:
        return 1
    diff = abs(na - nb)
    wheel = min(diff, 12 - diff)
    return wheel if la == lb else wheel + 1


def _parse_cam_fast(cam: Any) -> tuple[int, int] | None:
    if not cam:
        return None
    s = str(cam).strip().upper()
    if len(s) < 2 or s[-1] not in ("A", "B"):
        return None
    try:
        n = int(s[:-1])
    except ValueError:
        return None
    if 1 <= n <= 12:
        return (n, 0 if s[-1] == "A" else 1)
    return None


def _fold_bpm_to_ref(bpm: float, ref_bpm: float) -> float:
    if bpm <= 0.0 or ref_bpm <= 0.0:
        return bpm
    best = bpm
    best_dist = abs(math.log2(bpm / ref_bpm))
    for mult in (0.5, 2.0):
        cand = bpm * mult
        d = abs(math.log2(cand / ref_bpm))
        if d < best_dist:
            best_dist = d
            best = cand
    return best


def compute_smart_reorder(
    tracks: list[dict[str, Any]],
    analyses_map: dict[str, dict[str, Any]],
    existing_transitions: list[dict[str, Any]] | None = None,
    anchor_video_id: str | None = None,
    multi_start: bool = True,
    cancel=None,
    goal: str = "smooth",
    style: str | None = None,
) -> dict[str, Any]:
    """Phase 4 Smart Reorder with goals (smooth, rise, wave, harmonic, cooldown).
    Retain edited pairs unless a measured tempo cliff conflicts with smooth ordering.
    When multi_start=False and anchor_video_id is given, the anchor is placed first
    (cutting only the glued link before the anchor, if any).
    """
    eff_goal = str(goal or "smooth").strip().lower()
    if eff_goal not in {"smooth", "rise", "wave", "harmonic", "cooldown"}:
        eff_goal = "smooth"

    n = len(tracks)
    orig_ids = [str(t.get("videoId") or "") for t in tracks]
    if n <= 2:
        new_trs, preserved = recompute_auto_transitions(orig_ids, existing_transitions, analyses_map, style=style)
        return {
            "videoIds": orig_ids,
            "analyzedCount": sum(1 for vid in orig_ids if float((analyses_map.get(vid) or {}).get("bpm") or 0) > 0),
            "transitions": new_trs,
            "goal": eff_goal,
            "stats": {
                "beforeCost": 0.0, "afterCost": 0.0, "costReductionPct": 0.0,
                "beforeAvgBpmJump": 0.0, "avgBpmJump": 0.0,
                "beforeHarmonicPairs": 0, "harmonicPairs": 0, "totalPairs": max(0, n - 1),
                "preservedCustomCount": preserved, "goal": eff_goal,
            },
        }

    metas: list[dict[str, Any] | None] = [analyses_map.get(vid) for vid in orig_ids]
    analyzed_flags = [bool(m and float(m.get("bpm") or 0.0) > 0.0) for m in metas]
    m_cnt = sum(1 for f in analyzed_flags if f)
    if m_cnt <= 2:
        new_trs, preserved = recompute_auto_transitions(orig_ids, existing_transitions, analyses_map, style=style)
        return {
            "videoIds": orig_ids,
            "analyzedCount": m_cnt,
            "transitions": new_trs,
            "goal": eff_goal,
            "stats": {
                "beforeCost": 0.0, "afterCost": 0.0, "costReductionPct": 0.0,
                "beforeAvgBpmJump": 0.0, "avgBpmJump": 0.0,
                "beforeHarmonicPairs": 0, "harmonicPairs": 0, "totalPairs": max(0, n - 1),
                "preservedCustomCount": preserved, "goal": eff_goal,
            },
        }

    def check_cancel():
        if cancel is not None and cancel.is_set():
            raise RuntimeError("superseded")

    # Identify adjusted consecutive pairs to glue into indivisible blocks.
    custom_pairs: set[tuple[str, str]] = set()
    for t in existing_transitions or []:
        if not isinstance(t, dict):
            continue
        fid = str(t.get("from_track_id") or t.get("fromVideoId") or "")
        tid = str(t.get("to_track_id") or t.get("toVideoId") or "")
        mode = str(t.get("mode") or "").lower()
        if fid and tid and mode == "custom" and t.get("bypass") is not True:
            left, right = analyses_map.get(fid) or {}, analyses_map.get(tid) or {}
            if (eff_goal == "smooth" and left.get("outroProfile") and right.get("introProfile")
                    and left.get("bpm") and right.get("bpm")
                    and abs(float(left["bpm"]) - float(right["bpm"])) >= 40):
                continue
            custom_pairs.add((fid, tid))

    # Build glued chains across ALL indices (analysed or not) for retained pairs.
    # If multi_start=False and anchor_video_id is given, cut only the link BEFORE the anchor.
    lock_anchor = bool(anchor_video_id and not multi_start and anchor_video_id in orig_ids)
    blocks: list[list[int]] = []
    unanalyzed_blocks: list[list[int]] = []
    i = 0
    while i < n:
        chain = [i]
        while i + 1 < n and (orig_ids[i], orig_ids[i + 1]) in custom_pairs:
            if lock_anchor and orig_ids[i + 1] == anchor_video_id:
                break
            i += 1
            chain.append(i)
        has_analyzed = any(analyzed_flags[idx] for idx in chain)
        has_anchor = lock_anchor and any(orig_ids[idx] == anchor_video_id for idx in chain)
        if has_analyzed or has_anchor:
            blocks.append(chain)
        else:
            unanalyzed_blocks.append(chain)
        i += 1

    b_cnt = len(blocks)

    # Reference BPM (median of analysed tracks) for half/double folding.
    bpms_sorted = sorted(float(metas[k]["bpm"]) for k in range(n) if analyzed_flags[k])
    ref_bpm = bpms_sorted[len(bpms_sorted) // 2]

    folded_bpm: list[float] = [
        _fold_bpm_to_ref(float(metas[k]["bpm"]), ref_bpm) if analyzed_flags[k] else 0.0
        for k in range(n)
    ]
    raw_e: list[float] = []
    for meta in metas:
        energy = _intensity_of(meta)
        if energy is None:
            energy = (meta or {}).get("energyAvg")
        raw_e.append(clamp(float(0.5 if energy is None else energy), 0.0, 1.0))
    fb_vals = [folded_bpm[k] for k in range(n) if analyzed_flags[k]]
    fb_min, fb_max = min(fb_vals), max(fb_vals)
    fb_span = fb_max - fb_min
    e_vals = [raw_e[k] for k in range(n) if analyzed_flags[k]]
    e_min, e_max = min(e_vals), max(e_vals)
    e_span = e_max - e_min

    track_intensity: list[float] = [0.5] * n
    for k in range(n):
        if analyzed_flags[k]:
            bn = (folded_bpm[k] - fb_min) / fb_span if fb_span > 1e-6 else 0.5
            en = (raw_e[k] - e_min) / e_span if e_span > 1e-6 else raw_e[k]
            track_intensity[k] = clamp(0.5 * bn + 0.5 * en, 0.0, 1.0)

    # Precompute fast per-block arrays.
    blk_bpm_in: list[float] = []
    blk_bpm_out: list[float] = []
    blk_cam_in: list[tuple[int, int] | None] = []
    blk_cam_out: list[tuple[int, int] | None] = []
    blk_e_in: list[float] = []
    blk_e_out: list[float] = []
    intros, outros = [], []
    blk_int: list[float] = []
    blk_fold_bpm: list[float] = []

    for blk in blocks:
        m_in = metas[blk[0]]
        m_out = metas[blk[-1]]
        blk_bpm_in.append(float(m_in.get("bpm") or 0.0) if m_in else 0.0)
        blk_bpm_out.append(float(m_out.get("bpm") or 0.0) if m_out else 0.0)
        blk_cam_in.append(_parse_cam_fast(m_in.get("camelot")) if m_in else None)
        blk_cam_out.append(_parse_cam_fast(m_out.get("camelot")) if m_out else None)
        blk_e_in.append(float(m_in.get("energyIn") if m_in and m_in.get("energyIn") is not None else raw_e[blk[0]]))
        blk_e_out.append(float(m_out.get("energyOut") if m_out and m_out.get("energyOut") is not None else raw_e[blk[-1]]))
        intros.append((m_in or {}).get("introProfile"))
        outros.append((m_out or {}).get("outroProfile"))
        ana_in_blk = [k for k in blk if analyzed_flags[k]]
        if ana_in_blk:
            blk_int.append(sum(track_intensity[k] for k in ana_in_blk) / len(ana_in_blk))
            blk_fold_bpm.append(sum(folded_bpm[k] for k in ana_in_blk) / len(ana_in_blk))
        else:
            blk_int.append(0.5)
            blk_fold_bpm.append(ref_bpm)

    # Goal weights and target curve over position.
    shaped = eff_goal in {"rise", "cooldown", "wave"}
    if eff_goal == "harmonic":
        w_bpm, w_key, w_e, w_target = 0.6, 18.0, 4.0, 0.0
    elif eff_goal == "rise":
        w_bpm, w_key, w_e, w_target = 0.45, 3.0, 0.0, 200.0
    elif eff_goal == "cooldown":
        w_bpm, w_key, w_e, w_target = 0.45, 3.0, 0.0, 200.0
    elif eff_goal == "wave":
        w_bpm, w_key, w_e, w_target = 0.30, 2.5, 0.0, 260.0
    else:  # smooth
        w_bpm, w_key, w_e, w_target = 1.0, 6.0, 8.0, 0.0

    known_costs: list[dict[int, float]] = [{} for _ in range(b_cnt)]

    def edge_cost(ba: int, bb: int) -> float:
        # The search asks for the same pairs over and over, against the clock.
        cost = known_costs[ba].get(bb)
        if cost is None:
            cost = known_costs[ba][bb] = measure_edge(ba, bb)
        return cost

    def measure_edge(ba: int, bb: int) -> float:
        bpm_a = blk_bpm_out[ba]
        bpm_b = blk_bpm_in[bb]
        bpm_diff, jump = _tempo_apart(bpm_a, bpm_b)
        cd = _fast_camelot_dist(blk_cam_out[ba], blk_cam_in[bb])
        if outros[ba] and intros[bb]:
            fit = _boundary_cost(outros[ba], intros[bb], bpm_diff,
                                 _keys_apart(metas[blocks[ba][-1]], metas[blocks[bb][0]]), jump)
            if eff_goal == "smooth":
                return fit
            # Keep the chosen energy arc / harmonic goal dominant.
            return w_bpm * bpm_diff + w_key * cd + 0.15 * fit
        if w_e > 0.0:
            return w_bpm * bpm_diff + w_key * cd + w_e * abs(blk_e_out[ba] - blk_e_in[bb])
        return w_bpm * bpm_diff + w_key * cd

    targets: list[float] = []
    if shaped and b_cnt > 0:
        denom = float(max(1, b_cnt - 1))
        crests = 2 if b_cnt < 30 else (3 if b_cnt < 100 else 4)
        for p in range(b_cnt):
            u = p / denom
            if eff_goal == "rise":
                targets.append(u)
            elif eff_goal == "cooldown":
                targets.append(1.0 - u)
            else:  # wave
                targets.append(0.5 - 0.5 * math.cos(2.0 * math.pi * crests * u))

    def pos_cost(b: int, p: int) -> float:
        d = blk_int[b] - targets[p]
        return w_target * d * d

    # Anchor block (contains anchor_video_id if specified).
    anchor_blk = 0
    if anchor_video_id:
        for bi, blk in enumerate(blocks):
            if any(orig_ids[idx] == anchor_video_id for idx in blk):
                anchor_blk = bi
                break

    start_pos = 1 if lock_anchor else 0
    deadline = time.monotonic() + (1.5 if b_cnt <= 400 else 2.2)

    check_cancel()
    if b_cnt <= 1:
        path = list(range(b_cnt))
    elif eff_goal == "smooth" and b_cnt <= 13:
        # Exact directed shortest path through all blocks (Held–Karp). Two
        # partial sets with the same visited mask and end have identical futures.
        costs = [[edge_cost(i, j) for j in range(b_cnt)] for i in range(b_cnt)]
        # And how well the mixer gets from one to the other, for the pairs that may end up together.
        for i in range(b_cnt):
            ma = metas[blocks[i][-1]] or {}
            likely = sorted((j for j in range(b_cnt) if j != i), key=lambda j: costs[i][j])
            for rank, j in enumerate(likely):
                mb = metas[blocks[j][0]] or {}
                if not (ma.get("edges") and mb.get("edges")):
                    continue
                check_cancel()
                costs[i][j] += _trouble(orig_ids[blocks[i][-1]], orig_ids[blocks[j][0]], ma, mb, style) if rank < 5 else 15.0
        starts = [anchor_blk] if lock_anchor else range(b_cnt)
        states = {(1 << i, i): (0.0, (i,)) for i in starts}
        for _ in range(1, b_cnt):
            check_cancel()
            following = {}
            for (mask, end), (cost, seq) in states.items():
                remaining = ((1 << b_cnt) - 1) ^ mask
                while remaining:
                    bit = remaining & -remaining
                    remaining ^= bit
                    nxt = bit.bit_length() - 1
                    key = (mask | bit, nxt)
                    value = cost + costs[end][nxt]
                    if key not in following or value < following[key][0]:
                        following[key] = (value, seq + (nxt,))
            states = following
        path = list(min(states.values())[1])
    elif shaped:
        # 1. Construct initial order by matching intensity-sorted blocks to target-sorted positions.
        assignable_blks = [b for b in range(b_cnt) if not (lock_anchor and b == anchor_blk)]
        assignable_blks.sort(key=lambda b: (blk_int[b], b))
        assignable_pos = list(range(start_pos, b_cnt))
        assignable_pos.sort(key=lambda p: (targets[p], p))

        path = [0] * b_cnt
        if lock_anchor:
            path[0] = anchor_blk
        for b, p in zip(assignable_blks, assignable_pos):
            path[p] = b

        # 2. Local improvement (bounded-window swap + short relocate + short 2-opt) minimizing
        #    sum(pos_cost(path[p], p)) + sum(edge_cost(path[p], path[p+1])).
        win = b_cnt if b_cnt <= 28 else (16 if b_cnt <= 350 else 10)

        def seg_cost(p_lo: int, p_hi: int) -> float:
            """Total position + incident edge cost for indices in [p_lo, p_hi] inclusive."""
            c = 0.0
            for p in range(p_lo, p_hi + 1):
                c += pos_cost(path[p], p)
            e_lo = max(0, p_lo - 1)
            e_hi = min(b_cnt - 2, p_hi)
            for p in range(e_lo, e_hi + 1):
                c += edge_cost(path[p], path[p + 1])
            return c

        max_passes = 24 if b_cnt <= 120 else 8
        for _ in range(max_passes):
            check_cancel()
            if time.monotonic() >= deadline:
                break
            improved = False
            # Swap pass
            for p in range(start_pos, b_cnt - 1):
                if (p & 31) == 0:
                    check_cancel()
                    if time.monotonic() >= deadline:
                        break
                q_hi = min(b_cnt, p + win + 1)
                bp = path[p]
                for q in range(p + 1, q_hi):
                    bq = path[q]
                    old_p = pos_cost(bp, p) + pos_cost(bq, q)
                    new_p = pos_cost(bq, p) + pos_cost(bp, q)
                    if q == p + 1:
                        old_e = edge_cost(bp, bq)
                        new_e = edge_cost(bq, bp)
                        if p > 0:
                            old_e += edge_cost(path[p - 1], bp)
                            new_e += edge_cost(path[p - 1], bq)
                        if q + 1 < b_cnt:
                            old_e += edge_cost(bq, path[q + 1])
                            new_e += edge_cost(bp, path[q + 1])
                    else:
                        old_e = edge_cost(bp, path[p + 1]) + edge_cost(path[q - 1], bq)
                        new_e = edge_cost(bq, path[p + 1]) + edge_cost(path[q - 1], bp)
                        if p > 0:
                            old_e += edge_cost(path[p - 1], bp)
                            new_e += edge_cost(path[p - 1], bq)
                        if q + 1 < b_cnt:
                            old_e += edge_cost(bq, path[q + 1])
                            new_e += edge_cost(bp, path[q + 1])
                    if (new_p + new_e) < (old_p + old_e) - 1e-6:
                        path[p], path[q] = bq, bp
                        bp = bq
                        improved = True
            # Short 2-opt reversal pass (reverses small windows when beneficial for key/BPM flow)
            rev_win = min(8, win)
            for p in range(start_pos, b_cnt - 2):
                if (p & 31) == 0:
                    check_cancel()
                    if time.monotonic() >= deadline:
                        break
                q_hi = min(b_cnt - 1, p + rev_win)
                for q in range(p + 2, q_hi + 1):
                    old_c = seg_cost(p, q)
                    path[p:q + 1] = path[p:q + 1][::-1]
                    new_c = seg_cost(p, q)
                    if new_c < old_c - 1e-6:
                        improved = True
                        break
                    path[p:q + 1] = path[p:q + 1][::-1]
            if not improved:
                break
    else:
        # Unshaped goals: smooth and harmonic.
        # 1. Greedy nearest-neighbor construction (same algorithm for every size).
        def build_nn(first: int) -> list[int]:
            remaining = [k for k in range(b_cnt) if k != first]
            # Deterministic order for candidate scanning / tie-breaking.
            p_out = [first]
            while remaining:
                check_cancel()
                cur = p_out[-1]
                best_idx = 0
                best_val = edge_cost(cur, remaining[0])
                for r_i in range(1, len(remaining)):
                    val = edge_cost(cur, remaining[r_i])
                    if val < best_val:
                        best_val = val
                        best_idx = r_i
                p_out.append(remaining.pop(best_idx))
            return p_out

        def total_edge_cost(p_seq: list[int]) -> float:
            return sum(edge_cost(p_seq[k], p_seq[k + 1]) for k in range(len(p_seq) - 1))

        if lock_anchor:
            path = build_nn(anchor_blk)
        elif b_cnt <= 400:
            step_s = max(1, (b_cnt + 5) // 6)
            starts = sorted({anchor_blk, *range(0, b_cnt, step_s)})
            path = min((build_nn(s) for s in starts), key=total_edge_cost)
        else:
            path = build_nn(anchor_blk)

        if eff_goal == "smooth":
            # A greedy pass can exhaust a tempo range and strand one fast
            # song at the end. Consider ascending and descending seeds too.
            rest = [b for b in range(b_cnt) if not lock_anchor or b != anchor_blk]
            rest.sort(key=lambda b: blk_bpm_in[b])
            prefix = [anchor_blk] if lock_anchor else []
            path = min((path, prefix + rest, prefix + rest[::-1]), key=total_edge_cost)

        # 2. Local improvement: directed 2-opt (bounded window for huge sets, full for <= 400) + relocate.
        def _path_edge_slice(p_seq: list[int], lo: int, hi: int) -> float:
            s = 0.0
            for k in range(lo, hi):
                s += edge_cost(p_seq[k], p_seq[k + 1])
            return s

        opt_win = b_cnt if b_cnt <= 400 else 18
        max_passes = 16 if b_cnt <= 400 else 8
        for _ in range(max_passes):
            check_cancel()
            if time.monotonic() >= deadline:
                break
            improved = False
            # Directed 2-opt
            for left in range(start_pos, b_cnt - 1):
                if (left & 31) == 0:
                    check_cancel()
                    if time.monotonic() >= deadline:
                        break
                right_hi = min(b_cnt, left + opt_win)
                a = path[left]
                internal_old = 0.0
                internal_new = 0.0
                best_delta = -1e-6
                best_r = -1
                prev = a
                for right in range(left + 1, right_hi):
                    b = path[right]
                    internal_old += edge_cost(prev, b)
                    internal_new += edge_cost(b, prev)
                    delta = internal_new - internal_old
                    if left > 0:
                        pl = path[left - 1]
                        delta += edge_cost(pl, b) - edge_cost(pl, a)
                    if right + 1 < b_cnt:
                        pr = path[right + 1]
                        delta += edge_cost(a, pr) - edge_cost(b, pr)
                    if delta < best_delta:
                        best_delta = delta
                        best_r = right
                    prev = b
                if best_r != -1:
                    path[left:best_r + 1] = path[left:best_r + 1][::-1]
                    improved = True
            # Relocate single block to a better position
            rel_win = b_cnt if b_cnt <= 400 else 16
            for p in range(start_pos, b_cnt):
                if (p & 31) == 0:
                    check_cancel()
                    if time.monotonic() >= deadline:
                        break
                blk_id = path[p]
                rm_delta = 0.0
                if p > 0:
                    rm_delta -= edge_cost(path[p - 1], blk_id)
                if p + 1 < b_cnt:
                    rm_delta -= edge_cost(blk_id, path[p + 1])
                if p > 0 and p + 1 < b_cnt:
                    rm_delta += edge_cost(path[p - 1], path[p + 1])
                q_lo = max(start_pos, p - rel_win)
                q_hi = min(b_cnt - 1, p + rel_win)
                best_delta = -1e-6
                best_q = -1
                for q in range(q_lo, q_hi + 1):
                    if q == p:
                        continue
                    # Position in list after removing p:
                    # inserting at q means between left_n and right_n
                    if q < p:
                        ins_delta = 0.0
                        if q > 0:
                            ins_delta += edge_cost(path[q - 1], blk_id) - edge_cost(path[q - 1], path[q])
                        ins_delta += edge_cost(blk_id, path[q])
                    else:
                        ins_delta = edge_cost(path[q], blk_id)
                        if q + 1 < b_cnt:
                            ins_delta += edge_cost(blk_id, path[q + 1]) - edge_cost(path[q], path[q + 1])
                    d = rm_delta + ins_delta
                    if d < best_delta:
                        best_delta = d
                        best_q = q
                if best_q != -1:
                    val = path.pop(p)
                    path.insert(best_q, val)
                    improved = True
            if not improved:
                break

    check_cancel()
    final_indices: list[int] = []
    for bk in path:
        final_indices.extend(blocks[bk])
    for ub in unanalyzed_blocks:
        final_indices.extend(ub)
    out_ids = [orig_ids[k] for k in final_indices]

    def _pair_stats(indices: list[int]) -> tuple[float, float, int, int]:
        total_cost = 0.0
        bpm_sum = 0.0
        bpm_pairs = 0
        harm_pairs = 0
        for idx in range(len(indices) - 1):
            ma = metas[indices[idx]]
            mb = metas[indices[idx + 1]]
            total_cost += pair_reorder_cost(ma, mb)
            if ma and mb and float(ma.get("bpm") or 0) > 0 and float(mb.get("bpm") or 0) > 0:
                ba, bb = float(ma["bpm"]), float(mb["bpm"])
                bpm_sum += abs(ba - bb)
                bpm_pairs += 1
                if camelot_distance(ma.get("camelot"), mb.get("camelot")) <= 1:
                    harm_pairs += 1
        avg_bpm = round(bpm_sum / bpm_pairs, 1) if bpm_pairs > 0 else 0.0
        return total_cost, avg_bpm, harm_pairs, bpm_pairs

    before_cost, before_avg_bpm, before_harm, total_pairs = _pair_stats(list(range(n)))
    after_cost, after_avg_bpm, after_harm, _ = _pair_stats(final_indices)
    # Negative when the chosen shape costs more than the current order: the page says so.
    red_pct = round(max(-9.99, (before_cost - after_cost) / max(before_cost, 1e-6)) * 100.0, 1) if before_cost > 0 else 0.0

    new_trs, preserved_custom = recompute_auto_transitions(out_ids, existing_transitions, analyses_map, cancel, style)

    return {
        "videoIds": out_ids,
        "analyzedCount": m_cnt,
        "transitions": new_trs,
        "goal": eff_goal,
        "stats": {
            "beforeCost": round(before_cost, 2),
            "afterCost": round(after_cost, 2),
            "costReductionPct": red_pct,
            "beforeAvgBpmJump": before_avg_bpm,
            "avgBpmJump": after_avg_bpm,
            "beforeHarmonicPairs": before_harm,
            "harmonicPairs": after_harm,
            "totalPairs": total_pairs,
            "preservedCustomCount": preserved_custom,
            "goal": eff_goal,
        },
    }


def _attach_compat_aliases(obj: dict[str, Any]) -> dict[str, Any]:
    """Keep legacy camelCase aliases in sync so existing QML/UI components remain functional."""
    obj["fromVideoId"] = obj["from_track_id"]
    obj["toVideoId"] = obj["to_track_id"]
    obj["outCueSec"] = obj["out_start_sec"]
    obj["inCueSec"] = obj["in_start_sec"]
    obj["presetName"] = obj["preset_name"]
    obj["beatmatch"] = obj["beatmatch_mode"] != "off"
    obj["speedA"] = obj["speed_override_a"]
    obj["speedB"] = obj["speed_override_b"]
    return obj


# ── Idempotent v1 -> v2 Migration ────────────────────────────────────────────

def _scale_fx_curve(pts: list[list[float]], intensity: float) -> list[list[float]]:
    inten = clamp(float(intensity), 0.0, 1.0)
    return [[round(float(p[0]), 4), round(clamp(float(p[1]) * inten, 0.0, 1.0), 4)] for p in pts]


def _migrate_v1_fx(name: str, is_deck_a: bool, intensity: float) -> tuple[dict[str, Any], list[list[float]]]:
    n = str(name or "none").lower()
    if n in ("echo_out", "echo_in", "echo"):
        curve = [[0.0, 0.0], [0.45, 0.65], [0.85, 0.72], [1.0, 0.0]] if is_deck_a else [[0.0, 0.60], [0.45, 0.35], [0.75, 0.0], [1.0, 0.0]]
        return ({"type": "echo", "subdivision": 0.75}, _scale_fx_curve(curve, intensity))
    if n in ("reverb_wash", "reverb_in", "reverb"):
        curve = [[0.0, 0.0], [0.55, 0.45], [0.95, 0.70], [1.0, 0.0]] if is_deck_a else [[0.0, 0.55], [0.45, 0.25], [0.80, 0.0], [1.0, 0.0]]
        return ({"type": "reverb", "subdivision": 0.75}, _scale_fx_curve(curve, intensity))
    if n == "flanger":
        curve = [[0.0, 0.0], [0.5, 0.60], [1.0, 0.0]]
        return ({"type": "flanger", "subdivision": 0.75}, _scale_fx_curve(curve, intensity))
    if n == "noise_sweep":
        curve = [[0.0, 0.0], [0.85, 0.45], [1.0, 0.0]]
        return ({"type": "noise_sweep", "subdivision": 0.75}, _scale_fx_curve(curve, intensity))
    return ({"type": "none", "subdivision": 0.75}, [[0.0, 0.0], [1.0, 0.0]])


def _migrate_v1_filter(raw: dict[str, Any]) -> tuple[str, list[list[float]], list[list[float]]]:
    flt = str(raw.get("filterPattern") or "").lower()
    legacy = str(raw.get("effectType") or "none").lower()
    if not flt and legacy != "none":
        if legacy == "low_pass":
            flt = "lpf_in_lpf_out"
        elif legacy == "high_pass":
            flt = "hpf_out"
        elif legacy == "filter_sweep":
            flt = "lpf_in_hpf_out"

    if flt == "custom_points":
        def _conv_v1_flt(pts: Any, mode_str: str) -> list[list[float]]:
            if not isinstance(pts, list) or len(pts) < 2:
                return [[0.0, 0.5], [1.0, 0.5]]
            is_hpf = (str(mode_str or "lpf").lower() == "hpf")
            out = []
            for p in pts:
                if isinstance(p, (list, tuple)) and len(p) >= 2:
                    tx = clamp(float(p[0]), 0.0, 1.0)
                    yv = clamp(float(p[1]), 0.0, 1.0)
                    # In v1, 1.0 meant open/neutral and 0.0 meant max filtering
                    mapped = (0.5 + 0.45 * (1.0 - yv)) if is_hpf else (0.5 * yv)
                    out.append([round(tx, 4), round(clamp(mapped), 4)])
            return normalize_curve_points(out, 0.5)

        fa = _conv_v1_flt(raw.get("customFxA"), raw.get("customFilterModeA") or "lpf")
        fb = _conv_v1_flt(raw.get("customFxB"), raw.get("customFilterModeB") or "lpf")
        return ("custom", fa, fb)

    if flt in FILTER_SUBPRESETS:
        sp = FILTER_SUBPRESETS[flt]
        return (flt, copy.deepcopy(sp["filter_a"]), copy.deepcopy(sp["filter_b"]))
    if flt == "hpf_in_lpf_out":
        return ("custom", copy.deepcopy(FILTER_SUBPRESETS["lpf_out"]["filter_a"]), copy.deepcopy(FILTER_SUBPRESETS["hpf_in"]["filter_b"]))
    return ("none", [[0.0, 0.5], [1.0, 0.5]], [[0.0, 0.5], [1.0, 0.5]])


def _clean_fx_meta(spec: Any, fb: dict[str, Any]) -> dict[str, Any]:
    """Normalize an FX slot spec (dict or string shorthand) into {type, subdivision}."""
    if isinstance(spec, str):
        t = spec.strip().lower() or "none"
        if t not in ALLOWED_FX_TYPES:
            t = "none"
        default_sub = float(FX_DEFAULT_SUBDIV.get(t, fb.get("subdivision", 0.75)))
        return {"type": t, "subdivision": round(clamp(default_sub, 0.125, 2.0), 3)}
    if not isinstance(spec, dict):
        return copy.deepcopy(fb)
    t = str(spec.get("type") or "none").lower()
    if t not in ALLOWED_FX_TYPES:
        t = "none"
    default_sub = FX_DEFAULT_SUBDIV.get(t, fb.get("subdivision", 0.75))
    try:
        sub = round(clamp(float(spec.get("subdivision", default_sub)), 0.125, 2.0), 3)
    except (TypeError, ValueError):
        sub = float(default_sub)
    return {"type": t, "subdivision": sub}


def _resolve_fx_curve_raw(
    raw: dict[str, Any],
    raw_curves: dict[str, Any],
    curve_key: str,
    alias_key: str,
    fx_key: str,
    fx_meta: dict[str, Any],
    is_deck_a: bool,
    fallback_curve: Any = None,
) -> list[list[Any]]:
    """Resolve an FX curve supporting canonical curves[fx_a(_2)] and optional top-level fx_curve_a(_2)."""
    top_alias = raw.get(alias_key)
    if isinstance(top_alias, list) and top_alias:
        return normalize_curve_points(top_alias, 0.0)
    if curve_key in raw_curves and isinstance(raw_curves[curve_key], list) and raw_curves[curve_key]:
        return normalize_curve_points(raw_curves[curve_key], 0.0)
    if alias_key in raw_curves and isinstance(raw_curves[alias_key], list) and raw_curves[alias_key]:
        return normalize_curve_points(raw_curves[alias_key], 0.0)
    raw_spec = raw.get(fx_key)
    if isinstance(raw_spec, dict) and isinstance(raw_spec.get("curve"), list) and raw_spec["curve"]:
        return normalize_curve_points(raw_spec["curve"], 0.0)
    if fallback_curve is not None:
        return normalize_curve_points(fallback_curve, 0.0)
    return normalize_curve_points(default_fx_curve(fx_meta.get("type", "none"), is_deck_a=is_deck_a), 0.0)


def migrate_transition(raw: Any) -> dict[str, Any] | None:
    """Convert ANY v1 or v2 transition dict into a clean, canonical schema v2 dict.

    100% IDEMPOTENT: calling migrate_transition(migrate_transition(x)) produces an identical result.
    Never modifies user out_start_sec / in_start_sec offsets!
    """
    if not isinstance(raw, dict):
        return None

    from_id = str(raw.get("from_track_id") or raw.get("fromVideoId") or "").strip()
    to_id = str(raw.get("to_track_id") or raw.get("toVideoId") or "").strip()
    if not from_id or not to_id:
        return None

    # ── Fast, strictly idempotent path when already schema_version == 2 ──────
    if int(raw.get("schema_version") or 0) == TRANSITION_SCHEMA_VERSION:
        mode = str(raw.get("mode") or "auto").lower()
        if mode not in ALLOWED_MODES:
            mode = "auto"
        preset_name = str(raw.get("preset_name") or raw.get("presetName") or ("auto" if mode == "auto" else "custom")).lower()
        preset_name = _V1_PRESET_MAP.get(preset_name, preset_name)
        if preset_name not in PRESET_IDS:
            preset_name = "auto" if mode == "auto" else "custom"

        is_bypass = bool(raw.get("bypass")) or preset_name == "no_mix"
        if is_bypass:
            bars = 0
            mode = "none"
            preset_name = "no_mix"
        elif mode == "none" or preset_name == "no_transition":
            bars = 0
            mode = "none"
            preset_name = "no_transition"
        else:
            bars = clamp_bars(raw.get("bars", 8))

        out_sec = max(0.0, float(raw.get("out_start_sec") if "out_start_sec" in raw else raw.get("outCueSec", 0.0)))
        # Allow negative in_start_sec (delayed Deck B start inside transition window, e.g. -(T_sec - 1 beat))
        in_sec = max(-120.0, float(raw.get("in_start_sec") if "in_start_sec" in raw else raw.get("inCueSec", 0.0)))

        bm = str(raw.get("beatmatch_mode") or "ramp").lower()
        if bm not in ALLOWED_BEATMATCH_MODES:
            bm = "ramp"
        if bars == 0:
            bm = "off"

        loop_a = normalize_loop_beats(raw.get("loop_a_beats") or 0)
        loop_b = normalize_loop_beats(raw.get("loop_b_beats") or 0)
        soft_entry = 0.0 if is_bypass else normalize_soft_entry_beats(raw.get("soft_entry_beats", 0.0))

        speed_a = round(clamp(float(raw.get("speed_override_a", 1.0)), 0.75, 1.30), 3)
        speed_b = round(clamp(float(raw.get("speed_override_b", 1.0)), 0.75, 1.30), 3)

        # Ensure curves structure is complete without altering any existing v2 curve points
        base_preset = preset_name if preset_name in ALL_MACRO_PRESETS else str(raw.get("resolved_preset") or "club_overlap")
        fallback_built = build_curves_from_macro(base_preset)
        raw_curves = raw.get("curves") if isinstance(raw.get("curves"), dict) else {}

        vol_interp = str(raw_curves.get("vol_interp") or fallback_built["curves"]["vol_interp"]).lower()
        if vol_interp not in ALLOWED_INTERP:
            vol_interp = "smooth"

        fx_a_clean = _clean_fx_meta(raw.get("fx_a"), fallback_built["fx_a"])
        fx_b_clean = _clean_fx_meta(raw.get("fx_b"), fallback_built["fx_b"])
        fx_a_2_clean = _clean_fx_meta(raw.get("fx_a_2"), fallback_built["fx_a_2"])
        fx_b_2_clean = _clean_fx_meta(raw.get("fx_b_2"), fallback_built["fx_b_2"])

        curves = {
            "vol_a": normalize_curve_points(raw_curves.get("vol_a") or fallback_built["curves"]["vol_a"], 1.0),
            "vol_b": normalize_curve_points(raw_curves.get("vol_b") or fallback_built["curves"]["vol_b"], 1.0),
            "vol_interp": vol_interp,
            "a_low": normalize_curve_points(raw_curves.get("a_low") or fallback_built["curves"]["a_low"], 0.5),
            "a_mid": normalize_curve_points(raw_curves.get("a_mid") or fallback_built["curves"]["a_mid"], 0.5),
            "a_high": normalize_curve_points(raw_curves.get("a_high") or fallback_built["curves"]["a_high"], 0.5),
            "b_low": normalize_curve_points(raw_curves.get("b_low") or fallback_built["curves"]["b_low"], 0.5),
            "b_mid": normalize_curve_points(raw_curves.get("b_mid") or fallback_built["curves"]["b_mid"], 0.5),
            "b_high": normalize_curve_points(raw_curves.get("b_high") or fallback_built["curves"]["b_high"], 0.5),
            "filter_a": normalize_curve_points(raw_curves.get("filter_a") or fallback_built["curves"]["filter_a"], 0.5),
            "filter_b": normalize_curve_points(raw_curves.get("filter_b") or fallback_built["curves"]["filter_b"], 0.5),
            "fx_a": _resolve_fx_curve_raw(
                raw, raw_curves, "fx_a", "fx_curve_a", "fx_a", fx_a_clean, True,
                fallback_curve=fallback_built["curves"]["fx_a"] if raw.get("fx_a") is None else None,
            ),
            "fx_b": _resolve_fx_curve_raw(
                raw, raw_curves, "fx_b", "fx_curve_b", "fx_b", fx_b_clean, False,
                fallback_curve=fallback_built["curves"]["fx_b"] if raw.get("fx_b") is None else None,
            ),
            "fx_a_2": _resolve_fx_curve_raw(
                raw, raw_curves, "fx_a_2", "fx_curve_a_2", "fx_a_2", fx_a_2_clean, True,
            ),
            "fx_b_2": _resolve_fx_curve_raw(
                raw, raw_curves, "fx_b_2", "fx_curve_b_2", "fx_b_2", fx_b_2_clean, False,
            ),
        }

        out_v2: dict[str, Any] = {
            "schema_version": TRANSITION_SCHEMA_VERSION,
            "from_track_id": from_id,
            "to_track_id": to_id,
            "mode": mode,
            "preset_name": preset_name,
            "bars": bars,
            "out_start_sec": round(out_sec, 3),
            "in_start_sec": round(in_sec, 3),
            "beatmatch_mode": bm,
            "bypass": is_bypass,
            "loop_a_beats": loop_a,
            "loop_b_beats": loop_b,
            "soft_entry_beats": soft_entry,
            "volume_preset": str(raw.get("volume_preset") or fallback_built["volume_preset"]),
            "eq_preset": str(raw.get("eq_preset") or fallback_built["eq_preset"]),
            "filter_preset": str(raw.get("filter_preset") or fallback_built["filter_preset"]),
            "fx_a": fx_a_clean,
            "fx_b": fx_b_clean,
            "fx_a_2": fx_a_2_clean,
            "fx_b_2": fx_b_2_clean,
            "curves": curves,
            "speed_override_a": speed_a,
            "speed_override_b": speed_b,
        }
        if raw.get("key_shift_b"):
            out_v2["key_shift_b"] = round(clamp(float(raw["key_shift_b"]), -2.0, 2.0), 2)
        if raw.get("resolved_preset"):
            out_v2["resolved_preset"] = str(raw["resolved_preset"])
        return _attach_compat_aliases(out_v2)

    # ── v1 -> v2 Migration Path ──────────────────────────────────────────────
    out_sec = max(0.0, float(raw.get("out_start_sec") if "out_start_sec" in raw else raw.get("outCueSec", 0.0)))
    in_sec = max(-120.0, float(raw.get("in_start_sec") if "in_start_sec" in raw else raw.get("inCueSec", 0.0)))
    bars = clamp_bars(raw.get("bars", 8))
    bm_mode = "ramp" if bool(raw.get("beatmatch", True)) else "off"
    speed_a = round(clamp(float(raw.get("speedA", raw.get("speed_override_a", 1.0))), 0.75, 1.30), 3)
    speed_b = round(clamp(float(raw.get("speedB", raw.get("speed_override_b", 1.0))), 0.75, 1.30), 3)
    v1_mode = str(raw.get("mode") or "preset").lower()
    v1_preset = str(raw.get("presetName") or raw.get("preset_name") or "auto").lower()
    mapped_preset = _V1_PRESET_MAP.get(v1_preset, v1_preset)
    v1_bypass = bool(raw.get("bypass")) or mapped_preset == "no_mix"
    v1_soft_entry = 0.0 if v1_bypass else normalize_soft_entry_beats(raw.get("soft_entry_beats", 0.0))

    if v1_bypass:
        built = build_curves_from_macro("no_mix")
        return _attach_compat_aliases({
            "schema_version": TRANSITION_SCHEMA_VERSION,
            "from_track_id": from_id,
            "to_track_id": to_id,
            "mode": "none",
            "preset_name": "no_mix",
            "bars": 0,
            "out_start_sec": round(out_sec, 3),
            "in_start_sec": round(in_sec, 3),
            "beatmatch_mode": "off",
            "bypass": True,
            "loop_a_beats": 0,
            "loop_b_beats": 0,
            "soft_entry_beats": 0.0,
            "volume_preset": built["volume_preset"],
            "eq_preset": built["eq_preset"],
            "filter_preset": built["filter_preset"],
            "fx_a": built["fx_a"],
            "fx_b": built["fx_b"],
            "fx_a_2": built["fx_a_2"],
            "fx_b_2": built["fx_b_2"],
            "curves": built["curves"],
            "speed_override_a": speed_a,
            "speed_override_b": speed_b,
        })

    if v1_mode in ("preset", "auto") and mapped_preset == "auto":
        built = build_curves_from_macro("club_overlap")
        return _attach_compat_aliases({
            "schema_version": TRANSITION_SCHEMA_VERSION,
            "from_track_id": from_id,
            "to_track_id": to_id,
            "mode": "auto",
            "preset_name": "auto",
            "bars": bars,
            "out_start_sec": round(out_sec, 3),
            "in_start_sec": round(in_sec, 3),
            "beatmatch_mode": bm_mode,
            "bypass": False,
            "loop_a_beats": 0,
            "loop_b_beats": 0,
            "soft_entry_beats": v1_soft_entry,
            "volume_preset": built["volume_preset"],
            "eq_preset": built["eq_preset"],
            "filter_preset": built["filter_preset"],
            "fx_a": built["fx_a"],
            "fx_b": built["fx_b"],
            "fx_a_2": built["fx_a_2"],
            "fx_b_2": built["fx_b_2"],
            "curves": built["curves"],
            "speed_override_a": speed_a,
            "speed_override_b": speed_b,
        })

    if v1_mode == "preset" and mapped_preset in ALL_MACRO_PRESETS:
        built = build_curves_from_macro(mapped_preset)
        mode_v2 = "none" if mapped_preset == "no_transition" else "custom"
        return _attach_compat_aliases({
            "schema_version": TRANSITION_SCHEMA_VERSION,
            "from_track_id": from_id,
            "to_track_id": to_id,
            "mode": mode_v2,
            "preset_name": mapped_preset,
            "bars": 0 if mode_v2 == "none" else bars,
            "out_start_sec": round(out_sec, 3),
            "in_start_sec": round(in_sec, 3),
            "beatmatch_mode": "off" if mode_v2 == "none" else bm_mode,
            "bypass": False,
            "loop_a_beats": built["loop_a_beats"],
            "loop_b_beats": built["loop_b_beats"],
            "soft_entry_beats": 0.0 if mode_v2 == "none" else v1_soft_entry,
            "volume_preset": built["volume_preset"],
            "eq_preset": built["eq_preset"],
            "filter_preset": built["filter_preset"],
            "fx_a": built["fx_a"],
            "fx_b": built["fx_b"],
            "fx_a_2": built["fx_a_2"],
            "fx_b_2": built["fx_b_2"],
            "curves": built["curves"],
            "speed_override_a": speed_a,
            "speed_override_b": speed_b,
        })

    # Custom v1 transition -> convert Volume, EQ (0..1 -> 0..0.5), Filter (to bipolar), and separate FX A/B
    v1_vol = str(raw.get("volumeCurve") or "overlap").lower()
    if v1_vol == "cut_in":
        v1_vol = "cut_in_fade_out"
    if v1_vol == "fade_in_out":
        v1_vol = "fade_in_fade_out"
    if v1_vol == "custom_points" and isinstance(raw.get("customVolA"), list):
        vol_a = normalize_curve_points(raw.get("customVolA"), 1.0)
        vol_b = normalize_curve_points(raw.get("customVolB"), 1.0)
        vol_interp = "linear"
        vol_preset_name = "custom"
    else:
        vp = VOLUME_SUBPRESETS.get(v1_vol, VOLUME_SUBPRESETS["overlap"])
        vol_a = copy.deepcopy(vp["vol_a"])
        vol_b = copy.deepcopy(vp["vol_b"])
        vol_interp = str(vp.get("interp") or "smooth")
        vol_preset_name = v1_vol if v1_vol in VOLUME_SUBPRESETS else "overlap"

    v1_eq = str(raw.get("eqCurve") or "end_bass_swap").lower()
    if v1_eq == "3band_fade":
        v1_eq = "3_band_fade"
    if v1_eq == "custom_points" and isinstance(raw.get("customEqA"), list):
        eq_preset_name = "custom"
        eq_curves = copy.deepcopy(EQ_SUBPRESETS["none"])
        eq_curves["a_low"] = [[round(clamp(float(p[0])), 4), round(clamp(float(p[1])) * 0.5, 4)] for p in raw["customEqA"] if isinstance(p, (list, tuple)) and len(p) >= 2] or [[0.0, 0.5], [1.0, 0.5]]
        eq_curves["b_low"] = [[round(clamp(float(p[0])), 4), round(clamp(float(p[1])) * 0.5, 4)] for p in (raw.get("customEqB") or []) if isinstance(p, (list, tuple)) and len(p) >= 2] or [[0.0, 0.5], [1.0, 0.5]]
    else:
        eq_preset_name = v1_eq if v1_eq in ALL_EQ_SUBPRESETS else "end_bass_swap"
        eq_curves = copy.deepcopy(ALL_EQ_SUBPRESETS[eq_preset_name])

    flt_preset_name, flt_a, flt_b = _migrate_v1_filter(raw)

    inten = clamp(float(raw.get("fxIntensity", 0.85)), 0.0, 1.0)
    eff_a_raw = str(raw.get("effectA") or "").lower()
    eff_b_raw = str(raw.get("effectB") or "").lower()
    if not eff_a_raw and str(raw.get("effectType") or "").lower() in ("echo_out", "reverb_wash", "flanger", "beat_roll"):
        eff_a_raw = str(raw["effectType"]).lower()

    fx_a_meta, fx_a_curve = _migrate_v1_fx(eff_a_raw, True, inten)
    fx_b_meta, fx_b_curve = _migrate_v1_fx(eff_b_raw, False, inten)
    loop_a_beats = 4 if eff_a_raw == "beat_roll" else 0
    loop_b_beats = 4 if eff_b_raw == "roll_in" else 0

    return _attach_compat_aliases({
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": from_id,
        "to_track_id": to_id,
        "mode": "custom",
        "preset_name": "custom",
        "bars": bars,
        "out_start_sec": round(out_sec, 3),
        "in_start_sec": round(in_sec, 3),
        "beatmatch_mode": bm_mode,
        "bypass": False,
        "loop_a_beats": loop_a_beats,
        "loop_b_beats": loop_b_beats,
        "soft_entry_beats": v1_soft_entry,
        "volume_preset": vol_preset_name,
        "eq_preset": eq_preset_name,
        "filter_preset": flt_preset_name,
        "fx_a": fx_a_meta,
        "fx_b": fx_b_meta,
        "fx_a_2": {"type": "none", "subdivision": 0.75},
        "fx_b_2": {"type": "none", "subdivision": 0.75},
        "curves": {
            "vol_a": normalize_curve_points(vol_a, 1.0),
            "vol_b": normalize_curve_points(vol_b, 1.0),
            "vol_interp": vol_interp,
            "a_low": normalize_curve_points(eq_curves["a_low"], 0.5),
            "a_mid": normalize_curve_points(eq_curves["a_mid"], 0.5),
            "a_high": normalize_curve_points(eq_curves["a_high"], 0.5),
            "b_low": normalize_curve_points(eq_curves["b_low"], 0.5),
            "b_mid": normalize_curve_points(eq_curves["b_mid"], 0.5),
            "b_high": normalize_curve_points(eq_curves["b_high"], 0.5),
            "filter_a": flt_a,
            "filter_b": flt_b,
            "fx_a": fx_a_curve,
            "fx_b": fx_b_curve,
            "fx_a_2": [[0.0, 0.0], [1.0, 0.0]],
            "fx_b_2": [[0.0, 0.0], [1.0, 0.0]],
        },
        "speed_override_a": speed_a,
        "speed_override_b": speed_b,
    })


# ── Real-Time Evaluation & UI Curve Sampling ─────────────────────────────────

def resolve_transition_spec(
    transition: dict[str, Any],
    bpm_a: float | None = None,
    bpm_b: float | None = None,
    camelot_a: str | None = None,
    camelot_b: str | None = None,
    energy_a: float = 0.5,
    energy_b: float = 0.5,
    vocal_clash: float = 0.0,
    dur_a: float = 180.0,
    dur_b: float = 180.0,
) -> dict[str, Any]:
    """Normalize any v1/v2 transition and materialize macro curves when mode=='auto'."""
    # Ensure a quick minimal v2 dict even when transition omits from/to ids (e.g. unit tests)
    if int(transition.get("schema_version") or 0) == TRANSITION_SCHEMA_VERSION and isinstance(transition.get("curves"), dict):
        tr = transition
    else:
        patched = dict(transition)
        patched.setdefault("from_track_id", patched.get("fromVideoId") or "_a")
        patched.setdefault("to_track_id", patched.get("toVideoId") or "_b")
        tr = migrate_transition(patched) or default_transition("_a", "_b")

    mode = str(tr.get("mode") or "auto").lower()
    preset_name = str(tr.get("preset_name") or "auto").lower()
    bypass_flag = is_bypass_transition(tr)
    if bypass_flag or mode == "none" or preset_name == "no_transition" or int(tr.get("bars") or 0) == 0:
        built = build_curves_from_macro("no_mix" if bypass_flag else "no_transition")
        return {
            "curves": built["curves"],
            "fx_a": built["fx_a"],
            "fx_b": built["fx_b"],
            "fx_a_2": built["fx_a_2"],
            "fx_b_2": built["fx_b_2"],
            "beatmatch_mode": "off",
            "bypass": bypass_flag,
            "bars": 0,
            "loop_a_beats": 0,
            "loop_b_beats": 0,
            "soft_entry_beats": 0.0,
            "resolved_preset": "no_mix" if bypass_flag else "no_transition",
        }

    soft_entry_val = normalize_soft_entry_beats(tr.get("soft_entry_beats", 0.0))

    if (mode == "auto" or preset_name == "auto") and not tr.get("resolved_preset"):
        info = resolve_auto_preset(bpm_a, bpm_b, camelot_a, camelot_b, energy_a, energy_b, vocal_clash, dur_a, dur_b)
        built = build_curves_from_macro(info["resolvedPreset"])
        return {
            "curves": built["curves"],
            "fx_a": built["fx_a"],
            "fx_b": built["fx_b"],
            "fx_a_2": built["fx_a_2"],
            "fx_b_2": built["fx_b_2"],
            "beatmatch_mode": info["beatmatchMode"],
            "bypass": False,
            "bars": info["recommendedBars"],
            "loop_a_beats": built["loop_a_beats"],
            "loop_b_beats": built["loop_b_beats"],
            "soft_entry_beats": soft_entry_val,
            "resolved_preset": info["resolvedPreset"],
        }

    none_fx = {"type": "none", "subdivision": 0.75}
    fx_a_meta = _clean_fx_meta(tr.get("fx_a"), none_fx)
    fx_b_meta = _clean_fx_meta(tr.get("fx_b"), none_fx)
    fx_a_2_meta = _clean_fx_meta(tr.get("fx_a_2"), none_fx)
    fx_b_2_meta = _clean_fx_meta(tr.get("fx_b_2"), none_fx)
    raw_curves = tr["curves"]
    has_top_fx_alias = (
        isinstance(tr.get("fx_curve_a"), list)
        or isinstance(tr.get("fx_curve_b"), list)
        or isinstance(tr.get("fx_curve_a_2"), list)
        or isinstance(tr.get("fx_curve_b_2"), list)
    )
    need_fx2_curve_fallback = (
        (fx_a_2_meta["type"] != "none" and "fx_a_2" not in raw_curves)
        or (fx_b_2_meta["type"] != "none" and "fx_b_2" not in raw_curves)
        or (fx_a_meta["type"] != "none" and "fx_a" not in raw_curves)
        or (fx_b_meta["type"] != "none" and "fx_b" not in raw_curves)
    )
    if has_top_fx_alias or need_fx2_curve_fallback:
        eff_curves = dict(raw_curves)
        eff_curves["fx_a"] = _resolve_fx_curve_raw(tr, raw_curves, "fx_a", "fx_curve_a", "fx_a", fx_a_meta, True)
        eff_curves["fx_b"] = _resolve_fx_curve_raw(tr, raw_curves, "fx_b", "fx_curve_b", "fx_b", fx_b_meta, False)
        eff_curves["fx_a_2"] = _resolve_fx_curve_raw(tr, raw_curves, "fx_a_2", "fx_curve_a_2", "fx_a_2", fx_a_2_meta, True)
        eff_curves["fx_b_2"] = _resolve_fx_curve_raw(tr, raw_curves, "fx_b_2", "fx_curve_b_2", "fx_b_2", fx_b_2_meta, False)
    else:
        eff_curves = raw_curves

    return {
        "curves": eff_curves,
        "fx_a": fx_a_meta,
        "fx_b": fx_b_meta,
        "fx_a_2": fx_a_2_meta,
        "fx_b_2": fx_b_2_meta,
        "beatmatch_mode": str(tr.get("beatmatch_mode") or "ramp"),
        "bypass": False,
        "bars": clamp_bars(tr.get("bars", 8)),
        "loop_a_beats": normalize_loop_beats(tr.get("loop_a_beats") or 0),
        "loop_b_beats": normalize_loop_beats(tr.get("loop_b_beats") or 0),
        "soft_entry_beats": soft_entry_val,
        "resolved_preset": str(tr["resolved_preset"]) if preset_name == "auto" else preset_name,
    }


def evaluate_transition(
    transition: dict[str, Any],
    p: float,
    bpm_a: float | None = None,
    bpm_b: float | None = None,
    camelot_a: str | None = None,
    camelot_b: str | None = None,
    energy_a: float = 0.5,
    energy_b: float = 0.5,
    vocal_clash: float = 0.0,
    dur_a: float = 180.0,
    dur_b: float = 180.0,
) -> dict[str, Any]:
    """Compute exact DSP targets for Deck A & Deck B at normalized transition progress p in [0, 1]."""
    spec = resolve_transition_spec(
        transition, bpm_a, bpm_b, camelot_a, camelot_b, energy_a, energy_b, vocal_clash, dur_a, dur_b
    )
    return evaluate_spec(spec, p)


def evaluate_spec(spec: dict[str, Any], p: float) -> dict[str, Any]:
    """Interpolate a resolved transition. Only progress varies within a render block."""
    t = clamp(float(p), 0.0, 1.0)
    curves = spec["curves"]
    vol_interp = str(curves.get("vol_interp") or "smooth")

    gain_a = eval_curve(curves.get("vol_a"), t, default_interp=vol_interp, fallback=1.0 - t)
    gain_b = eval_curve(curves.get("vol_b"), t, default_interp=vol_interp, fallback=t)

    la = eq_norm_to_gain(eval_curve(curves.get("a_low"), t, default_interp="smooth", fallback=0.5))
    ma = eq_norm_to_gain(eval_curve(curves.get("a_mid"), t, default_interp="smooth", fallback=0.5))
    ha = eq_norm_to_gain(eval_curve(curves.get("a_high"), t, default_interp="smooth", fallback=0.5))
    lb = eq_norm_to_gain(eval_curve(curves.get("b_low"), t, default_interp="smooth", fallback=0.5))
    mb = eq_norm_to_gain(eval_curve(curves.get("b_mid"), t, default_interp="smooth", fallback=0.5))
    hb = eq_norm_to_gain(eval_curve(curves.get("b_high"), t, default_interp="smooth", fallback=0.5))

    flt_y_a = eval_curve(curves.get("filter_a"), t, default_interp="smooth", fallback=0.5)
    flt_y_b = eval_curve(curves.get("filter_b"), t, default_interp="smooth", fallback=0.5)
    a_mode, a_freq, a_q, a_wet = filter_norm_to_params(flt_y_a)
    b_mode, b_freq, b_q, b_wet = filter_norm_to_params(flt_y_b)

    fx_a_meta = spec["fx_a"]
    fx_b_meta = spec["fx_b"]
    fx_a_2_meta = spec["fx_a_2"]
    fx_b_2_meta = spec["fx_b_2"]
    fx_a_type = str(fx_a_meta.get("type") or "none").lower()
    fx_b_type = str(fx_b_meta.get("type") or "none").lower()
    fx_a_2_type = str(fx_a_2_meta.get("type") or "none").lower()
    fx_b_2_type = str(fx_b_2_meta.get("type") or "none").lower()
    fx_a_wet = eval_curve(curves.get("fx_a"), t, default_interp="smooth", fallback=0.0) if fx_a_type != "none" else 0.0
    fx_b_wet = eval_curve(curves.get("fx_b"), t, default_interp="smooth", fallback=0.0) if fx_b_type != "none" else 0.0
    fx_a_2_wet = eval_curve(curves.get("fx_a_2"), t, default_interp="smooth", fallback=0.0) if fx_a_2_type != "none" else 0.0
    fx_b_2_wet = eval_curve(curves.get("fx_b_2"), t, default_interp="smooth", fallback=0.0) if fx_b_2_type != "none" else 0.0

    return {
        "gainA": gain_a,
        "gainB": gain_b,
        "eqA": (la, ma, ha),
        "eqB": (lb, mb, hb),
        "filterYA": flt_y_a,
        "filterYB": flt_y_b,
        "fx": {
            "aMode": a_mode,
            "aFreq": a_freq,
            "aQ": a_q,
            "aWet": a_wet,
            "aFilterY": flt_y_a,
            "bMode": b_mode,
            "bFreq": b_freq,
            "bQ": b_q,
            "bWet": b_wet,
            "bFilterY": flt_y_b,
            "aSpecial": fx_a_type,
            "aSpecialAmount": fx_a_wet,
            "aSpecialParam": float(fx_a_meta.get("subdivision", 0.75)),
            "bSpecial": fx_b_type,
            "bSpecialAmount": fx_b_wet,
            "bSpecialParam": float(fx_b_meta.get("subdivision", 0.75)),
            "aSpecial2": fx_a_2_type,
            "aSpecialAmount2": fx_a_2_wet,
            "aSpecialParam2": float(fx_a_2_meta.get("subdivision", 0.75)),
            "bSpecial2": fx_b_2_type,
            "bSpecialAmount2": fx_b_2_wet,
            "bSpecialParam2": float(fx_b_2_meta.get("subdivision", 0.75)),
        },
        "beatmatchMode": spec["beatmatch_mode"],
        "bypass": bool(spec.get("bypass", False)),
        "loopABeats": spec["loop_a_beats"],
        "loopBBeats": spec["loop_b_beats"],
        "softEntryBeats": float(spec.get("soft_entry_beats", 0.0)),
    }


def sample_curves(
    transition: dict[str, Any],
    points: int = 96,
    bpm_a: float | None = None,
    bpm_b: float | None = None,
    camelot_a: str | None = None,
    camelot_b: str | None = None,
    energy_a: float = 0.5,
    energy_b: float = 0.5,
    vocal_clash: float = 0.0,
    dur_a: float = 180.0,
    dur_b: float = 180.0,
) -> dict[str, list[float]]:
    """Sample all normalized v2 curves (plus legacy overlay aliases) for UI rendering."""
    n = max(16, min(512, int(points)))
    spec = resolve_transition_spec(
        transition, bpm_a, bpm_b, camelot_a, camelot_b, energy_a, energy_b, vocal_clash, dur_a, dur_b
    )
    curves = spec["curves"]
    vol_interp = str(curves.get("vol_interp") or "smooth")
    fx_a_on = str(spec["fx_a"].get("type") or "none") != "none"
    fx_b_on = str(spec["fx_b"].get("type") or "none") != "none"
    fx_a_2_on = str(spec["fx_a_2"].get("type") or "none") != "none"
    fx_b_2_on = str(spec["fx_b_2"].get("type") or "none") != "none"

    out: dict[str, list[float]] = {
        "volA": [], "volB": [],
        "aLow": [], "aMid": [], "aHigh": [],
        "bLow": [], "bMid": [], "bHigh": [],
        "filterA": [], "filterB": [],
        "fxA": [], "fxB": [],
        "fxA2": [], "fxB2": [],
        # Legacy aliases kept for existing QML canvas until Phase 5 UI upgrade
        "eqA": [], "eqB": [],
    }
    for i in range(n):
        t = i / float(n - 1)
        va = eval_curve(curves.get("vol_a"), t, default_interp=vol_interp, fallback=1.0 - t)
        vb = eval_curve(curves.get("vol_b"), t, default_interp=vol_interp, fallback=t)
        al = eval_curve(curves.get("a_low"), t, default_interp="smooth", fallback=0.5)
        am = eval_curve(curves.get("a_mid"), t, default_interp="smooth", fallback=0.5)
        ah = eval_curve(curves.get("a_high"), t, default_interp="smooth", fallback=0.5)
        bl = eval_curve(curves.get("b_low"), t, default_interp="smooth", fallback=0.5)
        bm = eval_curve(curves.get("b_mid"), t, default_interp="smooth", fallback=0.5)
        bh = eval_curve(curves.get("b_high"), t, default_interp="smooth", fallback=0.5)
        fa = eval_curve(curves.get("filter_a"), t, default_interp="smooth", fallback=0.5)
        fb = eval_curve(curves.get("filter_b"), t, default_interp="smooth", fallback=0.5)
        xa = eval_curve(curves.get("fx_a"), t, default_interp="smooth", fallback=0.0) if fx_a_on else 0.0
        xb = eval_curve(curves.get("fx_b"), t, default_interp="smooth", fallback=0.0) if fx_b_on else 0.0
        xa2 = eval_curve(curves.get("fx_a_2"), t, default_interp="smooth", fallback=0.0) if fx_a_2_on else 0.0
        xb2 = eval_curve(curves.get("fx_b_2"), t, default_interp="smooth", fallback=0.0) if fx_b_2_on else 0.0

        out["volA"].append(round(va, 4))
        out["volB"].append(round(vb, 4))
        out["aLow"].append(round(al, 4))
        out["aMid"].append(round(am, 4))
        out["aHigh"].append(round(ah, 4))
        out["bLow"].append(round(bl, 4))
        out["bMid"].append(round(bm, 4))
        out["bHigh"].append(round(bh, 4))
        out["filterA"].append(round(fa, 4))
        out["filterB"].append(round(fb, 4))
        out["fxA"].append(round(xa, 4))
        out["fxB"].append(round(xb, 4))
        out["fxA2"].append(round(xa2, 4))
        out["fxB2"].append(round(xb2, 4))
        out["eqA"].append(round(al, 4))
        out["eqB"].append(round(bl, 4))
    return out
