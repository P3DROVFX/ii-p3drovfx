"""Chooses the automatic transition of a pair by listening to it on paper.

Every recipe is tried at every downbeat near the end of A, with several lengths. The curves are
applied to the edge maps of both songs (bass, mids, highs, attacks and voice, four times a second)
and what would be heard is measured in seconds of something going wrong: a hole in the level or in
the bass, two basses at once, two voices, drums out of step, music thrown away. The recipe that
suits the material best and does the least harm wins. A small preference tied to the pair keeps
a set varied, while the same pair always gets the same move."""

from __future__ import annotations

import copy
import math
import zlib
from bisect import bisect_left, bisect_right
from functools import lru_cache
from typing import Any

import numpy as np

from mix_presets import (
    MIX_STYLES,
    build_curves_from_macro,
    camelot_distance,
    clamp,
    effective_bpm_match,
    key_match,
    transition_duration_sec,
)

STEP = 0.25
POINTS = 48
MAX_OVERLAP_SEC = 16.0
MAX_CUT_SEC = 12.0
SYNC_GAP = 0.095
LOST = 0.55                 # a second of music thrown away against a second of silence
LOUD = np.array([0.5, 1.0, 1.6])[:, None]      # rough loudness weight of bass, mids and highs
CENTERS = np.array([90.0, 800.0, 5000.0])[:, None]

# How much a move asks for itself against the seconds of harm it causes, and how much luck counts.
FIT_WEIGHT = {"smooth": 1.8, "club": 2.6, "wild": 3.2}
LUCK = {"smooth": 0.9, "club": 1.4, "wild": 1.8}
WET = {"smooth": 0.55, "club": 0.85, "wild": 1.0}

# name: (bars to try, needs the beats locked, where B drops or None for a blend, styles)
RECIPES: dict[str, tuple[tuple[int, ...], bool, float | None, str]] = {
    "bass_swap":     ((4, 8), True, None, "scw"),
    "handoff":       ((4, 8), True, None, "scw"),
    "club_overlap":  ((4, 8), True, None, "scw"),
    "blend":         ((2, 4, 8), True, None, "scw"),
    "rise":          ((2, 4), True, None, "scw"),
    "phase_ride":    ((4, 8), True, None, "cw"),
    "pump_blend":    ((4, 8), True, None, "cw"),
    "gate_out":      ((2, 4), True, None, "cw"),
    "loop_out":      ((4,), True, None, "cw"),
    "wave":          ((4, 8), True, None, "scw"),
    "surge":         ((2, 4), True, None, "w"),
    "crush_out":     ((2, 4), True, None, "w"),
    "loop_tease":    ((4,), True, None, "w"),
    "radio_in":      ((2, 4), False, None, "cw"),
    "echo_out":      ((1, 2, 4), False, None, "cw"),
    "dub_out":       ((1, 2, 4), False, None, "cw"),
    "wash_out":      ((1, 2, 4), False, None, "scw"),
    "freeze_out":    ((2, 4), False, None, "scw"),
    "dissolve":      ((2, 4), False, None, "scw"),
    "melt":          ((2, 4, 8), False, None, "scw"),
    "afterglow":     ((2, 4, 8), False, None, "scw"),
    "fade":          ((1, 2, 4), False, None, "scw"),
    "slam":          ((1,), False, None, "cw"),
    "echo_drop":     ((2,), False, 0.5, "cw"),
    "impact_drop":   ((2,), False, 0.5, "cw"),
    "brake_drop":    ((2,), False, 0.985, "cw"),
    "spinback_drop": ((2,), False, 0.93, "cw"),
    "roll_drop":     ((2, 4), False, 0.985, "cw"),
    "snare_drop":    ((2, 4), False, 0.9, "cw"),
    "swell_in":      ((1, 2), False, 0.89, "scw"),
}


# How much of A keeps sounding in the tail of the effect after its fader has closed.
RINGS = {"wash_out": 0.6, "freeze_out": 0.7, "dissolve": 0.6, "melt": 0.5, "echo_out": 0.3, "dub_out": 0.5,
         "echo_drop": 0.4, "impact_drop": 0.3, "swell_in": 0.4, "loop_out": 0.2, "afterglow": 0.4}


# Moves with drums, noise or a machine in them have no place between two calm songs.
HARD = {"slam", "surge", "crush_out", "gate_out", "pump_blend", "loop_tease", "echo_drop", "impact_drop", "brake_drop",
        "spinback_drop", "roll_drop", "snare_drop"}


# ── What each song sounds like at its edge ──────────────────────────────────

class Edge:
    """Per-cell power and activity from `start`, padded with silence outside the song."""

    def __init__(self, start: float, low, mid, high, hit, voice):
        self.start = float(start)
        kernel = np.array([0.25, 0.5, 0.25])
        self.power = np.vstack([np.convolve(p, kernel, "same") for p in (low, mid, high)])
        self.loud = (self.power * LOUD).sum(axis=0)
        self.low = self.power[0]
        wide = np.ones(8) / 8                       # two seconds
        self.hit = np.clip((np.convolve(hit, wide, "same") - 0.08) / 0.42, 0, 1)
        self.voice = np.clip((np.convolve(voice, np.ones(4) / 4, "same") - 0.36) / 0.36, 0, 1)
        # Drums split the bands of a voice. With no drums the estimate cannot tell it from a pad.
        self.voice *= 0.45 + 0.55 * np.clip(self.hit * 3, 0, 1)
        self.end = self.start + len(self.loud) * STEP
        body = np.sort(self.loud)[-max(4, len(self.loud) // 2):]
        self.body = float(np.median(body)) + 1e-9
        self.body_low = float(np.median(np.sort(self.low)[-max(4, len(self.low) // 2):])) + 1e-9
        self.presence = np.clip(1 + _db(self.loud / self.body) / 16, 0, 1)

    def at(self, times: np.ndarray, name: str) -> np.ndarray:
        data = getattr(self, name)
        i = np.floor((times - self.start) / STEP).astype(int)
        inside = (i >= 0) & (i < data.shape[-1])
        return np.where(inside, data[..., np.clip(i, 0, data.shape[-1] - 1)], 0.0)

    def mean(self, start, seconds: float, name: str) -> np.ndarray:
        return self.at(np.asarray(start)[..., None] + np.arange(0, seconds, STEP), name).mean(axis=-1)


def _db(x):
    return 10 * np.log10(np.maximum(x, 1e-9))


def _edge(meta: dict[str, Any], incoming: bool, cue: float, end: float) -> Edge | None:
    gain = min(3.0, float(meta.get("gainDb") or 0.0))
    maps = (meta.get("edges") or {}).get("intro" if incoming else "outro")
    if maps:
        low, mid, high = (10 ** ((np.array(maps[k], dtype=float) + gain) / 10) for k in ("lo", "mi", "hi"))
        return Edge(maps["start"], low, mid, high, np.array(maps["hit"]) / 100, np.array(maps["voc"]) / 100)
    # Until the song is analyzed again: a coarser picture from the bars, or from the edge summary.
    profile = meta.get("introProfile" if incoming else "outroProfile")
    if not profile:
        return None
    start = cue if incoming else max(0.0, end - 64)
    n = max(8, int(min(40 if incoming else 64, end - start) / STEP))
    ones = np.ones(n)
    rows = [r for r in meta.get("energyProfilePerBar") or [] if isinstance(r, dict) and {"time", "low", "mid", "high"} <= r.keys()]
    if len(rows) > 3:
        times = [r["time"] for r in rows]
        i = np.clip(np.searchsorted(times, start + np.arange(n) * STEP, "right") - 1, 0, len(rows) - 1)
        low, mid, high = (np.array([float(r[k]) for r in rows])[i] ** 2 for k in ("low", "mid", "high"))
        voices = meta.get("vocalPresencePerBar") or []
        voice = np.array([voices[k] if k < len(voices) else 0 for k in i], dtype=float)
        hit = ones * profile["motion"] * 0.5 if incoming else np.where(low > 0.12, 0.45, profile["motion"] * 0.5)
    else:
        low, mid, high = ones * profile["bass"] ** 2, ones * profile["level"] ** 2, ones * profile["level"] ** 2
        voice, hit = ones * profile["vocal"], ones * profile["motion"] * 0.5
        if profile.get("fade", 0) > 0.3:
            slope = np.clip(np.arange(n) * STEP / 6 + 0.02, 0, 1)
            slope = slope if incoming else slope[::-1]
            low, mid, high = low * slope, mid * slope, high * slope
    return Edge(start, low * 0.05, mid * 0.04, high * 0.002, hit, voice)


# ── The curves on paper ─────────────────────────────────────────────────────

def _sample(points, interp: str, p: np.ndarray) -> np.ndarray:
    """eval_curve for many positions at once."""
    if interp == "cosine" and len(points) == 3 and abs(points[1][1] - 0.707) < 0.01:
        return np.cos(p * math.pi / 2) if points[0][1] > 0.5 else np.sin(p * math.pi / 2)
    t = np.array([q[0] for q in points], dtype=float)
    y = np.array([q[1] for q in points], dtype=float)
    i = np.clip(np.searchsorted(t, p, "right") - 1, 0, len(t) - 2)
    u = np.clip((p - t[i]) / np.maximum(1e-9, t[i + 1] - t[i]), 0, 1)
    if interp != "linear":
        u = np.floor(u) if interp == "step" else u * u * (3 - 2 * u)
    return y[i] + (y[i + 1] - y[i]) * u


def _band_gain(curves: dict[str, Any], deck: str, p: np.ndarray) -> np.ndarray:
    """Power gain of low, mid and high for one deck: fader, isolator and filter."""
    fader = _sample(curves[f"vol_{deck}"], curves.get("vol_interp") or "smooth", p)
    y = np.vstack([_sample(curves[f"{deck}_{b}"], "smooth", p) for b in ("low", "mid", "high")])
    eq = np.where(y <= 0.5, (2 * y) ** 1.5, 10 ** (0.3 * (2 * y - 1)))
    d = 2 * _sample(curves[f"filter_{deck}"], "smooth", p) - 1
    low_pass = 1 / (1 + (CENTERS / (20000 * 0.006 ** np.abs(d))) ** 4)
    high_pass = 1 / (1 + ((20 * 325 ** np.abs(d)) / CENTERS) ** 4)
    passed = np.where(np.abs(d) <= 0.02, 1.0, np.where(d < 0, low_pass, high_pass))
    return fader ** 2 * eq ** 2 * passed


@lru_cache(maxsize=128)
def _macro(name: str) -> dict[str, Any]:
    return build_curves_from_macro(name)


P = (np.arange(POINTS) + 0.5) / POINTS


@lru_cache(maxsize=256)
def _macro_gains(name: str, handover: float) -> tuple[np.ndarray, np.ndarray]:
    curves = _macro(name)["curves"] if handover < 0 else _shaped(name, handover)["curves"]
    return _band_gain(curves, "a", P), _band_gain(curves, "b", P)


@lru_cache(maxsize=256)
def _shaped(name: str, attack: float) -> dict[str, Any]:
    """Versions of the macros that start at once, for a B that must be heard from its first note."""
    built = copy.deepcopy(_macro(name))
    curves = built["curves"]
    curves.update(vol_a=[[0, 1], [attack * 0.5, 0.8], [attack, 0.3], [min(0.9, attack + 0.35), 0], [1, 0]],
                  vol_b=[[0, 0], [attack * 0.5, 0.75], [attack, 1], [1, 1]], vol_interp="smooth",
                  a_low=[[0, 0.5], [attack, 0], [1, 0]], b_low=[[0, 0], [attack, 0.5], [1, 0.5]],
                  b_mid=[[0, 0.5], [1, 0.5]], filter_b=[[0, 0.5], [1, 0.5]])
    built.update(volume_preset="custom", eq_preset="custom", filter_preset="custom")
    return built


# ── What suits what ─────────────────────────────────────────────────────────

def _fits(c: dict[str, Any]) -> dict[str, Any]:
    """How much each move belongs between these two sounds, from 0 to 1.

    Suffix a is A just before it hands over (one value per exit), b is the opening of B."""
    drums, tonal = np.minimum(c["hit_a"], c["hit_b"]), 1 - c["hit_a"]
    loud = np.minimum(c["level_a"], c["level_b"])
    calm = (1 - 0.8 * c["hit_a"]) * (1 - 0.8 * c["hit_b"])
    dark_drop = np.clip(c["level_b"] - c["level_a"], 0, 1)      # B comes in above A
    settle = np.clip(c["level_a"] - c["level_b"], 0, 1)         # B comes in below A
    basses = np.minimum(c["bass_a"], c["bass_b"])
    fast = clamp((c["bpm"] - 95) / 45)
    slow = 1 - clamp((c["bpm"] - 85) / 50)
    far = clamp((c["gap"] - 0.05) / 0.08)
    keys = 1.0 if c["distance"] <= 2 else 0.35
    strike = np.maximum(c["hit_b"], 0.85 * c["voice_b"])       # B has something to land on
    drop = loud * strike
    alive = np.maximum(c["voice_a"], c["hit_a"])
    loops = 1 - 0.8 * c["voice_a"]                              # half a word repeated is a mistake
    opening = c["level_b"] * (0.4 + 0.6 * c["bass_b"])
    # Two grooves that can be locked deserve to be heard together. Drops are for the others.
    apart = 1 - 0.6 * drums * (1 - far)
    held = 0.6 + 0.4 * c["stays_a"]
    fits = {
        "bass_swap": drums * basses * held,
        # A is about to lose its drums: thin it out and let the kick of B take the place.
        "handoff": loud * c["hit_b"] * c["bass_b"] * (0.85 + 0.15 * c["bright_a"]) * (1.4 - 0.7 * c["stays_a"]),
        "club_overlap": drums * basses * 0.88 * keys * held,
        "blend": 0.55 * keys * (0.4 + 0.6 * drums),
        "rise": c["hit_b"] * (0.35 + 0.65 * dark_drop) * 0.72,
        "phase_ride": drums * (0.55 + 0.45 * c["bright_a"]) * 0.9 * held,
        "pump_blend": c["level_a"] * c["hit_b"] * (0.55 + 0.45 * fast) * (0.6 + 0.4 * tonal) * 0.9,
        "gate_out": c["level_a"] * tonal * c["hit_b"] * 0.95,
        "loop_out": c["hit_a"] * c["level_a"] * (1 - c["hit_b"]) * loops * 0.85,
        "wave": (1 - drums) * keys * 0.6,
        "surge": c["hit_b"] * loud * 0.75,
        "crush_out": c["level_a"] * drums * 0.8,
        "loop_tease": drums * loud * loops * 0.75,
        "radio_in": loud * (0.35 + 0.65 * c["voice_b"]) * (1 - 0.6 * c["hit_a"]) * (1 - 0.5 * c["bass_b"]) * 1.1,
        "echo_out": c["level_a"] * (0.15 + 0.85 * alive) * (0.5 + 0.5 * strike) * 0.52 * apart,
        "dub_out": c["level_a"] * (0.35 + 0.65 * slow) * (0.3 + 0.7 * alive) * (0.4 + 0.6 * c["hit_b"]) * 0.95,
        "wash_out": c["level_a"] * (0.45 + 0.55 * np.maximum(tonal, settle)) * (1 - 0.4 * c["hit_b"]) * 0.62 * apart,
        "freeze_out": c["level_a"] * tonal * (1 - 0.4 * c["voice_a"]) * keys * 1.15,
        "dissolve": c["level_a"] * (0.4 + 0.6 * settle) * (1 - 0.5 * c["hit_b"]) * 0.85,
        "melt": calm * keys * (0.4 + 0.6 * settle) * 1.2,
        "afterglow": calm * (0.6 + 0.3 * keys),
        "fade": 0.10 + 0.25 * calm * (1 - loud),
        "slam": apart * drop * 0.6,
        "echo_drop": apart * drop * (0.7 + 0.3 * far) * 0.9,
        "impact_drop": apart * c["level_a"] * opening * (0.4 + 0.6 * c["bass_b"]) * (0.65 + 0.35 * far) * 0.9,
        "brake_drop": drop * c["hit_a"] * (0.35 + 0.65 * far) * 0.95,
        "spinback_drop": drop * c["hit_a"] * (0.35 + 0.65 * far) * (0.7 + 0.3 * slow) * 0.95,
        "roll_drop": apart * drop * c["hit_a"] * loops * (0.6 + 0.4 * fast) * 0.95,
        "snare_drop": apart * opening * c["hit_b"] * c["level_a"] * (0.35 + 0.65 * fast) * 0.88,
        "swell_in": 1.15 * apart * opening * (0.4 + 0.6 * dark_drop) * (0.4 + 0.6 * tonal) * 0.95,
    }
    # Products of several likings come out small. Bring them back to a common scale.
    return {name: fit if name == "fade" else np.maximum(fit, 0) ** 0.7 for name, fit in fits.items()}


def _luck(from_id: str, to_id: str, name: str) -> float:
    return zlib.crc32(f"{from_id}>{to_id}:{name}".encode()) / 0xFFFFFFFF


# ── The search ──────────────────────────────────────────────────────────────

def _harm(a: Edge, b: Edge, gains, starts, seconds_a, seconds_b, seconds, delay, cue, end, synced, clash, loop, rings):
    """Seconds of trouble for every start at once."""
    gain_a, gain_b = gains
    dt = seconds / POINTS
    along = P * seconds_a
    time_a = starts[:, None] + (along % loop if loop else along)
    time_b = cue + P * seconds_b - delay
    b_on = time_b >= cue
    pow_a = a.at(time_a, "power").transpose(1, 0, 2) * gain_a
    pow_b = b.at(time_b, "power") * gain_b * b_on
    total = ((pow_a + pow_b) * LOUD).sum(axis=1)
    floor, ceiling = min(a.body, b.body), max(a.body, b.body)
    low_floor = min(a.body_low, b.body_low)
    hole = np.clip((_db(floor / np.maximum(total, 1e-9)) - 1.5) / 10, 0, 1.2).sum(axis=1) * dt
    low = pow_a[:, 0] + pow_b[0]
    thin = np.clip((_db(low_floor / np.maximum(low, 1e-9)) - 4) / 12, 0, 1).sum(axis=1) * dt
    crowd = np.clip((_db(total / ceiling) - 2) / 4, 0, 1.5).sum(axis=1) * dt
    mud = np.clip(np.minimum(pow_a[:, 0], pow_b[0]) / low_floor, 0, 1).sum(axis=1) * dt

    heard_a, heard_b = np.sqrt(np.minimum(1, gain_a[1])), np.sqrt(np.minimum(1, gain_b[1])) * b_on
    there_a, there_b = a.at(time_a, "presence"), b.at(time_b, "presence")
    voice_a, voice_b = a.at(time_a, "voice"), b.at(time_b, "voice")
    hit_a, hit_b = a.at(time_a, "hit"), b.at(time_b, "hit")
    both = heard_a * there_a * heard_b * there_b
    voices = (both * voice_a * voice_b).sum(axis=1) * dt
    drums = (both * hit_a * hit_b).sum(axis=1) * dt
    notes = (both * np.sqrt((1 - 0.8 * hit_a) * (1 - 0.8 * hit_b))).sum(axis=1) * dt
    lost = (1 - heard_a) * there_a * (0.35 + 0.5 * voice_a + 0.35 * hit_a)
    lost = lost.sum(axis=1) * seconds_a / POINTS * (1 - 0.5 * rings)
    hole, thin = hole * (1 - 0.5 * rings), thin * (1 - 0.3 * rings)
    hidden = (np.where(b_on, 1 - heard_b, 0) * there_b * (0.25 + 1.1 * voice_b)).sum() * seconds_b / POINTS

    # The rest of A that is never played, and the level before and after the overlap.
    grid = np.arange(starts.min(), end, STEP)
    value = a.at(grid, "presence") * (0.35 + 0.5 * a.at(grid, "voice") + 0.75 * a.at(grid, "hit"))
    left = np.append(np.cumsum(value[::-1])[::-1], 0) * STEP
    # A loop holds the record: what comes after it is not heard either.
    after = np.clip(np.ceil((starts + (loop or seconds_a) - grid[0]) / STEP).astype(int), 0, len(grid))
    lost = lost + left[after]

    def gap(edge, times):
        quiet = np.clip((_db(floor / np.maximum(edge.at(times, "loud"), 1e-9)) - 1.5) / 10, 0, 1.2)
        bare = np.clip((_db(low_floor / np.maximum(edge.at(times, "low"), 1e-9)) - 4) / 12, 0, 1)
        return (quiet + 0.45 * bare) * STEP
    before = np.concatenate([[0], np.cumsum(gap(a, grid))])
    waited = before[np.clip(np.round((starts - grid[0]) / STEP).astype(int), 0, len(grid))]
    # The intro of B is part of the music: what it leaves empty counts for less.
    still = np.arange(cue + max(0.0, seconds_b - delay), cue + 20, STEP)
    alone = 0.5 * gap(b, still).sum()

    return (1.5 * hole + waited + alone + 0.45 * thin + 0.5 * crowd
            + (0.7 if synced else 1.3) * mud + 1.6 * voices + (0.08 if synced else 1.5) * drums
            + 0.7 * clash * notes + LOST * lost + 0.45 * hidden)


def plan(from_id: str, to_id: str, a: dict[str, Any], b: dict[str, Any], style: str | None = None,
         explain: list | None = None) -> dict[str, Any]:
    """The pieces compute_auto_transition needs: preset, bars, cues, curves and what was measured."""
    taste = style if style in MIX_STYLES else "smooth"
    bpm_a, bpm_b = (float(m.get("bpm") or 120) for m in (a, b))
    dur_a, dur_b = (max(0.1, float(m.get("duration") or 180)) for m in (a, b))
    end = clamp(float(a.get("lastActiveSec") or dur_a), 0, dur_a)
    bar = 240 / max(40, bpm_a)
    first = clamp(float(b.get("firstActiveSec") or 0), 0, dur_b)
    # Before v6 defaultInCue was a downbeat, sometimes many seconds into the song.
    cue = min(first, max(0.0, float(b.get("defaultInCue") or 0))) if b.get("introProfile") else 0.0
    _, matched_bpm, gap = effective_bpm_match(bpm_a, bpm_b)
    distance = camelot_distance(a.get("camelot"), b.get("camelot"))
    grid_a, grid_b = a.get("downbeats") or [], b.get("downbeats") or []

    def result(name, bars, start, built=None, mode="off", in_cue=cue, **metrics):
        shift, left = key_match(a, b) if mode != "off" else (0, distance)
        built = built or copy.deepcopy(_macro(name))
        return dict(name=name, bars=bars, start=max(0.0, start), cue=in_cue, mode=mode, shift=shift, built=built,
                    metrics={"bpm_diff_pct": round(gap, 4), "camelot_dist": left, "energy_a": 0.5, "energy_b": 0.5,
                             "vocal_clash": 0.0, **metrics})

    if bar > end or dur_b - cue < 1.5 * bar:
        return result("no_transition", 0, end)
    edge_a, edge_b = _edge(a, False, cue, end), _edge(b, True, cue, dur_b)
    unknown = any(not m.get("bpm") or (m.get("isFallback") and not m.get("schemaVersion")) for m in (a, b))
    if unknown or edge_a is None or edge_b is None:
        # Nothing was heard yet. A short fade is right more often than any guess.
        return result("fade", 1, end - bar)

    pulse_b = edge_b.mean(cue, 8.0, "hit")
    lockable = gap <= SYNC_GAP and bool(grid_a and grid_b)
    pickup = max(0.0, (grid_b[bisect_left(grid_b, cue - 0.05)] - cue)) if grid_b and bisect_left(grid_b, cue - 0.05) < len(grid_b) else 0.0
    pickup = pickup if pickup < 1.2 * 240 / max(40, bpm_b) else 0.0
    limit = min(MAX_CUT_SEC, 0.10 * end)
    budget = min(MAX_OVERLAP_SEC, 0.35 * end, 0.35 * (dur_b - cue))
    sections = [x["time"] for x in a.get("phraseBoundaries") or [] if isinstance(x, dict) and "time" in x]

    @lru_cache(maxsize=None)
    def exits(seconds_a: float, offset: float) -> np.ndarray:
        """Starts that put the first beat of B (after `offset` source seconds of A) on a downbeat of A."""
        latest, earliest = end - seconds_a, max(2 * bar, end - seconds_a - limit)
        if latest <= earliest:
            return np.array([max(0.0, latest)])
        if not grid_a:
            return np.arange(latest, earliest, -bar / 2)
        i, j = bisect_left(grid_a, earliest + offset), bisect_right(grid_a, latest + offset + 0.35 * bar)
        found = np.array([t - offset for t in grid_a[i:j] if t >= offset])
        return found if found.size else np.array([latest])

    level_b = float(edge_b.mean(cue, 2 * bar, "presence"))
    voice_b = float(np.max(edge_b.mean(cue + np.array([0.0, 1.5]), 2.0, "voice")))
    fresh = dict(hit_b=float(edge_b.mean(cue, 2 * bar, "hit")), level_b=level_b, voice_b=voice_b,
                 bass_b=float(np.clip(edge_b.mean(cue, 2 * bar, "low") / edge_b.body_low, 0, 1)),
                 gap=gap, bpm=bpm_a, distance=distance)

    fit_cache: dict[tuple, dict[str, Any]] = {}

    def fits_at(moments: np.ndarray) -> dict[str, Any]:
        key = tuple(np.round(moments, 2))
        if key not in fit_cache:
            back = moments - 2 * bar
            power = np.stack([edge_a.at(back[:, None] + np.arange(0, 2 * bar, STEP), "power")[k].mean(axis=1) for k in range(3)])
            # Drums that stop and come back are a break, not the end of the song.
            returns = edge_a.at(moments[:, None] + np.arange(2 * bar, max(2 * bar + STEP, end - moments.min()), STEP), "hit").max(axis=1)
            here = dict(
                fresh, stays_a=np.maximum(edge_a.mean(moments, 2 * bar, "hit"), returns), hit_a=edge_a.mean(back, 2 * bar, "hit"), level_a=edge_a.mean(back, 2 * bar, "presence"),
                voice_a=edge_a.mean(back, 2 * bar, "voice"), bass_a=np.clip(power[0] / edge_a.body_low, 0, 1),
                bright_a=np.clip((_db(power[2] / np.maximum(1e-9, power[1])) + 20) / 14, 0, 1))
            fit_cache[key] = {**_fits(here), "hit_a": here["hit_a"]}
        return fit_cache[key]

    best = None
    for name, (lengths, locked, drop, styles) in RECIPES.items():
        if taste[0] not in styles or (locked and not lockable):
            continue
        # Lock the beats of a free move too when the tempos allow it. Drops keep A as it is.
        mode = "ramp" if lockable and drop is None and name not in ("fade", "slam") else "off"
        synced = mode == "ramp"
        shift, left = key_match(a, b) if synced else (0, distance)
        clash = {0: 0.0, 1: 0.1, 2: 0.3}.get(left, 1.0)
        for bars in lengths:
            seconds = transition_duration_sec(bars, bpm_a, bpm_b, mode)
            seconds_a = bars * bar
            if bars > 1 and max(seconds, seconds_a) > budget:
                continue
            seconds_b = seconds_a * bpm_a / matched_bpm if synced else seconds
            if drop is None:
                delay, offset = 0.0, pickup * (matched_bpm / bpm_a if synced else 1.0)
            else:
                delay = max(0.0, drop * seconds - pickup)
                offset = drop * seconds_a
            offset = offset if synced or drop is not None or pulse_b > 0.2 else 0.0
            starts = exits(round(seconds_a, 4), round(offset, 4))
            quick = drop is None and not synced and voice_b > 0.45 and name in ("fade", "slam", "echo_out", "wash_out", "dub_out")
            for attack in ((round(min(0.3, 0.45 / seconds), 3), -1.0) if quick else (-1.0,)):
                gains = _macro_gains(name, attack)
                loop = _macro(name)["loop_a_beats"] * bar / 4
                harm = _harm(edge_a, edge_b, gains, starts, seconds_a, seconds_b, seconds, delay, cue, end, synced, clash, loop, RINGS.get(name, 0))
                middle = starts + (0.5 if drop is None else drop) * seconds_a
                fits = fits_at(middle)
                fit = np.broadcast_to(fits[name], starts.shape)
                if name in HARD:
                    fit = np.where(np.maximum(fits["hit_a"], fresh["hit_b"]) < 0.25, -9.0, fit)
                # Hand over where the song itself turns the page.
                phrase = np.zeros(len(starts))
                if sections:
                    into = middle - np.array([max([s for s in sections if s <= m + 0.2], default=0.0) for m in middle])
                    phrase = 0.12 * (np.abs(into / bar / 4 - np.round(into / bar / 4)) > 0.08)
                # Two grooves running together are the point of a mix, not only a lack of trouble.
                together = 0.7 * np.minimum(fits["hit_a"], fresh["hit_b"]) if locked and synced else 0.0
                score = (harm + phrase - together + 25 * abs(gap) * synced * 0.06 + 0.1 * abs(shift)
                         + 8 * np.maximum(0, 0.15 - fit) - FIT_WEIGHT[taste] * fit - LUCK[taste] * _luck(from_id, to_id, name))
                k = int(np.argmin(score))
                if explain is not None:
                    explain.append((float(score[k]), name, bars, round(float(starts[k]), 2), round(float(harm[k]), 2), round(float(fit[k]), 2)))
                if best is None or score[k] < best[0]:
                    best = (float(score[k]), name, bars, float(starts[k]), mode, attack, seconds, delay, drop, middle[k])

    _, name, bars, start, mode, attack, seconds, delay, drop, middle = best
    built = copy.deepcopy(_macro(name) if attack < 0 else _shaped(name, attack))
    if drop is not None and pickup:
        # B starts early by its pickup, so its first beat still lands on the drop.
        opens = clamp(delay / seconds - 0.01, 0.0, 0.98)
        built["curves"].update(vol_b=[[0, 0], [opens, 0], [min(1.0, opens + 0.01), 1], [1, 1]])
        built["volume_preset"] = "custom"
    level_a = float(edge_a.mean(middle - 2 * bar, 2 * bar, "presence"))
    _shape(built, name, WET[taste], level_a, edge_b, fresh, cue, seconds)
    voices = float(edge_a.mean(start, seconds, "voice") * edge_b.mean(cue, max(1.0, seconds - delay), "voice")) if drop is None else 0.0
    return result(name, bars, start, built, mode, cue - delay if delay else cue,
                  energy_a=round(level_a, 3), energy_b=round(level_b, 3), vocal_clash=round(voices, 3))


def _shape(built: dict[str, Any], name: str, wet: float, level_a: float, edge_b: Edge, fresh: dict[str, float],
           cue: float, seconds: float) -> None:
    """Fit the effects and the filters of the chosen move to these two songs."""
    curves = built["curves"]
    sounds = ("impact", "swell", "snare_build", "noise_sweep", "downlifter")
    for slot in ("fx_a", "fx_b", "fx_a_2", "fx_b_2"):
        kind = built[slot]["type"]
        if kind == "none" or kind in ("vinyl_brake", "spinback", "roll_14", "roll_18", "roll_build", "radio", "gate_116"):
            continue
        # An echo of a whisper is a whisper; an added sound has to be held back by hand.
        amount = wet if kind not in sounds else wet * (0.55 + 0.45 * level_a)
        if kind != "impact":
            curves[slot] = [[t[0], round(t[1] * amount, 4), *t[2:]] for t in curves[slot]]
    if name == "handoff":
        # A bassless opening has nothing to hide, a heavy one stays thin until the kick of A is gone.
        weight = fresh["bass_b"]
        curves["b_low"] = [[t, round(0.5 - (0.5 - y) * weight, 3)] for t, y, *_ in curves["b_low"]]
        curves["filter_b"] = [[0, round(0.5 + 0.36 * weight, 3)], [0.45, 0.5], [1, 0.5]]
        built.update(eq_preset="custom", filter_preset="custom")
        if fresh["hit_b"] < 0.4 or wet < 0.7:
            built["fx_b"] = {"type": "none", "subdivision": 0.75}
        if wet < 0.7:
            built["fx_a"] = {"type": "none", "subdivision": 0.75}
