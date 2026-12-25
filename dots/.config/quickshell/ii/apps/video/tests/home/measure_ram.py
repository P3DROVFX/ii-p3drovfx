#!/usr/bin/env python3
"""Measure PSS and Pss_Anon (smaps_rollup) and child process count of ii Video under virtual KWin."""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import shots as shot_mod  # noqa: E402


def read_smaps_mb(pid: int) -> tuple[float, float]:
    pss_kb = -1
    anon_kb = -1
    try:
        for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
            if line.startswith("Pss:"):
                pss_kb = int(line.split()[1])
            elif line.startswith("Pss_Anon:"):
                anon_kb = int(line.split()[1])
    except OSError:
        pass
    return (
        round(pss_kb / 1024.0, 1) if pss_kb >= 0 else -1,
        round(anon_kb / 1024.0, 1) if anon_kb >= 0 else -1,
    )


def count_children(pid: int) -> int:
    try:
        out = subprocess.check_output(["pgrep", "-P", str(pid)], text=True)
        return len([x for x in out.splitlines() if x.strip()])
    except subprocess.CalledProcessError:
        return 0


def measure_case(name: str, shot_cfg: dict, display: str, entries: list[dict], folders: list[str], igpu: bool) -> dict:
    sandbox = shot_mod.WORK / f"mem-{name}-{os.getpid()}"
    env = shot_mod.seed_sandbox(sandbox, True, "en_US", entries, folders, empty=False)
    if igpu:
        env["__EGL_VENDOR_LIBRARY_FILENAMES"] = "/usr/share/glvnd/egl_vendor.d/50_mesa.json"
        env["DRI_PRIME"] = "pci-0000_00_02_0"
    env = {**env, "WAYLAND_DISPLAY": display, "VIDEO_SHOTS": json.dumps([shot_cfg])}
    proc = subprocess.Popen(
        ["qs", "-p", str(sandbox / "shot.qml")],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    try:
        wait_s = max(1.8, (shot_cfg.get("wait", 2200) / 1000.0) - 0.3)
        time.sleep(wait_s)
        pss_mb, anon_mb = read_smaps_mb(proc.pid)
        children = count_children(proc.pid)
        try:
            proc.wait(timeout=12)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=5)
        return {"case": name, "pss_mb": pss_mb, "pss_anon_mb": anon_mb, "children": children}
    finally:
        if proc.poll() is None:
            proc.kill()
        shutil.rmtree(sandbox, ignore_errors=True)


def measure_roundtrip(display: str, entries: list[dict], folders: list[str], igpu: bool) -> dict:
    """Measure home -> player -> home PSS delta in one process."""
    sandbox = shot_mod.WORK / f"mem-rt-{os.getpid()}"
    env = shot_mod.seed_sandbox(sandbox, True, "en_US", entries, folders, empty=False)
    if igpu:
        env["__EGL_VENDOR_LIBRARY_FILENAMES"] = "/usr/share/glvnd/egl_vendor.d/50_mesa.json"
        env["DRI_PRIME"] = "pci-0000_00_02_0"
    shots = [
        {"page": "home", "width": 1320, "height": 800, "wait": 2400},
        {"view": "player", "width": 1320, "height": 800, "wait": 2000},
        {"view": "home", "page": "home", "width": 1320, "height": 800, "wait": 2400},
    ]
    env = {**env, "WAYLAND_DISPLAY": display, "VIDEO_SHOTS": json.dumps(shots)}
    proc = subprocess.Popen(
        ["qs", "-p", str(sandbox / "shot.qml")],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    try:
        time.sleep(2.1)
        h1_pss, h1_anon = read_smaps_mb(proc.pid)
        time.sleep(2.1)
        p_pss, p_anon = read_smaps_mb(proc.pid)
        time.sleep(2.2)
        h2_pss, h2_anon = read_smaps_mb(proc.pid)
        try:
            proc.wait(timeout=12)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=5)
        return {
            "home1_pss_mb": h1_pss,
            "home1_anon_mb": h1_anon,
            "player_pss_mb": p_pss,
            "player_anon_mb": p_anon,
            "home2_pss_mb": h2_pss,
            "home2_anon_mb": h2_anon,
            "delta_pss_mb": round(h2_pss - h1_pss, 1) if h1_pss > 0 and h2_pss > 0 else -1,
        }
    finally:
        if proc.poll() is None:
            proc.kill()
        shutil.rmtree(sandbox, ignore_errors=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--igpu", action="store_true")
    ap.add_argument("--runs", type=int, default=2)
    args = ap.parse_args()

    fixtures_home = shot_mod.WORK / "fixtures-home"
    entries, folders = shot_mod.make_fixtures(fixtures_home)

    display = f"ii-video-mem-{os.getpid()}"
    kwin = subprocess.Popen(
        ["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts", "--width", "1920", "--height", "1200", "--socket", display],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env={k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")},
    )
    try:
        sock = Path(os.environ["XDG_RUNTIME_DIR"]) / display
        for _ in range(100):
            if sock.exists():
                break
            time.sleep(0.1)
        cases = [
            ("home_idle", {"page": "home", "width": 1320, "height": 800, "wait": 2400}),
            ("library_14", {"page": "library", "width": 1320, "height": 800, "wait": 2400}),
            ("library_1500", {"page": "library", "width": 1320, "height": 800, "synthetic": 1500, "scrollRatio": 1.0, "wait": 3000}),
            ("settings", {"page": "settings", "width": 1320, "height": 800, "wait": 2400}),
        ]
        all_results = []
        for run in range(1, args.runs + 1):
            res = [measure_case(n, cfg, display, entries, folders, args.igpu) for n, cfg in cases]
            rt = measure_roundtrip(display, entries, folders, args.igpu)
            all_results.append({"run": run, "cases": res, "roundtrip": rt})
        print(json.dumps({"igpu": args.igpu, "results": all_results}, indent=2))
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)
    return 0


if __name__ == "__main__":
    sys.exit(main())
