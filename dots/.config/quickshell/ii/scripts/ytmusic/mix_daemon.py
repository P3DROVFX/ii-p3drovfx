#!/usr/bin/env python3
"""NDJSON stdin/stdout daemon for ii-p3drovfx Music Mixer (Dual-Deck DSP + Cache + Analysis).

Protocol matches MusicBackend.qml:
  stdin:  {"id": 1, "op": "ping", ...}
  stdout: {"id": 1, "result": {...}} | {"id": 1, "error": "..."}
          {"event": "status"|"trackChanged"|"transitionState"|"analysisProgress"|...}
"""

from __future__ import annotations

import argparse
import gc
import json
import os
import signal
import sys
import threading
import time
import traceback
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

# Ensure sibling modules resolve cleanly regardless of cwd
_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

# Pure-stdlib modules are ALWAYS safe to import even when optional DSP packages
# (numpy, scipy, ffmpeg, librubberband) are missing on the host system.
from mix_presets import (
    EFFECT_TYPES,
    EQ_CURVES,
    editor_catalog,
    pair_reorder_cost,
    PRESET_IDS,
    PRESET_META,
    TRANSITION_SCHEMA_VERSION,
    VOLUME_CURVES,
    allowed_bars,
    check_mixer_dependencies,
    clamp_bars,
    compute_auto_transition,
    compute_smart_reorder,
    default_transition,
    MIX_STYLES,
    migrate_transition,
    recompute_auto_transitions,
    resolve_auto_preset,
    sample_curves,
)
from mix_storage import PLAYLISTS_DIR, LyricsOffsetStore, PlaylistMixStore

_DSP_IMPORT_ERROR: str | None = None
try:
    if not os.environ.get("II_MIX_SIMULATE_MISSING_DEPS", "").strip():
        from mix_analyzer import AnalysisStore, AnalysisWorker
        from mix_cache import AUDIO_CACHE_DIR, MAX_CACHE_BYTES, AudioCache
        from mix_dsp import DualDeckEngine, RubberBandStretcher
        from mix_exporter import export_mixed_audio
    else:
        AnalysisStore = AnalysisWorker = AudioCache = DualDeckEngine = RubberBandStretcher = export_mixed_audio = None  # type: ignore[assignment]
        AUDIO_CACHE_DIR = Path.home() / ".cache" / "ii-p3drovfx" / "music-mix" / "audio"
        MAX_CACHE_BYTES = 2 * 1024 * 1024 * 1024
except Exception as _imp_exc:
    _DSP_IMPORT_ERROR = str(_imp_exc)
    AnalysisStore = AnalysisWorker = AudioCache = DualDeckEngine = RubberBandStretcher = export_mixed_audio = None  # type: ignore[assignment]
    AUDIO_CACHE_DIR = Path.home() / ".cache" / "ii-p3drovfx" / "music-mix" / "audio"
    MAX_CACHE_BYTES = 2 * 1024 * 1024 * 1024


class UnavailableMixDaemon:
    """Pure-stdlib fallback daemon when optional DSP/system dependencies are missing.

    Keeps the NDJSON protocol alive so the ii Music app never crashes or blocks normal
    YouTube Music playback; reports exact missing packages and install hints to the UI.
    """

    def __init__(self, deps: dict[str, Any], playlists_dir: Path | None = None):
        self._out_lock = threading.Lock()
        self._deps = deps
        self._restart = False
        self.playlist_store = PlaylistMixStore(playlists_dir=playlists_dir or PLAYLISTS_DIR)
        offsets_path = (playlists_dir.parent / "lyrics_offsets.json") if playlists_dir else None
        self.lyrics_offsets = LyricsOffsetStore(file_path=offsets_path)

    def emit(self, message: dict[str, Any]) -> None:
        with self._out_lock:
            try:
                sys.stdout.write(json.dumps(message, ensure_ascii=False, allow_nan=False) + "\n")
                sys.stdout.flush()
            except Exception:
                pass

    def handle(self, req: dict[str, Any]) -> dict[str, Any]:
        op = req["op"]
        if op == "recheckDependencies":
            # Python caches failed lookups and the DSP modules load at startup: look again in a fresh process.
            self._restart = True
            return {"restarting": True}
        if op == "ping":
            return {
                "ok": True,
                "available": False,
                "engine": "ii-mix-dsp",
                "schemaVersion": TRANSITION_SCHEMA_VERSION,
                "rubberband": False,
                "rubberbandEngine": 0,
                "rubberbandEngineName": "fallback",
                "dependencies": self._deps,
                "cacheMaxBytes": 0,
                "presets": list(PRESET_IDS),
                "presetMeta": PRESET_META,
                "volumeCurves": list(VOLUME_CURVES),
                "eqCurves": list(EQ_CURVES),
                "effectTypes": list(EFFECT_TYPES),
                "maxFxSlots": 2,
            }
        if op == "getCatalog":
            return editor_catalog()
        if op == "getLyricsOffsets":
            return {"offsets": self.lyrics_offsets.get_all()}
        if op == "setLyricsOffset":
            return self.lyrics_offsets.set(str(req.get("videoId") or ""), float(req.get("offsetSec") or 0.0))
        if op == "loadPlaylistMix":
            pid = str(req.get("playlistId") or "")
            if not pid:
                raise ValueError("missing_playlist_id")
            return self.playlist_store.load(pid)
        if op == "savePlaylistMix":
            pid = str(req.get("playlistId") or "")
            if not pid:
                raise ValueError("missing_playlist_id")
            return self.playlist_store.save(pid, req.get("state") or {})
        if op == "listPlaylistMixes":
            return {"playlists": self.playlist_store.list_all()}
        if op == "status":
            return {"active": False, "available": False, "dependencies": self._deps}
        if op in ("stop", "pause", "resume", "volume", "muted", "stopPreview", "updateTransitions"):
            return {"ok": True}
        missing = ",".join(self._deps.get("missingRequired") or ["unknown"])
        raise RuntimeError(f"mixer_dependencies_missing:{missing}")

    def serve(self) -> None:
        self.emit({
            "event": "ready",
            "engine": "ii-mix-dsp",
            "available": False,
            "dependencies": self._deps,
        })
        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            try:
                req = json.loads(line)
                if not isinstance(req, dict) or not isinstance(req.get("op"), str):
                    raise TypeError("invalid_request")
            except Exception:
                self.emit({"id": None, "error": "invalid_request"})
                continue
            req_id = req.get("id")
            try:
                res = self.handle(req)
            except Exception as exc:
                self.emit({"id": req_id, "error": str(exc)[:240]})
            else:
                self.emit({"id": req_id, "result": res})
            if self._restart:
                # Same pipes, same arguments: the app only sees a new "ready" event.
                os.execv(sys.executable, [sys.executable, *sys.argv])


class MixDaemon:
    def __init__(
        self,
        silent: bool = False,
        cache_dir: Path | None = None,
        db_path: Path | None = None,
        playlists_dir: Path | None = None,
        max_cache_bytes: int = MAX_CACHE_BYTES,
        deps: dict[str, Any] | None = None,
    ):
        self._out_lock = threading.Lock()
        self._deps = deps or check_mixer_dependencies(check_audio_sink=not silent)
        self.cache = AudioCache(
            cache_dir=cache_dir or AUDIO_CACHE_DIR,
            max_bytes=max_cache_bytes,
            on_event=self.emit,
        )
        self.cache.clear_stale_parts()
        self.store = AnalysisStore(db_path=db_path)
        self.playlist_store = PlaylistMixStore(playlists_dir=playlists_dir or PLAYLISTS_DIR)
        offsets_path = (playlists_dir.parent / "lyrics_offsets.json") if playlists_dir else None
        self.lyrics_offsets = LyricsOffsetStore(file_path=offsets_path)
        self.analyzer = AnalysisWorker(self.cache, self.store, on_event=self._on_worker_event)
        self.engine = DualDeckEngine(
            self.cache,
            self.analyzer,
            on_event=self.emit,
            silent=silent,
        )
        self._reorder_pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="mix-order")
        self._cancel_order = threading.Event()
        self._export_cancels: dict[Any, threading.Event] = {}
        self._export_lock = threading.Lock()
        self._io_pool = ThreadPoolExecutor(max_workers=3, thread_name_prefix="mix-rpc")

    def _on_worker_event(self, ev: dict[str, Any]) -> None:
        if ev.get("event") == "analysisReady" and hasattr(self, "engine"):
            vid = str(ev.get("videoId") or "")
            if vid:
                full = self.store.get(vid, include_waveform=False)
                if full:
                    self.engine.refresh_track_meta(vid, full)
        self.emit(ev)

    def emit(self, message: dict[str, Any]) -> None:
        with self._out_lock:
            try:
                sys.stdout.write(json.dumps(message, ensure_ascii=False, allow_nan=False) + "\n")
                sys.stdout.flush()
            except Exception:
                pass

    def cancel_exports(self, wait: float) -> None:
        """Stop the sets being written and give them `wait` seconds to remove their files."""
        with self._export_lock:
            for cancel in self._export_cancels.values():
                cancel.set()
        end = time.monotonic() + wait
        while self._export_cancels and time.monotonic() < end:
            time.sleep(0.02)

    def close(self) -> None:
        self._cancel_order.set()
        self._reorder_pool.shutdown(wait=False, cancel_futures=True)
        self.engine.close()
        self.analyzer.close()
        self.cache.close()
        self.store.close()
        self._io_pool.shutdown(wait=False, cancel_futures=True)

    def handle(self, req: dict[str, Any]) -> dict[str, Any]:
        op = req["op"]

        if op == "ping":
            rb_probe = RubberBandStretcher()
            rb_ok = rb_probe.available_lib
            rb_eng = rb_probe.engine_version
            rb_eng_name = rb_probe.engine_name
            rb_probe.close()
            return {
                "ok": True,
                "available": True,
                "engine": "ii-mix-dsp",
                "schemaVersion": TRANSITION_SCHEMA_VERSION,
                "rubberband": rb_ok,
                "rubberbandEngine": rb_eng,
                "rubberbandEngineName": rb_eng_name,
                "dependencies": self._deps,
                "cacheMaxBytes": self.cache.max_bytes,
                "presets": list(PRESET_IDS),
                "presetMeta": PRESET_META,
                "volumeCurves": list(VOLUME_CURVES),
                "eqCurves": list(EQ_CURVES),
                "effectTypes": list(EFFECT_TYPES),
                "maxFxSlots": 2,
            }

        if op == "getCatalog":
            return editor_catalog()

        if op == "cancelReorder":
            self._cancel_order.set()
            return {"ok": True}

        if op == "cancelExport":
            job_id = req.get("jobId")
            with self._export_lock:
                if job_id is not None and job_id in self._export_cancels:
                    self._export_cancels[job_id].set()
                elif job_id is None and hasattr(self, "_cancel_export"):
                    self._cancel_export.set()
            return {"ok": True}

        if op == "previewSmartReorder":
            pid = str(req.get("playlistId") or "")
            tracks = req.get("tracks") or []
            anchor_id = str(req.get("anchorVideoId") or "") or None
            multi_start = bool(req.get("multiStart", True))
            goal = str(req.get("goal") or "smooth")
            existing = req.get("existingTransitions")
            if existing is None and pid:
                existing = self.playlist_store.load(pid).get("transitions") or []
            amap: dict[str, dict[str, Any]] = {}
            cancel = req.get("_cancel")
            for t in tracks:
                if cancel and cancel.is_set():
                    raise RuntimeError("superseded")
                vid = str(t.get("videoId") or "")
                if not vid:
                    continue
                full = self.store.get(vid, include_waveform=False) or self.store.get(vid, include_waveform=False, allow_older=True)
                if full:
                    amap[vid] = full
            return compute_smart_reorder(
                tracks, amap, existing_transitions=existing, anchor_video_id=anchor_id,
                multi_start=multi_start, cancel=cancel, goal=goal, style=self.engine.style,
            )

        if op == "recomputeAutoMix":
            pid = str(req.get("playlistId") or "")
            ordered_ids = [str(v) for v in (req.get("videoIds") or []) if v]
            existing = req.get("existingTransitions")
            if existing is None and pid:
                existing = self.playlist_store.load(pid).get("transitions") or []
            amap = {}
            for vid in ordered_ids:
                full = self.store.get(vid, include_waveform=False) or self.store.get(vid, include_waveform=False, allow_older=True)
                if full:
                    amap[vid] = full
            trs, preserved = recompute_auto_transitions(ordered_ids, existing, amap, style=self.engine.style)
            return {"transitions": trs, "preservedCustomCount": preserved}

        if op == "cacheStats":
            return self.cache.stats()

        if op == "prefetch":
            vid = str(req.get("videoId") or "")
            if not vid:
                raise ValueError("missing_video_id")
            self.cache.prefetch(vid, req.get("localPath"))
            return {"ok": True, "videoId": vid}

        if op == "analyzePlaylist":
            pl_id = str(req.get("playlistId") or "queue")
            tracks = req.get("tracks") or []
            if not isinstance(tracks, list):
                raise ValueError("invalid_tracks")
            if pl_id != "queue":
                self.analyzer.drop_batches({"queue", pl_id, self.engine._playlist_id},
                                           {str(t.get("videoId") or "") for t in tracks})
            return self.analyzer.enqueue_playlist(pl_id, tracks)

        if op == "getAnalysis":
            vid = str(req.get("videoId") or "")
            if not vid:
                raise ValueError("missing_video_id")
            include_wf = bool(req.get("includeWaveform", True))
            compute = bool(req.get("computeIfMissing", False))
            data = self.store.get(vid, include_waveform=include_wf)
            if not data and compute:
                data = self.analyzer.ensure_sync(vid, req.get("localPath"), include_waveform=include_wf)
            return {"found": data is not None, "data": data}

        if op == "getTransitionData":
            from_id = str(req.get("fromVideoId") or "")
            to_id = str(req.get("toVideoId") or "")
            if not from_id or not to_id:
                raise ValueError("missing_track_ids")
            a = self.analyzer.ensure_sync(from_id, req.get("fromLocal"), include_waveform=True)
            b = self.analyzer.ensure_sync(to_id, req.get("toLocal"), include_waveform=True)
            tr = req.get("transition")
            auto_ref = compute_auto_transition(from_id, to_id, a, b, style=self.engine.style)
            tr = migrate_transition(tr) if isinstance(tr, dict) else None
            if not tr or tr["mode"] == "auto":
                tr = auto_ref
            bars_opts = allowed_bars(a.get("bpm"), b.get("bpm"))
            am = auto_ref["auto_metrics"]
            auto_info = {
                "presetName": auto_ref["resolved_preset"],
                "resolvedPreset": auto_ref["resolved_preset"],
                "recommendedBars": auto_ref["bars"],
                "beatmatchMode": auto_ref["beatmatch_mode"],
                "bpmDiffPct": am["bpm_diff_pct"],
                "camelotDist": am["camelot_dist"],
                "vocalClash": am["vocal_clash"],
            }
            curves = sample_curves(
                tr,
                points=int(req.get("points") or 96),
                bpm_a=a.get("bpm"),
                bpm_b=b.get("bpm"),
                camelot_a=a.get("camelot"),
                camelot_b=b.get("camelot"),
                energy_a=float(am.get("energy_a", a.get("energyAvg", 0.5))),
                energy_b=float(am.get("energy_b", b.get("energyAvg", 0.5))),
                vocal_clash=float(am.get("vocal_clash", 0.0)),
                dur_a=float(a.get("duration") or 180.0),
                dur_b=float(b.get("duration") or 180.0),
            )
            return {
                "analysisA": a,
                "analysisB": b,
                "transition": tr,
                "allowedBars": bars_opts,
                "autoInfo": auto_info,
                "curves": curves,
            }

        if op == "sampleCurves":
            tr = req.get("transition") or {}
            bpm_a = req.get("bpmA")
            bpm_b = req.get("bpmB")
            cam_a = req.get("camelotA")
            cam_b = req.get("camelotB")
            en_a = float(req.get("energyA") or 0.5)
            en_b = float(req.get("energyB") or 0.5)
            return {
                "allowedBars": allowed_bars(bpm_a, bpm_b),
                "autoInfo": resolve_auto_preset(bpm_a, bpm_b, cam_a, cam_b, en_a, en_b),
                "curves": sample_curves(
                    tr,
                    points=int(req.get("points") or 96),
                    bpm_a=bpm_a,
                    bpm_b=bpm_b,
                    camelot_a=cam_a,
                    camelot_b=cam_b,
                    energy_a=en_a,
                    energy_b=en_b,
                ),
            }

        if op == "repeatOne":
            self.engine.set_repeat_one(bool(req.get("value")))
            return {"ok": True}

        if op == "playQueue":
            return self.engine.play_queue(
                generation=req.get("_generation"),
                paused=bool(req.get("paused")),
                session=req.get("session"),
                keep=bool(req.get("keep")),
                repeat_one=bool(req.get("repeatOne")),
                playlist_id=str(req.get("playlistId") or "queue"),
                tracks=req.get("tracks") or [],
                start_index=int(req.get("startIndex") or 0),
                transitions=req.get("transitions") or [],
                start_sec=float(req.get("startSec") or 0.0),
            )

        if op == "updateTransitions":
            self.engine.update_transitions(req.get("transitions") or [])
            return {"ok": True}

        if op == "updateQueue":
            return self.engine.update_queue(
                tracks=req.get("tracks") or [],
                current_index=int(req.get("currentIndex") or 0),
                transitions=req.get("transitions"),
            )

        if op == "pause":
            self.engine.pause()
            return {"ok": True}

        if op == "resume":
            self.engine.resume()
            return {"ok": True}

        if op == "stop":
            self.engine.stop()
            return {"ok": True}

        if op == "seek":
            return self.engine.seek(float(req.get("value") or 0.0), req.get("_generation"))

        if op == "next":
            return self.engine.next_track(req.get("_generation"))

        if op == "previous":
            return self.engine.previous_track(req.get("_generation"))

        if op == "volume":
            self.engine.set_volume(float(req.get("value") or 0.0))
            return {"ok": True}

        if op == "mixStyle":
            style = str(req.get("value") or "")
            if style not in MIX_STYLES:
                raise ValueError("unknown_style")
            self.engine.set_style(style)
            return {"ok": True}

        if op == "autoPlans":
            # What the mixer will do by itself between two songs, for the lists to announce.
            plans = {}
            for pair in (req.get("pairs") or [])[:200]:
                a, b = (self.store.get(str(v), include_waveform=False) for v in pair)
                if not a or not b:
                    continue
                tr = compute_auto_transition(str(pair[0]), str(pair[1]), a, b, style=self.engine.style)
                plans[f"{pair[0]}->{pair[1]}"] = {
                    "preset": tr["resolved_preset"], "bars": tr["bars"], "keyShift": tr["key_shift_b"],
                    "curves": {k: tr["curves"][k] for k in ("vol_a", "vol_b", "vol_interp")},
                    "keyDistance": tr["auto_metrics"]["camelot_dist"], "synced": tr["beatmatch_mode"] != "off",
                }
            return {"plans": plans}

        if op == "compatible":
            here = self.store.get_summary(str(req.get("videoId") or ""))
            most = float(req.get("most") or 65.0)
            songs = []
            for vid in dict.fromkeys(str(v) for v in (req.get("ids") or [])[:1500]) if here else ():
                meta = self.store.get_summary(vid) if vid != here["videoId"] else None
                if meta and (cost := pair_reorder_cost(here, meta)) <= most:
                    songs.append((cost, vid, meta))
            songs.sort(key=lambda s: s[:2])
            return {"songs": [s[2] for s in songs[: int(req.get("limit") or 3)]]}

        if op == "normalize":
            self.engine.normalize = bool(req.get("value"))
            return {"ok": True}

        if op == "prepare":
            # Have a song on disk before the player hands over to the mixer.
            self.cache.ensure(str(req.get("videoId") or ""), req.get("localPath") or None)
            return {"ok": True}

        if op == "muted":
            self.engine.set_muted(bool(req.get("value")))
            return {"ok": True}

        if op == "status":
            return self.engine.status()

        if op == "startPreview":
            return self.engine.start_preview(
                generation=req.get("_generation"),
                from_video_id=str(req.get("fromVideoId") or ""),
                to_video_id=str(req.get("toVideoId") or ""),
                transition=req.get("transition") or {},
                from_local=req.get("fromLocal"),
                to_local=req.get("toLocal"),
            )

        if op == "updatePreview":
            return self.engine.update_preview(req.get("transition") or {})

        if op == "seekPreview":
            return self.engine.seek_preview(float(req.get("timelineT") or 0.0))

        if op == "stopPreview":
            return self.engine.stop_preview()

        if op == "setLiveControl":
            return self.engine.set_live_control(req)

        if op == "triggerMixNow":
            return self.engine.trigger_mix_now(req.get("presetName"))

        if op == "handBack":
            return self.engine.hand_back()

        if op == "getLyricsOffsets":
            return {"offsets": self.lyrics_offsets.get_all()}

        if op == "setLyricsOffset":
            return self.lyrics_offsets.set(str(req.get("videoId") or ""), float(req.get("offsetSec") or 0.0))

        if op == "overrideBpm":
            vid = str(req.get("videoId") or "")
            new_bpm = float(req.get("bpm") or 0.0)
            if not vid or new_bpm <= 0:
                raise ValueError("invalid_override_bpm")
            # Ensure track is analyzed first if not in DB yet
            if not self.store.get_summary(vid):
                self.analyzer.ensure_sync(vid, req.get("localPath"), include_waveform=True)
            updated = self.store.override_bpm(vid, new_bpm)
            if not updated:
                raise RuntimeError("track_not_found")
            summary = self.analyzer._strip_heavy(updated)
            # Apply the corrected BPM/beatgrid immediately to the live decks and Loop Preview
            self.engine.refresh_track_meta(vid, updated)
            self.emit({"event": "analysisReady", "videoId": vid, "summary": summary})
            return {"ok": True, "analysis": updated, "summary": summary}

        if op == "exportAudioSet":
            pid = str(req.get("playlistId") or "mix")
            job_id = req.get("jobId")
            try:
                return export_mixed_audio(
                    playlist_id=pid,
                    title=str(req.get("title") or pid),
                    tracks=req.get("tracks") or [],
                    transitions=req.get("transitions") or [],
                    cache=self.cache,
                    analyzer=self.analyzer,
                    target_path=req.get("targetPath"),
                    target_dir=req.get("targetDir"),
                    fmt=str(req.get("format") or "mp3"),
                    on_progress=lambda event: self.emit({**event, "jobId": job_id}),
                    cancel=req.get("_cancel_export"),
                    style=self.engine.style,
                )
            finally:
                if job_id is not None:
                    with self._export_lock:
                        if self._export_cancels.get(job_id) is req.get("_cancel_export"):
                            self._export_cancels.pop(job_id, None)

        if op == "loadPlaylistMix":
            pid = str(req.get("playlistId") or "")
            if not pid:
                raise ValueError("missing_playlist_id")
            return self.playlist_store.load(pid)

        if op == "savePlaylistMix":
            pid = str(req.get("playlistId") or "")
            state = req.get("state") or {}
            if not pid:
                raise ValueError("missing_playlist_id")
            saved = self.playlist_store.save(pid, state)
            # Keep live DSP engine transitions synced if playing this playlist
            if isinstance(saved.get("transitions"), list):
                self.engine.update_transitions(saved["transitions"], playlist_id=pid, replace=True)
            return saved

        if op == "listPlaylistMixes":
            return {"playlists": self.playlist_store.list_all()}

        if op == "exportPlaylistMix":
            pid = str(req.get("playlistId") or "")
            if not pid:
                raise ValueError("missing_playlist_id")
            return self.playlist_store.export_json(
                playlist_id=pid,
                title=str(req.get("title") or ""),
                target_path=req.get("targetPath"),
                target_dir=req.get("targetDir"),
            )

        if op == "importPlaylistMix":
            pid = str(req.get("playlistId") or "")
            src = str(req.get("sourcePath") or "")
            if not pid or not src:
                raise ValueError("missing_import_args")
            res = self.playlist_store.import_json(pid, src)
            if isinstance(res.get("state", {}).get("transitions"), list):
                self.engine.update_transitions(res["state"]["transitions"], playlist_id=pid, replace=True)
            return res

        raise ValueError(f"unknown_op:{op}")

    def dispatch(self, req: dict[str, Any]) -> None:
        req_id = req.get("id")
        op = req.get("op")
        # Fast non-blocking control ops execute immediately; blocking IO/decode ops run in pool
        if op == "startPreview":
            req["_generation"] = self.engine.reserve_preview()
        elif op in {"playQueue", "next", "previous", "seek"}:
            req["_generation"] = self.engine.reserve_transport()
        if op == "previewSmartReorder":
            self._cancel_order.set()
            self._cancel_order = req["_cancel"] = threading.Event()
        if op == "exportAudioSet":
            ev = threading.Event()
            job_id = req.get("jobId")
            with self._export_lock:
                prev = getattr(self, "_cancel_export", None)
                if prev is not None:
                    prev.set()
                self._cancel_export = req["_cancel_export"] = ev
                if job_id is not None:
                    self._export_cancels[job_id] = ev
        async_ops = {"prepare", "sampleCurves", "recomputeAutoMix", "playQueue", "seek", "next", "previous", "startPreview", "updatePreview", "getTransitionData", "getAnalysis", "exportAudioSet", "overrideBpm"}

        def _exec() -> None:
            try:
                result = self.handle(req)
            except Exception as exc:
                self.emit({"id": req_id, "error": str(exc)[:200]})
            else:
                self.emit({"id": req_id, "result": result})

        if op == "previewSmartReorder":
            self._reorder_pool.submit(_exec)
        elif op in async_ops:
            self._io_pool.submit(_exec)
        else:
            _exec()

    def serve(self) -> None:
        self.emit({
            "event": "ready",
            "engine": "ii-mix-dsp",
            "available": True,
            "dependencies": self._deps,
        })
        try:
            for line in sys.stdin:
                line = line.strip()
                if not line:
                    continue
                try:
                    req = json.loads(line)
                    if not isinstance(req, dict) or not isinstance(req.get("op"), str):
                        raise TypeError("invalid_request")
                except Exception:
                    self.emit({"id": None, "error": "invalid_request"})
                    continue
                self.dispatch(req)
        finally:
            self.engine.close()     # the sound first
            self.cache.close()      # nor another way to fetch a song when this one is ended
            end_children()
            self.cancel_exports(1.0)
            self.close()


def end_children() -> None:
    """End what this process started (ffmpeg, yt-dlp and its node). They share its group."""
    if os.getpgrp() != os.getpid():
        return
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    os.killpg(0, signal.SIGTERM)


def main() -> None:
    parser = argparse.ArgumentParser(description="ii-p3drovfx Music Mixer DSP Daemon")
    parser.add_argument("--silent", action="store_true", help="Use silent audio output (testing)")
    parser.add_argument("--cache-dir", type=Path, default=None, help="Override audio cache directory")
    parser.add_argument("--db-path", type=Path, default=None, help="Override analysis SQLite path")
    parser.add_argument("--playlists-dir", type=Path, default=None, help="Override playlist JSON directory")
    args = parser.parse_args()
    deps = check_mixer_dependencies(check_audio_sink=not args.silent)
    if not deps["available"] or _DSP_IMPORT_ERROR is not None or DualDeckEngine is None:
        if deps["available"] and _DSP_IMPORT_ERROR:
            deps = dict(deps)
            deps["available"] = False
            deps["importError"] = _DSP_IMPORT_ERROR
            deps["message"] = f"The mixer engine failed to load: {_DSP_IMPORT_ERROR}"
        UnavailableMixDaemon(deps, playlists_dir=args.playlists_dir).serve()
        return
    # The audio thread shares the interpreter with the analysis and the plans. At the usual 5 ms
    # per turn it could wait longer than its buffer lasts; and nothing loaded so far is garbage.
    sys.setswitchinterval(0.0005)
    gc.collect()
    gc.freeze()
    daemon = MixDaemon(
        silent=args.silent,
        cache_dir=args.cache_dir,
        db_path=args.db_path,
        playlists_dir=args.playlists_dir,
        deps=deps,
    )
    # The app closes the pipe when it quits and waits a moment (MixBackend.shutdown). Not through
    # the interpreter's own exit: that waits for the pools, which may be on a long download.
    if os.getpgrp() != os.getpid():
        os.setpgid(0, 0)
    code = 1
    try:
        daemon.serve()
        code = 0
    except Exception:
        traceback.print_exc()
    finally:
        end_children()      # what a thread was starting meanwhile
        os._exit(code)


if __name__ == "__main__":
    main()
