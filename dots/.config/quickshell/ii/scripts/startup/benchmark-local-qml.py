#!/usr/bin/env python3
"""Compare ii launch paths in an isolated Wayland session using real buffer commits."""

import argparse
import json
import os
from pathlib import Path
import re
import selectors
import signal
import subprocess
import sys
import time


LAYER = re.compile(r'get_layer_surface\([^,]+, (wl_surface#\d+), [^,]+, [^,]+, "([^"]+)"')
ATTACH = re.compile(r'(wl_surface#\d+)\.attach\((wl_buffer#\d+|nil)')
COMMIT = re.compile(r'(wl_surface#\d+)\.commit\(')
BAR_NAMES = {"quickshell:bar", "quickshell:verticalBar", "quickshell:topLayer"}
BOOT_TIMINGS = {
    "config ready": "config_ready_ms",
    "family loaded": "family_loaded_ms",
    "wallpaper grant": "wallpaper_grant_ms",
    "wallpaper source compiled": "wallpaper_compiled_ms",
    "wallpaper loaded": "wallpaper_loaded_ms",
    "bar grant": "bar_grant_ms",
    "bar loaded": "bar_loaded_ms",
    "boot settled": "boot_settled_ms",
    "deferred services started": "deferred_services_ms",
}
SOCKET = "ii-boot-benchmark"


def measure(binary, root, log_path, seconds, after_bar_seconds, expected, named):
    start = time.monotonic()
    entry = ["-c", "ii"] if named else ["-p", root / "shell.qml"]
    process = subprocess.Popen(
        [binary, *entry], stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, start_new_session=True,
        env=dict(os.environ, WAYLAND_DEBUG="client", II_BOOT_TRACE="1"),
    )
    events = {}
    layers = {}
    attached = set()
    partial = b""
    first_bar = None
    try:
        with selectors.DefaultSelector() as selector, log_path.open("w", encoding="utf-8") as log:
            selector.register(process.stdout, selectors.EVENT_READ)
            while time.monotonic() - start < seconds:
                if first_bar is not None and expected != "none" and time.monotonic() - start > first_bar / 1000 + after_bar_seconds:
                    break
                if not selector.select(timeout=0.15):
                    continue
                chunk = os.read(process.stdout.fileno(), 65536)
                if not chunk:
                    events["exited_before_measurement"] = True
                    break
                now = round((time.monotonic() - start) * 1000)
                *lines, partial = (partial + chunk).split(b"\n")
                for raw in lines:
                    line = raw.decode(errors="replace")
                    print(now, line, file=log)
                    if "Configuration Loaded" in line:
                        events.setdefault("configuration_loaded_ms", now)
                    if "quickshell.desktopentry" in line:
                        events.setdefault("desktop_entry_log_ms", now)
                        if events.get("bar_gate_reason") != "frame":
                            events["desktop_entry_logs_before_bar"] = events.get("desktop_entry_logs_before_bar", 0) + 1
                    if "II_BOOT " in line:
                        event = line.split("II_BOOT ", 1)[1].strip()
                        for prefix, key in BOOT_TIMINGS.items():
                            if event == prefix or event.startswith(prefix + " "):
                                events.setdefault(key, now)
                        surface, _, reason = event.partition(" startup ")
                        if reason and surface in {"bar", "wallpaper"}:
                            events.setdefault(f"{surface}_gate_reason", reason)
                            events.setdefault(f"{surface}_gate_ms", now)
                        if event.startswith("wallpaper dimensions "):
                            events.setdefault("wallpaper_dimensions", event.rsplit(" ", 1)[1])
                    layer = LAYER.search(line)
                    if layer:
                        layers[layer[1]] = layer[2]
                        if layer[2] == "quickshell:background":
                            events.setdefault("wallpaper_layer_created_ms", now)
                    attach = ATTACH.search(line)
                    if attach and attach[2] == "nil":
                        attached.discard(attach[1])
                    elif attach:
                        attached.add(attach[1])
                    commit = COMMIT.search(line)
                    if commit and commit[1] in layers and commit[1] in attached:
                        events.setdefault(layers[commit[1]], now)
                first_bar = min((events[key] for key in BAR_NAMES if key in events), default=None)
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGTERM)
        process.wait(timeout=5)
    return events


def run_inside(args, root, sample):
    actual = sample / "runtime" / SOCKET
    with (sample / "kwin.log").open("wb") as log:
        compositor = subprocess.Popen(["kwin_wayland", "--virtual", "--socket", SOCKET], stdout=log, stderr=log)
        try:
            deadline = time.monotonic() + 5
            while not actual.is_socket() and compositor.poll() is None and time.monotonic() < deadline:
                time.sleep(0.05)
            if not actual.is_socket():
                raise RuntimeError(f"KWin did not open {actual}")
            events = measure(
                args.quickshell, root, sample / "wayland.log", args.seconds, args.after_bar_seconds,
                args.expect, args.named,
            )
            print(json.dumps(events), flush=True)
            if events.get("exited_before_measurement"):
                return 1
            bar_frames = BAR_NAMES & events.keys()
            if args.verify_desktop_entry_order:
                if events.get("bar_gate_reason") != "frame" or "desktop_entry_log_ms" not in events:
                    print("Missing bar frame or quickshell.desktopentry evidence", file=sys.stderr)
                    return 1
                if events.get("desktop_entry_logs_before_bar", 0):
                    print("quickshell.desktopentry logged before the bar frame", file=sys.stderr)
                    return 1
            if args.expect == "none":
                return 0 if "configuration_loaded_ms" in events and not bar_frames else 1
            if args.expect == "any":
                return 0 if bar_frames else 1
            return 0 if f"quickshell:{args.expect}" in bar_frames else 1
        finally:
            compositor.terminate()
            compositor.wait(timeout=5)


def sample_command(args, root, sample, cache):
    for folder in ("runtime", "home", "state", "data", "config/illogical-impulse"):
        (sample / folder).mkdir(parents=True, mode=0o700)
    cache.mkdir(parents=True, exist_ok=True)
    if args.named:
        (sample / "config/quickshell").mkdir()
        (sample / "config/quickshell/ii").symlink_to(root, target_is_directory=True)
    (sample / "config/illogical-impulse/config.json").write_bytes(args.config.read_bytes())
    if args.state:
        state = sample / "state/quickshell/states.json"
        state.parent.mkdir()
        state.write_bytes(args.state.read_bytes())
    bus = sample / "dbus.conf"
    bus.write_text(
        Path("/usr/share/dbus-1/session.conf").read_text().replace("/tmp</listen>", f"{sample}</listen>"),
        encoding="utf-8",
    )
    inside = [
        "bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/", "--dev", "/dev",
        "--proc", "/proc", "--tmpfs", "/run", "--bind", str(sample), str(sample),
        "--bind", str(cache), str(cache), "--clearenv",
    ]
    env = {
        "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "HOME": sample / "home",
        "XDG_CONFIG_HOME": sample / "config", "XDG_DATA_HOME": sample / "data",
        "XDG_STATE_HOME": sample / "state", "XDG_RUNTIME_DIR": sample / "runtime",
        "XDG_CACHE_HOME": cache, "WAYLAND_DISPLAY": SOCKET,
        "QT_QPA_PLATFORM": "wayland", "QT_QUICK_BACKEND": "software",
        "QML_DISK_CACHE": "aot" if args.cache == "off" else "aot,qmlc-write,qmlc-read",
    }
    for key, value in env.items():
        inside.extend(["--setenv", key, str(value)])
    return inside + [
        "dbus-run-session", f"--config-file={bus}", "--", sys.executable,
        str(Path(__file__).resolve()), "--inside", str(root), str(sample),
        "--quickshell", str(args.quickshell), "--seconds", str(args.seconds),
        "--after-bar-seconds", str(args.after_bar_seconds), "--expect", args.expect,
    ] + (["--named"] if args.named else []) + (
        ["--verify-desktop-entry-order"] if args.verify_desktop_entry_order else []
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("roots", nargs="*", type=Path, help="configuration directories containing shell.qml")
    parser.add_argument("--quickshell", type=Path, default=Path("/usr/bin/quickshell"))
    parser.add_argument("--config", type=Path, help="config.json copied into each sandbox")
    parser.add_argument("--state", type=Path, help="optional states.json copied into each sandbox")
    parser.add_argument("--output", type=Path, help="new directory for samples and Wayland logs")
    parser.add_argument("--cache", choices=["off", "cold", "warm"], default="off")
    parser.add_argument("--expect", choices=["any", "bar", "verticalBar", "topLayer", "none"], default="any")
    parser.add_argument("--verify-desktop-entry-order", action="store_true",
                        help="require a desktop-entry log after the bar frame and none before")
    parser.add_argument("--named", action="store_true", help="start with -c ii in the isolated XDG config")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--seconds", type=float, default=18)
    parser.add_argument("--after-bar-seconds", type=float, default=1.4,
                        help="additional observation window for deferred work")
    parser.add_argument("--inside", nargs=2, type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    args.quickshell = args.quickshell.resolve(strict=True)
    if args.inside:
        return run_inside(args, *args.inside)
    if not args.config or not args.output or not args.roots or args.runs < 1 or args.seconds < 1 or args.after_bar_seconds < 0:
        parser.error("provide --config, --output, at least one root, and a positive run count and timeout")

    output = args.output.resolve()
    output.mkdir(parents=True)
    failed = False
    for trial in range(args.runs + (args.cache == "warm")):
        for index, root in enumerate(args.roots):
            sample = output / f"{trial}-{index}"
            cache = output / f"cache-{index}" if args.cache == "warm" else sample / "cache"
            root = root.absolute()
            phase = "warmup" if args.cache == "warm" and trial == 0 else "measurement"
            print(f"run={trial} phase={phase} cache={args.cache} root={root}", flush=True)
            failed |= run_sample(args, root, sample, cache) != 0
    return int(failed)


def run_sample(args, root, sample, cache):
    command = sample_command(args, root, sample, cache)
    with (sample / "session.log").open("w", encoding="utf-8") as log:
        return subprocess.run(command, stderr=log, check=False).returncode


if __name__ == "__main__":
    sys.exit(main())
