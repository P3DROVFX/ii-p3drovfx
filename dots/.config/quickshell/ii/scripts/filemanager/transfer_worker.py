#!/usr/bin/env python3
"""
Real chunked async file copy/move worker for the standalone File Manager app.

Pure Python 3 stdlib (zero external dependencies).
Streams newline-delimited JSON progress lines on stdout and listens on stdin for:
  - pause
  - resume
  - cancel

Handles files, symlinks, and recursive directories with collision-safe renaming,
preserves permissions/timestamps, cleans up partial destinations on cancel,
and exits cleanly on stdin EOF or SIGTERM (0 orphan processes).
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import signal
import sys
import threading
import time
from pathlib import Path

CHUNK_SIZE = 256 * 1024  # 256 KB chunks -> responsive pause/cancel + high throughput


class ControlState:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.paused = False
        self.cancelled = False
        self.resume_event = threading.Event()
        self.resume_event.set()

    def set_paused(self, val: bool) -> None:
        with self.lock:
            self.paused = val
            if val:
                self.resume_event.clear()
            else:
                self.resume_event.set()

    def cancel(self) -> None:
        with self.lock:
            self.cancelled = True
            self.paused = False
            self.resume_event.set()


def emit(obj: dict) -> None:
    try:
        sys.stdout.write(json.dumps(obj, separators=(",", ":"), ensure_ascii=False) + "\n")
        sys.stdout.flush()
    except BrokenPipeError:
        os._exit(0)


def unique_dest(dest_dir: Path, name: str) -> Path:
    cand = dest_dir / name
    if not cand.exists() and not cand.is_symlink():
        return cand
    p = Path(name)
    stem, ext = p.stem, p.suffix
    if not stem:
        stem, ext = name, ""
    for i in range(2, 10000):
        nxt = dest_dir / f"{stem} ({i}){ext}"
        if not nxt.exists() and not nxt.is_symlink():
            return nxt
    return dest_dir / f"{stem}-{int(time.time())}{ext}"


def measure_total_bytes(paths: list[Path]) -> int:
    total = 0
    for p in paths:
        try:
            if p.is_symlink():
                total += 1
            elif p.is_file():
                total += max(1, p.stat().st_size)
            elif p.is_dir():
                for root, _dirs, files in os.walk(p, followlinks=False):
                    for fn in files:
                        fp = os.path.join(root, fn)
                        try:
                            st = os.lstat(fp)
                            total += max(1, st.st_size)
                        except OSError:
                            pass
        except OSError:
            pass
    return max(1, total)


def stdin_listener(ctrl: ControlState) -> None:
    try:
        for line in sys.stdin:
            cmd = line.strip().lower()
            if cmd == "pause":
                ctrl.set_paused(True)
            elif cmd == "resume":
                ctrl.set_paused(False)
            elif cmd == "cancel":
                ctrl.cancel()
                return
    except Exception:
        pass
    # If parent closed stdin unexpectedly, exit cleanly so no orphan survives.
    ctrl.cancel()


def cleanup_targets(created: list[Path]) -> None:
    for p in reversed(created):
        try:
            if p.is_symlink() or p.is_file():
                p.unlink(missing_ok=True)
            elif p.is_dir():
                shutil.rmtree(p, ignore_errors=True)
        except OSError:
            pass


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--op", choices=["copy", "move"], default="copy")
    ap.add_argument("--paths-json", required=True)
    ap.add_argument("--dest", required=True)
    args = ap.parse_args()

    ctrl = ControlState()

    def _on_sigterm(_signum, _frame) -> None:
        ctrl.cancel()

    signal.signal(signal.SIGTERM, _on_sigterm)
    signal.signal(signal.SIGINT, _on_sigterm)

    t = threading.Thread(target=stdin_listener, args=(ctrl,), daemon=True)
    t.start()

    try:
        raw_paths = json.loads(args.paths_json)
    except json.JSONDecodeError:
        emit({"event": "error", "error": "Invalid paths JSON"})
        return 1

    dest_dir = Path(os.path.expanduser(args.dest))
    if not dest_dir.is_dir():
        emit({"event": "error", "error": "Destination is not a folder"})
        return 1

    dest_real = os.path.realpath(dest_dir)
    dest_dev = os.stat(dest_dir).st_dev
    sources = [Path(os.path.expanduser(str(p))) for p in raw_paths if p]
    valid_sources: list[Path] = []
    for src in sources:
        if not src.exists() and not src.is_symlink():
            continue
        if args.op == "move" and src.parent == dest_dir:
            continue
        src_real = os.path.realpath(src)
        if src.is_dir() and not src.is_symlink() and (dest_real == src_real or dest_real.startswith(src_real + os.sep)):
            emit({"event": "error", "error": f"Cannot {args.op} a folder into itself"})
            return 1
        valid_sources.append(src)

    if not valid_sources:
        emit({"event": "done", "done": 1, "total": 1, "destPaths": []})
        return 0

    total_bytes = measure_total_bytes(valid_sources)
    done_bytes = 0
    ema_speed = 0.0
    last_emit_t = 0.0
    last_speed_t = time.monotonic()
    last_speed_bytes = 0
    created_top: list[Path] = []
    dest_paths: list[str] = []
    current_name = valid_sources[0].name

    def maybe_emit(force: bool = False, status: str = "running") -> None:
        nonlocal last_emit_t, last_speed_t, last_speed_bytes, ema_speed
        now = time.monotonic()
        dt = now - last_speed_t
        if dt >= 0.15:
            inst = (done_bytes - last_speed_bytes) / max(0.001, dt)
            ema_speed = inst if ema_speed <= 0 else (ema_speed * 0.65 + inst * 0.35)
            last_speed_t = now
            last_speed_bytes = done_bytes
        if not force and (now - last_emit_t) < 0.12:
            return
        last_emit_t = now
        rem = max(0, total_bytes - done_bytes)
        eta = (rem / ema_speed) if (ema_speed > 1 and status == "running") else 0.0
        emit({
            "event": "progress",
            "status": status,
            "done": min(done_bytes, total_bytes),
            "total": total_bytes,
            "speed": round(ema_speed if status == "running" else 0.0, 1),
            "eta": round(eta, 1),
            "currentFile": current_name,
        })

    def wait_if_paused() -> bool:
        if ctrl.cancelled:
            return False
        if ctrl.paused:
            maybe_emit(force=True, status="paused")
            while ctrl.paused and not ctrl.cancelled:
                ctrl.resume_event.wait(timeout=0.15)
            if ctrl.cancelled:
                return False
            nonlocal last_speed_t, last_speed_bytes
            last_speed_t = time.monotonic()
            last_speed_bytes = done_bytes
            maybe_emit(force=True, status="running")
        return not ctrl.cancelled

    def copy_file_chunked(src_f: Path, dst_f: Path) -> bool:
        nonlocal done_bytes, current_name
        current_name = src_f.name
        if src_f.is_symlink():
            if not wait_if_paused():
                return False
            os.symlink(os.readlink(src_f), dst_f)
            done_bytes += 1
            maybe_emit()
            return True

        file_size = max(1, src_f.stat().st_size)
        written = 0
        with open(src_f, "rb") as fin, open(dst_f, "wb") as fout:
            while True:
                if not wait_if_paused():
                    return False
                buf = fin.read(CHUNK_SIZE)
                if not buf:
                    break
                fout.write(buf)
                written += len(buf)
                done_bytes += len(buf)
                maybe_emit()
        if written == 0:
            done_bytes += file_size
        try:
            shutil.copystat(src_f, dst_f, follow_symlinks=False)
        except OSError:
            pass
        return True

    def copy_tree_chunked(src_d: Path, dst_d: Path) -> bool:
        dst_d.mkdir(parents=True, exist_ok=True)
        for root_dir, dirs, files in os.walk(src_d, followlinks=False):
            if not wait_if_paused():
                return False
            rel = os.path.relpath(root_dir, src_d)
            cur_dst = dst_d if rel == "." else (dst_d / rel)
            cur_dst.mkdir(parents=True, exist_ok=True)
            for dname in dirs:
                sd = Path(root_dir) / dname
                dd = cur_dst / dname
                if sd.is_symlink():
                    os.symlink(os.readlink(sd), dd)
                else:
                    dd.mkdir(parents=True, exist_ok=True)
            for fname in files:
                if not copy_file_chunked(Path(root_dir) / fname, cur_dst / fname):
                    return False
        try:
            shutil.copystat(src_d, dst_d, follow_symlinks=False)
        except OSError:
            pass
        return True

    maybe_emit(force=True, status="running")

    try:
        for src in valid_sources:
            if not wait_if_paused():
                cleanup_targets(created_top)
                emit({"event": "cancelled"})
                return 0

            target = unique_dest(dest_dir, src.name)
            current_name = src.name

            # Fast atomic rename for same-filesystem move
            same_fs = False
            try:
                same_fs = (os.lstat(src).st_dev == dest_dev)
            except OSError:
                same_fs = False

            if args.op == "move" and same_fs:
                item_bytes = measure_total_bytes([src])
                os.rename(src, target)
                dest_paths.append(str(target))
                done_bytes += item_bytes
                maybe_emit(force=True, status="running")
                continue

            created_top.append(target)
            ok = (
                copy_tree_chunked(src, target)
                if (src.is_dir() and not src.is_symlink())
                else copy_file_chunked(src, target)
            )
            if not ok:
                cleanup_targets(created_top)
                emit({"event": "cancelled"})
                return 0

            if args.op == "move":
                if src.is_dir() and not src.is_symlink():
                    shutil.rmtree(src)
                else:
                    src.unlink(missing_ok=True)
            dest_paths.append(str(target))
    except OSError as exc:
        cleanup_targets(created_top)
        emit({"event": "error", "error": str(exc)})
        return 1

    emit({
        "event": "done",
        "done": total_bytes,
        "total": total_bytes,
        "destPaths": dest_paths,
    })
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
