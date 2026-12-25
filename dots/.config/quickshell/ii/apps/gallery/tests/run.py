#!/usr/bin/env python3
"""Behaviour tests, screenshots, and photo PSS comparison for GalleryViewer."""

import argparse
import concurrent.futures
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
II_ROOT = HERE.parents[2]
APPS = II_ROOT / "apps"
CACHE_WORK = Path.home() / ".cache/ii-video-work"
MEDIA_DIR = CACHE_WORK / "gal/media"
SHOTS_DIR = CACHE_WORK / "shots/gallery"
MPV_QML = CACHE_WORK / "qml"

KEYS = {
    "background": "bg", "surface": "bg", "surface_container_lowest": "bg", "surface_container_low": "l1", "surface_container": "l2",
    "surface_container_high": "hi", "surface_container_highest": "hst", "on_surface": "tx",
    "on_background": "tx", "on_surface_variant": "sub", "outline_variant": "ol", "outline": "ol",
    "primary": "p", "on_primary": "onp", "primary_container": "pc", "on_primary_container": "onpc",
    "secondary": "p", "on_secondary": "onp", "secondary_container": "sc", "on_secondary_container": "onsc",
    "tertiary": "t", "on_tertiary": "ont", "tertiary_container": "tc", "on_tertiary_container": "ontc",
    "error": "er", "on_error": "onp", "error_container": "erc", "on_error_container": "tx"
}
LIGHT = "bg:#f3f9fe;l1:#ebf4fc;l2:#e1eefa;hi:#dceaf6;hst:#d5e4f1;tx:#121a21;sub:#58646f;ol:#b3c8db;p:#045fae;onp:#ffffff;pc:#0075db;onpc:#ffffff;sc:#c5e2fc;onsc:#0b2841;t:#a0520d;ont:#ffffff;tc:#fbd9bb;ontc:#442204;er:#ba1a1a;erc:#ffdad6"
DARK = "bg:#101316;l1:#171b1f;l2:#1e2327;hi:#23292e;hst:#2d3339;tx:#dfe6ec;sub:#a9b3bc;ol:#49525a;p:#9ccffc;onp:#042b4e;pc:#045195;onpc:#cfe7fc;sc:#2e4456;onsc:#d4e7f7;t:#f3bf91;ont:#442204;tc:#683a12;ontc:#fae4d1;er:#ffb4ab;erc:#93000a"


def palette(dark: bool):
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    return {k: v[n] for k, n in KEYS.items()} | {"darkmode": dark}


def make_media():
    MEDIA_DIR.mkdir(parents=True, exist_ok=True)
    p1 = MEDIA_DIR / "photo1.png"
    p2 = MEDIA_DIR / "photo2.png"
    gif = MEDIA_DIR / "anim.gif"
    v1 = MEDIA_DIR / "vid1.mp4"
    v2 = MEDIA_DIR / "vid 100% #2.mp4"
    if not p1.exists():
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=#3366aa:size=640x360", "-frames:v", "1", str(p1)], check=True)
    if not p2.exists():
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "color=c=#aa5533:size=640x360", "-frames:v", "1", str(p2)], check=True)
    if not gif.exists():
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=5:duration=1", str(gif)], check=True)
    if not v1.exists():
        subprocess.run([
            "ffmpeg", "-y", "-loglevel", "error",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=3",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=3",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", str(v1),
        ], check=True)
    if not v2.exists():
        subprocess.run([
            "ffmpeg", "-y", "-loglevel", "error",
            "-f", "lavfi", "-i", "smptebars=size=640x360:rate=24:duration=3",
            "-f", "lavfi", "-i", "sine=frequency=520:duration=3",
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", str(v2),
        ], check=True)


def make_sandbox(root: Path, dark: bool, extra_gallery_override: Path = None):
    for name in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml"):
        src = APPS / name
        if src.exists():
            (root / name).symlink_to(src)
    gal_dst = root / "gallery"
    gal_dst.mkdir()
    for f in (APPS / "gallery").iterdir():
        if f.name == "GalleryViewer.qml" and extra_gallery_override is not None:
            shutil.copyfile(extra_gallery_override, gal_dst / "GalleryViewer.qml")
        else:
            (gal_dst / f.name).symlink_to(f)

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
    config.setdefault("language", {})["ui"] = "en_US"
    config.setdefault("appearance", {}).setdefault("transparency", {})["enable"] = False
    config.setdefault("appearance", {})["animationMultiplier"] = 1
    (conf / "config.json").write_text(json.dumps(config))
    env = {
        **os.environ,
        "II_SANDBOX": "1",
        "HOME": str(root),
        "XDG_STATE_HOME": str(root / "state"),
        "XDG_CONFIG_HOME": str(root / "config"),
        "XDG_CACHE_HOME": str(root / "cache"),
        "QT_QPA_PLATFORM": "wayland",
        "QT_SCALE_FACTOR": "1",
        "QT_LOGGING_RULES": "qml.debug=true",
    }
    env.pop("QML_IMPORT_PATH", None)
    return env


def run_behaviour(display: str, backend: str, extra_import: str = ""):
    with tempfile.TemporaryDirectory(prefix="ii-gal-beh-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=True)
        env["WAYLAND_DISPLAY"] = display
        env["GAL_TEST_MEDIA"] = str(MEDIA_DIR)
        env["GAL_TEST_BACKEND"] = backend
        if extra_import:
            env["QML_IMPORT_PATH"] = extra_import
        shutil.copyfile(HERE / "behaviour.qml", root / "behaviour.qml")
        p = subprocess.run(["qs", "-p", str(root / "behaviour.qml")], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=45)
        lines = [f"[beh {backend}] rc={p.returncode}"]
        for line in p.stdout.splitlines():
            if any(k in line for k in ("PASS ", "FAIL ", "SUMMARY ", "TypeError", "ReferenceError", "ERROR", "WARN")):
                if "portal" not in line.lower() and "icon" not in line.lower():
                    lines.append("  " + line)
        return p.returncode == 0, "\n".join(lines)


def run_shot(display: str, w: int, h: int, dark: bool, out_file: Path, extra_import: str = ""):
    with tempfile.TemporaryDirectory(prefix="ii-gal-shot-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=dark)
        env["WAYLAND_DISPLAY"] = display
        env["GAL_SHOT_W"] = str(w)
        env["GAL_SHOT_H"] = str(h)
        env["GAL_SHOT_OUT"] = str(out_file)
        env["GAL_SHOT_FILE"] = str(MEDIA_DIR / "vid1.mp4")
        if extra_import:
            env["QML_IMPORT_PATH"] = extra_import
        shutil.copyfile(HERE / "shot.qml", root / "shot.qml")
        p = subprocess.run(["qs", "-p", str(root / "shot.qml")], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=40)
        lines = [f"[shot {w}x{h} dark={dark}] rc={p.returncode}"]
        for line in p.stdout.splitlines():
            if any(k in line for k in ("SHOT ", "TypeError", "ReferenceError", "ERROR")):
                lines.append("  " + line)
        return p.returncode == 0 and out_file.exists(), "\n".join(lines)


def run_pss(display: str, label: str, override_viewer: Path = None):
    with tempfile.TemporaryDirectory(prefix="ii-gal-pss-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=True, extra_gallery_override=override_viewer)
        env["WAYLAND_DISPLAY"] = display
        env["GAL_PSS_FILE"] = str(MEDIA_DIR / "photo1.png")
        shutil.copyfile(HERE / "pss.qml", root / "pss.qml")
        p = subprocess.run(["qs", "-p", str(root / "pss.qml")], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=35)
        kb = None
        for line in p.stdout.splitlines():
            if "PSS_KB " in line:
                try:
                    kb = int(line.split("PSS_KB ", 1)[1].strip())
                except ValueError:
                    pass
        if kb is not None:
            return True, f"[pss {label}] {kb / 1024.0:.1f} MB ({kb} kB)"
        return False, f"[pss {label}] rc={p.returncode} no PSS output\n{p.stdout[-400:]}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", choices=["all", "beh", "shots", "pss"], default="all")
    args = ap.parse_args()

    make_media()
    SHOTS_DIR.mkdir(parents=True, exist_ok=True)
    mpv_ok = (MPV_QML / "MpvPlayer").exists()
    display = f"ii-gal-test-{os.getpid()}"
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

        tasks = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            if args.only in ("all", "beh"):
                tasks.append(ex.submit(run_behaviour, display, "QtMultimedia", ""))
                if mpv_ok:
                    tasks.append(ex.submit(run_behaviour, display, "libmpv", str(MPV_QML)))
            if args.only in ("all", "shots"):
                imp = str(MPV_QML) if mpv_ok else ""
                for (w, h, dark, name) in [
                    (1100, 720, False, "video-1100x720-light.png"),
                    (1100, 720, True, "video-1100x720-dark.png"),
                    (640, 560, False, "video-640x560-light.png"),
                    (640, 560, True, "video-640x560-dark.png"),
                ]:
                    tasks.append(ex.submit(run_shot, display, w, h, dark, SHOTS_DIR / name, imp))
            if args.only in ("all", "pss"):
                before_path = CACHE_WORK / "gal/GalleryViewer.before.qml"
                base_copy = CACHE_WORK / "gal/base/GalleryViewer.qml"
                head_show = subprocess.run(
                    ["git", "show", "HEAD:apps/gallery/GalleryViewer.qml"],
                    cwd=II_ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE
                )
                if head_show.returncode == 0 and head_show.stdout:
                    before_path.write_text(head_show.stdout)
                    tasks.append(ex.submit(run_pss, display, "before", before_path))
                elif base_copy.exists():
                    tasks.append(ex.submit(run_pss, display, "before", base_copy))
                tasks.append(ex.submit(run_pss, display, "after", None))

            for fut in tasks:
                t_ok, out = fut.result()
                print(out)
                ok &= t_ok
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
