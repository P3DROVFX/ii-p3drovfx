#!/usr/bin/env python3
"""Render screenshots and run playback behaviour test for qs.modules.common.video."""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
II_ROOT = HERE.parents[3]
APPS = II_ROOT / "apps"

KEYS = {
    "background": "bg", "surface": "bg", "surface_container_low": "l1", "surface_container": "l2",
    "surface_container_high": "hi", "surface_container_highest": "hst", "on_surface": "tx",
    "on_background": "tx", "on_surface_variant": "sub", "outline_variant": "ol", "outline": "ol",
    "primary": "p", "on_primary": "onp", "primary_container": "pc", "on_primary_container": "onpc",
    "secondary": "p", "on_secondary": "onp", "secondary_container": "sc", "on_secondary_container": "onsc",
    "tertiary": "t", "on_tertiary": "ont", "tertiary_container": "tc", "on_tertiary_container": "ontc",
    "error": "er", "on_error": "onp", "error_container": "erc", "on_error_container": "tx"
}
LIGHT = "bg:#f3f9fe;l1:#ebf4fc;l2:#e1eefa;hi:#dceaf6;hst:#d5e4f1;tx:#121a21;sub:#58646f;ol:#b3c8db;p:#045fae;onp:#ffffff;pc:#0075db;onpc:#ffffff;sc:#c5e2fc;onsc:#0b2841;t:#a0520d;ont:#ffffff;tc:#fbd9bb;ontc:#442204;er:#ba1a1a;erc:#ffdad6"
DARK = "bg:#101316;l1:#171b1f;l2:#1e2327;hi:#23292e;hst:#2d3339;tx:#dfe6ec;sub:#a9b3bc;ol:#49525a;p:#9ccffc;onp:#042b4e;pc:#045195;onpc:#cfe7fc;sc:#2e4456;onsc:#d4e7f7;t:#f3bf91;ont:#442204;tc:#683a12;ontc:#fae4d1;er:#ffb4ab;erc:#93000a"


def palette(dark):
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    return {k: v[n] for k, n in KEYS.items()} | {"darkmode": dark}


def make_sandbox(root: Path, dark: bool, lang: str = "en_US"):
    for name in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml"):
        src = APPS / name
        if src.exists():
            (root / name).symlink_to(src)
    user = root / "state/quickshell/user"
    (user / "generated").mkdir(parents=True, exist_ok=True)
    (user / "generated/colors.json").write_text(json.dumps(palette(dark)))
    conf = root / "config/illogical-impulse"
    conf.mkdir(parents=True, exist_ok=True)
    for name in ("qt6ct", "kdeglobals"):
        src = Path.home() / ".config" / name
        if src.exists():
            (root / "config" / name).symlink_to(src)
    real = Path.home() / ".config/illogical-impulse/config.json"
    config = json.loads(real.read_text()) if real.exists() else {}
    config.setdefault("language", {})["ui"] = lang
    config.setdefault("appearance", {}).setdefault("transparency", {})["enable"] = False
    config.setdefault("appearance", {})["animationMultiplier"] = 1
    (conf / "config.json").write_text(json.dumps(config))
    return {
        **os.environ,
        "II_SANDBOX": "1",
        "XDG_STATE_HOME": str(root / "state"),
        "XDG_CONFIG_HOME": str(root / "config"),
        "XDG_CACHE_HOME": str(root / "cache"),
        "QT_QPA_PLATFORM": "wayland",
        "QT_SCALE_FACTOR": "1",
    }


def make_test_video(path: Path):
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=2",
        "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
        "-shortest", str(path),
    ]
    subprocess.run(cmd, check=True, timeout=30)


def run_shot(display: str, out_file: Path, dark: bool):
    with tempfile.TemporaryDirectory(prefix="ii-video-shot-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark)
        env["WAYLAND_DISPLAY"] = display
        env["VIDEO_SHOT_OUT"] = str(out_file)
        shutil.copyfile(HERE / "shot.qml", root / "shot.qml")
        p = subprocess.run(
            ["qs", "-p", str(root / "shot.qml")],
            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30
        )
        print(f"[shot dark={dark}] rc={p.returncode}")
        for line in p.stdout.splitlines():
            if any(k in line for k in ("SHOT ", "ERROR", "WARN", "TypeError", "ReferenceError")):
                if "portal" not in line.lower():
                    print(" ", line)
        return p.returncode == 0 and out_file.exists()


def run_behaviour(display: str, media_file: Path, backend: str, extra_import: str = ""):
    with tempfile.TemporaryDirectory(prefix="ii-video-beh-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=True)
        env["WAYLAND_DISPLAY"] = display
        env["VIDEO_TEST_FILE"] = str(media_file)
        env["VIDEO_TEST_BACKEND"] = backend
        if extra_import:
            env["QML_IMPORT_PATH"] = extra_import
        shutil.copyfile(HERE / "behaviour.qml", root / "behaviour.qml")
        p = subprocess.run(
            ["qs", "-p", str(root / "behaviour.qml")],
            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30
        )
        print(f"[behaviour {backend}] rc={p.returncode}")
        for line in p.stdout.splitlines():
            if any(k in line for k in ("PASS ", "FAIL ", "ERROR", "WARN", "TypeError", "ReferenceError")):
                if "portal" not in line.lower():
                    print(" ", line)
        return p.returncode == 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path.home() / ".cache/ii-video-work/shots-common"))
    args = ap.parse_args()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    media = out_dir / "sample.mp4"
    make_test_video(media)

    display = f"ii-video-test-{os.getpid()}"
    kwin = subprocess.Popen(
        ["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts",
         "--width", "1280", "--height", "800", "--socket", display],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        env={k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")},
    )
    ok = True
    try:
        sock = Path(os.environ["XDG_RUNTIME_DIR"]) / display
        for _ in range(100):
            if sock.exists():
                break
            time.sleep(0.1)
        ok &= run_shot(display, out_dir / "components-light.png", dark=False)
        ok &= run_shot(display, out_dir / "components-dark.png", dark=True)
        ok &= run_behaviour(display, media, "qt")
        mpv_dir = Path.home() / ".cache/ii-video-work/qml/MpvPlayer"
        if mpv_dir.exists():
            ok &= run_behaviour(display, media, "auto", str(mpv_dir.parent))
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
