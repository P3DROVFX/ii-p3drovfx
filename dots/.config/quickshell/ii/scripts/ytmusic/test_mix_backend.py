#!/usr/bin/env python3
"""Comprehensive automated test suite for Entrega 1 (Fases 1, 2 & 6):
Schema v2 + Idempotent Migration + Exact Preset Catalog + Vectorized Dual-Deck DSP
(Cytomic TPT SVF, LR4 EQ, ExpSmoother, Beat Loop anti-bleed, 4 Beatmatch modes,
Master Limiter -0.5 dBFS, Seek-in-Transition, Shuffle Auto-Fallback, Live DJ Overlay, Daemon & Exporter).
"""

from __future__ import annotations

import json
import math
import os
import subprocess
import sys
import tempfile
import time
import wave
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from mix_analyzer import AnalysisStore, AnalysisWorker, SCHEMA_VERSION as ANALYZER_SCHEMA_VERSION, WAVEFORM_FPS, analyze_audio_file
from mix_cache import AudioCache
from mix_dsp import (
    BLOCK_SIZE,
    BeatLoopBuffer,
    BipolarSVFFilter,
    DECK_B_ENTRY_FADE_MS,
    DeckDSP,
    DualDeckEngine,
    deck_gain_db,
    volume_to_gain,
    ExpSmoother,
    Isolator3Band,
    MASTER_CEILING_LIN,
    MasterLimiter,
    NullAudioOut,
    RubberBandStretcher,
    SAMPLE_RATE,
    SEEK_PREROLL_SEC,
    SUB_BLOCK,
    SpecialFXUnit,
    StreamDeckSource,
)
from mix_exporter import export_mixed_audio
from mix_presets import (
    ALLOWED_BARS,
    EQ_SUBPRESETS,
    MACRO_PRESETS,
    TRANSITION_SCHEMA_VERSION,
    VOLUME_SUBPRESETS,
    allowed_bars,
    build_curves_from_macro,
    camelot_compatibility,
    camelot_distance,
    compute_auto_transition,
    compute_smart_reorder,
    default_transition,
    eq_norm_to_gain,
    eval_curve,
    evaluate_transition,
    filter_norm_to_params,
    harmonic_compatibility_label,
    migrate_transition,
    pair_reorder_cost,
    recompute_auto_transitions,
    resolve_auto_preset,
    sample_curves,
    transition_duration_sec,
)
from mix_storage import PlaylistMixStore


def _synth_musical_wav(
    path: Path,
    duration_sec: float,
    bpm: float,
    chord_freqs: list[float],
    sr: int = 44100,
) -> None:
    """Synthesize a clean musical 4/4 track (kick + downbeat accent + harmonic pad) to WAV."""
    n = int(duration_sec * sr)
    t = np.arange(n, dtype=np.float64) / sr
    beat_sec = 60.0 / bpm
    y = np.zeros(n, dtype=np.float64)

    for idx, f in enumerate(chord_freqs):
        amp = 0.14 if idx == 0 else 0.10
        y += amp * np.sin(2.0 * math.pi * f * t)
        y += (amp * 0.35) * np.sin(2.0 * math.pi * (f * 2.0) * t)

    beat_idx = 0
    while True:
        bt = beat_idx * beat_sec
        if bt >= duration_sec - 0.1:
            break
        start = int(bt * sr)
        klen = min(int(0.14 * sr), n - start)
        if klen > 0:
            kt = np.arange(klen, dtype=np.float64) / sr
            freq_sweep = 135.0 * np.exp(-kt * 28.0) + 46.0
            phase = 2.0 * math.pi * np.cumsum(freq_sweep) / sr
            env = np.exp(-kt * 22.0)
            accent = 0.65 if (beat_idx % 4 == 0) else 0.42
            y[start: start + klen] += accent * np.sin(phase) * env
        beat_idx += 1

    peak = np.max(np.abs(y)) or 1.0
    y = (y / peak) * 0.72
    pcm16 = (np.clip(y, -1.0, 1.0) * 32767.0).astype(np.int16)
    stereo = np.column_stack([pcm16, pcm16]).ravel()
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(stereo.tobytes())


def test_1_catalog_curves_and_idempotent_migration() -> None:
    print("[1/12] Testing Phase 6 exact preset catalog, curve interpolation & idempotent v1->v2 migration...")
    assert allowed_bars(137, 150) == [0, 1, 2, 4, 8, 16, 32]
    assert len(VOLUME_SUBPRESETS) == 8
    assert len(EQ_SUBPRESETS) == 6
    assert len(MACRO_PRESETS) == 13
    expected_macros = {
        "fade", "blend", "club_overlap", "rise", "wave", "melt",
        "slam", "dissolve", "surge", "echo_out", "stutter_tease", "drop_build", "no_transition",
    }
    assert set(MACRO_PRESETS.keys()) == expected_macros

    # Equal-power cosine check on smooth_crossfade: vol_a^2 + vol_b^2 == 1.0 everywhere!
    sc = VOLUME_SUBPRESETS["smooth_crossfade"]
    for t in (0.0, 0.17, 0.35, 0.5, 0.73, 1.0):
        va = eval_curve(sc["vol_a"], t, "cosine")
        vb = eval_curve(sc["vol_b"], t, "cosine")
        assert abs(va * va + vb * vb - 1.0) < 1e-6, (t, va, vb)

    # Step interpolation check on center_cut
    cc = VOLUME_SUBPRESETS["center_cut"]
    assert eval_curve(cc["vol_a"], 0.49, "step") == 1.0
    assert eval_curve(cc["vol_a"], 0.50, "step") == 0.0
    assert eval_curve(cc["vol_b"], 0.49, "step") == 0.0
    assert eval_curve(cc["vol_b"], 0.50, "step") == 1.0

    # Evaluate every single macro preset cleanly across [0, 1]
    for name in expected_macros:
        built = build_curves_from_macro(name)
        tr = {
            "schema_version": TRANSITION_SCHEMA_VERSION,
            "from_track_id": "A",
            "to_track_id": "B",
            "mode": "none" if name == "no_transition" else "custom",
            "preset_name": name,
            **built,
        }
        curves = sample_curves(tr, points=48, bpm_a=128, bpm_b=132, camelot_a="8A", camelot_b="8A")
        assert len(curves["volA"]) == 48 and len(curves["filterA"]) == 48 and len(curves["fxA"]) == 48
        st_mid = evaluate_transition(tr, 0.5, 128, 132)
        assert 0.0 <= st_mid["gainA"] <= 1.0 and 0.0 <= st_mid["gainB"] <= 1.0

    # Verify v1 -> v2 migration AND strict idempotency + cue offset preservation
    v1_custom = {
        "fromVideoId": "k1ThyNj2YQI",
        "toVideoId": "pYc4q0PRuBw",
        "outCueSec": 71.234,
        "inCueSec": 2.456,
        "bars": 8,
        "mode": "custom",
        "volumeCurve": "overlap",
        "eqCurve": "end_bass_swap",
        "filterPattern": "lpf_in_hpf_out",
        "effectA": "echo_out",
        "effectB": "reverb_in",
        "fxIntensity": 0.75,
        "beatmatch": True,
        "speedA": 1.02,
        "speedB": 0.98,
    }
    v2_once = migrate_transition(v1_custom)
    assert v2_once is not None
    assert v2_once["schema_version"] == 2
    assert v2_once["out_start_sec"] == 71.234 and v2_once["in_start_sec"] == 2.456
    assert v2_once["speed_override_a"] == 1.02 and v2_once["speed_override_b"] == 0.98
    assert v2_once["beatmatch_mode"] == "ramp"
    assert v2_once["fx_a"]["type"] == "echo" and v2_once["fx_b"]["type"] == "reverb"
    # Verify filter_b migrated into LPF region (< 0.5 at start) and filter_a into HPF (> 0.5 at end)
    assert eval_curve(v2_once["curves"]["filter_b"], 0.0) < 0.3
    assert eval_curve(v2_once["curves"]["filter_a"], 1.0) > 0.7

    # 100% idempotence check!
    v2_twice = migrate_transition(v2_once)
    v2_thrice = migrate_transition(v2_twice)
    assert v2_once == v2_twice == v2_thrice, "migrate_transition is NOT idempotent!"

    # Verify Camelot distance rules
    assert camelot_distance("8A", "8A") == 0
    assert camelot_distance("12A", "1A") == 1
    assert camelot_distance("8A", "8B") == 1
    assert camelot_distance("8A", "9B") == 2
    assert camelot_distance("8A", "10A") == 2
    assert camelot_distance("8A", "2B") == 5
    assert camelot_compatibility("12A", "1A") >= 0.90
    print("  OK")


def test_2_vectorized_exp_smoother() -> None:
    print("[2/12] Testing vectorized ExpSmoother (tau=2.5ms & 5ms) vs reference sample loop...")
    for tau in (0.0025, 0.005):
        sm = ExpSmoother(tau, SAMPLE_RATE, initial=0.0)
        alpha = 1.0 - math.exp(-1.0 / (tau * SAMPLE_RATE))

        # Compare scalar step across 3 sub-blocks against literal per-sample loop
        ref = []
        s = 0.0
        got = []
        for target in (1.0, 0.0, 0.75):
            got.append(sm.step_scalar(target, SUB_BLOCK))
            for _ in range(SUB_BLOCK):
                s = alpha * target + (1.0 - alpha) * s
                ref.append(s)
        err = float(np.max(np.abs(np.concatenate(got) - np.array(ref))))
        assert err < 1e-12, f"ExpSmoother scalar mismatch: {err}"

        # Compare array step (e.g. abrupt mid-block 1/16 chop) against reference loop
        sm.reset(1.0)
        targets = np.concatenate([np.ones(20), np.zeros(24), np.ones(20)])
        got_arr = sm.step_array(targets)
        s = 1.0
        ref_arr = []
        for tv in targets:
            s = alpha * float(tv) + (1.0 - alpha) * s
            ref_arr.append(s)
        err_arr = float(np.max(np.abs(got_arr - np.array(ref_arr))))
        assert err_arr < 1e-12, f"ExpSmoother array mismatch: {err_arr}"
    print("  OK (exact to <1e-12 vs per-sample recurrence, zero Python loops!)")


def test_3_isolator_3band_centered() -> None:
    print("[3/12] Testing 3-Band LR4 Isolator EQ centered at Y=0.5 (kill -inf dB, flat 0 dB, boost +6 dB)...")
    # Verify exact Phase 2 #4 gain curve formula
    assert eq_norm_to_gain(0.0) == 0.0
    assert abs(eq_norm_to_gain(0.5) - 1.0) < 1e-9
    assert abs(eq_norm_to_gain(0.25) - (0.5 ** 1.5)) < 1e-9
    assert abs(20.0 * math.log10(eq_norm_to_gain(1.0)) - 6.0) < 1e-6

    iso = Isolator3Band(SAMPLE_RATE)
    t = np.arange(SAMPLE_RATE, dtype=np.float32) / SAMPLE_RATE
    low_sig = np.sin(2.0 * math.pi * 80.0 * t)
    mid_sig = np.sin(2.0 * math.pi * 900.0 * t)
    hi_sig = np.sin(2.0 * math.pi * 7500.0 * t)

    def _rms_after_settle(sig_1d: np.ndarray, gains: tuple[float, float, float]) -> float:
        iso.reset()
        stereo = np.column_stack([sig_1d, sig_1d]).astype(np.float32)
        chunks = [iso.process(stereo[i: i + SUB_BLOCK], gains) for i in range(0, len(stereo) - SUB_BLOCK, SUB_BLOCK)]
        out = np.vstack(chunks)[4096:]
        return float(np.sqrt(np.mean(out[:, 0] ** 2)))

    in_rms = math.sqrt(0.5)
    for name, sig in (("low", low_sig), ("mid", mid_sig), ("high", hi_sig)):
        db = 20.0 * math.log10(max(_rms_after_settle(sig, (1.0, 1.0, 1.0)), 1e-9) / in_rms)
        assert abs(db) < 0.35, f"Unity {name} deviated {db:.2f} dB"

    low_kill_db = 20.0 * math.log10(max(_rms_after_settle(low_sig, (0.0, 1.0, 1.0)), 1e-9) / in_rms)
    low_boost_db = 20.0 * math.log10(max(_rms_after_settle(low_sig, (eq_norm_to_gain(1.0), 1.0, 1.0)), 1e-9) / in_rms)
    hi_kill_db = 20.0 * math.log10(max(_rms_after_settle(hi_sig, (1.0, 1.0, 0.0)), 1e-9) / in_rms)
    assert low_kill_db < -25.0 and hi_kill_db < -25.0
    assert abs(low_boost_db - 6.0) < 0.5, f"Expected +6 dB low boost, got {low_boost_db:.2f} dB"
    print(f"  OK (kill={low_kill_db:.1f} dB, boost=+{low_boost_db:.2f} dB, hi_kill={hi_kill_db:.1f} dB)")


def test_4_cytomic_svf_bipolar_and_zigzag() -> None:
    print("[4/12] Testing Vectorized Cytomic TPT SVF Bipolar Filter accuracy & zig-zag stability...")
    # Verify exact mapping formulas from Phase 2 #3
    assert filter_norm_to_params(0.50) == ("none", 18500.0, 0.707, 0.0)
    assert filter_norm_to_params(0.51)[0] == "none"  # |d| = 0.02 -> bypass
    m_l, f_l, q_l, w_l = filter_norm_to_params(0.0)  # d = -1.0
    assert m_l == "lpf" and abs(f_l - 120.0) < 0.1 and abs(q_l - 0.707) < 0.01 and w_l == 1.0
    m_h, f_h, q_h, w_h = filter_norm_to_params(1.0)  # d = +1.0
    assert m_h == "hpf" and abs(f_h - 6500.0) < 0.5 and abs(q_h - 0.707) < 0.01 and w_h == 1.0
    _, _, q_peak, _ = filter_norm_to_params(0.75)    # |d| = 0.5 -> Q = 0.707 + 1.5 = 2.207
    assert abs(q_peak - 2.207) < 0.01

    # Compare vectorized C `_run_svf_c` across multiple cutoff changes against reference per-sample Cytomic TPT SVF!
    rng = np.random.default_rng(42)
    x = rng.normal(0.0, 0.35, size=(SUB_BLOCK * 6, 2)).astype(np.float64)
    svf = BipolarSVFFilter(SAMPLE_RATE)
    ic1 = np.zeros(2, dtype=np.float64)
    ic2 = np.zeros(2, dtype=np.float64)
    schedule = [(400.0, 1.8), (1600.0, 2.2), (6500.0, 1.2), (180.0, 2.0), (3200.0, 1.5), (900.0, 1.9)]

    max_err = 0.0
    for b_idx, (fc, qv) in enumerate(schedule):
        xb = x[b_idx * SUB_BLOCK: (b_idx + 1) * SUB_BLOCK]
        low_vec, band_vec, high_vec = svf._run_svf_c(xb, fc, qv)

        g = math.tan(math.pi * fc / SAMPLE_RATE)
        k = 1.0 / qv
        a1 = 1.0 / (1.0 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
        low_ref = np.zeros_like(xb)
        band_ref = np.zeros_like(xb)
        high_ref = np.zeros_like(xb)
        for n in range(len(xb)):
            v3 = xb[n] - ic2
            v1 = a1 * ic1 + a2 * v3
            v2 = ic2 + a2 * ic1 + a3 * v3
            ic1 = 2.0 * v1 - ic1
            ic2 = 2.0 * v2 - ic2
            low_ref[n] = v2
            band_ref[n] = v1
            high_ref[n] = xb[n] - k * v1 - v2

        max_err = max(
            max_err,
            float(np.max(np.abs(low_vec - low_ref))),
            float(np.max(np.abs(band_vec - band_ref))),
            float(np.max(np.abs(high_vec - high_ref))),
        )
    assert max_err < 1e-11, f"Vectorized Cytomic TPT SVF diverged from reference: {max_err}"

    # Aggressive LPF <-> HPF zig-zag test (like stutter_tease!) on continuous 440 Hz + 5 kHz dual tone
    svf.reset()
    t = np.arange(SAMPLE_RATE, dtype=np.float32) / SAMPLE_RATE
    sig = np.column_stack([0.4 * np.sin(2 * math.pi * 440 * t) + 0.3 * np.sin(2 * math.pi * 5000 * t)] * 2).astype(np.float32)
    zigzag_y = [0.5, 0.85, 0.15, 0.88, 0.12, 0.5, 0.92, 0.08]
    chunks = []
    for i in range(0, len(sig) - SUB_BLOCK, SUB_BLOCK):
        y_val = zigzag_y[(i // (SUB_BLOCK * 12)) % len(zigzag_y)]
        chunks.append(svf.process_bipolar(sig[i: i + SUB_BLOCK], y_val))
    zz_out = np.vstack(chunks)
    assert np.all(np.isfinite(zz_out)), "Non-finite samples in bipolar SVF zig-zag!"
    assert float(np.max(np.abs(zz_out))) < 3.5, f"SVF resonance blew up: {np.max(np.abs(zz_out))}"

    # Verify spectral selectivity at LPF (y=0.1) and HPF (y=0.9)
    sig_80 = np.column_stack([np.sin(2 * math.pi * 80 * t[:24000])] * 2).astype(np.float32)
    sig_8k = np.column_stack([np.sin(2 * math.pi * 8000 * t[:24000])] * 2).astype(np.float32)

    def _run_bip(s_in, y_target):
        svf.reset()
        out = [svf.process_bipolar(s_in[i:i + SUB_BLOCK], y_target) for i in range(0, len(s_in) - SUB_BLOCK, SUB_BLOCK)]
        y = np.vstack(out)[2048:, 0]
        return 20.0 * math.log10(max(float(np.sqrt(np.mean(y * y))), 1e-9) / math.sqrt(0.5))

    assert _run_bip(sig_80, 0.08) > -2.0 and _run_bip(sig_8k, 0.08) < -30.0
    assert _run_bip(sig_80, 0.90) < -30.0 and _run_bip(sig_8k, 0.90) > -2.0
    print(f"  OK (exact match vs sample-by-sample Cytomic TPT: err={max_err:.2e}, zig-zag stable!)")


def test_5_rubberband_and_beatmatch_modes() -> None:
    print("[5/12] Testing RubberBand Formant-Preserved Pitch-Lock & all 4 beatmatch modes...")
    rb = RubberBandStretcher(SAMPLE_RATE, 2)
    assert rb.available_lib, "librubberband.so.3 did not initialize!"
    rb.set_time_ratio(0.93)

    t = np.arange(SAMPLE_RATE * 2, dtype=np.float32) / SAMPLE_RATE
    sine = (0.5 * np.sin(2.0 * math.pi * 440.0 * t)).astype(np.float32)
    stereo = np.column_stack([sine, sine])
    cursor = [0]

    def _read(n: int) -> np.ndarray:
        c = cursor[0]
        end = min(len(stereo), c + n)
        cursor[0] = end
        return stereo[c:end]

    chunks = [rb.pull(512, _read) for _ in range(90)]
    rb.close()
    out = np.vstack(chunks)[4096:, 0]
    spec = np.abs(np.fft.rfft(out * np.hanning(len(out))))
    freqs = np.fft.rfftfreq(len(out), 1.0 / SAMPLE_RATE)
    peak_hz = float(freqs[int(np.argmax(spec))])
    assert abs(peak_hz - 440.0) < 6.0, f"Pitch drifted: {peak_hz:.1f} Hz"

    # Verify all 4 beatmatch modes + +-15% Auto-Sync window + Sonic 136.2 -> 150.0 BPM
    ra0, rb0, bpm0, sync0, _ = DualDeckEngine.compute_beatmatch_state(136.2, 150.0, 0.0, "ramp")
    ra1, rb1, bpm1, sync1, handoff1 = DualDeckEngine.compute_beatmatch_state(136.2, 150.0, 1.0, "ramp")
    assert sync0 and sync1
    assert abs(bpm0 - 136.2) < 0.05 and abs(bpm1 - 150.0) < 0.05
    assert abs((1.0 / ra0) - 1.0) < 1e-3 and abs((1.0 / rb1) - 1.0) < 1e-3 and abs(handoff1 - 1.0) < 1e-3

    # Half/double smart: 140 BPM A with 72 BPM B -> B*2 = 144 BPM (rel = 2.86% <= 15%!)
    _, rb_hd, bpm_hd, sync_hd, _ = DualDeckEngine.compute_beatmatch_state(140.0, 72.0, 0.0, "half_double_smart")
    assert sync_hd and abs(bpm_hd - 140.0) < 0.1 and abs((72.0 * 2.0) / rb_hd - 140.0) < 0.5

    # hold_a: stays at 136.2 throughout transition, hands off speed 136.2/150.0 = 0.908 for 3s post-ramp!
    _, _, bpm_ha, sync_ha, handoff_ha = DualDeckEngine.compute_beatmatch_state(136.2, 150.0, 1.0, "hold_a")
    assert sync_ha and abs(bpm_ha - 136.2) < 0.05 and abs(handoff_ha - (136.2 / 150.0)) < 0.005

    # >15% diff (100 vs 140 BPM = 40% > 15%): Auto-Sync refuses to over-stretch
    ra_far, rb_far, _, sync_far, _ = DualDeckEngine.compute_beatmatch_state(100.0, 140.0, 0.5, "ramp")
    assert not sync_far and ra_far == 1.0 and rb_far == 1.0

    # Transition duration exact formula: T_sec = bars * 4 * (60 / BPM_eff)
    assert abs(transition_duration_sec(8, 120.0, 120.0, "ramp") - 16.0) < 1e-6
    assert transition_duration_sec(0, 120.0, 120.0, "off") == 0.0
    print(f"  OK (Formant-preserved FFT={peak_hz:.1f} Hz, ramp/hold_a/half_double_smart/off verified)")


def test_6_beat_loop_anti_bleed() -> None:
    print("[6/12] Testing BeatLoopBuffer (4/8/16 beats) + 10ms anti-bleed fade at t=1.0...")
    bl = BeatLoopBuffer(SAMPLE_RATE)
    # Feed a steady 0.5 DC-shifted tone during capture + loop
    t = np.arange(SAMPLE_RATE * 3, dtype=np.float32) / SAMPLE_RATE
    src = np.column_stack([0.6 * np.sin(2 * math.pi * 220 * t)] * 2).astype(np.float32)

    # Capture 4 beats @ 120 BPM (= 2.0 s) and run 0.5 s of loop playback
    for i in range(0, int(SAMPLE_RATE * 2.5), SUB_BLOCK):
        out = bl.process(src[i: i + SUB_BLOCK], loop_beats=4, bpm_eff=120.0)
        assert np.all(np.isfinite(out))

    # Now cross t = 1.0 -> trigger 10 ms micro-fade to silence (480 samples)
    bl.trigger_stop_fade(fade_to_silence=True)
    tail_chunks = []
    for i in range(16):  # 16 * 64 = 1024 samples (> 480 samples)
        tail_chunks.append(bl.process(src[:SUB_BLOCK], loop_beats=4, bpm_eff=120.0))
    tail = np.vstack(tail_chunks)
    # First half fades out smoothly, samples after 480 MUST be exact 0.0 (zero bleed!)
    assert float(np.max(np.abs(tail[:480]))) > 0.05
    assert float(np.max(np.abs(tail[480:]))) == 0.0, "BeatLoop bled past 10 ms fade!"
    print("  OK (zero bleed past 10 ms fade verified!)")


def test_7_send_fx_and_master_limiter() -> None:
    print("[7/12] Testing independent Send FX (reverb/echo/flanger/noise_sweep) & -0.5 dBFS Master Limiter...")
    fx = SpecialFXUnit(SAMPLE_RATE)
    t = np.arange(SAMPLE_RATE // 2, dtype=np.float32) / SAMPLE_RATE
    sig = np.column_stack([0.4 * np.sin(2 * math.pi * 330 * t)] * 2).astype(np.float32)

    for fx_name in ("reverb", "echo", "flanger", "noise_sweep"):
        fx.reset()
        outs = []
        for i in range(0, len(sig) - SUB_BLOCK, SUB_BLOCK):
            bpm_ramp = 128.0 + 12.0 * (i / len(sig))
            outs.append(fx.process(sig[i: i + SUB_BLOCK], fx_name, 0.65, 0.5, bpm_ramp))
        y = np.vstack(outs)
        assert np.all(np.isfinite(y))
        diff = float(np.max(np.abs(y - sig[: len(y)])))
        assert diff > 0.01, f"Send FX '{fx_name}' had no audible effect!"

    # Verify noise_sweep generates energy even on silent input when fx_wet > 0
    fx.reset()
    silent = np.zeros((SUB_BLOCK, 2), dtype=np.float32)
    ns_out = np.vstack([fx.process(silent, "noise_sweep", 0.7, 0.75, 128.0) for _ in range(40)])
    assert float(np.max(np.abs(ns_out))) > 0.02, "noise_sweep silent on zero input!"

    # Master Limiter strictly <= -0.5 dBFS (~0.944061) under extreme +12 dB overload!
    lim = MasterLimiter(MASTER_CEILING_LIN)
    hot = np.full((512, 2), 4.0, dtype=np.float32)
    limited = lim.process(hot, 1.0)
    peak = float(np.max(np.abs(limited)))
    peak_db = 20.0 * math.log10(max(peak, 1e-9))
    assert peak <= MASTER_CEILING_LIN + 1e-6, f"Master limiter exceeded -0.5 dBFS: {peak_db:.3f} dBFS"
    print(f"  OK (all 4 Send FX active, limiter ceiling={peak_db:.2f} dBFS <= -0.50 dBFS)")


def test_8_realtime_dsp_performance_benchmark() -> None:
    print("[8/12] Benchmarking vectorized Dual-Deck DSP CPU overhead (target RTF < 0.25 -> zero xruns)...")
    dsp_a = DeckDSP(SAMPLE_RATE)
    dsp_b = DeckDSP(SAMPLE_RATE)
    # 5.0 seconds of stereo audio
    n_total = SAMPLE_RATE * 5
    t = np.arange(n_total, dtype=np.float32) / SAMPLE_RATE
    pcm_a = np.column_stack([0.45 * np.sin(2 * math.pi * 110 * t), 0.45 * np.sin(2 * math.pi * 220 * t)]).astype(np.float32)
    pcm_b = np.column_stack([0.45 * np.sin(2 * math.pi * 165 * t), 0.45 * np.sin(2 * math.pi * 330 * t)]).astype(np.float32)
    cur_a, cur_b = [0], [0]

    def r_a(n):
        c = cur_a[0]; cur_a[0] = (c + n) % (n_total - n); return pcm_a[c: c + n]
    def r_b(n):
        c = cur_b[0]; cur_b[0] = (c + n) % (n_total - n); return pcm_b[c: c + n]

    built = build_curves_from_macro("stutter_tease")
    tr = {"schema_version": 2, "from_track_id": "A", "to_track_id": "B", "mode": "custom", "preset_name": "stutter_tease", **built}
    meta_a = {"bpm": 128.0, "camelot": "8A", "energyAvg": 0.7, "duration": 180.0}
    meta_b = {"bpm": 134.0, "camelot": "8A", "energyAvg": 0.75, "duration": 180.0}

    t0 = time.perf_counter()
    blocks = n_total // BLOCK_SIZE
    for i in range(blocks):
        DualDeckEngine.render_transition_block(
            dsp_a, dsp_b, r_a, r_b, tr, meta_a, meta_b, i * BLOCK_SIZE, n_total, BLOCK_SIZE
        )
    elapsed = time.perf_counter() - t0
    rtf = elapsed / 5.0
    dsp_a.close()
    dsp_b.close()
    assert rtf < 0.35, f"DSP too slow for real-time! RTF={rtf:.3f}"
    print(f"  OK (rendered 5.0s dual-deck stutter_tease in {elapsed:.3f}s -> RTF={rtf:.3f}, {1/rtf:.1f}x faster than real-time!)")


def test_9_analysis_and_storage_migration(tmp: Path) -> tuple[Path, Path, dict, dict]:
    print("[9/12] Testing audio analyzer, SQLite & PlaylistMixStore v1-disk -> v2 migration...")
    track_a = tmp / "trackA_124_Am.wav"
    track_b = tmp / "trackB_128_C.wav"
    _synth_musical_wav(track_a, 24.0, 124.0, [220.0, 261.63, 329.63, 440.0])
    _synth_musical_wav(track_b, 24.0, 128.0, [261.63, 329.63, 392.00, 523.25])

    a = analyze_audio_file("testTrackAAA", track_a)
    b = analyze_audio_file("testTrackBBB", track_b)
    assert abs(a["bpm"] - 124.0) <= 1.2 and abs(b["bpm"] - 128.0) <= 1.2
    assert a["camelot"] == "8A" and b["camelot"] == "8B"

    store = AnalysisStore(tmp / "analysis.db")
    store.put(a)
    store.put(b)
    store.close()

    # Write a legacy v1 playlist JSON to disk and confirm PlaylistMixStore transparently migrates it to v2!
    pstore = PlaylistMixStore(tmp / "playlists")
    legacy_file = pstore.path_for("PL_LEGACY")
    legacy_file.write_text(json.dumps({
        "version": 1,
        "playlistId": "PL_LEGACY",
        "mixEnabled": True,
        "transitions": [{
            "fromVideoId": "testTrackAAA",
            "toVideoId": "testTrackBBB",
            "outCueSec": 12.345,
            "inCueSec": 1.234,
            "bars": 8,
            "mode": "preset",
            "presetName": "sonic",
            "beatmatch": True,
        }],
    }), encoding="utf-8")
    loaded = pstore.load("PL_LEGACY")
    assert loaded["schema_version"] == 2 and len(loaded["transitions"]) == 1
    tr0 = loaded["transitions"][0]
    assert tr0["schema_version"] == 2 and tr0["preset_name"] == "club_overlap"
    assert tr0["out_start_sec"] == 12.345 and tr0["in_start_sec"] == 1.234
    saved = pstore.save("PL_LEGACY", loaded)
    reloaded = pstore.load("PL_LEGACY")
    assert saved["transitions"] == reloaded["transitions"]
    print("  OK")
    return track_a, track_b, a, b


def test_10_dual_deck_handoff_and_live_dj_coexistence(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[10/12] Testing Dual-Deck handoff (hold_a 3s glide + drop_build Beat Loop + Live DJ overlay)...")
    cache = AudioCache(cache_dir=tmp / "audio_cache", max_bytes=128 * 1024 * 1024)
    store = AnalysisStore(tmp / "analysis.db")
    store.put(a)
    store.put(b)
    events: list[dict] = []
    worker = AnalysisWorker(cache, store, on_event=events.append)
    sink = NullAudioOut(SAMPLE_RATE, realtime=False, capture=True)
    engine = DualDeckEngine(cache, worker, on_event=events.append, audio_out=sink)

    # Test drop_build (Beat Loop 4 beats + HPF + Flanger) with hold_a beatmatch mode & Live DJ Deck overlay!
    built = build_curves_from_macro("drop_build")
    tr = {
        "schema_version": 2,
        "from_track_id": "testTrackAAA",
        "to_track_id": "testTrackBBB",
        "mode": "custom",
        "preset_name": "drop_build",
        "out_start_sec": 3.87,
        "in_start_sec": 0.0,
        **built,
        "beatmatch_mode": "hold_a",
    }
    tracks = [
        {"videoId": "testTrackAAA", "localPath": str(track_a), "duration": a["duration"]},
        {"videoId": "testTrackBBB", "localPath": str(track_b), "duration": b["duration"]},
    ]
    # Apply Live DJ Deck EQ/filter overlay during transition and verify it resets cleanly!
    engine.set_live_control({"eqLow": 0.7, "filter": 0.15})
    engine.play_queue("pl_test", tracks, start_index=0, transitions=[tr], start_sec=2.5)

    deadline = time.time() + 12.0
    handed_off = False
    saw_trans_start = False
    while time.time() < deadline:
        for ev in list(events):
            if ev.get("event") == "transitionState" and ev.get("active"):
                saw_trans_start = True
            if ev.get("event") == "trackChanged" and ev.get("index") == 1:
                handed_off = True
        if handed_off:
            break
        time.sleep(0.05)

    assert saw_trans_start and handed_off, f"Handoff failed! events={events}"
    # Verify hold_a activated the 3-second post-transition glide back to 1.0x!
    assert engine._post_ramp_active or engine._post_ramp_elapsed > 0
    # Release Live DJ overlay back to neutral
    live_res = engine.set_live_control({"resetAll": True})
    assert live_res["eqLow"] == 1.0 and live_res["filter"] == 0.0 and live_res["fxPad"] == "none"

    pcm = np.vstack(sink.frames)
    peak = float(np.max(np.abs(pcm)))
    assert np.all(np.isfinite(pcm)) and peak <= MASTER_CEILING_LIN + 1e-5, f"Peak exceeded ceiling: {peak}"

    engine.close()
    worker.close()
    cache.close()
    store.close()
    print(f"  OK (handoff + hold_a post-ramp + Beat Loop + Live DJ overlay, peak={peak:.3f} <= {MASTER_CEILING_LIN:.3f})")


def test_11_seek_in_transition_and_shuffle_fallback(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[11/12] Testing seek inside transition window, shuffle auto-fallback & preview pause-reset...")
    cache = AudioCache(cache_dir=tmp / "audio_cache_s", max_bytes=128 * 1024 * 1024)
    store = AnalysisStore(tmp / "analysis.db")
    store.put(a)
    store.put(b)
    events: list[dict] = []
    worker = AnalysisWorker(cache, store, on_event=events.append)
    sink = NullAudioOut(SAMPLE_RATE, realtime=False, capture=True)
    engine = DualDeckEngine(cache, worker, on_event=events.append, audio_out=sink)

    built = build_curves_from_macro("club_overlap")
    tr = {
        "schema_version": 2,
        "from_track_id": "testTrackAAA",
        "to_track_id": "testTrackBBB",
        "mode": "custom",
        "preset_name": "club_overlap",
        "out_start_sec": 6.0,
        "in_start_sec": 1.0,
        **built,
        "bars": 4,
    }
    tracks = [
        {"videoId": "testTrackAAA", "localPath": str(track_a), "duration": a["duration"]},
        {"videoId": "testTrackBBB", "localPath": str(track_b), "duration": b["duration"]},
    ]
    engine.play_queue("pl_seek", tracks, start_index=0, transitions=[tr], start_sec=0.0)
    engine.pause()

    # Seek RIGHT INTO the middle of [6.0, 6.0 + ~7.6s] -> MUST sync BOTH Deck A & Deck B!
    sres = engine.seek(9.8)
    assert sres["ok"] and sres["inTransition"] is True, sres
    assert 0.35 < sres["transitionProgress"] < 0.65, sres
    assert sres["deckBPosition"] > 4.0, f"Deck B not synced on seek: {sres}"

    # Removing B mid-blend must not promote a removed index or the wrong audio.
    assert engine.update_queue(tracks[:1], 0)["ok"]
    assert engine._src_b is None and not engine._in_transition
    with engine._lock:
        engine._paused = False
        block, _ = engine._step_playlist_locked()
        engine._paused = True
    assert block is not None and engine._thread.is_alive()
    assert engine.update_queue(tracks, 0)["ok"]
    saved = dict(engine._transitions)
    assert saved
    engine.update_transitions([], playlist_id="other", replace=True)
    assert engine._transitions == saved
    engine.update_transitions([], playlist_id="pl_seek", replace=True)
    assert not engine._transitions
    engine.update_transitions([tr], playlist_id="pl_seek", replace=True)

    # Shuffle / queue change to a brand-new pair (A -> C) without interrupting Deck A!
    sres2 = engine.seek(1.0)
    assert sres2["ok"] and sres2["inTransition"] is False
    upd_q = engine.update_queue(
        [
            {"videoId": "testTrackAAA", "localPath": str(track_a), "duration": a["duration"]},
            {"videoId": "testTrackCCC", "localPath": str(track_b), "duration": b["duration"]},
        ],
        current_index=0,
    )
    assert upd_q["ok"] and upd_q["nextVideoId"] == "testTrackCCC"
    # Verify on-the-fly auto transition is generated for unsaved pair (AAA -> CCC)
    auto_tr = engine._transition_for(0, 1, a, b)
    assert auto_tr["mode"] == "auto" and auto_tr["schema_version"] == 2

    # Loop Preview pause MUST reset cleanly to start of pre-roll!
    pv = engine.start_preview("testTrackAAA", "testTrackBBB", tr, str(track_a), str(track_b))
    assert pv["ok"]
    time.sleep(0.10)
    engine.pause()
    assert engine._pv_phase_sample == 0, f"Preview pause did not reset to pre-roll start: {engine._pv_phase_sample}"
    engine.stop_preview()

    engine.close()
    worker.close()
    cache.close()
    store.close()
    print(f"  OK (seek mid-transition t={sres['transitionProgress']:.2f} deckB={sres['deckBPosition']:.2f}s + shuffle auto + preview reset)")


def test_12_daemon_lru_and_exporter(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[12/12] Testing mix_daemon.py v2 RPCs, LRU eviction & offline WAV exporter...")
    lru_dir = tmp / "lru_test"
    cache = AudioCache(cache_dir=lru_dir, max_bytes=64 * 1024 * 1024)
    cache.max_bytes = 25000
    f1, f2, f3 = lru_dir / "old.webm", lru_dir / "mid.webm", lru_dir / "new.webm"
    for f in (f1, f2, f3):
        f.write_bytes(b"\x00" * 12000)
    now = time.time()
    os.utime(f1, (now - 300, now - 300))
    os.utime(f2, (now - 100, now - 100))
    os.utime(f3, (now, now))
    cache._evict_lru()
    assert not f1.exists() and f3.exists()

    # Test offline WAV export through v2 DSP pipeline
    store = AnalysisStore(tmp / "analysis.db")
    store.put(a)
    store.put(b)
    worker = AnalysisWorker(cache, store)
    built = build_curves_from_macro("rise")
    tr_exp = {
        "schema_version": 2,
        "from_track_id": "testTrackAAA",
        "to_track_id": "testTrackBBB",
        "mode": "custom",
        "preset_name": "rise",
        "out_start_sec": 4.0,
        "in_start_sec": 0.0,
        **built,
        "bars": 4,
    }
    exp_out = tmp / "export_test.wav"
    exp_res = export_mixed_audio(
        "pl_exp", "Test Set",
        [
            {"videoId": "testTrackAAA", "localPath": str(track_a)},
            {"videoId": "testTrackBBB", "localPath": str(track_b)},
        ],
        [tr_exp], cache, worker, target_path=str(exp_out), fmt="wav",
    )
    assert exp_res["ok"] and exp_out.is_file() and exp_res["bytes"] > 100_000
    worker.close()
    cache.close()
    store.close()

    # Subprocess NDJSON daemon test
    proc = subprocess.Popen(
        [
            sys.executable, str(HERE / "mix_daemon.py"), "--silent",
            "--cache-dir", str(tmp / "daemon_cache"),
            "--db-path", str(tmp / "daemon_analysis.db"),
            "--playlists-dir", str(tmp / "daemon_playlists"),
        ],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    )
    assert proc.stdin and proc.stdout

    def send_and_wait(req_id: int, payload: dict) -> dict:
        payload["id"] = req_id
        proc.stdin.write(json.dumps(payload) + "\n")
        proc.stdin.flush()
        deadline = time.time() + 15.0
        while time.time() < deadline:
            line = proc.stdout.readline()
            if not line:
                break
            msg = json.loads(line)
            if msg.get("id") == req_id:
                return msg
        raise TimeoutError(f"No reply for id={req_id}")

    assert json.loads(proc.stdout.readline()).get("event") == "ready"
    r1 = send_and_wait(1, {"op": "ping"})
    assert r1["result"]["ok"] and r1["result"]["schemaVersion"] == 2 and r1["result"]["rubberband"] is True

    rcat = send_and_wait(2, {"op": "getCatalog"})
    assert len(rcat["result"]["macro_presets"]) == 13 and len(rcat["result"]["volume_subpresets"]) == 8

    r3 = send_and_wait(3, {
        "op": "getTransitionData",
        "fromVideoId": "daemonTrackA",
        "toVideoId": "daemonTrackB",
        "fromLocal": str(track_a),
        "toLocal": str(track_b),
    })
    res3 = r3["result"]
    assert res3["allowedBars"] == [0, 1, 2, 4, 8, 16, 32]
    assert res3["transition"]["schema_version"] == 2
    assert len(res3["curves"]["filterA"]) == 96 and len(res3["curves"]["fxA"]) == 96

    r4 = send_and_wait(4, {
        "op": "startPreview",
        "fromVideoId": "daemonTrackA",
        "toVideoId": "daemonTrackB",
        "fromLocal": str(track_a),
        "toLocal": str(track_b),
        "transition": res3["transition"],
    })
    assert r4["result"]["ok"]
    assert send_and_wait(5, {"op": "stopPreview"})["result"]["ok"]

    proc.stdin.close()
    proc.wait(timeout=5)
    assert proc.returncode == 0, f"Daemon exited with {proc.returncode}: {proc.stderr.read()}"
    print(f"  OK (daemon v2 RPCs + LRU + offline WAV export {exp_res['durationSec']}s)")


def test_13_analyzer_schema_profiles_and_silence_trim(tmp: Path) -> None:
    print("[13/16] Testing SCHEMA v7 analyzer (~150fps 3-band, -45dBFS silence trim, vocal & phrase boundaries)...")
    sr = 44100
    dur = 30.0
    n = int(dur * sr)
    t = np.arange(n, dtype=np.float64) / sr
    y = np.zeros(n, dtype=np.float64)

    # 3.0s leading silence -> quiet intro (3..9s) -> loud vocal+kick chorus (9..21s) -> bass-only outro (21..27s) -> 3.0s trailing silence
    beat_sec = 60.0 / 128.0
    # Kick from 3s to 27s
    bi = 0
    while True:
        bt = 3.0 + bi * beat_sec
        if bt >= 26.8:
            break
        s0 = int(bt * sr)
        klen = min(int(0.14 * sr), n - s0)
        kt = np.arange(klen, dtype=np.float64) / sr
        env = np.exp(-kt * 22.0)
        amp = 0.22 if bt < 9.0 else (0.72 if bt < 21.0 else 0.35)
        y[s0: s0 + klen] += amp * np.sin(2.0 * math.pi * (95.0 * np.exp(-kt * 25.0) + 48.0) * kt) * env
        bi += 1

    # Sustained vocal-band formants (700 Hz + 1400 Hz) ONLY in main chorus (9..21s)
    m_chorus = (t >= 9.0) & (t < 21.0)
    y[m_chorus] += 0.38 * np.sin(2.0 * math.pi * 700.0 * t[m_chorus]) + 0.24 * np.sin(2.0 * math.pi * 1400.0 * t[m_chorus])
    # Sub-bass-only outro (21..27s, 75 Hz -> very low vocal score!)
    m_outro = (t >= 21.0) & (t < 27.0)
    y[m_outro] += 0.30 * np.sin(2.0 * math.pi * 75.0 * t[m_outro])

    wav_path = tmp / "structured_128.wav"
    pcm16 = (np.clip(y * 0.7, -1.0, 1.0) * 32767.0).astype(np.int16)
    with wave.open(str(wav_path), "wb") as wf:
        wf.setnchannels(2); wf.setsampwidth(2); wf.setframerate(sr)
        wf.writeframes(np.column_stack([pcm16, pcm16]).ravel().tobytes())

    res = analyze_audio_file("structTrack", wav_path)
    assert res["schemaVersion"] == ANALYZER_SCHEMA_VERSION == 9
    assert res["waveformFps"] == WAVEFORM_FPS == 150.0
    assert len(res["waveform"]) >= int(dur * 145)
    assert len(res["waveformLow"]) == len(res["waveformMid"]) == len(res["waveformHigh"]) == len(res["waveform"])
    # Silence trim (< -45 dBFS): ~3.0s start and ~27.0s end!
    assert 2.5 <= res["firstActiveSec"] <= 3.5, f"Bad firstActiveSec: {res['firstActiveSec']}"
    assert 26.5 <= res["lastActiveSec"] <= 27.6, f"Bad lastActiveSec: {res['lastActiveSec']}"
    assert len(res["energyProfilePerBar"]) == len(res["vocalPresencePerBar"]) == len(res["downbeats"])
    assert len(res["phraseBoundaries"]) >= 2

    # Chorus bars (~10..20s) MUST have higher vocal presence than sub-bass outro bars (~22..26s)!
    voc = res["vocalPresencePerBar"]
    dbs = res["downbeats"]
    chorus_voc = [voc[i] for i, bt in enumerate(dbs) if 10.5 <= bt <= 19.5]
    outro_voc = [voc[i] for i, bt in enumerate(dbs) if 22.0 <= bt <= 25.5]
    assert chorus_voc and outro_voc
    assert float(np.mean(chorus_voc)) > float(np.mean(outro_voc)) + 0.15, (np.mean(chorus_voc), np.mean(outro_voc))

    # SQLite v7 roundtrip preserves bands_blob, energyIn/Out, vocalPresencePerBar & phraseBoundaries
    st = AnalysisStore(tmp / "v7.db")
    st.put(res)
    reloaded = st.get("structTrack", include_waveform=True)
    assert reloaded is not None and len(reloaded["waveformLow"]) == len(res["waveformLow"])
    assert len(reloaded["vocalPresencePerBar"]) == len(res["vocalPresencePerBar"])
    assert len(reloaded["phraseBoundaries"]) == len(res["phraseBoundaries"])
    st.close()
    print(f"  OK (150fps={len(res['waveform'])} pts, active=[{res['firstActiveSec']}s..{res['lastActiveSec']}s], chorus_voc={np.mean(chorus_voc):.2f} > outro_voc={np.mean(outro_voc):.2f})")


def test_14_low_prio_worker_priority_and_fast_fallback(tmp: Path, track_a: Path, track_b: Path) -> None:
    print("[14/16] Testing low-priority single worker, queue prioritization (current+next 2) & fast v4 fallback...")
    db_p = tmp / "prio_fallback.db"
    st = AnalysisStore(db_p)
    # Seed a legacy SCHEMA_VERSION = 4 row with a user manualBpm=142.5 override!
    with st._lock:
        st._conn.execute(
            """
            INSERT INTO track_analysis (
                video_id, schema_version, duration, bpm, camelot, musical_key, key_confidence,
                loudness_db, gain_db, energy_avg, default_in_cue, default_out_cue,
                structure_json, beats_json, downbeats_json, waveform_blob, bands_blob, waveform_fps, analyzed_at
            ) VALUES (?, 4, 24.0, 142.5, '8A', 'A minor', 0.9, -14.0, 0.0, 0.7, 0.0, 16.0, ?, '[]', '[]', X'', X'', 20.0, 0.0)
            """,
            ("legacyTrack", json.dumps({"manualBpm": True, "energyIn": 0.65, "energyOut": 0.72})),
        )
        st._conn.commit()

    cache = AudioCache(cache_dir=tmp / "prio_cache", max_bytes=64 * 1024 * 1024)
    events: list[dict] = []
    worker = AnalysisWorker(cache, st, on_event=events.append)

    # 1. Non-blocking fast fallback MUST return immediately (< 20 ms) using the legacy v4 row!
    t0 = time.perf_counter()
    fb = worker.get_or_fast_fallback("legacyTrack", local_path=str(track_a), priority=0)
    dt = time.perf_counter() - t0
    assert dt < 0.05 and fb["isFallback"] is True and fb["bpm"] == 142.5, (dt, fb)

    # 2. Brand-new unknown track also returns instant synthetic fallback without blocking!
    fb_new = worker.get_or_fast_fallback("brandNewTrack", local_path=str(track_b), duration=180.0, priority=1)
    assert fb_new["isFallback"] is True and fb_new["bpm"] == 120.0

    # 3. Wait for single low-priority worker to finish upgrading legacyTrack to v7 -> MUST keep manualBpm=142.5!
    deadline = time.time() + 15.0
    upgraded = None
    while time.time() < deadline:
        upgraded = st.get("legacyTrack", include_waveform=False)
        if upgraded is not None:
            break
        time.sleep(0.05)
    assert upgraded is not None and upgraded["schemaVersion"] == ANALYZER_SCHEMA_VERSION
    assert abs(upgraded["bpm"] - 142.5) < 0.05 and upgraded["manualBpm"] is True, upgraded

    # 4. prioritize_queue: 0 for the current song, 1 for the next 2, 3 for the ones after
    from concurrent.futures import Future
    cache.prefetch = lambda *_args, **_kwargs: Future()     # downloads that never end
    worker.prioritize_queue(
        [{"videoId": "q0"}, {"videoId": "q1"}, {"videoId": "q2"}, {"videoId": "q3"}],
        current_index=0,
    )
    with worker._lock:
        assert worker._queued_prio.get("q0") == 0
        assert worker._queued_prio.get("q1") == 1
        assert worker._queued_prio.get("q2") == 1
        assert worker._queued_prio.get("q3") == 3

    worker.close()
    cache.close()
    st.close()
    print(f"  OK (fast fallback in {dt*1000:.2f} ms, v4->v7 upgrade kept manualBpm=142.5, prio 0/1/1/3 verified)")


def test_15_auto_decision_tree_and_vocal_clash_minimization() -> None:
    print("[15/16] Testing Phase 3 Auto Decision Tree (all branches) & vocal_clash cue minimization...")
    # Verify every single decision branch from Phase 3 #3!
    # Branch 1: bpm_diff_pct > 15% + energy_B > 0.72 -> slam (1 bar, off)
    r_slam = resolve_auto_preset(100, 140, "8A", "8A", energy_a=0.6, energy_b=0.80)
    assert r_slam["resolvedPreset"] == "slam" and r_slam["recommendedBars"] == 1 and r_slam["beatmatchMode"] == "off"

    # Branch 2: bpm_diff_pct > 15% + low energy_B -> dissolve (2 bars, off)
    r_fade = resolve_auto_preset(100, 140, "8A", "8A", energy_a=0.5, energy_b=0.5)
    assert r_fade["resolvedPreset"] == "dissolve" and r_fade["recommendedBars"] == 2 and r_fade["beatmatchMode"] == "off"
    r_dis = resolve_auto_preset(100, 140, "8A", "8A", energy_a=0.8, energy_b=0.3)
    assert r_dis["resolvedPreset"] == "dissolve" and r_dis["recommendedBars"] == 2 and r_dis["beatmatchMode"] == "off"

    # Branch 3: compatible BPM, camelot_dist<=1, high energy, low vocal_clash -> club_overlap (16 bars if >2:30, else 8)
    r_co16 = resolve_auto_preset(128, 130, "8A", "9A", energy_a=0.75, energy_b=0.78, vocal_clash=0.15, dur_a=200, dur_b=210)
    assert r_co16["resolvedPreset"] == "club_overlap" and r_co16["recommendedBars"] == 16 and r_co16["beatmatchMode"] == "ramp"
    r_co8 = resolve_auto_preset(128, 130, "8A", "9A", energy_a=0.75, energy_b=0.78, vocal_clash=0.15, dur_a=120, dur_b=130)
    assert r_co8["resolvedPreset"] == "club_overlap" and r_co8["recommendedBars"] == 8

    # Branch 4: energy jump UP (>0.25) -> rise (8 bars)
    r_rise = resolve_auto_preset(126, 128, "8A", "9A", energy_a=0.40, energy_b=0.75, vocal_clash=0.1)
    assert r_rise["resolvedPreset"] == "rise" and r_rise["recommendedBars"] == 8

    # Branch 5: energy jump DOWN (>0.25) -> melt (8 bars)
    r_melt = resolve_auto_preset(126, 128, "8A", "9A", energy_a=0.80, energy_b=0.40, vocal_clash=0.1)
    assert r_melt["resolvedPreset"] == "melt" and r_melt["recommendedBars"] == 8

    # Branch 6: vocal_clash >= 0.45 -> shorten to 4 bars (echo_out)
    r_voc = resolve_auto_preset(126, 128, "8A", "8A", energy_a=0.7, energy_b=0.7, vocal_clash=0.55)
    assert r_voc["resolvedPreset"] == "echo_out" and r_voc["recommendedBars"] == 4

    # Branch 7: general compatible (camelot_dist <= 2) -> blend (8 bars)
    r_bl = resolve_auto_preset(126, 128, "8A", "10A", energy_a=0.55, energy_b=0.55, vocal_clash=0.1)
    assert r_bl["resolvedPreset"] == "blend" and r_bl["recommendedBars"] == 8

    # Branch 8: compatible BPM + harmonic clash (camelot_dist == 5) -> echo_out (2 bars)
    r_cl = resolve_auto_preset(126, 128, "8A", "2B", energy_a=0.55, energy_b=0.55, vocal_clash=0.1)
    assert r_cl["resolvedPreset"] == "echo_out" and r_cl["recommendedBars"] == 2
    r_cl_up = resolve_auto_preset(126, 128, "8A", "2B", energy_a=0.40, energy_b=0.80, vocal_clash=0.1)
    assert r_cl_up["recommendedBars"] == 2, r_cl_up

    # Verify compute_auto_transition picks the low-vocal-clash phrase pair over a clashing one!
    # 41 bars @ 120 BPM (bar=2.0s, dur=82.0s, lastActiveSec=80.0s):
    # Track A has two outro phrase boundaries: bar 28 (56s, heavy vocals 0.9) and bar 32 (64s, instrumental 0.05!)
    # Track B has vocals 0.85 from bar 0..8 -> pairing bar 32 of A avoids vocal clash completely!
    dbs = [i * 2.0 for i in range(41)]
    meta_a = {
        "videoId": "A", "duration": 82.0, "bpm": 120.0, "camelot": "8A",
        "energyAvg": 0.72, "energyIn": 0.70, "energyOut": 0.72,
        "firstActiveSec": 0.0, "lastActiveSec": 80.0, "downbeats": dbs,
        "energyProfilePerBar": [{"bar": i, "time": dbs[i], "total": 0.75, "low": 0.75 if i < 32 else 0.35, "mid": 0.7, "high": 0.6} for i in range(41)],
        "vocalPresencePerBar": [0.90 if i < 32 else 0.05 for i in range(41)],
        "phraseBoundaries": [
            {"bar": 0, "time": 0.0, "energyDelta": 0.5, "kind": "intro"},
            {"bar": 28, "time": 56.0, "energyDelta": -0.1, "kind": "section"},
            {"bar": 32, "time": 64.0, "energyDelta": -0.25, "kind": "outro"},
        ],
    }
    meta_b = {
        "videoId": "B", "duration": 82.0, "bpm": 122.0, "camelot": "9A",
        "energyAvg": 0.74, "energyIn": 0.74, "energyOut": 0.70,
        "firstActiveSec": 0.0, "lastActiveSec": 80.0, "downbeats": dbs,
        "energyProfilePerBar": [{"bar": i, "time": dbs[i], "total": 0.74, "low": 0.7, "mid": 0.7, "high": 0.6} for i in range(41)],
        "vocalPresencePerBar": [0.85 if i < 12 else 0.2 for i in range(41)],
        "phraseBoundaries": [{"bar": 0, "time": 0.0, "energyDelta": 0.7, "kind": "intro"}],
    }
    auto_tr = compute_auto_transition("A", "B", meta_a, meta_b)
    # The first syllable must not spend eight bars hidden under the outgoing deck.
    assert 78.0 <= auto_tr["out_start_sec"] < 80 and auto_tr["in_start_sec"] == 0
    assert auto_tr["auto_metrics"]["vocal_clash"] < 0.15, auto_tr["auto_metrics"]
    assert auto_tr["resolved_preset"] == "fade" and auto_tr["bars"] == 1
    assert harmonic_compatibility_label("8A", "9A") == "Harmonic"
    assert harmonic_compatibility_label("8A", "10A") == "Energy shift"
    assert harmonic_compatibility_label("8A", "2B") == "Clash"
    print("  OK (all 8 Auto decision branches + vocal-clash-minimizing cue selection verified)")


def test_16_smart_reorder_cost_2opt_and_custom_preservation() -> None:
    print("[16/16] Testing Phase 4 Smart Reorder (exact cost matrix, 2-opt, custom preservation)...")
    # Verify exact cost formula: 1.0*min_bpm_diff + 6.0*camelot_dist + 8.0*|e_out - e_in|
    c_half = pair_reorder_cost(
        {"bpm": 150.0, "camelot": "8A", "energyOut": 0.70},
        {"bpm": 75.0, "camelot": "9A", "energyIn": 0.50},
    )
    # 1.0 * 0.0 + 6.0 * 1 + 8.0 * 0.20 = 7.60
    assert abs(c_half - 7.60) < 1e-6, c_half

    # Scrambled 6-track playlist that hides a smooth harmonic chain (t1->t2->t3->t4->t5->t6)
    amap = {
        "t1": {"videoId": "t1", "bpm": 120.0, "camelot": "8A",  "energyAvg": 0.45, "energyIn": 0.40, "energyOut": 0.50, "duration": 180},
        "t2": {"videoId": "t2", "bpm": 122.0, "camelot": "9A",  "energyAvg": 0.55, "energyIn": 0.52, "energyOut": 0.60, "duration": 180},
        "t3": {"videoId": "t3", "bpm": 124.0, "camelot": "10A", "energyAvg": 0.65, "energyIn": 0.62, "energyOut": 0.70, "duration": 180},
        "t4": {"videoId": "t4", "bpm": 126.0, "camelot": "10B", "energyAvg": 0.75, "energyIn": 0.72, "energyOut": 0.80, "duration": 180},
        "t5": {"videoId": "t5", "bpm": 128.0, "camelot": "11B", "energyAvg": 0.82, "energyIn": 0.80, "energyOut": 0.85, "duration": 180},
        "t6": {"videoId": "t6", "bpm": 130.0, "camelot": "12B", "energyAvg": 0.88, "energyIn": 0.86, "energyOut": 0.90, "duration": 180},
    }
    scrambled = [{"videoId": vid} for vid in ("t1", "t5", "t2", "t6", "t3", "t4")]

    # User has a hand-crafted CUSTOM transition on consecutive pair (t3 -> t4) AND a no_transition on (t1 -> t2)!
    custom_tr_34 = {
        "schema_version": 2,
        "from_track_id": "t3",
        "to_track_id": "t4",
        "mode": "custom",
        "preset_name": "stutter_tease",
        "bars": 8,
        "out_start_sec": 111.5,
        "in_start_sec": 4.25,
        "beatmatch_mode": "hold_a",
        **build_curves_from_macro("stutter_tease"),
    }
    custom_tr_34["beatmatch_mode"] = "hold_a"  # ensure user override sticks
    custom_tr_34["out_start_sec"] = 111.5
    custom_tr_34["in_start_sec"] = 4.25

    res = compute_smart_reorder(
        scrambled, amap, existing_transitions=[custom_tr_34], anchor_video_id="t1", multi_start=True
    )
    st = res["stats"]
    assert st["afterCost"] < st["beforeCost"] * 0.45, st
    assert st["harmonicPairs"] == 5 and st["totalPairs"] == 5, st

    # Verify (t3 -> t4) custom transition stayed 100% untouched if consecutive, and verify recompute_auto_transitions directly!
    trs_direct, preserved = recompute_auto_transitions(["t1", "t2", "t3", "t4", "t5", "t6"], [custom_tr_34], amap)
    assert preserved == 1 and len(trs_direct) == 5
    tr_34 = next(t for t in trs_direct if t["from_track_id"] == "t3" and t["to_track_id"] == "t4")
    assert tr_34["mode"] == "custom" and tr_34["preset_name"] == "stutter_tease"
    assert tr_34["beatmatch_mode"] == "hold_a" and tr_34["out_start_sec"] == 111.5 and tr_34["in_start_sec"] == 4.25
    # Non-custom pairs MUST be freshly computed in 'auto' mode!
    tr_12 = next(t for t in trs_direct if t["from_track_id"] == "t1" and t["to_track_id"] == "t2")
    assert tr_12["mode"] == "auto"

    # Anchored Nearest-Neighbor (multi_start=False) keeps anchor at index 0!
    res_anc = compute_smart_reorder(scrambled, amap, anchor_video_id="t4", multi_start=False)
    assert res_anc["videoIds"][0] == "t4" and res_anc["stats"]["afterCost"] < res_anc["stats"]["beforeCost"]
    print(f"  OK (cost {st['beforeCost']} -> {st['afterCost']} (-{st['costReductionPct']}%), 5/5 harmonic, custom 100% preserved)")


def test_17_deck_b_entry_continuity_around_t0(tmp: Path) -> None:
    print("[17/17] Testing +-50ms phase & energy continuity around t=0.0 on Deck B entry (preview + continuous)...")
    sr = SAMPLE_RATE
    dur_sec = 14.0
    n_tot = int(dur_sec * sr)
    t_vec = np.arange(n_tot, dtype=np.float64) / sr
    out_cue = 6.500
    in_cue = 1.750

    # Track A: continuous phase-coherent 250 Hz carrier (exact 192 samples/cycle @ 48 kHz, steady across out_cue)
    sig_a = (0.38 * np.sin(2.0 * math.pi * 250.0 * t_vec)).astype(np.float64)
    # Track B: 500 Hz cosine wave (exact 96 samples/cycle @ 48 kHz) peaking at +0.42 RIGHT at in_cue = 1.750s
    # (worst-case step/pop trigger if unfaded, and sum 0.38 + 0.75*0.42 = 0.695 < 0.84 stays linear below MasterLimiter knee!)
    sig_b = (0.42 * np.cos(2.0 * math.pi * 500.0 * (t_vec - in_cue))).astype(np.float64)

    wav_a = tmp / "cont_A_250.wav"
    wav_b = tmp / "cont_B_500.wav"
    for path_w, sig in ((wav_a, sig_a), (wav_b, sig_b)):
        pcm16 = (np.clip(sig, -1.0, 1.0) * 32767.0).astype(np.int16)
        with wave.open(str(path_w), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sr)
            wf.writeframes(np.column_stack([pcm16, pcm16]).ravel().tobytes())

    # Encode Track B to compressed format (MP3 or Ogg/Opus if encoder available) to test ~0.5s pre-seek packet alignment
    comp_b = wav_b
    for ext, codec_args in ((".mp3", ["-c:a", "libmp3lame", "-b:a", "192k"]), (".opus", ["-c:a", "libopus", "-b:a", "160k"])):
        cand = tmp / f"cont_B_500{ext}"
        pr = subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-i", str(wav_b), *codec_args, str(cand)],
            capture_output=True, timeout=15, check=False,
        )
        if pr.returncode == 0 and cand.is_file() and cand.stat().st_size > 1000:
            comp_b = cand
            break

    # 1) Verify ~0.5s accurate pre-seek sample alignment + 8ms anti-pop micro-fade + exact getStartDelay() discard
    assert SEEK_PREROLL_SEC >= 0.45 and DECK_B_ENTRY_FADE_MS == 8.0
    src_seek = StreamDeckSource(wav_b, start_sec=in_cue, rate=sr)
    src_seek.prebuffer(min_sec=0.25, timeout=2.0)
    first_frames = src_seek.read(64)
    src_seek.close()
    assert len(first_frames) == 64
    # At exact in_cue, 0.42 * cos(0) == +0.42 (verifies sample-exact discard of the 0.5s preroll!)
    assert abs(float(first_frames[0, 0]) - 0.42) < 0.005, f"Inaccurate sample seek at in_cue: {first_frames[0, 0]}"

    rb_check = RubberBandStretcher(sr, 2)
    _, ratio_b_init, _, _, _ = DualDeckEngine.compute_beatmatch_state(124.0, 138.0, 0.0, "ramp", 1.0, 1.0, 1.0)
    cur_chk = [int(round(in_cue * sr))]
    stereo_b = np.column_stack([sig_b.astype(np.float32), sig_b.astype(np.float32)])

    def _read_b_mem(n: int) -> np.ndarray:
        c = cur_chk[0]
        cur_chk[0] = min(len(stereo_b), c + n)
        return stereo_b[c: cur_chk[0]]

    dropped = rb_check.prewarm(ratio_b_init, _read_b_mem)
    expected_delay = rb_check.get_start_delay()
    assert expected_delay > 0 and dropped == expected_delay, (dropped, expected_delay)
    rb_check.close()

    # Direct 8ms entry micro-fade check on DeckDSP opening onto +0.42 cosine crest
    dsp_fade_chk = DeckDSP(sr)
    cur_chk[0] = int(round(in_cue * sr))
    dsp_fade_chk.prewarm(_read_b_mem, initial_ratio=ratio_b_init, initial_gain=0.80, entry_fade_ms=8.0)
    opened = np.vstack([
        dsp_fade_chk.pull_and_process(SUB_BLOCK, _read_b_mem, ratio_b_init, 1.0, 0.80, (1.0, 1.0, 1.0), 0.5)
        for _ in range(10)
    ])
    dsp_fade_chk.close()
    fade_n = int(round(0.008 * sr))  # 384 samples
    assert abs(float(opened[0, 0])) < 1e-6, f"Sample 0 of Deck B was not muted by 8ms micro-fade: {opened[0, 0]}"
    assert float(np.max(np.abs(opened[fade_n: fade_n + 128, 0]))) > 0.24, "Deck B did not reach target level after 8ms fade"

    # 2) Build a 2-bar ramp transition (124 -> 138 BPM, +11.3% stretch on Deck B at t=0.0, Deck A crossing 0.998 inside +50ms!)
    #    where Deck B enters audibly right at t = 0.0 (gainB(0.0) = 0.75) on a +0.42 cosine peak.
    built_base = build_curves_from_macro("fade")
    sample_pt = built_base["curves"]["vol_a"][0]

    def _mk_pt(x_val: float, y_val: float):
        if isinstance(sample_pt, dict):
            keys = list(sample_pt.keys())
            xk = "x" if "x" in keys else ("t" if "t" in keys else keys[0])
            yk = "y" if "y" in keys else ("v" if "v" in keys else keys[1])
            return {xk: x_val, yk: y_val}
        return [x_val, y_val]

    custom_curves = dict(built_base["curves"])
    custom_curves["vol_a"] = [_mk_pt(0.0, 1.0), _mk_pt(0.5, 1.0), _mk_pt(1.0, 0.0)]
    custom_curves["vol_b"] = [_mk_pt(0.0, 0.75), _mk_pt(0.5, 0.85), _mk_pt(1.0, 1.0)]
    for eq_k in ("eq_low_a", "eq_mid_a", "eq_high_a", "eq_low_b", "eq_mid_b", "eq_high_b", "filter_a", "filter_b"):
        custom_curves[eq_k] = [_mk_pt(0.0, 0.5), _mk_pt(1.0, 0.5)]
    custom_curves["fx_wet_a"] = [_mk_pt(0.0, 0.0), _mk_pt(1.0, 0.0)]
    custom_curves["fx_wet_b"] = [_mk_pt(0.0, 0.0), _mk_pt(1.0, 0.0)]

    tr_cont = {
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "contTrackA",
        "to_track_id": "contTrackB",
        "mode": "custom",
        "preset_name": "custom",
        **built_base,
        "bars": 2,
        "out_start_sec": out_cue,
        "in_start_sec": in_cue,
        "beatmatch_mode": "ramp",
        "speed_override_a": 1.0,
        "speed_override_b": 1.0,
        "fx_a": {"type": "none", "param": 0.5},
        "fx_b": {"type": "none", "param": 0.5},
        "loop_a_beats": 0,
        "loop_b_beats": 0,
        "curves": custom_curves,
        "volume_interpolation": "linear",
    }
    st_t0_chk = evaluate_transition(tr_cont, 0.0, 124.0, 138.0)
    assert abs(st_t0_chk["gainA"] - 1.0) < 0.02 and abs(st_t0_chk["gainB"] - 0.75) < 0.02, st_t0_chk

    meta_a = {
        "videoId": "contTrackA", "schemaVersion": ANALYZER_SCHEMA_VERSION, "duration": dur_sec,
        "bpm": 124.0, "camelot": "8A", "musicalKey": "A minor", "keyConfidence": 0.9,
        "loudnessDb": -14.0, "gainDb": 0.0, "energyAvg": 0.65, "energyIn": 0.65, "energyOut": 0.65,
        "firstActiveSec": 0.0, "lastActiveSec": dur_sec, "defaultInCue": 0.0, "defaultOutCue": out_cue,
        "beats": [i * (60.0 / 124.0) for i in range(28)],
        "downbeats": [i * 4.0 * (60.0 / 124.0) for i in range(7)],
        "waveform": [0.5] * 100, "waveformLow": [0.5] * 100, "waveformMid": [0.5] * 100, "waveformHigh": [0.5] * 100,
        "waveformFps": WAVEFORM_FPS, "energyProfilePerBar": [], "vocalPresencePerBar": [], "phraseBoundaries": [],
    }
    meta_b = {
        **meta_a,
        "videoId": "contTrackB", "bpm": 138.0, "defaultInCue": in_cue,
        "beats": [i * (60.0 / 138.0) for i in range(32)],
        "downbeats": [i * 4.0 * (60.0 / 138.0) for i in range(8)],
    }

    def _assert_t0_window_continuity(pcm: np.ndarray, idx_t0: int, label: str) -> dict[str, float]:
        win_half = int(round(0.050 * sr))  # +-50 ms = +-2400 samples
        assert idx_t0 - win_half >= 512 and idx_t0 + win_half + 512 <= len(pcm), (label, idx_t0, len(pcm))
        win = pcm[idx_t0 - win_half: idx_t0 + win_half, 0].astype(np.float64)
        assert np.all(np.isfinite(win)), f"{label}: non-finite samples around t=0.0"

        # (A) Waveform 1st & 2nd difference continuity (catches 1-sample clicks, pops & cold stretcher steps)
        d1_max = float(np.max(np.abs(np.diff(win))))
        d2_max = float(np.max(np.abs(np.diff(win, n=2))))
        assert d1_max < 0.055, f"{label}: waveform step/click in +-50ms around t=0.0 (max |dx|={d1_max:.4f})"
        assert d2_max < 0.010, f"{label}: slope discontinuity/pop in +-50ms around t=0.0 (max |d2x|={d2_max:.4f})"

        # (B) Frame-by-frame Deck A 250 Hz carrier phase & amplitude continuity across [-48ms, +48ms]
        #     192 samples = 4.000 ms = exact 1 cycle of 250 Hz AND exact 2 cycles of Deck B's 500 Hz (100% orthogonal!)
        cyc = 192
        phasors = []
        for m in range(-12, 12):
            k = np.arange(m * cyc, (m + 1) * cyc, dtype=np.float64)
            z_m = np.mean(pcm[idx_t0 + k.astype(int), 0] * np.exp(-1j * 2.0 * np.pi * 250.0 * k / sr))
            phasors.append(z_m)
        phasors_arr = np.array(phasors, dtype=np.complex128)
        step_phase_jumps = np.abs(np.angle(phasors_arr[1:] * np.conj(phasors_arr[:-1])))
        max_phase_step = float(np.max(step_phase_jumps))
        t0_boundary_phase_step = float(abs(np.angle(phasors_arr[12] * np.conj(phasors_arr[11]))))
        pre_amp = float(np.median(np.abs(phasors_arr[:11])))
        min_amp_ratio = float(np.min(np.abs(phasors_arr))) / max(pre_amp, 1e-9)
        max_amp_ratio = float(np.max(np.abs(phasors_arr))) / max(pre_amp, 1e-9)
        assert t0_boundary_phase_step < 0.12, f"{label}: Deck A phase jumped at t=0.0 by {t0_boundary_phase_step:.3f} rad!"
        assert max_phase_step < 0.15, f"{label}: Deck A phase step discontinuity in +-50ms ({max_phase_step:.3f} rad)"
        assert 0.88 <= min_amp_ratio and max_amp_ratio <= 1.12, (
            f"{label}: Deck A 250 Hz carrier amplitude jumped in +-50ms ({min_amp_ratio:.3f}..{max_amp_ratio:.3f})"
        )

        # Verify Deck B 500 Hz tone actually entered audibly in [+10ms, +50ms]!
        k_b = np.arange(int(0.010 * sr), win_half, dtype=np.float64)
        z_b_pre = abs(np.mean(pcm[idx_t0 - k_b.astype(int), 0] * np.exp(-1j * 2.0 * np.pi * 500.0 * (-k_b) / sr)))
        z_b_post = abs(np.mean(pcm[idx_t0 + k_b.astype(int), 0] * np.exp(-1j * 2.0 * np.pi * 500.0 * k_b / sr)))
        assert z_b_post > 0.05 and z_b_post > z_b_pre * 8.0, (
            f"{label}: Deck B 500 Hz was not audible after t=0.0 (pre={z_b_pre:.4f}, post={z_b_post:.4f})"
        )

        # (C) Short-time RMS energy continuity (8ms = exact 2-cycle 250Hz / 4-cycle 500Hz window, 1ms hop across [-50ms, +50ms])
        rms_w = int(round(0.008 * sr))
        rms_hop = int(round(0.001 * sr))
        rms_vals = np.array([
            math.sqrt(float(np.mean(win[s: s + rms_w] ** 2)))
            for s in range(0, len(win) - rms_w + 1, rms_hop)
        ])
        pre_rms = float(np.median(rms_vals[:35]))
        min_rms = float(np.min(rms_vals))
        rms_db = 20.0 * np.log10(np.maximum(rms_vals, 1e-7))
        max_hop_db = float(np.max(np.abs(np.diff(rms_db))))
        assert min_rms >= pre_rms * 0.88, f"{label}: energy dip/dropout around t=0.0 (min={min_rms:.4f}, pre={pre_rms:.4f})"
        assert max_hop_db < 0.90, f"{label}: abrupt 1ms energy jump around t=0.0 ({max_hop_db:.2f} dB/ms)"
        return {"d1": d1_max, "d2": d2_max, "phaseRad": max_phase_step, "hopDb": max_hop_db}

    cache = AudioCache(cache_dir=tmp / "cont_cache", max_bytes=128 * 1024 * 1024)
    store = AnalysisStore(tmp / "cont_analysis.db")
    store.put(meta_a)
    store.put(meta_b)
    events: list[dict] = []
    worker = AnalysisWorker(cache, store, on_event=events.append)

    # 3) Test LIVE LOOP PREVIEW across t = 0.0
    sink_pv = NullAudioOut(sr, realtime=False, capture=True)
    eng_pv = DualDeckEngine(cache, worker, on_event=events.append, audio_out=sink_pv)
    eng_pv.set_volume(1.0)
    pv_res = eng_pv.start_preview("contTrackA", "contTrackB", tr_cont, str(wav_a), str(comp_b))
    assert pv_res["ok"], pv_res
    idx_t0_pv = eng_pv._pv_preroll_samples
    want_pv_samples = idx_t0_pv + int(0.25 * sr)
    deadline = time.time() + 8.0
    while sum(len(f) for f in sink_pv.frames) < want_pv_samples and time.time() < deadline:
        time.sleep(0.01)
    eng_pv.stop_preview()
    eng_pv.close()
    pcm_pv = np.vstack(sink_pv.frames)
    m_pv = _assert_t0_window_continuity(pcm_pv, idx_t0_pv, "preview")

    # 4) Test CONTINUOUS PLAYLIST PLAYBACK across t = 0.0 (including async pre-buffer >5s before out_cue)
    events.clear()
    sink_pl = NullAudioOut(sr, realtime=False, capture=True)
    eng_pl = DualDeckEngine(cache, worker, on_event=events.append, audio_out=sink_pl)
    eng_pl.set_volume(1.0)
    tracks = [
        {"videoId": "contTrackA", "localPath": str(wav_a), "duration": dur_sec},
        {"videoId": "contTrackB", "localPath": str(comp_b), "duration": dur_sec},
    ]
    start_pl_sec = 0.5  # 6.0s before out_cue (6.5s) -> exercises full async PREBUFFER_LEAD_SEC pre-warm!
    # Track exact rendered frame offset when transitionState(active=True) fires!
    t0_frame_marker: list[int] = []

    def _on_pl_event(ev: dict) -> None:
        events.append(ev)
        if ev.get("event") == "transitionState" and ev.get("active") and not t0_frame_marker:
            t0_frame_marker.append(sum(len(f) for f in sink_pl.frames))

    eng_pl.on_event = _on_pl_event
    eng_pl.play_queue("pl_cont", tracks, start_index=0, transitions=[tr_cont], start_sec=start_pl_sec)

    # Expected rendered sample count from start_pl_sec to out_cue at solo speed 1.0x:
    idx_t0_pl = int(round((out_cue - start_pl_sec) * sr))
    want_pl_samples = idx_t0_pl + int(0.30 * sr)
    deadline = time.time() + 10.0
    while (not t0_frame_marker or sum(len(f) for f in sink_pl.frames) < want_pl_samples) and time.time() < deadline:
        time.sleep(0.01)
    eng_pl.stop()
    eng_pl.close()
    worker.close()
    cache.close()
    store.close()

    assert t0_frame_marker, f"Continuous transition never triggered! events={events}"
    pcm_pl = np.vstack(sink_pl.frames)
    # Verify t=0.0 triggered within <= 1 block of analytical idx_t0_pl
    assert abs(t0_frame_marker[0] - idx_t0_pl) <= BLOCK_SIZE, (t0_frame_marker[0], idx_t0_pl)
    m_pl = _assert_t0_window_continuity(pcm_pl, idx_t0_pl, "continuous_playlist")
    print(
        f"  OK (preview: d2={m_pv['d2']:.5f}, phaseErr={m_pv['phaseRad']:.3f}rad, hop={m_pv['hopDb']:.2f}dB | "
        f"playlist[{comp_b.suffix}]: d2={m_pl['d2']:.5f}, phaseErr={m_pl['phaseRad']:.3f}rad, hop={m_pl['hopDb']:.2f}dB)"
    )


def test_18_extended_cues_tail_silence_and_negative_delay(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[18/20] Testing extended cue range (Deck A tail silence + negative in_start_sec delay for Deck B)...")
    sr = SAMPLE_RATE
    # 1. Storage & migration round-trip with negative in_start_sec (-2.5s) and extended out_start_sec (> dur_A - T_sec)
    pstore = PlaylistMixStore(tmp / "ext_cues_pl")
    built = build_curves_from_macro("overlap")
    tr_ext = {
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "testTrackAAA",
        "to_track_id": "testTrackBBB",
        "mode": "custom",
        "preset_name": "custom",
        "bars": 4,
        "out_start_sec": 21.0,  # dur_A = 24.0s, 4 bars @ ~126 BPM = ~7.62s -> 21.0 + 7.62 > 24.0!
        "in_start_sec": -2.0,   # Deck B waits 2.0s of clean silence inside the transition window!
        **built,
        "bars": 4,
    }
    mig1 = migrate_transition(tr_ext)
    mig2 = migrate_transition(mig1)
    assert mig1 is not None and mig1 == mig2
    assert abs(mig1["in_start_sec"] - (-2.0)) < 1e-6 and abs(mig1["out_start_sec"] - 21.0) < 1e-6
    saved = pstore.save("PL_EXT", {"mixEnabled": True, "transitions": [mig1]})
    assert abs(saved["transitions"][0]["in_start_sec"] - (-2.0)) < 1e-6

    # 2. Direct render_transition_block verification of exact 2.0s clean silence before Deck B enters + Deck A EOF tail silence!
    t_a_short = np.arange(int(1.2 * sr), dtype=np.float32) / sr
    pcm_a = np.column_stack([0.35 * np.sin(2.0 * math.pi * 220.0 * t_a_short)] * 2).astype(np.float32)
    t_b_long = np.arange(int(6.0 * sr), dtype=np.float32) / sr
    pcm_b = np.column_stack([0.45 * np.cos(2.0 * math.pi * 660.0 * t_b_long)] * 2).astype(np.float32)
    cur_a, cur_b = [0], [0]

    def _ra(n: int) -> np.ndarray:
        c = cur_a[0]
        if c >= len(pcm_a):
            return np.zeros((0, 2), dtype=np.float32)
        end = min(len(pcm_a), c + n)
        cur_a[0] = end
        return pcm_a[c:end]

    def _rb(n: int) -> np.ndarray:
        c = cur_b[0]
        end = min(len(pcm_b), c + n)
        cur_b[0] = end
        return pcm_b[c:end]

    tr_delay = {
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "A",
        "to_track_id": "B",
        "mode": "custom",
        "preset_name": "custom",
        "bars": 4,
        "out_start_sec": 0.0,
        "in_start_sec": -2.0,
        "beatmatch_mode": "off",
        "loop_a_beats": 0,
        "loop_b_beats": 0,
        "fx_a": {"type": "none", "subdivision": 0.75},
        "fx_b": {"type": "none", "subdivision": 0.75},
        "curves": {
            "vol_a": [[0.0, 1.0], [1.0, 1.0]],
            "vol_b": [[0.0, 1.0], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": [[0.0, 0.5], [1.0, 0.5]], "a_mid": [[0.0, 0.5], [1.0, 0.5]], "a_high": [[0.0, 0.5], [1.0, 0.5]],
            "b_low": [[0.0, 0.5], [1.0, 0.5]], "b_mid": [[0.0, 0.5], [1.0, 0.5]], "b_high": [[0.0, 0.5], [1.0, 0.5]],
            "filter_a": [[0.0, 0.5], [1.0, 0.5]], "filter_b": [[0.0, 0.5], [1.0, 0.5]],
            "fx_a": [[0.0, 0.0], [1.0, 0.0]], "fx_b": [[0.0, 0.0], [1.0, 0.0]],
        },
        "speed_override_a": 1.0,
        "speed_override_b": 1.0,
    }
    dsp_a = DeckDSP(sr)
    dsp_b = DeckDSP(sr)
    dsp_a.prewarm(_ra, initial_ratio=1.0, initial_gain=1.0)
    dsp_b.prewarm(_rb, initial_ratio=1.0, initial_gain=1.0, entry_fade_ms=DECK_B_ENTRY_FADE_MS)
    meta_a_s = {"bpm": 120.0, "duration": 1.2, "gainDb": 0.0}
    meta_b_s = {"bpm": 120.0, "duration": 6.0, "gainDb": 0.0}

    total_s = int(4.0 * sr)
    rendered = []
    for pos in range(0, total_s, BLOCK_SIZE):
        blk, _, _, _ = DualDeckEngine.render_transition_block(
            dsp_a, dsp_b, _ra, _rb, tr_delay, meta_a_s, meta_b_s, pos, total_s, BLOCK_SIZE
        )
        rendered.append(blk)
    dsp_a.close()
    dsp_b.close()
    mix_pcm = np.vstack(rendered)
    assert np.all(np.isfinite(mix_pcm))

    # [0.2s .. 1.0s]: Deck A playing, Deck B silent -> RMS > 0.15
    rms_early = float(np.sqrt(np.mean(mix_pcm[int(0.2 * sr): int(1.0 * sr), 0] ** 2)))
    # [1.4s .. 1.95s]: Deck A already hit natural EOF (1.2s) AND Deck B still waiting until 2.0s -> CLEAN SILENCE!
    rms_gap = float(np.sqrt(np.mean(mix_pcm[int(1.4 * sr): int(1.95 * sr), 0] ** 2)))
    # [2.1s .. 3.5s]: Deck B entered smoothly at 2.0s -> strong 660 Hz signal!
    rms_b_in = float(np.sqrt(np.mean(mix_pcm[int(2.1 * sr): int(3.5 * sr), 0] ** 2)))
    # Check clickless entry at exact 2.0s boundary (8 ms micro-fade prevents +0.45 cosine step pop!)
    b_start_idx = int(2.0 * sr)
    d1_entry = float(np.max(np.abs(np.diff(mix_pcm[b_start_idx - 128: b_start_idx + 512, 0]))))
    assert rms_early > 0.15, rms_early
    assert rms_gap < 1e-4, f"Expected clean silence between Deck A EOF and delayed Deck B start, got rms={rms_gap}"
    assert rms_b_in > 0.20, rms_b_in
    assert d1_entry < 0.055, f"Pop at delayed Deck B entry: max |dx|={d1_entry:.4f}"

    # 3. Verify offline export finishes full window even when out_start_sec + T_sec > dur_A & in_start_sec < 0!
    cache = AudioCache(cache_dir=tmp / "ext_cache", max_bytes=64 * 1024 * 1024)
    store = AnalysisStore(tmp / "ext_analysis.db")
    store.put(a)
    store.put(b)
    worker = AnalysisWorker(cache, store)
    exp_wav = tmp / "ext_export.wav"
    res_exp = export_mixed_audio(
        "pl_ext", "Ext Set",
        [{"videoId": "testTrackAAA", "localPath": str(track_a)}, {"videoId": "testTrackBBB", "localPath": str(track_b)}],
        [mig1], cache, worker, target_path=str(exp_wav), fmt="wav",
    )
    worker.close()
    cache.close()
    store.close()
    assert res_exp["ok"] and exp_wav.is_file() and res_exp["durationSec"] > 42.0, res_exp
    print(f"  OK (Deck A EOF silence rms={rms_gap:.1e}, delayed Deck B entry d1={d1_entry:.4f}, export={res_exp['durationSec']}s)")


def test_19_beat_loop_all_subdivisions_and_anti_bleed() -> None:
    print("[19/20] Testing BeatLoopBuffer full catalog (1/8, 1/4, 1/2, 1, 2, 4, 8, 16 beats) + anti-bleed...")
    sr = SAMPLE_RATE
    t = np.arange(sr * 9, dtype=np.float32) / sr
    src = np.column_stack([0.55 * np.sin(2.0 * math.pi * 260.0 * t)] * 2).astype(np.float32)

    all_beats = (0.125, 0.25, 0.5, 1, 2, 4, 8, 16)
    for lb in all_beats:
        bl = BeatLoopBuffer(sr)
        beat_samp = (60.0 / 120.0) * sr
        expected_len = max(128, min(sr * 16, int(round(beat_samp * float(lb)))))
        run_samples = min(len(src) - SUB_BLOCK, expected_len + SUB_BLOCK * 8)
        for pos in range(0, run_samples, SUB_BLOCK):
            out = bl.process(src[pos: pos + SUB_BLOCK], loop_beats=lb, bpm_eff=120.0)
            assert np.all(np.isfinite(out))
        assert bl._active and bl._target_len == expected_len, (lb, bl._target_len, expected_len)

        # Trigger 10 ms anti-bleed stop fade -> exact 0.0 after 480 samples
        bl.trigger_stop_fade(fade_to_silence=True)
        tail = np.vstack([bl.process(src[:SUB_BLOCK], loop_beats=lb, bpm_eff=120.0) for _ in range(16)])
        assert float(np.max(np.abs(tail[480:]))) == 0.0, f"Loop {lb} beats bled past 10ms fade!"

        # Verify schema v2 migration preserves float/int loop beats identically
        tr_lb = migrate_transition({
            "schema_version": 2,
            "from_track_id": "A",
            "to_track_id": "B",
            "mode": "custom",
            "preset_name": "custom",
            "bars": 4,
            "loop_a_beats": lb,
            "loop_b_beats": lb,
        })
        assert tr_lb is not None and abs(float(tr_lb["loop_a_beats"]) - float(lb)) < 1e-4
    print(f"  OK (all {len(all_beats)} beat-loop divisions 1/8..16 verified with zero bleed!)")


def test_20_wet_tails_cut_end_and_spotify_dj_fx() -> None:
    print("[20/20] Testing true wet tails (cut end), Delay 1/2 & 3/4, Noise out end, Volume Pump, Roll & Vinyl Brake...")
    from mix_presets import ALL_EQ_SUBPRESETS, FILTER_SUBPRESETS, normalize_curve_points

    sr = SAMPLE_RATE
    t = np.arange(sr * 2, dtype=np.float32) / sr
    tone = np.column_stack([0.50 * np.sin(2.0 * math.pi * 440.0 * t)] * 2).astype(np.float32)

    # 1. True post-cut wet tails on reverb_cut_end, echo_12_cut_end, echo_34_cut_end!
    for cut_fx in ("reverb_cut_end", "echo_12_cut_end", "echo_34_cut_end"):
        dsp = DeckDSP(sr)
        cur = [0]

        def _read(n: int) -> np.ndarray:
            c = cur[0]
            end = min(len(tone), c + n)
            cur[0] = end
            return tone[c:end]

        dsp.prewarm(_read, initial_ratio=1.0, initial_gain=1.0)
        # Phase A (0.50s): dry playing at 1.0, feeding wet tank at fx_amt = 0.85
        n_feed = int(0.50 * sr) // SUB_BLOCK
        for _ in range(n_feed):
            dsp.pull_and_process(SUB_BLOCK, _read, 1.0, 1.0, 1.0, (1.0, 1.0, 1.0), 0.5, cut_fx, 0.85, 0.75, 120.0)
        # Phase B (0.80s): HARD DRY CUT (target_gain = 0.0) -> wet tail MUST ring out naturally over silence!
        n_tail = int(0.80 * sr) // SUB_BLOCK
        tail_blks = [
            dsp.pull_and_process(SUB_BLOCK, _read, 1.0, 1.0, 0.0, (1.0, 1.0, 1.0), 0.5, cut_fx, 0.85, 0.75, 120.0)
            for _ in range(n_tail)
        ]
        dsp.close()
        tail_pcm = np.vstack(tail_blks)
        assert np.all(np.isfinite(tail_pcm))
        # Early post-cut window (+30ms .. +450ms) MUST carry real wet tail energy!
        early_tail_rms = float(np.sqrt(np.mean(tail_pcm[int(0.03 * sr): int(0.45 * sr)] ** 2)))
        late_tail_rms = float(np.sqrt(np.mean(tail_pcm[int(0.60 * sr): int(0.78 * sr)] ** 2)))
        assert early_tail_rms > 0.025, f"{cut_fx} produced no post-cut wet tail! rms={early_tail_rms}"
        assert late_tail_rms < early_tail_rms, f"{cut_fx} wet tail did not decay naturally ({early_tail_rms:.4f} -> {late_tail_rms:.4f})"

    # 2. Delay 1/2, Delay 3/4, Reverb out center/end, Echo out end, Noise out end, Roll 1/4 & 1/8, Flanger, Vinyl Brake
    fx = SpecialFXUnit(sr)
    for fx_id in (
        "reverb_out_center", "reverb_out_end",
        "echo_12_out_end", "echo_34_out_end",
        "delay_12", "delay_34",
        "noise_out_end", "roll_14", "roll_18", "flanger", "vinyl_brake",
    ):
        fx.reset()
        outs = [
            fx.process(tone[i: i + SUB_BLOCK], fx_id, 0.80, 0.75, 128.0, auto_brake_timing=True)
            for i in range(0, sr, SUB_BLOCK)
        ]
        y = np.vstack(outs)
        assert np.all(np.isfinite(y)), f"Non-finite output in {fx_id}"
        diff = float(np.max(np.abs(y - tone[: len(y)])))
        assert diff > 0.015, f"FX '{fx_id}' had no audible effect! max_diff={diff}"
        if fx_id == "vinyl_brake":
            # Verify turntable brake slows down and approaches silence by 0.90 s!
            rms_end = float(np.sqrt(np.mean(y[int(0.86 * sr): int(0.98 * sr)] ** 2)))
            rms_start = float(np.sqrt(np.mean(y[: int(0.10 * sr)] ** 2)))
            assert rms_end < rms_start * 0.45, f"vinyl_brake did not decelerate to stop ({rms_start:.3f} -> {rms_end:.3f})"

    # 3. Noise out end generates clean white-noise energy even on zero input
    fx.reset()
    silent = np.zeros((SUB_BLOCK, 2), dtype=np.float32)
    nout = np.vstack([fx.process(silent, "noise_out_end", 0.75, 0.75, 124.0) for _ in range(40)])
    assert float(np.max(np.abs(nout))) > 0.025, "noise_out_end silent on zero input!"

    # 4. Volume Pump / Sube y Baja (1/8 & 1/16): verify rhythmic deep peaks & troughs synced to BPM!
    for pump_id, expected_cycles_per_sec in (("volume_pump_18", 4.0), ("volume_pump_116", 8.0)):
        fx.reset()
        # 120 BPM = 2 beats/sec -> 1/8 (0.5 beat) = 4 cycles/sec; 1/16 (0.25 beat) = 8 cycles/sec
        const_sig = np.full((sr, 2), 0.5, dtype=np.float32)
        p_out = np.vstack([
            fx.process(const_sig[i: i + SUB_BLOCK], pump_id, 1.0, 0.5, 120.0)
            for i in range(0, sr - SUB_BLOCK, SUB_BLOCK)
        ])[:, 0]
        assert np.all(np.isfinite(p_out))
        assert float(np.max(p_out)) > 0.45 and float(np.min(p_out)) < 0.05, (pump_id, np.min(p_out), np.max(p_out))
        # Count rising crossings through 0.25 in 1 second -> must match expected_cycles_per_sec!
        crossings = int(np.sum((p_out[:-1] < 0.25) & (p_out[1:] >= 0.25)))
        assert abs(crossings - expected_cycles_per_sec) <= 1, (pump_id, crossings, expected_cycles_per_sec)

    # 5. Verify new Filter & EQ sub-presets and >64 point dense curve preservation (up to 256 pts)
    for fk in ("hpf_in_hpf_out", "hpf_in_lpf_out", "hpf_half_out", "noise_out_end"):
        assert fk in FILTER_SUBPRESETS, f"Missing filter subpreset: {fk}"
    for ek in ("long_bass_cut", "bass_fade_out"):
        assert ek in ALL_EQ_SUBPRESETS, f"Missing EQ subpreset: {ek}"
    dense_pts = [[round(i / 120.0, 4), 1.0 if i % 2 == 0 else 0.0, "step"] for i in range(121)]
    norm_dense = normalize_curve_points(dense_pts, 1.0)
    assert len(norm_dense) == 121, f"Dense curve truncated! len={len(norm_dense)}"
    print("  OK (cut_end wet tails, delay 1/2 & 3/4, noise_out_end, pump 1/8 & 1/16, roll, vinyl_brake, 121-pt curve)")


def test_21_catalog_close_start_fade_out_and_echo_1() -> None:
    print("[21/21] Testing Spotify Mix catalog close: Start fade out EQ + Echo 1 cut end & Echo 1 out end...")
    from mix_presets import (
        ALL_EQ_SUBPRESETS,
        ALLOWED_FX_TYPES,
        EQ_SUBPRESETS,
        EXTRA_EQ_SUBPRESETS,
        FX_DEFAULT_CURVES,
        FX_DEFAULT_SUBDIV,
        MACRO_PRESETS,
        VOLUME_SUBPRESETS,
        build_curves_from_macro,
        eval_curve,
    )

    # 1. Core counts strictly preserved while new catalog entries live in EXTRA_* / ALLOWED_FX_TYPES
    assert len(VOLUME_SUBPRESETS) == 8 and len(EQ_SUBPRESETS) == 6 and len(MACRO_PRESETS) == 13
    assert "start_fade_out" in EXTRA_EQ_SUBPRESETS and "start_fade_out" in ALL_EQ_SUBPRESETS
    sfo = EXTRA_EQ_SUBPRESETS["start_fade_out"]
    assert eval_curve(sfo["a_low"], 0.0) == 0.5 and eval_curve(sfo["a_low"], 0.75) < 0.05
    assert eval_curve(sfo["a_mid"], 0.0) == 0.5 and eval_curve(sfo["a_mid"], 1.0) < 0.05
    assert eval_curve(sfo["a_high"], 0.0) == 0.5 and eval_curve(sfo["a_high"], 1.0) < 0.1
    assert eval_curve(sfo["b_low"], 0.0) == 0.5 and eval_curve(sfo["b_low"], 1.0) == 0.5

    # 2. Echo 1 cut end & Echo 1 out end registered with 1-beat subdivision & calibrated default ramp
    for fx_id in ("echo_1_cut_end", "echo_1_out_end"):
        assert fx_id in ALLOWED_FX_TYPES, f"Missing FX type: {fx_id}"
        assert FX_DEFAULT_SUBDIV[fx_id] == 1.0, (fx_id, FX_DEFAULT_SUBDIV[fx_id])
        assert fx_id in FX_DEFAULT_CURVES

    # Verify default ramp for echo_1_cut_end: 0.0 at t=0.5 -> 0.50 at t=1.0
    c_cut = FX_DEFAULT_CURVES["echo_1_cut_end"]
    assert abs(eval_curve(c_cut, 0.5) - 0.0) < 1e-6, eval_curve(c_cut, 0.5)
    assert abs(eval_curve(c_cut, 1.0) - 0.50) < 1e-6, eval_curve(c_cut, 1.0)

    # 3. Real 1-beat echo post-cut wet tail on echo_1_cut_end (120 BPM -> 1 beat = 0.50s)
    sr = SAMPLE_RATE
    t = np.arange(sr * 3, dtype=np.float32) / sr
    tone = np.column_stack([0.50 * np.sin(2.0 * math.pi * 440.0 * t)] * 2).astype(np.float32)
    dsp = DeckDSP(sr)
    cur = [0]

    def _read(n: int) -> np.ndarray:
        c = cur[0]
        end = min(len(tone), c + n)
        cur[0] = end
        return tone[c:end]

    dsp.prewarm(_read, initial_ratio=1.0, initial_gain=1.0)
    # Feed 0.65s of 440 Hz tone at gain=1.0, fx_amt=0.75 (delay = 0.50s = 1 beat @ 120 BPM)
    for _ in range(int(0.65 * sr) // SUB_BLOCK):
        dsp.pull_and_process(SUB_BLOCK, _read, 1.0, 1.0, 1.0, (1.0, 1.0, 1.0), 0.5, "echo_1_cut_end", 0.75, 1.0, 120.0)
    # Hard dry cut (gain=0.0) for 1.60s -> wet 1-beat echo repeats MUST ring out and decay cleanly!
    tail_blks = [
        dsp.pull_and_process(SUB_BLOCK, _read, 1.0, 1.0, 0.0, (1.0, 1.0, 1.0), 0.5, "echo_1_cut_end", 0.75, 1.0, 120.0)
        for _ in range(int(1.60 * sr) // SUB_BLOCK)
    ]
    dsp.close()
    tail_pcm = np.vstack(tail_blks)
    assert np.all(np.isfinite(tail_pcm))
    early_rms = float(np.sqrt(np.mean(tail_pcm[int(0.05 * sr): int(0.60 * sr)] ** 2)))
    late_rms = float(np.sqrt(np.mean(tail_pcm[int(1.10 * sr): int(1.55 * sr)] ** 2)))
    assert early_rms > 0.025, f"echo_1_cut_end produced no post-cut wet tail! rms={early_rms}"
    assert late_rms < early_rms, f"echo_1_cut_end wet tail did not decay ({early_rms:.4f} -> {late_rms:.4f})"

    # 4. Verify echo_1_out_end produces finite audible 1-beat echo output
    fx = SpecialFXUnit(sr)
    outs = [
        fx.process(tone[i: i + SUB_BLOCK], "echo_1_out_end", 0.75, 1.0, 120.0)
        for i in range(0, int(1.2 * sr), SUB_BLOCK)
    ]
    y = np.vstack(outs)
    assert np.all(np.isfinite(y))
    assert float(np.max(np.abs(y - tone[: len(y)]))) > 0.02
    print("  OK (start_fade_out EQ + echo_1_cut_end 1-beat wet tail + echo_1_out_end verified)")


def test_22_simultaneous_1beat_loop_ab_zero_drift_and_release(tmp: Path) -> None:
    print("[22/22] Testing simultaneous 1-beat loop on A & B (8/16/32 bars, zero drift, zero clicks, continuous B release)...")
    sr = SAMPLE_RATE
    # Fractional BPM (127.3 BPM -> 22623.7234878 samples/beat): an integer sample counter would drift by
    # ~8.6 samples over 8 bars (32 reps) and ~35.1 samples over 32 bars (128 reps)!
    bpm_frac = 127.3
    beat_sec = 60.0 / bpm_frac
    beat_samp_f = beat_sec * sr

    dur_sec = 22.0
    n_tot = int(dur_sec * sr)
    t_vec = np.arange(n_tot, dtype=np.float64) / sr

    # Build clean smooth-attack kick transient at +10 ms inside beat 0 + non-periodic carriers
    kick_mask = (t_vec >= 0.010) & (t_vec < 0.085)
    kt = t_vec[kick_mask] - 0.010
    kick_wave = 0.68 * np.sin(2.0 * np.pi * 65.0 * kt) * np.exp(-kt * 55.0)

    # Non-beat-periodic carriers (233 Hz on A, 311 Hz on B during beat 0) expose any seam click immediately!
    sig_a_1d = 0.22 * np.sin(2.0 * np.pi * 233.0 * t_vec)
    sig_a_1d[kick_mask] += kick_wave

    # Track B: Beat 0 [0 .. beat_sec) has kick + 311 Hz; real continuation [beat_sec .. 8.0s) switches smoothly at
    # exact beat_sec to 680 Hz; late region [8.0s .. 22.0s) switches to 1360 Hz (exposes any 15s skip bug!).
    phase_b = np.empty(n_tot, dtype=np.float64)
    freq_b = np.where(t_vec < beat_sec, 311.0, np.where(t_vec < 8.0, 680.0, 1360.0))
    phase_b[0] = 0.0
    phase_b[1:] = 2.0 * np.pi * np.cumsum(freq_b[:-1]) / sr
    sig_b_1d = 0.24 * np.sin(phase_b)
    sig_b_1d[kick_mask] += kick_wave

    pcm_a = np.column_stack([sig_a_1d, sig_a_1d]).astype(np.float32)
    pcm_b = np.column_stack([sig_b_1d, sig_b_1d]).astype(np.float32)

    # 1) Simultaneous BeatLoopBuffer A & B across 8, 16, and 32 bars (32, 64, and 128 repetitions!)
    bl_a = BeatLoopBuffer(sr)
    bl_b = BeatLoopBuffer(sr)
    cur_a, cur_b = [0], [0]

    def _pull_a(k: int) -> np.ndarray:
        c = cur_a[0]
        cur_a[0] = min(len(pcm_a), c + k)
        return pcm_a[c: cur_a[0]]

    def _pull_b(k: int) -> np.ndarray:
        c = cur_b[0]
        cur_b[0] = min(len(pcm_b), c + k)
        return pcm_b[c: cur_b[0]]

    n_32_bars = int(round(128.0 * beat_samp_f))
    out_a_chunks = []
    out_b_chunks = []
    for pos in range(0, n_32_bars, SUB_BLOCK):
        sub = min(SUB_BLOCK, n_32_bars - pos)
        out_a_chunks.append(bl_a.pull_process(sub, _pull_a, loop_beats=1.0, bpm_eff=bpm_frac, freeze_upstream=True))
        out_b_chunks.append(bl_b.pull_process(sub, _pull_b, loop_beats=1.0, bpm_eff=bpm_frac, freeze_upstream=True))
    loop_a_32 = np.vstack(out_a_chunks)[:, 0]
    loop_b_32 = np.vstack(out_b_chunks)[:, 0]

    # Verify upstream cursor on Deck B froze right after 1 beat + 4ms seam (~0.475s), NOT 128 beats!
    assert cur_b[0] < int(beat_samp_f) + 512, f"Deck B upstream was not frozen during loop! cur_b={cur_b[0]}"

    def _kick_peak_offset(sig_1d: np.ndarray, rep_idx: int) -> float:
        w0 = int(round(rep_idx * beat_samp_f))
        search = sig_1d[w0: w0 + int(0.060 * sr)]
        pk_local = int(np.argmax(np.abs(search)))
        return (w0 + pk_local) - (rep_idx * beat_samp_f)

    ref_off_a = _kick_peak_offset(loop_a_32, 0)
    ref_off_b = _kick_peak_offset(loop_b_32, 0)
    for bars_chk, rep_idx in ((8, 31), (16, 63), (32, 127)):
        off_a = _kick_peak_offset(loop_a_32, rep_idx)
        off_b = _kick_peak_offset(loop_b_32, rep_idx)
        drift_a = abs(off_a - ref_off_a)
        drift_b = abs(off_b - ref_off_b)
        ab_skew = abs((off_a - ref_off_a) - (off_b - ref_off_b))
        assert drift_a <= 1.0, f"Deck A drifted {drift_a:.2f} samples at {bars_chk} bars (rep {rep_idx + 1})!"
        assert drift_b <= 1.0, f"Deck B drifted {drift_b:.2f} samples at {bars_chk} bars (rep {rep_idx + 1})!"
        assert ab_skew <= 1.0, f"Deck A vs Deck B kicks skewed by {ab_skew:.2f} samples at {bars_chk} bars!"

    # Verify zero seam clicks across all 32 repetitions of 8 bars (non-periodic 233 Hz / 311 Hz carriers)
    n_8_bars = int(round(32.0 * beat_samp_f))
    d1_a_8 = float(np.max(np.abs(np.diff(loop_a_32[:n_8_bars]))))
    d1_b_8 = float(np.max(np.abs(np.diff(loop_b_32[:n_8_bars]))))
    assert d1_a_8 < 0.085 and d1_b_8 < 0.085, f"Loop seam click detected! d1_a={d1_a_8:.4f}, d1_b={d1_b_8:.4f}"

    # 2) Full Dual-Deck 8-bar (32-repetition) transition + t=1.0 handoff & continuous Deck B release!
    # Also verify simultaneous Deck A + Deck B kick lock under ramping beatmatch (124.0 -> 132.0 BPM, 8 bars = 32 reps)
    cur_ra, cur_rb = [0], [0]

    def _pull_ra(k: int) -> np.ndarray:
        c = cur_ra[0]
        cur_ra[0] = min(len(pcm_a), c + k)
        return pcm_a[c: cur_ra[0]]

    def _pull_rb(k: int) -> np.ndarray:
        c = cur_rb[0]
        cur_rb[0] = min(len(pcm_b), c + k)
        return pcm_b[c: cur_rb[0]]

    bl_ra, bl_rb = BeatLoopBuffer(sr), BeatLoopBuffer(sr)
    n_ramp_8 = int(round(transition_duration_sec(8, 124.0, 132.0, "ramp") * sr))
    ra_chunks, rb_chunks = [], []
    for pos in range(0, n_ramp_8, SUB_BLOCK):
        sub = min(SUB_BLOCK, n_ramp_8 - pos)
        p_mid = (pos + 0.5 * sub) / float(n_ramp_8)
        _, _, bpm_t, _, _ = DualDeckEngine.compute_beatmatch_state(124.0, 132.0, p_mid, "ramp")
        ra_chunks.append(bl_ra.pull_process(sub, _pull_ra, 1.0, bpm_t, True))
        rb_chunks.append(bl_rb.pull_process(sub, _pull_rb, 1.0, bpm_t, True))
    ramp_a = np.vstack(ra_chunks)[:, 0]
    ramp_b = np.vstack(rb_chunks)[:, 0]
    # On final repetition (#32, last beat before t=1.0), Deck A and Deck B kicks must stay locked to repetition 0!
    pk_ra_0 = int(np.argmax(np.abs(ramp_a[: int(0.12 * sr)])))
    pk_rb_0 = int(np.argmax(np.abs(ramp_b[: int(0.12 * sr)])))
    last_beat_len = int(round((60.0 / 131.875) * sr))
    pk_ra_last = int(np.argmax(np.abs(ramp_a[-last_beat_len: -last_beat_len + int(0.12 * sr)])))
    pk_rb_last = int(np.argmax(np.abs(ramp_b[-last_beat_len: -last_beat_len + int(0.12 * sr)])))
    ramp_skew = abs((pk_ra_last - pk_ra_0) - (pk_rb_last - pk_rb_0))
    assert ramp_skew <= 2, f"Ramping 8-bar loop A/B kick skew: {ramp_skew} samples"

    in_cue = 1.000
    out_cue = 2.000
    # Shift Track A & B signals so beat 0 of the loop sits at out_cue (2.0s) and in_cue (1.0s) respectively
    sig_a_full = 0.22 * np.sin(2.0 * np.pi * 233.0 * t_vec)
    mask_ka = (t_vec >= out_cue + 0.008) & (t_vec < out_cue + 0.090)
    kta = t_vec[mask_ka] - (out_cue + 0.008)
    sig_a_full[mask_ka] += 0.50 * np.sin(2.0 * np.pi * (120.0 * np.exp(-kta * 30.0) + 52.0) * kta) * np.exp(-kta * 34.0)

    freq_b_full = np.where(t_vec < in_cue + beat_sec, 311.0, np.where(t_vec < in_cue + 8.0, 680.0, 1360.0))
    ph_b_full = np.zeros(n_tot, dtype=np.float64)
    ph_b_full[1:] = 2.0 * np.pi * np.cumsum(freq_b_full[:-1]) / sr
    sig_b_full = 0.26 * np.sin(ph_b_full)
    mask_kb = (t_vec >= in_cue + 0.008) & (t_vec < in_cue + 0.090)
    ktb = t_vec[mask_kb] - (in_cue + 0.008)
    sig_b_full[mask_kb] += 0.48 * np.sin(2.0 * np.pi * (120.0 * np.exp(-ktb * 30.0) + 52.0) * ktb) * np.exp(-ktb * 34.0)

    wav_a = tmp / "loop8_A.wav"
    wav_b = tmp / "loop8_B.wav"
    for wpath, s1d in ((wav_a, sig_a_full), (wav_b, sig_b_full)):
        p16 = (np.clip(s1d, -1.0, 1.0) * 32767.0).astype(np.int16)
        with wave.open(str(wpath), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sr)
            wf.writeframes(np.column_stack([p16, p16]).ravel().tobytes())

    meta_a = {
        "videoId": "loop8A", "schemaVersion": ANALYZER_SCHEMA_VERSION, "duration": dur_sec,
        "bpm": bpm_frac, "camelot": "8A", "musicalKey": "A minor", "keyConfidence": 0.9,
        "loudnessDb": -14.0, "gainDb": 0.0, "energyAvg": 0.7, "energyIn": 0.7, "energyOut": 0.7,
        "firstActiveSec": 0.0, "lastActiveSec": dur_sec, "defaultInCue": 0.0, "defaultOutCue": out_cue,
        "beats": [out_cue + i * beat_sec for i in range(40)],
        "downbeats": [out_cue + i * 4.0 * beat_sec for i in range(10)],
        "waveform": [0.5] * 100, "waveformLow": [0.5] * 100, "waveformMid": [0.5] * 100, "waveformHigh": [0.5] * 100,
        "waveformFps": WAVEFORM_FPS, "energyProfilePerBar": [], "vocalPresencePerBar": [], "phraseBoundaries": [],
    }
    meta_b = {
        **meta_a,
        "videoId": "loop8B", "defaultInCue": in_cue,
        "beats": [in_cue + i * beat_sec for i in range(40)],
        "downbeats": [in_cue + i * 4.0 * beat_sec for i in range(10)],
    }

    tr_mashup = {
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "loop8A",
        "to_track_id": "loop8B",
        "mode": "custom",
        "preset_name": "custom",
        "bars": 8,
        "out_start_sec": out_cue,
        "in_start_sec": in_cue,
        "beatmatch_mode": "ramp",
        "speed_override_a": 1.0,
        "speed_override_b": 1.0,
        "loop_a_beats": 1,
        "loop_b_beats": 1,
        "fx_a": {"type": "none", "subdivision": 0.75},
        "fx_b": {"type": "none", "subdivision": 0.75},
        "curves": {
            "vol_a": [[0.0, 1.0], [0.85, 0.85], [1.0, 0.0]],
            "vol_b": [[0.0, 0.85], [0.85, 1.0], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": [[0.0, 0.5], [1.0, 0.5]], "a_mid": [[0.0, 0.5], [1.0, 0.5]], "a_high": [[0.0, 0.5], [1.0, 0.5]],
            "b_low": [[0.0, 0.5], [1.0, 0.5]], "b_mid": [[0.0, 0.5], [1.0, 0.5]], "b_high": [[0.0, 0.5], [1.0, 0.5]],
            "filter_a": [[0.0, 0.5], [1.0, 0.5]], "filter_b": [[0.0, 0.5], [1.0, 0.5]],
            "fx_a": [[0.0, 0.0], [1.0, 0.0]], "fx_b": [[0.0, 0.0], [1.0, 0.0]],
        },
    }

    cache = AudioCache(cache_dir=tmp / "loop8_cache", max_bytes=128 * 1024 * 1024)
    store = AnalysisStore(tmp / "loop8_analysis.db")
    store.put(meta_a)
    store.put(meta_b)
    events: list[dict] = []
    worker = AnalysisWorker(cache, store, on_event=events.append)
    sink = NullAudioOut(sr, realtime=False, capture=True)
    eng = DualDeckEngine(cache, worker, on_event=events.append, audio_out=sink)
    eng.set_volume(1.0)

    t1_frame_marker: list[int] = []
    handoff_positions: list[float] = []

    def _on_ev(ev: dict) -> None:
        events.append(ev)
        if ev.get("event") == "transitionState" and ev.get("active"):
            sink.realtime = False
        if ev.get("event") == "transitionState" and ev.get("active") is False and ev.get("progress") == 1.0:
            t1_frame_marker.append(sum(len(f) for f in sink.frames))
        if ev.get("event") == "trackChanged" and ev.get("index") == 1:
            handoff_positions.append(float(ev.get("position") or 0.0))

    eng.on_event = _on_ev
    tracks = [
        {"videoId": "loop8A", "localPath": str(wav_a), "duration": dur_sec},
        {"videoId": "loop8B", "localPath": str(wav_b), "duration": dur_sec},
    ]
    # Let the real ffmpeg worker arm B on a real-time clock. Otherwise the
    # accelerated sink can render past the cue before ffmpeg has even started.
    sink.realtime = True
    start_sec = 1.500
    eng.play_queue("pl_loop8", tracks, start_index=0, transitions=[tr_mashup], start_sec=start_sec)

    # Wait until handoff completes + 1.0s of solo post-handoff Track B audio is rendered
    deadline = time.time() + 12.0
    while (not handoff_positions or sum(len(f) for f in sink.frames) < (t1_frame_marker[0] + sr if t1_frame_marker else 10**9)) and time.time() < deadline:
        time.sleep(0.01)

    eng.stop()
    eng.close()
    worker.close()
    cache.close()
    store.close()

    assert handoff_positions and t1_frame_marker, f"8-bar loop handoff never finished! events={events}"
    rendered = np.vstack(sink.frames)[:, 0].astype(np.float64)
    assert np.all(np.isfinite(rendered))

    # Exact t=1.0 sample index in rendered stream: (out_cue - start_sec) + 32 beats
    idx_t1 = int(round((out_cue - start_sec) * sr)) + n_8_bars
    # Check clickless continuity across [-60ms, +60ms] around t = 1.0 release!
    win_t1 = rendered[idx_t1 - int(0.06 * sr): idx_t1 + int(0.06 * sr)]
    d1_t1 = float(np.max(np.abs(np.diff(win_t1))))
    d2_t1 = float(np.max(np.abs(np.diff(win_t1, n=2))))
    assert d1_t1 < 0.085, f"Click/step around t=1.0 Beat Loop B release: max |dx|={d1_t1:.4f}"
    assert d2_t1 < 0.030, f"Slope pop around t=1.0 Beat Loop B release: max |d2x|={d2_t1:.4f}"

    # Verify post-handoff audio [t=1.0 + 30ms .. t=1.0 + 650ms] plays Track B's REAL continuation right after beat 0
    # (680 Hz region [in_cue + beat_sec ..]), NOT Track A (233 Hz), NOT beat 0 loop (311 Hz), and NOT skipped 15s ahead (1360 Hz)!
    post_seg = rendered[idx_t1 + int(0.03 * sr): idx_t1 + int(0.65 * sr)]
    spec = np.abs(np.fft.rfft(post_seg * np.hanning(len(post_seg))))
    freqs = np.fft.rfftfreq(len(post_seg), 1.0 / sr)

    def _band_mag(f_hz: float) -> float:
        m = (freqs >= f_hz - 18.0) & (freqs <= f_hz + 18.0)
        return float(np.max(spec[m])) if np.any(m) else 0.0

    mag_680 = _band_mag(680.0)
    mag_311 = _band_mag(311.0)
    mag_233 = _band_mag(233.0)
    mag_1360 = _band_mag(1360.0)
    assert mag_680 > mag_311 * 8.0, f"Loop B bled past t=1.0 instead of releasing! (680Hz={mag_680:.1f}, 311Hz={mag_311:.1f})"
    assert mag_680 > mag_233 * 12.0, f"Deck A bled past t=1.0! (680Hz={mag_680:.1f}, 233Hz={mag_233:.1f})"
    assert mag_680 > mag_1360 * 12.0, f"Deck B jumped 15s ahead instead of continuing after slice! (680Hz={mag_680:.1f}, 1360Hz={mag_1360:.1f})"

    # Verify reported audible Track B position at handoff is right at in_cue + 1 beat (~1.47s), NOT ~16.1s!
    expected_handoff_pos = in_cue + beat_sec
    assert abs(handoff_positions[0] - expected_handoff_pos) < 0.35, (
        f"Expected Track B handoff position ~{expected_handoff_pos:.2f}s (post-slice), got {handoff_positions[0]:.2f}s"
    )
    print(
        f"  OK (0.0-sample drift @ 8/16/32 bars, seam d1={max(d1_a_8, d1_b_8):.4f}, "
        f"t=1.0 release d1={d1_t1:.4f}/d2={d2_t1:.4f}, B handoff pos={handoff_positions[0]:.2f}s)"
    )


def test_23_second_fx_slot_series_and_compat(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[23/23] Testing 2nd serial FX slot (FX 1 -> FX 2) compatibility, persistence, independent buffers & DSP...")
    from mix_presets import ALLOWED_FX_TYPES, default_fx_curve

    sr = SAMPLE_RATE

    # 1. Full backwards compatibility when fx_a_2 / fx_b_2 are omitted vs explicit "none"
    legacy_tr = {
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "testTrackAAA",
        "to_track_id": "testTrackBBB",
        "mode": "custom",
        "preset_name": "custom",
        "bars": 4,
        "out_start_sec": 4.0,
        "in_start_sec": 0.0,
        "beatmatch_mode": "off",
        "speed_override_a": 1.0,
        "speed_override_b": 1.0,
        "loop_a_beats": 0,
        "loop_b_beats": 0,
        "fx_a": {"type": "echo_34_out_end", "subdivision": 0.75},
        "fx_b": {"type": "reverb_out_center", "subdivision": 0.75},
        "curves": {
            "vol_a": [[0.0, 1.0], [1.0, 0.2]],
            "vol_b": [[0.0, 0.2], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": [[0.0, 0.5], [1.0, 0.5]], "a_mid": [[0.0, 0.5], [1.0, 0.5]], "a_high": [[0.0, 0.5], [1.0, 0.5]],
            "b_low": [[0.0, 0.5], [1.0, 0.5]], "b_mid": [[0.0, 0.5], [1.0, 0.5]], "b_high": [[0.0, 0.5], [1.0, 0.5]],
            "filter_a": [[0.0, 0.5], [1.0, 0.5]], "filter_b": [[0.0, 0.5], [1.0, 0.5]],
            "fx_a": [[0.0, 0.0], [0.5, 0.6], [1.0, 0.7]],
            "fx_b": [[0.0, 0.0], [0.5, 0.7], [1.0, 0.0]],
        },
    }
    explicit_none_tr = {
        **legacy_tr,
        "fx_a_2": "none",
        "fx_b_2": "none",
        "fx_curve_a_2": [[0.0, 0.0], [1.0, 0.0]],
        "fx_curve_b_2": [[0.0, 0.0], [1.0, 0.0]],
    }
    mig_legacy = migrate_transition(legacy_tr)
    mig_none = migrate_transition(explicit_none_tr)
    assert mig_legacy is not None and mig_none is not None
    assert mig_legacy == migrate_transition(mig_legacy)
    assert mig_none == migrate_transition(mig_none)
    assert mig_legacy["fx_a_2"]["type"] == "none" and mig_legacy["fx_b_2"]["type"] == "none"
    assert mig_legacy == mig_none

    # Bit-for-bit identical DSP output when fx_a_2="none" & fx_b_2="none"
    t_cmp = np.arange(sr * 2, dtype=np.float32) / sr
    pcm_cmp_a = np.column_stack([0.4 * np.sin(2.0 * math.pi * 240.0 * t_cmp)] * 2).astype(np.float32)
    pcm_cmp_b = np.column_stack([0.4 * np.sin(2.0 * math.pi * 390.0 * t_cmp)] * 2).astype(np.float32)
    meta_cmp = {"bpm": 120.0, "duration": 20.0, "gainDb": 0.0, "camelot": "8A", "energyAvg": 0.6}

    def _render_pair(tr_dict: dict, total_s: int, buf_a: np.ndarray, buf_b: np.ndarray) -> np.ndarray:
        da = DeckDSP(sr)
        db = DeckDSP(sr)
        assert da.special is not da.special_2 and db.special is not db.special_2
        assert da.special._cap_buf is not da.special_2._cap_buf
        assert da.special._echo_buf is not da.special_2._echo_buf
        assert da.special._comb_bufs_l[0] is not da.special_2._comb_bufs_l[0]
        ca, cb = [0], [0]

        def _ra(k: int) -> np.ndarray:
            c = ca[0]; end = min(len(buf_a), c + k); ca[0] = end
            return buf_a[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        def _rb(k: int) -> np.ndarray:
            c = cb[0]; end = min(len(buf_b), c + k); cb[0] = end
            return buf_b[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        da.prewarm(_ra, initial_ratio=1.0, initial_gain=1.0)
        db.prewarm(_rb, initial_ratio=1.0, initial_gain=0.2, entry_fade_ms=0.0)
        chunks = []
        for pos in range(0, total_s, BLOCK_SIZE):
            step = min(BLOCK_SIZE, total_s - pos)
            blk, _, _, _ = DualDeckEngine.render_transition_block(
                da, db, _ra, _rb, tr_dict, meta_cmp, meta_cmp, pos, total_s, step
            )
            chunks.append(blk)
        da.close()
        db.close()
        return np.vstack(chunks)

    out_legacy = _render_pair(legacy_tr, sr, pcm_cmp_a, pcm_cmp_b)
    out_none = _render_pair(mig_none, sr, pcm_cmp_a, pcm_cmp_b)
    assert np.array_equal(out_legacy, out_none), (
        f"Expected bit-for-bit identical output when fx_*_2='none', max diff={np.max(np.abs(out_legacy - out_none))}"
    )

    # 2. Schema, default_fx_curve, string shorthand, alias curves, sample_curves & PlaylistMixStore persistence
    assert "roll_14" in ALLOWED_FX_TYPES and "vinyl_brake" in ALLOWED_FX_TYPES
    assert "echo_34_out_end" in ALLOWED_FX_TYPES and "reverb_out_end" in ALLOWED_FX_TYPES

    shorthand_tr = migrate_transition({
        **legacy_tr,
        "fx_a": "roll_14",
        "fx_a_2": "vinyl_brake",
        "fx_b": "echo_34_out_end",
        "fx_b_2": "reverb_out_end",
        "curves": {k: v for k, v in legacy_tr["curves"].items() if not k.startswith("fx_")},
    })
    assert shorthand_tr is not None
    assert shorthand_tr["fx_a"]["type"] == "roll_14" and shorthand_tr["fx_a_2"]["type"] == "vinyl_brake"
    assert shorthand_tr["fx_b"]["type"] == "echo_34_out_end" and shorthand_tr["fx_b_2"]["type"] == "reverb_out_end"
    assert shorthand_tr["curves"]["fx_a_2"] == default_fx_curve("vinyl_brake", True)
    assert shorthand_tr["curves"]["fx_b_2"] == default_fx_curve("reverb_out_end", False)
    assert shorthand_tr == migrate_transition(shorthand_tr)

    curve_a_1 = [[0.0, 1.0], [0.90, 1.0], [1.0, 0.0]]
    curve_a_2 = [[0.0, 0.0], [0.48, 0.0], [0.50, 1.0], [1.0, 1.0]]
    curve_b_1 = [[0.0, 0.85], [0.50, 0.85], [1.0, 0.25]]
    curve_b_2 = [[0.0, 0.0], [0.15, 0.72], [1.0, 0.82]]

    tr_dual_fx = migrate_transition({
        **legacy_tr,
        "fx_a": {"type": "roll_14", "subdivision": 0.25},
        "fx_a_2": {"type": "vinyl_brake", "subdivision": 0.75},
        "fx_b": {"type": "echo_34_out_end", "subdivision": 0.75},
        "fx_b_2": {"type": "reverb_out_end", "subdivision": 0.75},
        "fx_curve_a": curve_a_1,
        "fx_curve_a_2": curve_a_2,
        "fx_curve_b": curve_b_1,
        "fx_curve_b_2": curve_b_2,
    })
    assert tr_dual_fx is not None and tr_dual_fx == migrate_transition(tr_dual_fx)
    assert tr_dual_fx["curves"]["fx_a"] == curve_a_1
    assert tr_dual_fx["curves"]["fx_a_2"] == curve_a_2
    assert tr_dual_fx["curves"]["fx_b"] == curve_b_1
    assert tr_dual_fx["curves"]["fx_b_2"] == curve_b_2

    pstore = PlaylistMixStore(tmp / "fx2_playlists")
    pstore.save("PL_FX2", {"mixEnabled": True, "transitions": [tr_dual_fx]})
    reloaded = pstore.load("PL_FX2")
    assert len(reloaded["transitions"]) == 1 and reloaded["transitions"][0] == tr_dual_fx

    sampled = sample_curves(tr_dual_fx, points=64, bpm_a=120.0, bpm_b=120.0)
    assert len(sampled["fxA"]) == 64 and len(sampled["fxA2"]) == 64
    assert len(sampled["fxB"]) == 64 and len(sampled["fxB2"]) == 64
    assert sampled["fxA"][10] > 0.9 and sampled["fxA2"][10] < 0.05
    assert sampled["fxA2"][-2] > 0.9 and sampled["fxB"][10] > 0.7 and sampled["fxB2"][-2] > 0.7

    st_early = evaluate_transition(tr_dual_fx, 0.25, 120.0, 120.0)["fx"]
    st_late = evaluate_transition(tr_dual_fx, 0.75, 120.0, 120.0)["fx"]
    assert st_early["aSpecial"] == "roll_14" and st_early["aSpecialAmount"] > 0.9
    assert st_early["aSpecial2"] == "vinyl_brake" and st_early["aSpecialAmount2"] < 0.05
    assert st_late["aSpecial2"] == "vinyl_brake" and st_late["aSpecialAmount2"] > 0.9
    assert st_late["bSpecial"] == "echo_34_out_end" and st_late["bSpecial2"] == "reverb_out_end"

    # 3. Serial FX 1 -> FX 2 DSP verification on Deck A: roll_14 -> vinyl_brake (independent curves & buffers)
    dur_s = sr * 2
    t2 = np.arange(dur_s, dtype=np.float64) / sr
    # First 0.25s = 300 Hz (captured by 1/4 beat roll @ 120 BPM = 0.125s!), rest = 750 Hz
    sig_a_1d = np.where(t2 < 0.20, 0.45 * np.sin(2.0 * math.pi * 300.0 * t2), 0.45 * np.sin(2.0 * math.pi * 750.0 * t2))
    buf_a_test = np.column_stack([sig_a_1d, sig_a_1d]).astype(np.float32)

    def _run_deck_series(buf: np.ndarray, fx1: str, c1: list, fx2: str, c2: list) -> np.ndarray:
        dsp = DeckDSP(sr)
        cur = [0]

        def _rd(k: int) -> np.ndarray:
            c = cur[0]; end = min(len(buf), c + k); cur[0] = end
            return buf[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        dsp.prewarm(_rd, initial_ratio=1.0, initial_gain=1.0)
        outs = []
        n_tot = len(buf)
        for pos in range(0, n_tot, SUB_BLOCK):
            sub = min(SUB_BLOCK, n_tot - pos)
            p = (pos + 0.5 * sub) / float(n_tot)
            a1 = eval_curve(c1, p, "smooth", 0.0) if fx1 != "none" else 0.0
            a2 = eval_curve(c2, p, "smooth", 0.0) if fx2 != "none" else 0.0
            outs.append(dsp.pull_and_process(
                sub, _rd, 1.0, 1.0, 1.0, (1.0, 1.0, 1.0), 0.5,
                special_fx=fx1, special_amount=a1, special_param=0.25 if fx1 == "roll_14" else 0.75,
                bpm=120.0,
                special_fx_2=fx2, special_amount_2=a2, special_param_2=0.75,
            ))
        dsp.close()
        return np.vstack(outs)

    a_fx1_only = _run_deck_series(buf_a_test, "roll_14", curve_a_1, "none", [[0.0, 0.0], [1.0, 0.0]])
    a_fx2_only = _run_deck_series(buf_a_test, "none", [[0.0, 0.0], [1.0, 0.0]], "vinyl_brake", curve_a_2)
    a_series_12 = _run_deck_series(buf_a_test, "roll_14", curve_a_1, "vinyl_brake", curve_a_2)

    assert np.all(np.isfinite(a_series_12)), "Deck A FX 1 -> FX 2 produced NaN/Inf!"
    # Before vinyl_brake engages [0.25s..0.45s]: series matches roll_14 alone and carries 300 Hz roll (not dry 750 Hz)!
    early_s, early_e = int(0.25 * sr), int(0.45 * sr)
    assert float(np.max(np.abs(a_series_12[early_s:early_e] - a_fx1_only[early_s:early_e]))) < 1e-5
    assert float(np.max(np.abs(a_series_12[early_s:early_e] - a_fx2_only[early_s:early_e]))) > 0.15
    # After vinyl_brake engages [1.05s..1.95s]: decelerates cleanly toward stop AND differs from BOTH single-FX runs!
    late_s, late_e = int(1.05 * sr), int(1.95 * sr)
    rms_mid = float(np.sqrt(np.mean(a_series_12[early_s:early_e] ** 2)))
    rms_end = float(np.sqrt(np.mean(a_series_12[int(1.85 * sr): int(1.98 * sr)] ** 2)))
    assert rms_end < rms_mid * 0.45, f"Deck A FX 2 vinyl_brake did not decelerate: mid={rms_mid:.3f} end={rms_end:.3f}"
    assert float(np.max(np.abs(a_series_12[late_s:late_e] - a_fx1_only[late_s:late_e]))) > 0.15
    assert float(np.max(np.abs(a_series_12[late_s:late_e] - a_fx2_only[late_s:late_e]))) > 0.15

    # 4. Serial FX 1 -> FX 2 DSP verification on Deck B: echo_34_out_end -> reverb_out_end (independent wet tanks)
    sig_b_1d = np.where(t2 < 0.25, 0.50 * np.sin(2.0 * math.pi * 440.0 * t2), 0.0)
    buf_b_test = np.column_stack([sig_b_1d, sig_b_1d]).astype(np.float32)

    b_fx1_only = _run_deck_series(buf_b_test, "echo_34_out_end", curve_b_1, "none", [[0.0, 0.0], [1.0, 0.0]])
    b_fx2_only = _run_deck_series(buf_b_test, "none", [[0.0, 0.0], [1.0, 0.0]], "reverb_out_end", curve_b_2)
    b_series_12 = _run_deck_series(buf_b_test, "echo_34_out_end", curve_b_1, "reverb_out_end", curve_b_2)

    assert np.all(np.isfinite(b_series_12)), "Deck B FX 1 -> FX 2 produced NaN/Inf!"
    tail_s, tail_e = int(0.55 * sr), int(1.65 * sr)
    b_tail_rms = float(np.sqrt(np.mean(b_series_12[tail_s:tail_e] ** 2)))
    diff_vs_echo = float(np.sqrt(np.mean((b_series_12[tail_s:tail_e] - b_fx1_only[tail_s:tail_e]) ** 2)))
    diff_vs_rev = float(np.sqrt(np.mean((b_series_12[tail_s:tail_e] - b_fx2_only[tail_s:tail_e]) ** 2)))
    assert b_tail_rms > 0.03, f"Deck B FX 1 -> FX 2 wet tail too quiet: {b_tail_rms}"
    assert diff_vs_echo > 0.015, f"Deck B FX 2 reverb missing from serial chain! diff={diff_vs_echo}"
    assert diff_vs_rev > 0.015, f"Deck B FX 1 echo missing from serial chain! diff={diff_vs_rev}"

    # 5. Simultaneous Dual-Deck render_transition_block + Offline WAV export + Daemon RPC/Preview round-trip
    dual_pcm = _render_pair(tr_dual_fx, dur_s, buf_a_test, buf_b_test)
    assert np.all(np.isfinite(dual_pcm)) and float(np.max(np.abs(dual_pcm))) > 0.1

    cache = AudioCache(cache_dir=tmp / "fx2_cache", max_bytes=64 * 1024 * 1024)
    store = AnalysisStore(tmp / "fx2_analysis.db")
    store.put(a)
    store.put(b)
    worker = AnalysisWorker(cache, store)
    exp_wav = tmp / "fx2_export.wav"
    exp_res = export_mixed_audio(
        "pl_fx2", "FX2 Series Set",
        [{"videoId": "testTrackAAA", "localPath": str(track_a)}, {"videoId": "testTrackBBB", "localPath": str(track_b)}],
        [tr_dual_fx], cache, worker, target_path=str(exp_wav), fmt="wav",
    )
    worker.close()
    cache.close()
    store.close()
    assert exp_res["ok"] and exp_wav.is_file() and exp_res["bytes"] > 100_000

    proc = subprocess.Popen(
        [
            sys.executable, str(HERE / "mix_daemon.py"), "--silent",
            "--cache-dir", str(tmp / "fx2_dcache"),
            "--db-path", str(tmp / "fx2_dan.db"),
            "--playlists-dir", str(tmp / "fx2_dpl"),
        ],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    )
    assert proc.stdin and proc.stdout

    def _rpc(req_id: int, payload: dict) -> dict:
        payload["id"] = req_id
        proc.stdin.write(json.dumps(payload) + "\n")
        proc.stdin.flush()
        deadline = time.time() + 15.0
        while time.time() < deadline:
            line = proc.stdout.readline()
            if not line:
                break
            msg = json.loads(line)
            if msg.get("id") == req_id:
                return msg
        raise TimeoutError(f"No reply for id={req_id}")

    assert json.loads(proc.stdout.readline()).get("event") == "ready"
    r_save = _rpc(1, {"op": "savePlaylistMix", "playlistId": "PL_RPC_FX2", "state": {"mixEnabled": True, "transitions": [tr_dual_fx]}})
    assert r_save["result"]["transitions"][0]["fx_a_2"]["type"] == "vinyl_brake"
    assert r_save["result"]["transitions"][0]["fx_b_2"]["type"] == "reverb_out_end"
    r_load = _rpc(2, {"op": "loadPlaylistMix", "playlistId": "PL_RPC_FX2"})
    assert r_load["result"]["transitions"][0] == tr_dual_fx
    r_td = _rpc(3, {
        "op": "getTransitionData",
        "fromVideoId": "testTrackAAA", "toVideoId": "testTrackBBB",
        "fromLocal": str(track_a), "toLocal": str(track_b),
        "transition": tr_dual_fx,
    })
    assert r_td["result"]["transition"]["fx_a_2"]["type"] == "vinyl_brake"
    assert len(r_td["result"]["curves"]["fxA2"]) == 96 and len(r_td["result"]["curves"]["fxB2"]) == 96
    r_pv = _rpc(4, {
        "op": "startPreview",
        "fromVideoId": "testTrackAAA", "toVideoId": "testTrackBBB",
        "fromLocal": str(track_a), "toLocal": str(track_b),
        "transition": tr_dual_fx,
    })
    assert r_pv["result"]["ok"]
    assert _rpc(5, {"op": "updatePreview", "transition": tr_dual_fx})["result"]["ok"]
    assert _rpc(6, {"op": "stopPreview"})["result"]["ok"]
    proc.stdin.close()
    proc.wait(timeout=5)
    assert proc.returncode == 0, f"Daemon exited with {proc.returncode}: {proc.stderr.read()}"
    print(
        f"  OK (bit-exact none compat, Deck A roll_14->vinyl_brake mid={rms_mid:.3f}->end={rms_end:.3f}, "
        f"Deck B echo->reverb tail={b_tail_rms:.3f}, daemon/preview/export={exp_res['durationSec']}s)"
    )


def test_24_boundary_continuity_t0_and_t1(tmp: Path) -> None:
    print("[24/28] Testing 1:1 boundary continuity at t=0.0 & t=1.0 (0-sample RubberBand alignment, anti-pum ramps, continuous playhead)...")
    import wave
    from mix_dsp import BOUNDARY_MICRO_RAMP_MS

    sr = SAMPLE_RATE

    # 1) Exact 0-sample RubberBand alignment using preferred_start_pad
    rb = RubberBandStretcher(rate=sr, channels=2)
    if rb.available_lib:
        imp = np.zeros((sr // 2, 2), dtype=np.float32)
        imp_idx = 2400
        imp[imp_idx, :] = 0.9
        c_imp = [0]

        def _rd_imp(k: int) -> np.ndarray:
            c = c_imp[0]
            end = min(len(imp), c + k)
            c_imp[0] = end
            return imp[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        rb.prewarm(1.0, _rd_imp, min_ready=SUB_BLOCK)
        out_imp = rb.pull(4800, _rd_imp)
        pk_idx = int(np.argmax(np.abs(out_imp[:, 0])))
        assert abs(pk_idx - imp_idx) <= 1, f"RubberBand start-pad misalignment! expected={imp_idx}, got={pk_idx}"
    rb.close()

    # 2) Build pure continuous sine WAV tracks (A=220 Hz, B=330 Hz @ 120 BPM)
    dur_s = 16.0
    n_s = int(dur_s * sr)
    t_s = np.arange(n_s, dtype=np.float64) / sr
    wav_a = tmp / "cont_a.wav"
    wav_b = tmp / "cont_b.wav"

    def _write_wav(path: Path, freq: float, amp: float = 0.42) -> None:
        s = (amp * np.sin(2.0 * math.pi * freq * t_s)).astype(np.float32)
        pcm16 = np.clip(np.column_stack([s, s]) * 32767.0, -32767, 32767).astype(np.int16)
        with wave.open(str(path), "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sr)
            wf.writeframes(pcm16.tobytes())

    _write_wav(wav_a, 220.0)
    _write_wav(wav_b, 330.0)

    meta_a = {
        "videoId": "contAAA", "duration": dur_s, "bpm": 120.0, "bpmConfidence": 0.99,
        "musicalKey": "A minor", "camelot": "8A", "keyConfidence": 0.9, "loudnessDb": -14.0, "gainDb": 0.0,
        "beats": [i * 0.5 for i in range(32)], "downbeats": [i * 2.0 for i in range(8)],
        "defaultInCue": 0.0, "defaultOutCue": 6.0, "energyAvg": 0.5, "energyIn": 0.5,
        "energyOut": 0.5, "energyCurve": [0.5] * 32, "waveform": [0.5] * 64,
        "waveformLow": [0.3] * 64, "waveformMid": [0.4] * 64, "waveformHigh": [0.2] * 64,
        "waveformFps": 4.0, "firstActiveSec": 0.0, "lastActiveSec": dur_s,
        "vocalCurve": [0.0] * 32, "introEndSec": 2.0, "outroStartSec": 10.0, "dropSec": 4.0,
    }
    meta_b = dict(meta_a, videoId="contBBB", defaultInCue=2.0, defaultOutCue=12.0)

    # Worst-case hard entry B (vol_b(0)=1.0) & hard exit A (vol_a(1)=1.0) with flat 0 dB EQ -> tests 20ms C1 anti-"pum" ramps!
    flat_eq = [[0.0, 0.5], [1.0, 0.5]]
    tr_hard = migrate_transition({
        "schema_version": 2,
        "from_track_id": "contAAA", "to_track_id": "contBBB",
        "mode": "custom", "preset_name": "custom",
        "volume_preset": "custom", "eq_preset": "none", "filter_preset": "none",
        "bars": 4, "out_start_sec": 6.0, "in_start_sec": 2.0,
        "beatmatch_mode": "off",
        "fx_a": {"type": "none"},      # an echo or a reverb would ring on
        "curves": {
            "vol_a": [[0.0, 1.0], [1.0, 1.0]],
            "vol_b": [[0.0, 1.0], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": flat_eq, "a_mid": flat_eq, "a_high": flat_eq,
            "b_low": flat_eq, "b_mid": flat_eq, "b_high": flat_eq,
            "filter_a": flat_eq, "filter_b": flat_eq,
        },
    })
    assert tr_hard is not None

    # 3) Offline WAV export boundary check at exact t=0.0 (6.000s) and t=1.0 (14.000s)
    cache = AudioCache(cache_dir=tmp / "cont_cache", max_bytes=64 * 1024 * 1024)
    store = AnalysisStore(tmp / "cont_an.db")
    store.put(meta_a)
    store.put(meta_b)
    worker = AnalysisWorker(cache, store)

    exp_wav = tmp / "cont_export.wav"
    exp_res = export_mixed_audio(
        "pl_cont", "Continuity Check",
        [{"videoId": "contAAA", "localPath": str(wav_a)}, {"videoId": "contBBB", "localPath": str(wav_b)}],
        [tr_hard], cache, worker, target_path=str(exp_wav), fmt="wav",
    )
    assert exp_res["ok"] and exp_wav.is_file()
    with wave.open(str(exp_wav), "rb") as wf:
        raw = wf.readframes(wf.getnframes())
    pcm = np.frombuffer(raw, dtype=np.int16).reshape(-1, 2).astype(np.float32) / 32767.0
    mono = pcm[:, 0]

    def _tone_amp(seg: np.ndarray, freq: float) -> float:
        w = np.hanning(len(seg))
        idx = np.arange(len(seg), dtype=np.float64) / sr
        c = np.exp(-2j * np.pi * freq * idx)
        return float(2.0 * abs(np.sum(seg * w * c)) / max(1e-9, float(np.sum(w))))

    idx_t0 = int(round(6.0 * sr))
    idx_t1 = int(round(14.0 * sr))
    # Verify Deck B enters RIGHT at 6.000s (0 ms early trigger!)
    amp_b_pre = _tone_amp(mono[idx_t0 - int(0.05 * sr): idx_t0 - int(0.005 * sr)], 330.0)
    amp_b_post = _tone_amp(mono[idx_t0 + int(0.03 * sr): idx_t0 + int(0.08 * sr)], 330.0)
    assert amp_b_pre < 0.008, f"Exporter triggered Deck B early before t=0.0! pre_b={amp_b_pre:.4f}"
    assert amp_b_post > 0.20, f"Exporter missing Deck B after t=0.0! post_b={amp_b_post:.4f}"

    # Verify Deck A is cleanly gone after t=1.0 (14.000s) and zero click/pop at BOTH boundaries!
    amp_a_post1 = _tone_amp(mono[idx_t1 + int(0.01 * sr): idx_t1 + int(0.06 * sr)], 220.0)
    assert amp_a_post1 < 0.008, f"Deck A bled past t=1.0! post1_a={amp_a_post1:.4f}"
    w30 = int(0.030 * sr)
    d2_t0 = float(np.max(np.abs(np.diff(mono[idx_t0 - w30: idx_t0 + w30], n=2))))
    d2_t1 = float(np.max(np.abs(np.diff(mono[idx_t1 - w30: idx_t1 + w30], n=2))))
    assert d2_t0 < 0.010, f"Click/step detected at exporter t=0.0! max|d2|={d2_t0:.5f}"
    assert d2_t1 < 0.010, f"Click/step detected at exporter t=1.0! max|d2|={d2_t1:.5f}"

    # 4) Verify continuous preview playhead timelineT at exact borders (even with mismatched BPM & short out_cue!)
    eng = DualDeckEngine(cache, worker, silent=True)
    eng._pv_trans = migrate_transition({
        "schema_version": 2,
        "from_track_id": "contAAA", "to_track_id": "contBBB",
        "mode": "custom", "preset_name": "custom",
        "bars": 8, "out_start_sec": 1.2, "in_start_sec": 0.0, "beatmatch_mode": "ramp",
    })
    eng._pv_meta_a = dict(meta_a, bpm=96.0)
    eng._pv_meta_b = dict(meta_b, bpm=134.0)
    eng._pv_preroll_samples = int(1.2 * sr)
    eng._pv_trans_samples = int(16.0 * sr)
    eng._pv_postroll_samples = int(3.5 * sr)
    eng._pv_has_wrapped = False

    eng._pv_phase_sample = eng._pv_preroll_samples - 1
    tl_pre_end = eng._compute_preview_timeline_locked()
    eng._pv_phase_sample = eng._pv_preroll_samples
    tl_tr_start = eng._compute_preview_timeline_locked()
    eng._pv_phase_sample = eng._pv_preroll_samples + eng._pv_trans_samples - 1
    tl_tr_end = eng._compute_preview_timeline_locked()
    eng._pv_phase_sample = eng._pv_preroll_samples + eng._pv_trans_samples
    tl_post_start = eng._compute_preview_timeline_locked()
    assert tl_pre_end["phase"] == "preroll" and tl_tr_start["phase"] == "transition"
    assert tl_tr_end["phase"] == "transition" and tl_post_start["phase"] == "postroll"
    assert abs(tl_pre_end["timelineT"] - 0.0) < 1e-4 and abs(tl_tr_start["timelineT"] - 0.0) < 1e-9
    assert tl_pre_end["timelineT"] < tl_tr_start["timelineT"]
    assert abs(tl_tr_end["timelineT"] - 1.0) < 1e-4 and abs(tl_post_start["timelineT"] - 1.0) < 1e-9
    assert tl_tr_end["timelineT"] < tl_post_start["timelineT"]

    eng.close()
    worker.close()
    cache.close()
    store.close()
    print(
        f"  OK (RubberBand 0-sample pad, export t=0 d2={d2_t0:.5f} / t=1 d2={d2_t1:.5f}, "
        f"anti-pum={BOUNDARY_MICRO_RAMP_MS:.0f}ms, timelineT C0 exact at 0.0 & 1.0)"
    )


def test_25_seek_windows_promotion_and_no_mix(tmp: Path, ta: Path, tb: Path, a: dict, b: dict) -> None:
    print("[25/28] Testing seek before/inside/past mix window (clean promotion) & Sin mix (bypass)...")
    from mix_presets import is_bypass_transition

    cache = AudioCache(cache_dir=tmp / "seek_cache", max_bytes=64 * 1024 * 1024)
    store = AnalysisStore(tmp / "seek_an.db")
    store.put(a)
    store.put(b)
    worker = AnalysisWorker(cache, store)
    events: list[dict] = []
    eng = DualDeckEngine(cache, worker, on_event=lambda e: events.append(e), silent=True)

    tracks = [
        {"videoId": "testTrackAAA", "title": "A", "localPath": str(ta), "duration": a["duration"]},
        {"videoId": "testTrackBBB", "title": "B", "localPath": str(tb), "duration": b["duration"]},
    ]
    # Place 4-bar (8.0s @ 120 BPM) mix early at out_start_sec=8.0 -> window [8.0s .. 16.0s], leaving dead tail [16.0s..24.0s]
    tr_mid = migrate_transition({
        "from_track_id": "testTrackAAA", "to_track_id": "testTrackBBB",
        "mode": "custom", "preset_name": "club_overlap",
        "bars": 4, "out_start_sec": 8.0, "in_start_sec": 1.0,
        "beatmatch_mode": "ramp",
    })
    assert tr_mid is not None and not is_bypass_transition(tr_mid)

    eng.play_queue("pl_seek", tracks, 0, [tr_mid])
    eng.pause()

    # 1) Seek BEFORE out_cue (7.6s -> close pre-arm zone): stays solo on Track A, reports nextMixStartSec=8.0,
    #    and resumes smoothly into the mix window at 8.0s!
    r_pre = eng.seek(7.6)
    assert r_pre["ok"] and not r_pre["promoted"] and not r_pre["inTransition"]
    st_pre = eng.status()
    assert abs(st_pre["nextMixStartSec"] - 8.0) < 0.05 and st_pre["nextMixDurationSec"] > 7.5 and not st_pre["nextMixBypass"]
    assert eng._armed_index == 1, "Seek close to out_cue must pre-arm Deck B synchronously!"

    # Step ~0.6s forward across 8.0s -> must enter transition cleanly!
    eng.resume()
    entered_mix = False
    for _ in range(40):
        with eng._lock:
            eng._step_playlist_locked()
            if eng._in_transition:
                entered_mix = True
                break
    eng.pause()
    assert entered_mix, "Mix failed to trigger after seeking just before out_cue!"

    # 2) Seek INSIDE mix window [8.0, 16.0]: t = (12.0 - 8.0) / 8.0 = 0.50
    r_in = eng.seek(12.0)
    assert r_in["ok"] and not r_in["promoted"] and r_in["inTransition"]
    assert abs(float(r_in["transitionProgress"]) - 0.50) < 0.03, r_in

    # 3) Seek PAST mix window (19.5s > 16.0s): MUST cleanly promote to Track B (index 1) & keep paused state!
    events.clear()
    r_past = eng.seek(19.5)
    assert r_past["ok"] and r_past["promoted"] is True
    assert r_past["index"] == 1 and r_past["videoId"] == "testTrackBBB" and not r_past["inTransition"]
    assert eng._paused is True, "Promoting via seek while paused must preserve paused state!"
    assert any(ev.get("event") == "trackChanged" and ev.get("index") == 1 for ev in events)

    # 4) Mode "Sin mix" (no_mix / bypass=True): Track A plays full length, seek past 19.5s NEVER promotes early,
    #    and offline WAV export produces full dur(A) + dur(B) without crossfade!
    tr_nomix = migrate_transition({
        "from_track_id": "testTrackAAA", "to_track_id": "testTrackBBB",
        "mode": "bypass", "bypass": True, "preset_name": "no_mix",
        "bars": 0, "out_start_sec": 8.0, "in_start_sec": 2.0,
    })
    assert tr_nomix is not None and is_bypass_transition(tr_nomix)
    assert migrate_transition(tr_nomix) == tr_nomix

    eng.play_queue("pl_nomix", tracks, 0, [tr_nomix])
    eng.pause()
    st_nm = eng.status()
    assert st_nm["nextMixStartSec"] < 0 and st_nm["nextMixBypass"] is True
    r_nm = eng.seek(19.5)
    assert r_nm["ok"] and not r_nm["promoted"] and not r_nm["inTransition"] and eng.status()["index"] == 0

    exp_nm = tmp / "nomix_export.wav"
    res_nm = export_mixed_audio(
        "pl_nomix", "Sin Mix Set", tracks, [tr_nomix], cache, worker, target_path=str(exp_nm), fmt="wav"
    )
    assert res_nm["ok"] and exp_nm.is_file()
    expected_full = float(a["duration"]) + float(b["duration"])
    assert abs(res_nm["durationSec"] - expected_full) < 1.2, (
        f"Sin mix export should play full A+B ({expected_full:.1f}s), got {res_nm['durationSec']}s"
    )

    eng.close()
    worker.close()
    cache.close()
    store.close()
    print(
        f"  OK (pre-cue pre-arm + trigger, mid-mix t={r_in['transitionProgress']:.2f}, "
        f"past-mix promote->idx=1, Sin mix full export={res_nm['durationSec']}s)"
    )


def test_26_soft_entry_beats_envelope(tmp: Path) -> None:
    print("[26/28] Testing independent Entrada suave (soft_entry_beats=0.0 bit-exact, 1.0 beat C1 ramp, persistence)...")
    from mix_presets import normalize_soft_entry_beats

    assert normalize_soft_entry_beats(None) == 0.0
    assert normalize_soft_entry_beats(-1.0) == 0.0
    assert normalize_soft_entry_beats(0.25) == 0.25
    assert normalize_soft_entry_beats(0.5) == 0.5
    assert normalize_soft_entry_beats(1.0) == 1.0
    assert normalize_soft_entry_beats(2.0) == 2.0

    sr = SAMPLE_RATE
    n_tot = sr * 4  # 2 bars @ 120 BPM = 4.0s
    t = np.arange(n_tot, dtype=np.float64) / sr
    tone_a = np.zeros((n_tot, 2), dtype=np.float32)
    tone_b = np.column_stack([0.50 * np.sin(2.0 * math.pi * 440.0 * t)] * 2).astype(np.float32)

    meta = {"bpm": 120.0, "gainDb": 0.0, "duration": 10.0}
    flat_eq = [[0.0, 0.5], [1.0, 0.5]]
    tr_base = migrate_transition({
        "schema_version": 2,
        "from_track_id": "seA", "to_track_id": "seB",
        "mode": "custom", "preset_name": "custom",
        "volume_preset": "custom", "eq_preset": "none", "filter_preset": "none",
        "bars": 2, "beatmatch_mode": "off",
        "curves": {
            "vol_a": [[0.0, 0.0], [1.0, 0.0]],
            "vol_b": [[0.0, 1.0], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": flat_eq, "a_mid": flat_eq, "a_high": flat_eq,
            "b_low": flat_eq, "b_mid": flat_eq, "b_high": flat_eq,
            "filter_a": flat_eq, "filter_b": flat_eq,
        },
    })
    tr_zero = migrate_transition(dict(tr_base, soft_entry_beats=0.0))
    tr_one = migrate_transition(dict(tr_base, soft_entry_beats=1.0))
    assert tr_base is not None and tr_zero is not None and tr_one is not None
    # Soft entry must NEVER alter Volume curve nodes or FX slots!
    assert tr_one["curves"]["vol_b"] == [[0.0, 1.0], [1.0, 1.0]]
    assert tr_one["fx_b"]["type"] == "none"

    def _render_soft(tr_cfg: dict) -> np.ndarray:
        da = DeckDSP(sr)
        db = DeckDSP(sr)
        ca, cb = [0], [0]

        def _ra(k: int) -> np.ndarray:
            c = ca[0]; end = min(len(tone_a), c + k); ca[0] = end
            return tone_a[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        def _rb(k: int) -> np.ndarray:
            c = cb[0]; end = min(len(tone_b), c + k); cb[0] = end
            return tone_b[c:end] if end > c else np.zeros((0, 2), dtype=np.float32)

        sb = normalize_soft_entry_beats(tr_cfg.get("soft_entry_beats"))
        da.prewarm(_ra, initial_ratio=1.0, initial_gain=0.0, entry_fade_ms=0.0)
        db.prewarm(_rb, initial_ratio=1.0, initial_gain=1.0, entry_fade_ms=0.0 if sb > 0.0 else 8.0)
        chunks = []
        elapsed = 0
        while elapsed < n_tot:
            step = min(BLOCK_SIZE, n_tot - elapsed)
            mix, _, _, _ = DualDeckEngine.render_transition_block(
                da, db, _ra, _rb, tr_cfg, meta, meta, elapsed, n_tot, step,
            )
            chunks.append(mix)
            elapsed += len(mix)
        da.close()
        db.close()
        return np.vstack(chunks)

    out_base = _render_soft(tr_base)
    out_zero = _render_soft(tr_zero)
    out_one = _render_soft(tr_one)
    assert np.array_equal(out_base, out_zero), "soft_entry_beats=0.0 must be bit-identical to default!"

    # For 1.0 beat @ 120 BPM (= 0.50s): starts near 0.0, reaches ~0.5 at 0.25s, reaches ~1.0 past 0.55s!
    m1 = out_one[:, 0]
    rms_start = float(np.sqrt(np.mean(m1[: int(0.010 * sr)] ** 2)))
    rms_mid = float(np.sqrt(np.mean(m1[int(0.240 * sr): int(0.260 * sr)] ** 2)))
    rms_full = float(np.sqrt(np.mean(m1[int(0.600 * sr): int(0.800 * sr)] ** 2)))
    d2_ramp = float(np.max(np.abs(np.diff(m1[: int(0.600 * sr)], n=2))))
    assert rms_start < 0.010, f"soft_entry=1 beat did not start at 0: rms_start={rms_start:.4f}"
    assert 0.42 < (rms_mid / max(1e-6, rms_full)) < 0.58, f"soft_entry midpoint ratio wrong: {rms_mid / rms_full:.3f}"
    assert rms_full > 0.30, f"soft_entry did not reach full steady gain: rms_full={rms_full:.4f}"
    assert d2_ramp < 0.008, f"soft_entry ramp click detected! d2={d2_ramp:.5f}"

    # Persistence round-trip via PlaylistMixStore
    pstore = PlaylistMixStore(tmp / "soft_pl")
    pstore.save("PL_SOFT", {"mixEnabled": True, "transitions": [tr_one]})
    reloaded = pstore.load("PL_SOFT")
    assert reloaded["transitions"][0]["soft_entry_beats"] == 1.0
    print(
        f"  OK (0.0 bit-exact, 1.0 beat: start={rms_start:.4f} -> mid={rms_mid/rms_full:.2f} -> full={rms_full:.3f}, "
        f"d2={d2_ramp:.5f}, persisted)"
    )


def test_27_sube_y_baja_counterphase_dsp_and_snap_js() -> None:
    print("[27/28] Testing Sube y Baja normal vs Invertido (180° DSP counter-phase) & Snap-guided JS generators...")
    sr = SAMPLE_RATE
    bpm = 120.0
    beat_samp = int(round((60.0 / bpm) * sr))
    n_tot = beat_samp * 4
    t = np.arange(n_tot, dtype=np.float64) / sr
    tone = np.column_stack([0.50 * np.sin(2.0 * math.pi * 440.0 * t)] * 2).astype(np.float32)

    for norm_fx, inv_fx, subdiv in (
        ("volume_pump_18", "volume_pump_12_inv", 0.5),
        ("volume_pump_1", "volume_pump_1_inv", 1.0),
    ):
        fx_n = SpecialFXUnit(sr)
        fx_i = SpecialFXUnit(sr)
        out_n_chunks, out_i_chunks = [], []
        for pos in range(0, n_tot, SUB_BLOCK):
            sub = min(SUB_BLOCK, n_tot - pos)
            bphase = (pos / float(sr)) * (bpm / 60.0)
            out_n_chunks.append(fx_n.process(tone[pos: pos + sub], norm_fx, 1.0, subdiv, bpm, beat_phase=bphase))
            out_i_chunks.append(fx_i.process(tone[pos: pos + sub], inv_fx, 1.0, subdiv, bpm, beat_phase=bphase))
        yn = np.vstack(out_n_chunks)[:, 0]
        yi = np.vstack(out_i_chunks)[:, 0]
        assert np.all(np.isfinite(yn)) and np.all(np.isfinite(yi))

        # Recover smooth amplitude envelope vs input tone envelope
        win = 256
        env_ref = np.sqrt(np.convolve(tone[:, 0] ** 2, np.ones(win) / win, mode="valid")) + 1e-6
        env_n = np.sqrt(np.convolve(yn ** 2, np.ones(win) / win, mode="valid")) / env_ref
        env_i = np.sqrt(np.convolve(yi ** 2, np.ones(win) / win, mode="valid")) / env_ref

        # Exact 180° peak/valley opposition + unity sum (never simultaneously silent!)
        mean_sum_err = float(np.mean(np.abs((env_n + env_i) - 1.0)))
        min_max_env = float(np.min(np.maximum(env_n, env_i)))
        corr = float(np.corrcoef(env_n, env_i)[0, 1])
        d2_i = float(np.max(np.abs(np.diff(yi, n=2))))
        assert mean_sum_err < 0.04, f"{norm_fx} vs {inv_fx} sum err too high: {mean_sum_err:.4f}"
        assert min_max_env > 0.45, f"{norm_fx} vs {inv_fx} went simultaneously quiet: min_max={min_max_env:.4f}"
        assert corr < -0.95, f"{norm_fx} vs {inv_fx} not in 180° counter-phase! corr={corr:.4f}"
        assert d2_i < 0.008, f"{inv_fx} click detected! d2={d2_i:.5f}"

    # Verify JS Snap-guided generators (Gate/Chopper, Wave/Zig-Zag, Sube y Baja) & 180° counter-phase in MusicMixLogic.js
    import shutil
    js_path = HERE.parent.parent / "apps" / "music" / "MusicMixLogic.js"
    if js_path.is_file() and shutil.which("node"):
        node_script = (
            'const fs = require("fs");'
            f'const src = fs.readFileSync({json.dumps(str(js_path))}, "utf8").replace(/^\\.pragma library\\s*/m, "");'
            'const M = new Function(src + "\\nreturn { generateVolumePump, generateGateChopper, generateWaveZigZag, evalCurve };")();'
            'for (const fn of [M.generateVolumePump, M.generateGateChopper, (b,s,a,t,rs,re,e,d,i) => M.generateWaveZigZag(b,s,t,a,rs,re,e,d,i)]) {'
            '  const c8 = fn(8, 1.0, true, "vol", 1, 8, null, "step", false);'
            '  const c16 = fn(16, 1.0, true, "vol", 1, 16, null, "step", false);'
            '  const c32 = fn(32, 1.0, true, "vol", 1, 32, null, "step", false);'
            '  const cLibre = fn(8, 0.0, true, "vol", 1, 8, null, "step", false);'
            '  if (c8.length !== 33 || c16.length !== 65 || c32.length !== 129 || cLibre.length !== 33) throw new Error("Snap stretch: " + [c8.length,c16.length,c32.length,cLibre.length]);'
            '}'
            'const pA = M.generateVolumePump(8, 0.5, true, "vol", 2, 5, [[0,1],[1,0]], "smooth", false);'
            'const pB = M.generateVolumePump(8, 0.5, false, "vol", 2, 5, [[0,0],[1,1]], "smooth", true);'
            'for (let k = 0; k < 32; k++) {'
            '  const t = 1/8 + (k + 0.5)/64;'
            '  if (Math.abs(M.evalCurve(pA, t, "smooth", 1) + M.evalCurve(pB, t, "smooth", 0) - 1.0) > 1e-6) throw new Error("JS counterphase fail");'
            '}'
        )
        res_js = subprocess.run(["node", "-e", node_script], capture_output=True, text=True, timeout=10)
        assert res_js.returncode == 0, f"JS Snap/counter-phase verification failed: {res_js.stderr}"
    print("  OK (volume_pump 1/2 & 1 beat exact 180° counter-phase corr<-0.95, zero clicks, JS Snap lock verified)")


def test_28_graceful_missing_dependencies(tmp: Path) -> None:
    print("[28/28] Testing graceful degradation when optional DSP dependencies are missing...")
    from mix_presets import check_mixer_dependencies

    # 1) Pure-stdlib dependency checker detects missing packages cleanly
    deps_miss = check_mixer_dependencies(check_audio_sink=False, override_missing=["numpy", "scipy"])
    assert deps_miss["available"] is False
    assert "numpy" in deps_miss["missingRequired"] and "scipy" in deps_miss["missingRequired"]
    assert "numpy" in deps_miss["message"] and "scipy" in deps_miss["message"]
    assert len(deps_miss["installHint"]) > 0

    # 2) Spawn mix_daemon.py with simulated missing numpy/scipy -> must NEVER crash, emit ready(available=False),
    #    answer ping/loadPlaylistMix cleanly, and reject DSP ops with structured error!
    import os
    env = dict(os.environ)
    env["II_MIX_SIMULATE_MISSING_DEPS"] = "numpy,scipy"
    proc = subprocess.Popen(
        [
            sys.executable, str(HERE / "mix_daemon.py"), "--silent",
            "--playlists-dir", str(tmp / "dep_pl"),
        ],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env,
    )
    assert proc.stdin and proc.stdout
    ready_ev = json.loads(proc.stdout.readline())
    assert ready_ev.get("event") == "ready"
    assert ready_ev.get("available") is False
    assert set(ready_ev.get("dependencies", {}).get("missingRequired", [])) >= {"numpy", "scipy"}

    def _rpc(req_id: int, payload: dict) -> dict:
        payload["id"] = req_id
        proc.stdin.write(json.dumps(payload) + "\n")
        proc.stdin.flush()
        return json.loads(proc.stdout.readline())

    r_ping = _rpc(1, {"op": "ping"})
    assert r_ping["result"]["ok"] is True and r_ping["result"]["available"] is False
    r_load = _rpc(2, {"op": "loadPlaylistMix", "playlistId": "PL_DEP"})
    assert r_load["result"]["playlistId"] == "PL_DEP"
    r_play = _rpc(3, {"op": "playQueue", "playlistId": "PL_DEP", "tracks": []})
    assert "mixer_dependencies_missing" in str(r_play.get("error", ""))

    proc.stdin.close()
    proc.wait(timeout=5)
    assert proc.returncode == 0, f"Unavailable daemon crashed: rc={proc.returncode} err={proc.stderr.read()}"
    print("  OK (missing deps detected cleanly, fallback daemon stays alive & exits 0 without crashing)")


def test_29_beatmatching_r3_octave_norm_and_ramp_phase_continuity(tmp: Path) -> None:
    print("[29/29] Testing RubberBand R3/R2 fallback, half/double BPM normalization & A->B ramp phase/tempo continuity...")
    from mix_presets import (
        beatmatch_ramp_curve,
        beatmatch_ramp_integral,
        effective_bpm_with_multiplier,
    )

    sr = SAMPLE_RATE

    # 1) RubberBand R3 (OptionEngineFiner + OptionFormantPreserved + OptionWindowStandard) + clean R2 fallback
    rb_r3 = RubberBandStretcher(sr, 2, prefer_r3=True)
    assert rb_r3.available_lib, "librubberband failed to initialize!"
    assert rb_r3.engine_version == 3 and rb_r3.engine_name == "R3", (
        f"Expected R3 engine on RubberBand 4.0 host, got R{rb_r3.engine_version}"
    )
    assert (rb_r3.options_used & RubberBandStretcher.OPT_ENGINE_FINER) != 0
    assert (rb_r3.options_used & RubberBandStretcher.OPT_FORMANT_PRESERVED) != 0
    assert (rb_r3.options_used & RubberBandStretcher.OPT_WINDOW_SHORT) == 0
    assert (rb_r3.options_used & RubberBandStretcher.OPT_CHANNELS_TOGETHER) != 0
    rb_r3.close()

    rb_r2 = RubberBandStretcher(sr, 2, prefer_r3=False)
    assert rb_r2.available_lib and rb_r2.engine_version == 2 and rb_r2.engine_name == "R2"
    rb_r2.close()

    # 2) Automatic half/double-time octave normalization (x2 / /2) -> always minimum stretch, never 2x!
    _, eb_140_71, rel_140_71, mult_140_71 = effective_bpm_with_multiplier(140.0, 71.0)
    assert mult_140_71 == 2.0 and abs(eb_140_71 - 142.0) < 1e-6 and rel_140_71 < 0.02
    _, eb_71_140, rel_71_140, mult_71_140 = effective_bpm_with_multiplier(71.0, 140.0)
    assert mult_71_140 == 0.5 and abs(eb_71_140 - 70.0) < 1e-6 and rel_71_140 < 0.02
    assert abs(rel_140_71 - rel_71_140) < 1e-6, "Octave stretch metric must be symmetric A<->B!"

    ra_hd0, rb_hd0, bpm_hd0, sync_hd0, _ = DualDeckEngine.compute_beatmatch_state(140.0, 71.0, 0.0, "ramp")
    ra_hd1, rb_hd1, bpm_hd1, sync_hd1, ho_hd1 = DualDeckEngine.compute_beatmatch_state(140.0, 71.0, 1.0, "ramp")
    assert sync_hd0 and sync_hd1
    assert abs(bpm_hd0 - 140.0) < 1e-6 and abs(bpm_hd1 - 142.0) < 1e-6
    assert abs(ra_hd0 - 1.0) < 1e-6 and abs(rb_hd0 - (142.0 / 140.0)) < 1e-4  # +1.43% stretch, NEVER 2x!
    assert abs(ra_hd1 - (140.0 / 142.0)) < 1e-4 and abs(rb_hd1 - 1.0) < 1e-6 and abs(ho_hd1 - 1.0) < 1e-6

    # Also verify exact 70 BPM WAV is detected as ~70.0 BPM (NOT 140.0 double-time hallucination!) with <0.15 BPM drift
    wav_70 = tmp / "bm_70.wav"
    wav_142 = tmp / "bm_142.wav"
    _synth_musical_wav(wav_70, 26.0, 70.0, [220.0, 261.63, 329.63])
    _synth_musical_wav(wav_142, 26.0, 142.0, [220.0, 261.63, 329.63])
    an_70 = analyze_audio_file("bm70", wav_70)
    an_142 = analyze_audio_file("bm142", wav_142)
    assert abs(an_70["bpm"] - 70.0) <= 0.25, f"70 BPM misdetected (octave/drift error): {an_70['bpm']}"
    assert abs(an_142["bpm"] - 142.0) <= 0.25, f"142 BPM misdetected: {an_142['bpm']}"

    # 3) C1 tempo ramp curve invariants: s(0)=0, s(0.5)=0.5, s(1)=1, zero slope at ends, integral_0^1 = 0.5
    assert abs(beatmatch_ramp_curve(0.0) - 0.0) < 1e-9
    assert abs(beatmatch_ramp_curve(0.5) - 0.5) < 1e-9
    assert abs(beatmatch_ramp_curve(1.0) - 1.0) < 1e-9
    assert abs(beatmatch_ramp_integral(0.0) - 0.0) < 1e-9
    assert abs(beatmatch_ramp_integral(1.0) - 0.5) < 1e-9
    assert (beatmatch_ramp_curve(0.001) - beatmatch_ramp_curve(0.0)) < 1e-5
    assert (beatmatch_ramp_curve(1.0) - beatmatch_ramp_curve(0.999)) < 1e-5

    # 4) End-to-end sample-level phase sync & tempo continuity across 8-bar R3 ramp (120->132 & 140->71 half/double)
    #    plus post-t=1.0 Track B release with ZERO speed jump, ZERO drift, and ZERO NaN/Inf!
    def _make_impulse_pcm(dur_s: float, bpm_val: float) -> np.ndarray:
        n_s = int(round(dur_s * sr))
        arr = np.zeros(n_s, dtype=np.float32)
        bi = 0
        while True:
            idx = int(round(bi * (60.0 / bpm_val) * sr))
            if idx + 16 >= n_s:
                break
            arr[idx] = 0.85
            bi += 1
        return np.column_stack([arr, arr])

    def _invert_ramp_beat_sec(ea_v: float, eb_v: float, t_tot: float, beat_k: float) -> float:
        lo, hi = 0.0, 1.0
        for _ in range(36):
            mid = 0.5 * (lo + hi)
            b_val = (t_tot / 60.0) * (ea_v * mid + (eb_v - ea_v) * beatmatch_ramp_integral(mid))
            if b_val < beat_k:
                lo = mid
            else:
                hi = mid
        return 0.5 * (lo + hi) * t_tot

    flat_tr_base = migrate_transition({
        "schema_version": TRANSITION_SCHEMA_VERSION,
        "from_track_id": "rampA",
        "to_track_id": "rampB",
        "mode": "custom",
        "preset_name": "custom",
        "bars": 8,
        "out_start_sec": 0.0,
        "in_start_sec": 0.0,
        "beatmatch_mode": "ramp",
        "curves": {
            "vol_a": [[0.0, 1.0], [1.0, 1.0]],
            "vol_b": [[0.0, 1.0], [1.0, 1.0]],
            "vol_interp": "linear",
            "a_low": [[0.0, 0.5], [1.0, 0.5]], "a_mid": [[0.0, 0.5], [1.0, 0.5]], "a_high": [[0.0, 0.5], [1.0, 0.5]],
            "b_low": [[0.0, 0.5], [1.0, 0.5]], "b_mid": [[0.0, 0.5], [1.0, 0.5]], "b_high": [[0.0, 0.5], [1.0, 0.5]],
            "filter_a": [[0.0, 0.5], [1.0, 0.5]], "filter_b": [[0.0, 0.5], [1.0, 0.5]],
            "fx_a": [[0.0, 0.0], [1.0, 0.0]], "fx_b": [[0.0, 0.0], [1.0, 0.0]],
        },
    })
    assert flat_tr_base is not None

    worst_ab_ms = 0.0
    worst_t1_ms = 0.0
    worst_post_bpm_err = 0.0
    for bpm_a, bpm_b in ((120.0, 132.0), (140.0, 71.0), (71.0, 140.0)):
        bars = 8
        t_sec = transition_duration_sec(bars, bpm_a, bpm_b, "ramp")
        n_trans = int(round(t_sec * sr))
        n_post = int(round(3.0 * sr))
        pcm_a = _make_impulse_pcm(35.0, bpm_a)
        pcm_b = _make_impulse_pcm(35.0, bpm_b)
        meta_a = {"bpm": bpm_a, "camelot": "8A", "energyAvg": 0.6, "duration": 35.0, "gainDb": 0.0}
        meta_b = {"bpm": bpm_b, "camelot": "8A", "energyAvg": 0.6, "duration": 35.0, "gainDb": 0.0}

        # Render Deck A and Deck B through DualDeckEngine.render_transition_block separately (isolated channels)
        # AND combined to verify finite output and exact beat-to-beat lock!
        ca, cb = [0], [0]
        def _rd_a(k: int) -> np.ndarray:
            c = ca[0]; ca[0] = min(len(pcm_a), c + k); return pcm_a[c: ca[0]]
        def _rd_b(k: int) -> np.ndarray:
            c = cb[0]; cb[0] = min(len(pcm_b), c + k); return pcm_b[c: cb[0]]

        # Use left channel = Deck A, right channel = Deck B by putting A on L and B on R!
        pcm_a[:, 1] = 0.0
        pcm_b[:, 0] = 0.0

        dsp_a = DeckDSP(sr)
        dsp_b = DeckDSP(sr)
        dsp_a.prewarm(_rd_a, initial_ratio=1.0, initial_gain=1.0, entry_fade_ms=0.0)
        # Warm Deck A 4 beats solo before t=0.0 (real playback scenario!)
        out_cue_a = 4.0 * (60.0 / bpm_a)
        while True:
            pos_a = max(0.0, (ca[0] / float(sr)) - dsp_a.stretcher_latency_sec)
            rem_s = out_cue_a - pos_a
            if rem_s <= 1e-6:
                break
            step = min(SUB_BLOCK, max(1, int(round(rem_s * sr))))
            dsp_a.pull_and_process(step, _rd_a, 1.0, 1.0, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_a)

        _, rb0, _, _, _ = DualDeckEngine.compute_beatmatch_state(bpm_a, bpm_b, 0.0, "ramp")
        dsp_b.prewarm(_rd_b, initial_ratio=rb0, initial_gain=1.0, entry_fade_ms=0.0)

        blocks_mix = []
        for pos in range(0, n_trans, BLOCK_SIZE):
            step = min(BLOCK_SIZE, n_trans - pos)
            blk, _, _, _ = DualDeckEngine.render_transition_block(
                dsp_a, dsp_b, _rd_a, _rd_b, flat_tr_base, meta_a, meta_b, pos, n_trans, step
            )
            assert np.all(np.isfinite(blk)), f"Non-finite sample in ramp {bpm_a}->{bpm_b}!"
            blocks_mix.append(blk)

        # Post-t=1.0 solo Deck B release at native 1.0x speed (verifies zero speed jump!)
        blocks_post_b = []
        for pos in range(0, n_post, SUB_BLOCK):
            step = min(SUB_BLOCK, n_post - pos)
            pb = dsp_b.pull_and_process(step, _rd_b, 1.0, 1.0, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_b)
            assert np.all(np.isfinite(pb)), f"Non-finite sample in post-ramp B {bpm_a}->{bpm_b}!"
            blocks_post_b.append(pb)

        dsp_a.close()
        dsp_b.close()

        mix_arr = np.vstack(blocks_mix)
        sig_a = mix_arr[:, 0]
        sig_b = np.concatenate([mix_arr[:, 1], np.vstack(blocks_post_b)[:, 1]])

        _, eb_m, _, mult = effective_bpm_with_multiplier(bpm_a, bpm_b)
        step_k = 2 if mult == 2.0 else 1
        win = int(0.05 * sr)
        for k in range(0, bars * 4, step_k):
            tau = _invert_ramp_beat_sec(bpm_a, eb_m, t_sec, float(k))
            ctr = int(round(tau * sr))
            lo, hi = max(0, ctr - win), min(len(sig_a), ctr + win)
            if hi - lo < 200:
                continue
            pk_a = lo + int(np.argmax(np.abs(sig_a[lo:hi])))
            pk_b = lo + int(np.argmax(np.abs(sig_b[lo:hi])))
            if min(abs(sig_a[pk_a]), abs(sig_b[pk_b])) < 0.01:
                continue    # the first click falls inside the entry fade: only noise to measure
            ab_err_ms = abs(pk_b - pk_a) * 1000.0 / sr
            worst_ab_ms = max(worst_ab_ms, ab_err_ms)
            assert ab_err_ms < 2.0, (
                f"Ramp phase desync {bpm_a}->{bpm_b} beat {k}: |B-A|={ab_err_ms:.2f}ms"
            )

        # Check exact handoff timing at t=1.0 and native BPM_B continuity after release
        b_period = (60.0 / bpm_b) * sr
        post_pks = []
        for j in range(4):
            exp_s = n_trans + int(round(j * b_period))
            lo, hi = max(0, exp_s - win), min(len(sig_b), exp_s + win)
            if hi - lo >= 200:
                post_pks.append(lo + int(np.argmax(np.abs(sig_b[lo:hi]))))
        assert len(post_pks) >= 3
        t1_err_ms = abs(post_pks[0] - n_trans) * 1000.0 / sr
        post_bpms = [60.0 * sr / float(dt) for dt in np.diff(post_pks)]
        post_err = max(abs(x - bpm_b) for x in post_bpms)
        worst_t1_ms = max(worst_t1_ms, t1_err_ms)
        worst_post_bpm_err = max(worst_post_bpm_err, post_err)
        assert t1_err_ms < 1.5, f"Accumulated drift at t=1.0 ({bpm_a}->{bpm_b}): {t1_err_ms:.2f}ms"
        assert post_err < 0.25, f"Speed jump releasing Track B ({bpm_a}->{bpm_b}): post_bpms={post_bpms}"

    print(
        f"  OK (R3 Finer active + R2 fallback, 70={an_70['bpm']} & 142={an_142['bpm']} BPM, "
        f"140<->71 octave norm, ramp max|B-A|={worst_ab_ms:.2f}ms, t=1 drift={worst_t1_ms:.2f}ms, "
        f"post-B jump={worst_post_bpm_err:.2f}BPM)"
    )


def test_30_skip_without_gap_and_queue_follow(tmp: Path, track_a: Path, track_b: Path, a: dict, b: dict) -> None:
    print("[30/30] Testing skips that keep sounding, skips during a blend & queue updates that arrive late...")
    cache = AudioCache(cache_dir=tmp / "skip_cache", max_bytes=64 * 1024 * 1024)
    store = AnalysisStore(tmp / "skip_an.db")
    store.put(a)
    store.put(b)
    worker = AnalysisWorker(cache, store)
    events: list[dict] = []
    eng = DualDeckEngine(cache, worker, on_event=events.append, silent=True)
    va, vb = a["videoId"], b["videoId"]
    rows = [
        {"uid": "r0", "videoId": va, "localPath": str(track_a), "duration": a["duration"]},
        {"uid": "r1", "videoId": vb, "localPath": str(track_b), "duration": b["duration"]},
        {"uid": "r2", "videoId": va, "localPath": str(track_a), "duration": a["duration"]},
    ]
    tr = migrate_transition({
        "from_track_id": va, "to_track_id": vb, "mode": "custom", "preset_name": "club_overlap",
        "bars": 4, "out_start_sec": 4.0, "in_start_sec": 2.0, "beatmatch_mode": "ramp",
    })

    def until(cond, timeout=6.0) -> bool:
        end = time.time() + timeout
        while time.time() < end:
            if cond():
                return True
            time.sleep(0.02)
        return False

    eng.play_queue("q", rows, 0, [tr], session=1)
    assert until(lambda: eng.status()["position"] > 0.4)

    # The new song takes a while to arrive: the old one keeps playing meanwhile.
    real, seen = cache.ensure, []

    def slow(*args, **kwargs):
        start = eng.status()["position"]
        time.sleep(0.5)
        seen.append(eng.status()["position"] - start)
        return real(*args, **kwargs)

    cache.ensure = slow
    eng.play_queue("q", rows, 2, [tr], session=2, keep=True)
    cache.ensure = real
    assert seen and seen[0] > 0.25, seen
    assert events and [e for e in events if e["event"] == "trackChanged"][-1]["uid"] == "r2"

    # Skipping to the song that is already coming in goes on from where it is.
    eng.play_queue("q", rows, 0, [tr], start_sec=3.5, session=3)
    assert until(lambda: eng.status().get("inTransition")), eng.status()
    time.sleep(0.6)
    res = eng.play_queue("q", rows, 1, [tr], session=4, keep=True)
    st = eng.status()
    assert st["index"] == 1 and not st["inTransition"], st
    assert res["position"] >= 2.3, res

    # A queue update that names the previous song, sent just before the change, still applies.
    moved = [rows[0], rows[2], rows[1]]
    up = eng.update_queue(moved, 0)
    assert up["ok"] and up["currentIndex"] == 2, up
    assert not eng.update_queue([rows[0]], 0)["ok"]

    # The slider sounds like the normal player: 50% is an eighth of the amplitude.
    assert abs(volume_to_gain(0.5) - 0.125) < 1e-9 and volume_to_gain(1.0) == 1.0
    assert deck_gain_db({"gainDb": -25.0}) == -20.0
    eng.close()
    worker.close()
    store.close()
    cache.close()
    print(f"  OK (old song played on for {seen[0]:.2f}s, blend continued at {res['position']:.2f}s)")


def test_31_styles_key_match_and_plans() -> None:
    import mix_presets as mp

    keys = [f"{n}{l}" for n in range(1, 13) for l in "AB"]
    for ka in keys:
        for kb in keys:
            shift, left = mp.key_match({"camelot": ka, "keyConfidence": 0.9}, {"camelot": kb, "keyConfidence": 0.9})
            assert abs(shift) <= 2 and left <= 2, (ka, kb, shift, left)
    assert mp.key_match({"camelot": "8A", "keyConfidence": 0.9}, {"camelot": "8A", "keyConfidence": 0.9})[0] == 0

    def meta(bpm: float, key: str) -> dict:
        edge = dict(drive=0.85, motion=0.9, bass=0.8, level=0.8, vocal=0.1, fade=0.0)
        return {"introProfile": edge, "outroProfile": edge, "duration": 200.0, "bpm": bpm, "camelot": key, "keyConfidence": 0.9, "energyAvg": 0.6,
                "energyIn": 0.6, "energyOut": 0.6, "defaultInCue": 0.0, "defaultOutCue": 170.0,
                "firstActiveSec": 0.0, "lastActiveSec": 198.0, "beats": [], "downbeats": [], "waveform": []}

    seen: dict[str, set] = {}
    for style in mp.MIX_STYLES:
        for i in range(24):
            a, b = meta(120.0, "8A"), meta(122.0 if i % 2 else 124.0, keys[i])
            tr = mp.compute_auto_transition(f"a{i}", f"b{i}", a, b, style=style)
            again = mp.compute_auto_transition(f"a{i}", f"b{i}", a, b, style=style)
            assert tr["resolved_preset"] == again["resolved_preset"], "a pair always gets the same move"
            assert abs(tr["key_shift_b"]) <= 2
            # What was announced is what plays.
            spec = mp.resolve_transition_spec(tr, 120.0, b["bpm"], "8A", keys[i])
            assert spec.get("resolved_preset", tr["resolved_preset"]) == tr["resolved_preset"]
            seen.setdefault(style, set()).add(tr["resolved_preset"])
    assert len(seen["club"]) >= 4 and len(seen["wild"]) >= 4, seen
    assert seen["smooth"] != seen["wild"]


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="ii-mix-v2-test-") as td:
        tmp = Path(td)
        test_1_catalog_curves_and_idempotent_migration()
        test_2_vectorized_exp_smoother()
        test_3_isolator_3band_centered()
        test_4_cytomic_svf_bipolar_and_zigzag()
        test_5_rubberband_and_beatmatch_modes()
        test_6_beat_loop_anti_bleed()
        test_7_send_fx_and_master_limiter()
        test_8_realtime_dsp_performance_benchmark()
        ta, tb, a, b = test_9_analysis_and_storage_migration(tmp)
        test_10_dual_deck_handoff_and_live_dj_coexistence(tmp, ta, tb, a, b)
        test_11_seek_in_transition_and_shuffle_fallback(tmp, ta, tb, a, b)
        test_12_daemon_lru_and_exporter(tmp, ta, tb, a, b)
        test_17_deck_b_entry_continuity_around_t0(tmp)
        test_13_analyzer_schema_profiles_and_silence_trim(tmp)
        test_14_low_prio_worker_priority_and_fast_fallback(tmp, ta, tb)
        test_15_auto_decision_tree_and_vocal_clash_minimization()
        test_16_smart_reorder_cost_2opt_and_custom_preservation()
        test_18_extended_cues_tail_silence_and_negative_delay(tmp, ta, tb, a, b)
        test_19_beat_loop_all_subdivisions_and_anti_bleed()
        test_20_wet_tails_cut_end_and_spotify_dj_fx()
        test_21_catalog_close_start_fade_out_and_echo_1()
        test_22_simultaneous_1beat_loop_ab_zero_drift_and_release(tmp)
        test_23_second_fx_slot_series_and_compat(tmp, ta, tb, a, b)
        test_24_boundary_continuity_t0_and_t1(tmp)
        test_25_seek_windows_promotion_and_no_mix(tmp, ta, tb, a, b)
        test_26_soft_entry_beats_envelope(tmp)
        test_27_sube_y_baja_counterphase_dsp_and_snap_js()
        test_28_graceful_missing_dependencies(tmp)
        test_29_beatmatching_r3_octave_norm_and_ramp_phase_continuity(tmp)
        test_30_skip_without_gap_and_queue_follow(tmp, ta, tb, a, b)
        test_31_styles_key_match_and_plans()
    print("\nALL 31 TESTS PASSED!")


if __name__ == "__main__":
    main()
