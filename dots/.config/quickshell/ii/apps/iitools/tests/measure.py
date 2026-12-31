#!/usr/bin/env python3
"""Memory and opening time of ii tools beside other apps of the shell, in the same session.

    measure.py [app …]        default: iitools gallery monitor

Runs the real services with a made-up phone (world.py) in a sway nobody sees. PSS comes from
/proc/<pid>/smaps_rollup; "opens" is from the start of the process to its window being mapped,
the middle of three starts. Without a GPU every number is higher than on a desktop: compare the
rows, not the machines.
"""

import json
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from shots import compositor
from world import SHELL, World

PAGES = ["screen", "camera", "gallery", "people", "settings", "home"]


def memory(pid):
    rows = dict(line.split(":", 1) for line in Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines()[1:])
    return [int(rows[k].split()[0]) / 1024 for k in ("Pss", "Pss_Anon")]


def children(pid):
    return len(subprocess.run(["pgrep", "-P", str(pid)], capture_output=True, text=True).stdout.split())


def cpu(pid, seconds=4):
    ticks = lambda: sum(map(int, Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[11:13]))
    before = ticks()
    time.sleep(seconds)
    return (ticks() - before) / os.sysconf("SC_CLK_TCK") / seconds * 100


def start(app, env, sway):
    watch = subprocess.Popen(["swaymsg", "-s", sway, "-t", "subscribe", '["window"]'], stdout=subprocess.PIPE, text=True)
    time.sleep(0.3)
    begin = time.time()
    qs = subprocess.Popen(["qs", "-p", str(SHELL / f"apps/{app}.qml")], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    watch.stdout.readline()
    took = time.time() - begin
    watch.kill()
    return qs, took


def stop(qs):
    os.killpg(qs.pid, signal.SIGTERM)
    qs.wait(10)


def main():
    run = Path(tempfile.mkdtemp(prefix="ii-tools-run-"))
    run.chmod(0o700)
    os.environ["XDG_RUNTIME_DIR"] = str(run)
    comp, display = compositor()
    try:
        sway = str(next(run.glob("sway-ipc.*.sock")))
        with World({**os.environ, "WAYLAND_DISPLAY": display}) as world:
            time.sleep(4)  # the shell's own start
            print(f"{'':10}{'opens':>8}{'PSS':>9}{'anon':>9}{'children':>10}{'CPU':>7}")
            for app in sys.argv[1:] or ["iitools", "gallery", "monitor"]:
                times = []
                for last in (False, False, True):
                    qs, took = start(app, world.env, sway)
                    times.append(took)
                    if not last:
                        time.sleep(1)
                        stop(qs)
                time.sleep(12)  # the shell trims an app's heap after ten idle seconds
                pss, anon = memory(qs.pid)
                print(f"{app:10}{sorted(times)[1] * 1000:6.0f} ms{pss:6.1f} MB{anon:6.1f} MB{children(qs.pid):10}{cpu(qs.pid):6.1f}%", flush=True)
                if app == "iitools":
                    for page in PAGES:
                        subprocess.run(["qs", "-p", str(SHELL / "apps/iitools.qml"), "ipc", "call", "iitools", "page", page], env=world.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        time.sleep(1.5)
                        print(f"  {page:8}{'':8}{memory(qs.pid)[0]:6.1f} MB", flush=True)
                    time.sleep(12)
                    pss, anon = memory(qs.pid)
                    print(f"  after all{'':7}{pss:6.1f} MB{anon:6.1f} MB{children(qs.pid):10}{cpu(qs.pid):6.1f}%", flush=True)
                stop(qs)
    finally:
        comp.send_signal(signal.SIGTERM)
        comp.wait(10)


if __name__ == "__main__":
    main()
