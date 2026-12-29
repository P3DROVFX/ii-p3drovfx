"""Offline full-speed DJ Set Audio Exporter (MP3 320 kbps / WAV).

Renders an entire mixed playlist continuously through the exact same Dual-Deck DSP
pipeline (RubberBand pitch+formant lock, Beat Loop Buffer, LR4 3-band EQ centered at 0.5,
Bipolar Cytomic SVF filter, independent Send FX, hold_a 3s glide, and -0.5 dBFS Master Limiter)
directly into an ffmpeg encoder at 10x-30x real-time speed!
"""

from __future__ import annotations

import os
import re
import subprocess
import uuid
from pathlib import Path
from typing import Any, Callable

import numpy as np

from mix_analyzer import AnalysisWorker
from mix_cache import AudioCache
from mix_dsp import (
    BLOCK_SIZE,
    BOUNDARY_MICRO_RAMP_MS,
    CHANNELS,
    DECK_B_ENTRY_FADE_MS,
    HOLD_A_POST_RAMP_SEC,
    post_ramp_sec,
    MASTER_CEILING_LIN,
    deck_gain_db,
    MAX_STRETCH_RATIO_DELTA,
    SAMPLE_RATE,
    SUB_BLOCK,
    DeckDSP,
    DualDeckEngine,
    MasterLimiter,
    StreamDeckSource,
)
from mix_presets import (
    clamp,
    default_transition,
    evaluate_transition,
    is_bypass_transition,
    migrate_transition,
    normalize_soft_entry_beats,
    transition_duration_sec,
)

_SAFE_SLUG = re.compile(r"[^A-Za-z0-9._-]+")


def export_mixed_audio(
    playlist_id: str,
    title: str,
    tracks: list[dict[str, Any]],
    transitions: list[dict[str, Any]],
    cache: AudioCache,
    analyzer: AnalysisWorker,
    target_path: str | None = None,
    target_dir: str | None = None,
    fmt: str = "mp3",
    on_progress: Callable[[dict[str, Any]], None] | None = None,
    cancel=None,
    style: str | None = None,
) -> dict[str, Any]:
    """Render all tracks + DJ transitions continuously to an MP3 or WAV file."""
    if not tracks:
        raise ValueError("empty_tracks")

    fmt = "wav" if str(fmt).lower() == "wav" else "mp3"
    if target_path:
        dest = Path(target_path).expanduser()
    else:
        folder = Path(target_dir).expanduser() if target_dir else (Path.home() / "Downloads")
        folder.mkdir(parents=True, exist_ok=True)
        slug = _SAFE_SLUG.sub("-", (title or playlist_id).strip()).strip("-")[:60] or "dj-mix"
        dest = folder / f"ii-djset-{slug}.{fmt}"

    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp_dest = dest.with_name(f".{dest.stem}.{os.getpid()}.{uuid.uuid4().hex[:8]}.part.{fmt}")

    tr_map: dict[str, dict[str, Any]] = {}
    for t in transitions or []:
        mig = migrate_transition(t)
        if mig:
            # Replan automatic pairs, including old saved cues, as in playback.
            if mig.get("mode") == "auto":
                continue
            tr_map[f"{mig['from_track_id']}->{mig['to_track_id']}"] = mig

    def _check_cancel() -> None:
        if cancel is not None and cancel.is_set():
            raise RuntimeError("cancelled")

    def _emit(pct: float, idx: int, stage: str) -> None:
        _check_cancel()
        if on_progress:
            try:
                on_progress({
                    "event": "exportProgress",
                    "playlistId": playlist_id,
                    "percent": round(max(0.0, min(100.0, pct)), 1),
                    "trackIndex": idx,
                    "totalTracks": len(tracks),
                    "stage": stage,
                })
            except Exception:
                pass

    def prepare(index):
        track = tracks[index]
        vid = str(track.get("videoId") or "")
        local = track.get("localPath") or track.get("path")
        meta = analyzer.ensure_sync(vid, local, include_waveform=False)
        return cache.ensure(vid, local, timeout=90.0), meta

    enc_cmd = [
        "ffmpeg", "-y", "-v", "error",
        "-f", "f32le", "-ar", str(SAMPLE_RATE), "-ac", str(CHANNELS),
        "-i", "pipe:0",
    ]
    if fmt == "mp3":
        enc_cmd += ["-c:a", "libmp3lame", "-b:a", "320k", "-id3v2_version", "3",
                    "-metadata", f"title={title or playlist_id} (ii DJ Mix)"]
    else:
        enc_cmd += ["-c:a", "pcm_s16le"]
    enc_cmd.append(str(tmp_dest))

    enc = subprocess.Popen(enc_cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    assert enc.stdin is not None

    dsp_a = DeckDSP(SAMPLE_RATE)
    dsp_b = DeckDSP(SAMPLE_RATE)
    limiter = MasterLimiter(MASTER_CEILING_LIN)
    src_a: StreamDeckSource | None = None
    src_b: StreamDeckSource | None = None
    total_written_samples = 0
    tail = None

    post_ramp_active = False
    post_ramp_elapsed = 0
    post_ramp_total = int(round(HOLD_A_POST_RAMP_SEC * SAMPLE_RATE))
    post_ramp_start_spd = 1.0
    post_ramp_target_spd = 1.0

    try:
        path_0, meta_0 = prepare(0)
        src_a = StreamDeckSource(path_0, start_sec=0.0, rate=SAMPLE_RATE)
        src_a.prebuffer(min_sec=0.3, timeout=3.0)
        dsp_a.prewarm(src_a.read, initial_ratio=1.0, initial_gain=1.0, entry_fade_ms=0.0)
        meta_a = meta_0

        for idx in range(len(tracks)):
            _emit((idx / max(1, len(tracks))) * 97.0, idx, "rendering")
            has_next = idx + 1 < len(tracks)
            vid_a = str(tracks[idx].get("videoId") or "")
            lg_a = 10.0 ** (deck_gain_db(meta_a) / 20.0)
            bpm_a = float(meta_a.get("bpm") or 120.0)

            tr_cfg = None
            bypass_tr = False
            out_cue = float(meta_a.get("duration") or 180.0)
            if has_next:
                _, meta_b = prepare(idx + 1)
                vid_b = str(tracks[idx + 1].get("videoId") or "")
                tr_cfg = tr_map.get(f"{vid_a}->{vid_b}") or default_transition(vid_a, vid_b, meta_a, meta_b, style=style)
                bypass_tr = is_bypass_transition(tr_cfg)
                out_cue = float(tr_cfg.get("out_start_sec", max(0.0, out_cue - 16.0)))

            # 1. Solo Deck A up to exact audible out_start_sec (or full EOF on last track / Sin mix)
            last_solo_spd = 1.0
            while not src_a.eof:
                _check_cancel()
                spd = 1.0
                if post_ramp_active:
                    u = clamp(post_ramp_elapsed / float(max(1, post_ramp_total)), 0.0, 1.0)
                    s = u * u * (3.0 - 2.0 * u)
                    spd = post_ramp_start_spd + (post_ramp_target_spd - post_ramp_start_spd) * s
                last_solo_spd = spd
                step = BLOCK_SIZE
                if has_next and not bypass_tr:
                    pos_a = max(0.0, src_a.position_sec - dsp_a.stretcher_latency_sec)
                    rem_src = out_cue - pos_a
                    if rem_src <= 1e-6:
                        break
                    rem_out = int(round((rem_src / max(0.25, spd)) * SAMPLE_RATE))
                    if rem_out <= 0:
                        break
                    step = min(BLOCK_SIZE, rem_out)
                if post_ramp_active:
                    post_ramp_elapsed += step
                    if post_ramp_elapsed >= post_ramp_total:
                        post_ramp_active = False
                ratio = clamp(1.0 / max(0.65, spd), 1.0 - MAX_STRETCH_RATIO_DELTA, 1.0 + MAX_STRETCH_RATIO_DELTA)
                blk = np.empty((step, CHANNELS), dtype=np.float32)
                pos = 0
                while pos < step:
                    sub = min(SUB_BLOCK, step - pos)
                    blk[pos: pos + sub] = dsp_a.pull_and_process(
                        sub, src_a.read, ratio, lg_a, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_a * spd
                    )
                    pos += sub
                if tail is not None:
                    tail.add_to(blk)
                enc.stdin.write(limiter.process(blk, 1.0).tobytes())
                total_written_samples += len(blk)

            # Drain remaining RubberBand buffer when playing to real EOF (last track or Sin mix)
            if (not has_next or bypass_tr) and src_a.eof:
                drain = int(round(dsp_a.stretcher_latency_sec * SAMPLE_RATE))
                while drain > 0:
                    _check_cancel()
                    step = min(BLOCK_SIZE, drain)
                    blk = np.empty((step, CHANNELS), dtype=np.float32)
                    pos = 0
                    while pos < step:
                        sub = min(SUB_BLOCK, step - pos)
                        blk[pos: pos + sub] = dsp_a.pull_and_process(
                            sub, src_a.read, 1.0, lg_a, 1.0, (1.0, 1.0, 1.0), 0.5, bpm=bpm_a
                        )
                        pos += sub
                    enc.stdin.write(limiter.process(blk, 1.0).tobytes())
                    total_written_samples += len(blk)
                    drain -= step

            if not has_next or tr_cfg is None:
                break

            # 2. Dual-Deck transition Deck A -> Deck B (or direct clean handoff for Sin mix / 0 bars)
            _check_cancel()
            path_b = cache.ensure(vid_b, tracks[idx + 1].get("localPath") or tracks[idx + 1].get("path"), timeout=90.0)
            _check_cancel()
            if bypass_tr:
                src_b = StreamDeckSource(path_b, start_sec=0.0, rate=SAMPLE_RATE)
                src_b.prebuffer(min_sec=0.3, timeout=3.0)
                dsp_b.prewarm(src_b.read, initial_ratio=1.0, initial_gain=1.0, entry_fade_ms=0.0)
                post_ramp_active = False
            else:
                in_cue = max(-120.0, float(tr_cfg.get("in_start_sec") or 0.0))
                src_b = StreamDeckSource(path_b, start_sec=max(0.0, in_cue), rate=SAMPLE_RATE)
                src_b.prebuffer(min_sec=0.3, timeout=3.0)

                bpm_b = float(meta_b.get("bpm") or 120.0)
                bars = int(tr_cfg.get("bars") if tr_cfg.get("bars") is not None else 8)
                spd_a = float(tr_cfg.get("speed_override_a", 1.0))
                spd_b = float(tr_cfg.get("speed_override_b", 1.0))

                if bars == 0:
                    dsp_b.prewarm(
                        src_b.read,
                        initial_ratio=1.0,
                        initial_gain=1.0,
                        entry_fade_ms=BOUNDARY_MICRO_RAMP_MS,
                    )
                    post_ramp_active = False
                else:
                    st0 = evaluate_transition(
                        tr_cfg, 0.0, bpm_a * spd_a, bpm_b * spd_b,
                        meta_a.get("camelot"), meta_b.get("camelot"),
                        float(meta_a.get("energyAvg") or 0.5), float(meta_b.get("energyAvg") or 0.5),
                        0.0, float(meta_a.get("duration") or 180.0), float(meta_b.get("duration") or 180.0),
                    )
                    bm_mode = str(st0.get("beatmatchMode") or tr_cfg.get("beatmatch_mode") or "ramp")
                    trans_sec = transition_duration_sec(bars, bpm_a, bpm_b, bm_mode, spd_a, spd_b)
                    total_t = max(BLOCK_SIZE, int(round(trans_sec * SAMPLE_RATE)))
                    _ra0, rb0, _, _, _ = DualDeckEngine.compute_beatmatch_state(
                        bpm_a, bpm_b, 0.0, bm_mode, spd_a, spd_b, 1.0
                    )
                    soft_beats = normalize_soft_entry_beats(tr_cfg.get("soft_entry_beats"))
                    entry_fade = (
                        0.0 if soft_beats > 0.0 else (
                            BOUNDARY_MICRO_RAMP_MS if float(st0["gainB"]) > 1e-4 else DECK_B_ENTRY_FADE_MS
                        )
                    )
                    dsp_b.prewarm(
                        src_b.read,
                        initial_ratio=rb0,
                        initial_gain=float(st0["gainB"]),
                        eq_gains=st0["eqB"],
                        filter_y=float(st0["filterYB"]),
                        entry_fade_ms=entry_fade,
                        key_shift=float(tr_cfg.get("key_shift_b") or 0.0),
                    )

                    elapsed = 0
                    while elapsed < total_t and not (src_a.eof and src_b.eof):
                        _check_cancel()
                        step_n = min(BLOCK_SIZE, total_t - elapsed)
                        mixed, _va, _vb, _ra = DualDeckEngine.render_transition_block(
                            dsp_a, dsp_b, src_a.read, src_b.read,
                            tr_cfg, meta_a, meta_b, elapsed, total_t, step_n,
                            pre_speed_a=last_solo_spd,
                        )
                        enc.stdin.write(limiter.process(mixed, 1.0).tobytes())
                        total_written_samples += len(mixed)
                        elapsed += len(mixed)

                    _, _, _, _, handoff_spd = DualDeckEngine.compute_beatmatch_state(
                        bpm_a, bpm_b, 1.0, bm_mode, spd_a, spd_b, 1.0
                    )
                    if abs(handoff_spd - 1.0) > 0.003:
                        post_ramp_active = True
                        post_ramp_elapsed = 0
                        post_ramp_start_spd = handoff_spd
                        post_ramp_total = int(round(post_ramp_sec(handoff_spd, 1.0) * SAMPLE_RATE))
                        post_ramp_target_spd = 1.0
                    else:
                        post_ramp_active = False

            # 3. Promote Deck B -> Deck A cleanly (disarm Deck A Beat Loop so it never bleeds!)
            src_a.close()
            src_a = src_b
            src_b = None
            dsp_a.beat_loop.reset()
            dsp_a, dsp_b = dsp_b, dsp_a
            dsp_a.release_key()
            tail = dsp_b.take_tail()
            dsp_b.reset(initial_gain=0.0)
            meta_a = meta_b

        _check_cancel()
        enc.stdin.close()
        enc.wait(timeout=60)
        if enc.returncode != 0 or not tmp_dest.is_file():
            err = (enc.stderr.read() if enc.stderr else b"").decode("utf-8", errors="replace")[:160]
            raise RuntimeError(f"ffmpeg_export_failed:{err or enc.returncode}")
        _check_cancel()
        os.replace(tmp_dest, dest)
        _emit(100.0, len(tracks), "done")
        return {
            "ok": True,
            "path": str(dest),
            "format": fmt,
            "durationSec": round(total_written_samples / float(SAMPLE_RATE), 2),
            "bytes": dest.stat().st_size,
        }
    except Exception:
        try:
            if enc.poll() is None:
                enc.kill()
                enc.wait(timeout=2.0)
        except Exception:
            pass
        tmp_dest.unlink(missing_ok=True)
        raise
    finally:
        if src_a:
            src_a.close()
        if src_b:
            src_b.close()
        dsp_a.close()
        dsp_b.close()
        try:
            if enc.stdin and not enc.stdin.closed:
                enc.stdin.close()
        except Exception:
            pass
        try:
            if enc.poll() is None:
                enc.terminate()
                try:
                    enc.wait(timeout=1.5)
                except subprocess.TimeoutExpired:
                    enc.kill()
                    enc.wait(timeout=1.5)
        except Exception:
            pass
        try:
            if enc.stderr and not enc.stderr.closed:
                enc.stderr.close()
        except Exception:
            pass
