#!/usr/bin/env python3
"""
Real chunked async file copy/move worker for the standalone File Manager app.

Pure Python 3 stdlib (zero external dependencies).
Streams newline-delimited JSON progress lines on stdout and listens on stdin for:
  - pause
  - resume
  - cancel
  - password "<JSON string>"   (answer to a "password" event; never on a command line)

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

from archive_extract import Cancelled, ExtractError, PasswordNeeded, extract

CHUNK_SIZE = 256 * 1024  # 256 KB chunks -> responsive pause/cancel + high throughput


class ControlState:
    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.paused = False
        self.cancelled = False
        self.resume_event = threading.Event()
        self.resume_event.set()
        self.conflict_event = threading.Event()
        self.conflict_choice = ""
        self.password_event = threading.Event()
        self.password = ""

    def set_paused(self, val: bool) -> None:
        with self.lock:
            self.paused = val
            if val:
                self.resume_event.clear()
            else:
                self.resume_event.set()

    def set_conflict_choice(self, choice: str) -> None:
        with self.lock:
            self.conflict_choice = choice
            self.conflict_event.set()

    def wait_conflict_choice(self) -> str:
        with self.lock:
            self.conflict_choice = ""
            self.conflict_event.clear()
        while not self.cancelled:
            if self.conflict_event.wait(timeout=0.15):
                with self.lock:
                    return self.conflict_choice or "skip"
        return "cancel"

    def set_password(self, password: str) -> None:
        with self.lock:
            self.password = password
            self.password_event.set()

    def wait_password(self) -> str | None:
        """The next password typed, or None when cancelled."""
        while not self.cancelled:
            if self.password_event.wait(timeout=0.15):
                with self.lock:
                    self.password_event.clear()
                    return None if self.cancelled else self.password
        return None

    def cancel(self) -> None:
        with self.lock:
            self.cancelled = True
            self.paused = False
            self.resume_event.set()
            self.conflict_event.set()
            self.password_event.set()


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
            if line.startswith("password "):
                try:
                    ctrl.set_password(str(json.loads(line[len("password "):])))
                except ValueError:
                    pass
                continue
            cmd = line.strip().lower()
            if cmd == "pause":
                ctrl.set_paused(True)
            elif cmd == "resume":
                ctrl.set_paused(False)
            elif cmd in ("replace", "skip", "keep", "replace_all", "skip_all", "keep_all"):
                ctrl.set_conflict_choice(cmd)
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


def run_extract(ctrl: ControlState, src: str, dest: str) -> int:
    total = measure_total_bytes([Path(os.path.expanduser(src))])
    label = os.path.basename(src)
    pct = 0.08
    last = 0.0

    def tick(force: bool = False) -> bool:
        # The tools report no usable progress, so the bar only shows that work goes on.
        nonlocal pct, last
        now = time.monotonic()
        if force or now - last >= 0.2:
            last = now
            pct = min(0.92, pct + 0.04)
            emit({"event": "progress", "status": "running", "done": int(total * pct), "total": total,
                  "speed": 0, "eta": 0, "currentFile": label})
        return ctrl.cancelled

    password: str | None = None
    while True:
        tick(True)
        try:
            created = extract(src, dest, password, tick)
        except PasswordNeeded:
            emit({"event": "password", "name": label, "wrong": password is not None})
            password = ctrl.wait_password()
            if password is None:
                emit({"event": "cancelled"})
                return 0
            continue
        except Cancelled:
            emit({"event": "cancelled"})
            return 0
        except ExtractError as exc:
            emit({"event": "error", "error": str(exc)})
            return 1
        emit({"event": "done", "done": total, "total": total, "destPaths": [created]})
        return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--op", choices=["copy", "move", "extract", "compress"], default="copy")
    ap.add_argument("--paths-json", required=True)
    ap.add_argument("--dest", required=True)
    ap.add_argument("--conflict", choices=["ask", "keep", "replace", "skip"], default="ask")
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

    if args.op == "extract":
        return run_extract(ctrl, str(raw_paths[0]) if raw_paths else "", args.dest)

    # Compression delegates to fs_helper while reporting live progress
    if args.op == "compress":
        import subprocess
        helper_dir = Path(__file__).resolve().parent
        cpp_bin = helper_dir / "fs_helper"
        base_cmd = [str(cpp_bin)] if (cpp_bin.is_file() and os.access(cpp_bin, os.X_OK)) else ["python3", str(helper_dir / "fs_helper.py")]
        label_name = os.path.basename(args.dest)
        total_est = measure_total_bytes([Path(os.path.expanduser(str(p))) for p in raw_paths if p])
        emit({
            "event": "progress",
            "status": "running",
            "done": max(1, int(total_est * 0.08)),
            "total": total_est,
            "speed": 0,
            "eta": 0,
            "currentFile": label_name,
        })
        cmd = base_cmd + ["compress", "--paths-json", args.paths_json, "--dest", args.dest]
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        fake_pct = 0.12
        while proc.poll() is None:
            if ctrl.cancelled:
                proc.terminate()
                emit({"event": "cancelled"})
                return 0
            time.sleep(0.2)
            fake_pct = min(0.92, fake_pct + 0.06)
            emit({
                "event": "progress",
                "status": "running",
                "done": int(total_est * fake_pct),
                "total": total_est,
                "speed": 0,
                "eta": 0,
                "currentFile": label_name,
            })
        out, err = proc.communicate()
        try:
            res = json.loads((out or "").strip().splitlines()[-1]) if (out or "").strip() else {}
        except Exception:
            res = {}
        if proc.returncode == 0 and res.get("ok"):
            dest_p = res.get("dest") or args.dest
            emit({
                "event": "done",
                "done": total_est,
                "total": total_est,
                "destPaths": [str(dest_p)],
            })
            return 0
        emit({"event": "error", "error": str(res.get("error") or err.strip() or f"{args.op} failed")})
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
    conflict_policy = "" if args.conflict == "ask" else args.conflict

    def _stat_info(p: Path) -> tuple[int, int]:
        try:
            st = os.lstat(p)
            return int(st.st_size), int(st.st_mtime * 1000)
        except OSError:
            return 0, 0

    try:
        for src in valid_sources:
            if not wait_if_paused():
                cleanup_targets(created_top)
                emit({"event": "cancelled"})
                return 0

            cand = dest_dir / src.name
            target = cand
            # Same-folder copy (Duplicate) silently auto-renames; cross-folder collisions prompt the user.
            if cand.exists() or cand.is_symlink():
                if args.op == "copy" and src.parent == dest_dir:
                    target = unique_dest(dest_dir, src.name)
                else:
                    action = conflict_policy
                    if not action:
                        s_sz, s_mt = _stat_info(src)
                        d_sz, d_mt = _stat_info(cand)
                        emit({
                            "event": "conflict",
                            "name": src.name,
                            "src": str(src),
                            "dst": str(cand),
                            "srcSize": s_sz,
                            "dstSize": d_sz,
                            "srcMtime": s_mt,
                            "dstMtime": d_mt,
                            "isDir": bool(src.is_dir() and not src.is_symlink()),
                        })
                        choice = ctrl.wait_conflict_choice()
                        if choice == "cancel" or ctrl.cancelled:
                            cleanup_targets(created_top)
                            emit({"event": "cancelled"})
                            return 0
                        if choice.endswith("_all"):
                            action = choice[:-4]
                            conflict_policy = action
                        else:
                            action = choice
                        last_speed_t = time.monotonic()
                        last_speed_bytes = done_bytes
                        maybe_emit(force=True, status="running")

                    if action == "skip":
                        done_bytes += measure_total_bytes([src])
                        maybe_emit(force=True, status="running")
                        continue
                    elif action == "keep":
                        target = unique_dest(dest_dir, src.name)
                    elif action == "replace":
                        target = cand
                        try:
                            if target.is_dir() and not target.is_symlink():
                                shutil.rmtree(target)
                            else:
                                target.unlink(missing_ok=True)
                        except OSError as exc:
                            cleanup_targets(created_top)
                            emit({"event": "error", "error": f"Cannot replace {target.name}: {exc}"})
                            return 1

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
