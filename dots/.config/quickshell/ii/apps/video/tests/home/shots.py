#!/usr/bin/env python3
"""Off-screen screenshots of ii Video (virtual KWin, temp HOME/XDG, ffmpeg fixtures).

Usage:
    python3 apps/video/tests/home/shots.py OUT_DIR [--suite review|single] [--dark] [--lang xx_XX] [--sizes ...] [--pages ...] [--empty]
"""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent
APPS = HERE.parents[2]
II_ROOT = APPS.parent
WORK = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "ii-video-work"

KEYS = {
    "background": "bg", "surface": "bg", "surface_container_low": "l1", "surface_container": "l2",
    "surface_container_high": "hi", "surface_container_highest": "hst", "on_surface": "tx",
    "on_background": "tx", "on_surface_variant": "sub", "outline_variant": "ol", "outline": "ol",
    "primary": "p", "on_primary": "onp", "primary_container": "pc", "on_primary_container": "onpc",
    "secondary": "p", "on_secondary": "onp", "secondary_container": "sc", "on_secondary_container": "onsc",
    "tertiary": "t", "on_tertiary": "ont", "tertiary_container": "tc", "on_tertiary_container": "ontc",
    "error": "er", "on_error": "onp", "error_container": "erc", "on_error_container": "tx",
}
LIGHT = "bg:#f3f9fe;l1:#ebf4fc;l2:#e1eefa;hi:#dceaf6;hst:#d5e4f1;tx:#121a21;sub:#58646f;ol:#b3c8db;p:#045fae;onp:#ffffff;pc:#0075db;onpc:#ffffff;sc:#c5e2fc;onsc:#0b2841;t:#a0520d;ont:#ffffff;tc:#fbd9bb;ontc:#442204;er:#ba1a1a;erc:#ffdad6"
DARK = "bg:#101316;l1:#171b1f;l2:#1e2327;hi:#23292e;hst:#2d3339;tx:#dfe6ec;sub:#a9b3bc;ol:#49525a;p:#9ccffc;onp:#042b4e;pc:#045195;onpc:#cfe7fc;sc:#2e4456;onsc:#d4e7f7;t:#f3bf91;ont:#442204;tc:#683a12;ontc:#fae4d1;er:#ffb4ab;erc:#93000a"


def palette(dark: bool) -> dict:
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    return {k: v[n] for k, n in KEYS.items()} | {"darkmode": dark}


def make_fixtures(base_home: Path) -> tuple[list[dict], list[str]]:
    videos = base_home / "Videos"
    trips = videos / "Trips"
    docs = videos / "Docs"
    clips = videos / "Clips"
    for d in (trips, docs, clips):
        d.mkdir(parents=True, exist_ok=True)

    specs = [
        (trips / "The.Ramparts.of.Ice.S02E12.Existence.1080p.NF.WEB-DL.DUAL.AAC2.0.H264.mkv.mp4", "testsrc2", "1280x720", 3, 3600),
        (trips / "Coastal_Drive.mp4", "smptebars", "1280x720", 2, 2400),
        (trips / "City_Walk_Night.mp4", "mandelbrot", "854x480", 2, 1800),
        (trips / "Rainy_Kyoto.mp4", "rgbtestsrc", "1280x720", 2, 1500),
        (docs / "Architecture_101.mp4", "yuvtestsrc", "1280x720", 2, 5400),
        (docs / "Space_Telescope.mp4", "testsrc", "1280x720", 2, 4200),
        (docs / "Ocean_Depths.mp4", "smptehdbars", "854x480", 2, 3100),
        (docs / "Alpine_Geology.mp4", "pal100bars", "1280x720", 2, 2700),
        (clips / "Skate_Trick.mp4", "testsrc2", "640x360", 1, 95),
        (clips / "Cat_Jump.mp4", "rgbtestsrc", "640x360", 1, 45),
        (clips / "Synth_Loop.mp4", "smptebars", "640x360", 1, 180),
        (clips / "Coffee_Pour.mp4", "yuvtestsrc", "640x360", 1, 60),
        (videos / "Family_Dinner.mp4", "testsrc", "1280x720", 2, 2100),
        (videos / "Concert_Encore.mp4", "smptehdbars", "1280x720", 2, 900),
    ]
    # Add a folder cover image so folderCover() is visually exercised.
    cover_file = trips / "folder.jpg"
    if not cover_file.exists():
        Image.new("RGB", (640, 360), (28, 92, 156)).save(cover_file, quality=85)

    entries = []
    for path, pattern, size, clip_sec, logical_dur in specs:
        if not path.exists():
            cmd = [
                "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", f"{pattern}=size={size}:rate=10",
                "-t", str(clip_sec),
                "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p",
                str(path),
            ]
            subprocess.run(cmd, check=True)
        entries.append({
            "path": str(path),
            "title": path.stem.replace("_", " "),
            "dur": logical_dur,
        })
    return entries, [str(videos)]


def _prepare_translations(root: Path, lang: str) -> None:
    """Copy translations into sandbox and merge ~/.cache/ii-video-work/strings/*.json for pt_BR."""
    src_tr = II_ROOT / "translations"
    dst_tr = root / "translations"
    dst_tr.mkdir(parents=True, exist_ok=True)
    for f in src_tr.glob("*.json"):
        shutil.copyfile(f, dst_tr / f.name)

    if lang == "pt_BR":
        tr_file = dst_tr / "pt_BR.json"
        data = json.loads(tr_file.read_text(encoding="utf-8")) if tr_file.exists() else {}
        strings_dir = WORK / "strings"
        if strings_dir.is_dir():
            for sf in sorted(strings_dir.glob("*.json")):
                try:
                    extra = json.loads(sf.read_text(encoding="utf-8"))
                    if isinstance(extra, dict):
                        data.update(extra)
                except Exception:
                    pass
        tr_file.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")


def _write_fake_plugin_script(root: Path, mode: str) -> Path:
    script = root / "fake-player-plugin.sh"
    if mode == "ready_prebuilt":
        body = 'echo \'{"state":"ok","origin":"prebuilt","dir":"/home/user/.local/lib/qt6/qml/MpvPlayer"}\''
    elif mode == "ready_built":
        body = 'echo \'{"state":"ok","origin":"built","dir":"/home/user/.local/lib/qt6/qml/MpvPlayer"}\''
    elif mode == "installing":
        body = (
            'if [[ "${1:-}" == "status" ]]; then echo \'{"state":"missing","origin":"","dir":""}\'; exit 0; fi\n'
            'sleep 8\n'
            'echo \'{"ok":false,"state":"missing","error":"offline"}\''
        )
    elif mode == "no_release":
        body = (
            'if [[ "${1:-}" == "status" ]]; then echo \'{"state":"missing","origin":"","dir":""}\'; exit 0; fi\n'
            'echo \'{"ok":false,"state":"missing","error":"no_release"}\''
        )
    else:
        body = (
            'if [[ "${1:-}" == "status" ]]; then echo \'{"state":"missing","origin":"","dir":""}\'; exit 0; fi\n'
            'echo \'{"ok":false,"state":"missing","error":"offline"}\''
        )
    script.write_text("#!/usr/bin/env bash\n" + body + "\n", encoding="utf-8")
    script.chmod(0o755)
    return script


def _write_fake_build_script(root: Path, mode: str) -> Path:
    script = root / "fake-build-mpv.sh"
    if mode == "missing":
        payload = json.dumps({
            "distro": "fedora",
            "missing": ["mpv-devel", "cmake"],
            "installCommand": "sudo dnf install mpv-devel cmake",
            "installedDir": "",
            "outdated": False,
            "qtMismatch": False,
            "userQmlDir": "/tmp/fake-qml",
            "buildScript": str(script),
        })
    elif mode == "qt_mismatch":
        payload = json.dumps({
            "distro": "arch",
            "missing": [],
            "installCommand": "",
            "installedDir": "/home/user/.local/lib/qt6/qml/MpvPlayer",
            "outdated": False,
            "qtMismatch": True,
            "userQmlDir": "/home/user/.local/lib/qt6/qml",
            "buildScript": str(script),
        })
    elif mode == "outdated":
        payload = json.dumps({
            "distro": "arch",
            "missing": [],
            "installCommand": "",
            "installedDir": "/home/user/.local/lib/qt6/qml/MpvPlayer",
            "outdated": True,
            "qtMismatch": False,
            "userQmlDir": "/home/user/.local/lib/qt6/qml",
            "buildScript": str(script),
        })
    else:
        payload = json.dumps({
            "distro": "arch",
            "missing": [],
            "installCommand": "",
            "installedDir": "/home/user/.local/lib/qt6/qml/MpvPlayer",
            "outdated": False,
            "qtMismatch": False,
            "userQmlDir": "/home/user/.local/lib/qt6/qml",
            "buildScript": str(script),
        })
    script.write_text(f"""#!/usr/bin/env bash
if [[ "${{1:-}}" == "--status" ]]; then
    printf '%s\\n' '{payload}'
    exit 0
fi
echo "Configuring fake build..."
sleep 0.2
echo "Fake build complete."
exit 0
""", encoding="utf-8")
    script.chmod(0o755)
    return script


def seed_sandbox(
    root: Path,
    dark: bool,
    lang: str,
    entries: list[dict],
    folders: list[str],
    empty: bool = False,
    plugin_mode: str = "missing",
    hybrid_gpu: bool = True,
) -> dict:
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True, exist_ok=True)

    # Symlink from apps/ so lightweight apps/modules/common/Appearance.qml reads colors.json directly.
    for name in ("scripts", "services", "modules", "assets", "GlobalStates.qml", "video"):
        src = APPS / name
        if src.exists():
            (root / name).symlink_to(src)
    (root / "apps").symlink_to(APPS)
    _prepare_translations(root, lang)

    shutil.copyfile(HERE / "shot.qml", root / "shot.qml")

    state_apps = root / "state/quickshell/user/apps"
    state_apps.mkdir(parents=True, exist_ok=True)
    colors_dir = root / "state/quickshell/user/generated"
    colors_dir.mkdir(parents=True, exist_ok=True)
    (colors_dir / "colors.json").write_text(json.dumps(palette(dark)))

    conf = root / "config/illogical-impulse"
    conf.mkdir(parents=True, exist_ok=True)
    real = Path.home() / ".config/illogical-impulse/config.json"
    for name in ("qt6ct", "kdeglobals"):
        if (Path.home() / ".config" / name).exists():
            (root / "config" / name).symlink_to(Path.home() / ".config" / name)
    config = json.loads(real.read_text()) if real.exists() else {}
    config.setdefault("language", {})["ui"] = lang
    config.setdefault("appearance", {}).setdefault("transparency", {})["enable"] = False
    (conf / "config.json").write_text(json.dumps(config))

    fake_sysfs = root / "sysfs"
    if hybrid_gpu:
        (fake_sysfs / "class/drm/renderD128/device").mkdir(parents=True, exist_ok=True)
        (fake_sysfs / "class/drm/renderD128/device/vendor").write_text("0x8086\n")
        (fake_sysfs / "class/drm/renderD129/device").mkdir(parents=True, exist_ok=True)
        (fake_sysfs / "class/drm/renderD129/device/vendor").write_text("0x10de\n")

    fake_build = _write_fake_build_script(root, "missing" if plugin_mode in ("mpv_missing", "missing") else "installed")
    setup_mode = {
        "installed": "ready_prebuilt",
        "ready_built": "ready_built",
        "installing": "installing",
        "no_release": "no_release",
        "mpv_missing": "offline",
        "missing": "offline",
        "qt_mismatch": "ready_built",
        "outdated": "ready_prebuilt",
    }.get(plugin_mode, "offline")
    fake_plugin = _write_fake_plugin_script(root, setup_mode)

    if not empty and folders:
        (root / "Videos").symlink_to(Path(folders[0]))
        now = int(time.time() * 1000)
        history = {
            "items": [
                {"path": entries[0]["path"], "title": entries[0]["title"], "pos": 720, "dur": entries[0]["dur"], "at": now - 10000, "done": False},
                {"path": entries[1]["path"], "title": entries[1]["title"], "pos": 600, "dur": entries[1]["dur"], "at": now - 20000, "done": False},
                {"path": entries[4]["path"], "title": entries[4]["title"], "pos": 1900, "dur": entries[4]["dur"], "at": now - 30000, "done": False},
                {"path": entries[2]["path"], "title": entries[2]["title"], "pos": 0, "dur": entries[2]["dur"], "at": now - 50000, "done": True},
                {"path": entries[5]["path"], "title": entries[5]["title"], "pos": 0, "dur": entries[5]["dur"], "at": now - 90000, "done": True},
                {"path": entries[6]["path"], "title": entries[6]["title"], "pos": 0, "dur": entries[6]["dur"], "at": now - 120000, "done": True},
            ],
            "favorites": [entries[0]["path"], entries[3]["path"], entries[4]["path"]],
            "prefs": {},
            "missing": {},
        }
        (state_apps / "video-history.json").write_text(json.dumps(history))
        (state_apps / "video.json").write_text(json.dumps({"folders": folders, "railOpen": True}))

        pl_dir = state_apps / "video-playlists"
        pl_dir.mkdir(parents=True, exist_ok=True)
        pl_lines = ["#EXTM3U"]
        for e in entries[:4]:
            pl_lines.append(f"#EXTINF:{e['dur']},{e['title']}")
            pl_lines.append(e["path"])
        (pl_dir / "Weekend_Trips.m3u8").write_text("\n".join(pl_lines) + "\n")

        pl_lines2 = ["#EXTM3U"]
        for e in entries[4:7]:
            pl_lines2.append(f"#EXTINF:{e['dur']},{e['title']}")
            pl_lines2.append(e["path"])
        (pl_dir / "Documentaries.m3u8").write_text("\n".join(pl_lines2) + "\n")
    else:
        (state_apps / "video.json").write_text(json.dumps({"folders": [str(root / "empty-videos")]}))
        (root / "empty-videos").mkdir(parents=True, exist_ok=True)

    return {
        **os.environ,
        "HOME": str(root),
        "II_SANDBOX": "1",
        "XDG_STATE_HOME": str(root / "state"),
        "XDG_CONFIG_HOME": str(root / "config"),
        "XDG_CACHE_HOME": str(root / "cache"),
        "QT_QPA_PLATFORM": "wayland",
        "QT_SCALE_FACTOR": "1",
        "II_VIDEO_BUILD_SCRIPT": str(fake_build),
        "II_VIDEO_PLUGIN_SCRIPT": str(fake_plugin),
        "II_VIDEO_SYSFS_ROOT": str(fake_sysfs),
    }


def _verify_shot(shot: dict, dark: bool) -> list[str]:
    errs = []
    out_path = Path(shot["out"])
    if not out_path.is_file():
        return [f"MISSING {out_path.name}"]
    im = Image.open(out_path).convert("RGB")
    exp_w, exp_h = int(shot["width"]), int(shot["height"])
    if im.size != (exp_w, exp_h):
        errs.append(f"SIZE {out_path.name}: got {im.size}, expected {(exp_w, exp_h)}")
    r, g, b = im.getpixel((4, 4))
    lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if dark and lum > 90:
        errs.append(f"LUMINANCE {out_path.name}: dark mode pixel(4,4)=({r},{g},{b}) lum={lum:.1f} > 90")
    if not dark and lum < 170:
        errs.append(f"LUMINANCE {out_path.name}: light mode pixel(4,4)=({r},{g},{b}) lum={lum:.1f} < 170")
    return errs


def run_batch(root: Path, env: dict, shots: list[dict], display: str, dark: bool) -> tuple[list[str], list[str]]:
    env = {**env, "WAYLAND_DISPLAY": display, "VIDEO_SHOTS": json.dumps(shots)}
    try:
        p = subprocess.run(
            ["qs", "-p", str(root / "shot.qml")],
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=50 + 4 * len(shots),
        )
        text = p.stdout
    except subprocess.TimeoutExpired as e:
        text = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT"
    warnings = [
        l.replace(str(root), "")
        for l in text.splitlines()
        if any(k in l for k in ("WARN", "ERROR", "SHOT-ERROR", "TIMEOUT", "ReferenceError", "TypeError", "Binding loop"))
        and "SHOT /" not in l
        and "SHOT_OVERLAY " not in l
        and "portal" not in l.lower()
    ]
    for line in text.splitlines():
        if "SHOT_OVERLAY " in line:
            parts = line.split("SHOT_OVERLAY ", 1)[1].strip().split()
            if len(parts) == 3:
                ov_base, ox, oy = Path(parts[0]), int(parts[1]), int(parts[2])
                ov_file = Path(str(ov_base) + ".overlay.png")
                if ov_base.is_file() and ov_file.is_file():
                    with Image.open(ov_base).convert("RGBA") as base_im, Image.open(ov_file).convert("RGBA") as ov_im:
                        base_im.alpha_composite(ov_im, (max(0, ox), max(0, oy)))
                        base_im.save(ov_base)
    verify_errors = []
    for s in shots:
        verify_errors.extend(_verify_shot(s, dark))
    return warnings, verify_errors


def _run_group(name: str, dark: bool, lang: str, shots: list[dict], entries: list[dict], folders: list[str], display: str, empty: bool = False, plugin_mode: str = "missing") -> dict:
    sandbox = WORK / f"sandbox-{name}-{os.getpid()}"
    env = seed_sandbox(sandbox, dark, lang, entries, folders, empty=empty, plugin_mode=plugin_mode)
    try:
        warnings, errs = run_batch(sandbox, env, shots, display, dark)
        return {"group": name, "warnings": warnings, "errors": errs, "count": len(shots)}
    finally:
        shutil.rmtree(sandbox, ignore_errors=True)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("out_dir")
    ap.add_argument("--suite", choices=("review", "single", "motion"), default="review")
    ap.add_argument("--dark", action="store_true")
    ap.add_argument("--lang", default="en_US")
    ap.add_argument("--pages", default="home,library,playlists,settings")
    ap.add_argument("--sizes", default="1320x800,900x640,520x700")
    ap.add_argument("--empty", action="store_true")
    args = ap.parse_args()

    out = Path(args.out_dir).resolve()
    out.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)

    fixtures_home = WORK / "fixtures-home"
    entries, folders = make_fixtures(fixtures_home)

    display = f"ii-video-shot-{os.getpid()}"
    kwin = subprocess.Popen(
        ["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts", "--width", "1920", "--height", "1200", "--socket", display],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env={k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")},
    )
    all_errors = []
    all_warnings = []
    total_shots = 0
    try:
        sock = Path(os.environ["XDG_RUNTIME_DIR"]) / display
        for _ in range(100):
            if sock.exists():
                break
            time.sleep(0.1)

        if args.suite == "review":
            groups = [
                ("dark-en", True, "en_US", False, "missing", [
                    {"out": str(out / "dark-en_US-home-1320x800.png"), "page": "home", "width": 1320, "height": 800, "railOpen": True, "wait": 2000},
                    {"out": str(out / "dark-en_US-library-grid-1320x800.png"), "page": "library", "grid": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1400},
                    {"out": str(out / "dark-en_US-library-folder-1320x800.png"), "page": "library", "grid": True, "openFolderPath": folders[0], "width": 1320, "height": 800, "railOpen": True, "wait": 1500},
                    {"out": str(out / "dark-en_US-library-folder-520x700.png"), "page": "library", "grid": True, "openFolderPath": folders[0], "width": 520, "height": 700, "wait": 1500},
                    {"out": str(out / "dark-en_US-tooltip-top-1320x800.png"), "page": "home", "tooltipTarget": "top", "width": 1320, "height": 800, "railOpen": True, "wait": 1400},
                    {"out": str(out / "dark-en_US-tooltip-rail-1320x800.png"), "page": "home", "tooltipTarget": "rail", "width": 1320, "height": 800, "railOpen": False, "wait": 1400},
                    {"out": str(out / "dark-en_US-library-list-1320x800.png"), "page": "library", "grid": False, "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "dark-en_US-library-menu-1320x800.png"), "page": "library", "grid": True, "openTileMenu": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1300},
                    {"out": str(out / "dark-en_US-library-nosearch-1320x800.png"), "page": "library", "grid": True, "query": "zzznomatch", "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                    {"out": str(out / "dark-en_US-playlists-1320x800.png"), "page": "playlists", "restorePlaylists": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1300},
                    {"out": str(out / "dark-en_US-playlists-empty-1320x800.png"), "page": "playlists", "emptyPlaylists": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                    {"out": str(out / "dark-en_US-playlists-empty-598x318.png"), "page": "playlists", "emptyPlaylists": True, "width": 598, "height": 318, "railOpen": False, "wait": 1000},
                    {"out": str(out / "dark-en_US-playlists-empty-520x700.png"), "page": "playlists", "emptyPlaylists": True, "width": 520, "height": 700, "railOpen": False, "wait": 1000},
                    {"out": str(out / "dark-en_US-urlsheet-1320x800.png"), "page": "home", "urlSheet": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                ]),
                ("dark-sizes", True, "en_US", False, "qt_mismatch", [
                    {"out": str(out / "dark-en_US-home-900x640.png"), "page": "home", "width": 900, "height": 640, "railOpen": False, "wait": 2000},
                    {"out": str(out / "dark-en_US-library-900x640.png"), "page": "library", "grid": True, "width": 900, "height": 640, "railOpen": False, "wait": 1400},
                    {"out": str(out / "dark-en_US-settings-900x640.png"), "page": "settings", "width": 900, "height": 640, "railOpen": False, "wait": 1400},
                    {"out": str(out / "dark-en_US-settings-engine-900x640.png"), "page": "settings", "scrollRatio": 0.65, "width": 900, "height": 640, "railOpen": False, "wait": 1400},
                    {"out": str(out / "dark-en_US-home-520x700.png"), "page": "home", "width": 520, "height": 700, "wait": 1400},
                    {"out": str(out / "dark-en_US-library-520x700.png"), "page": "library", "grid": True, "width": 520, "height": 700, "wait": 1400},
                    {"out": str(out / "dark-en_US-settings-520x700.png"), "page": "settings", "width": 520, "height": 700, "wait": 1400},
                    {"out": str(out / "dark-en_US-settings-380x600.png"), "page": "settings", "width": 380, "height": 600, "wait": 1400},
                ]),
                ("light-pt", False, "pt_BR", False, "missing", [
                    {"out": str(out / "light-pt_BR-home-1320x800.png"), "page": "home", "width": 1320, "height": 800, "railOpen": True, "wait": 2000},
                    {"out": str(out / "light-pt_BR-library-folder-1320x800.png"), "page": "library", "grid": True, "openFolderPath": folders[0], "width": 1320, "height": 800, "railOpen": True, "wait": 1500},
                    {"out": str(out / "light-pt_BR-library-folder-520x700.png"), "page": "library", "grid": True, "openFolderPath": folders[0], "width": 520, "height": 700, "wait": 1500},
                    {"out": str(out / "light-pt_BR-tooltip-top-1320x800.png"), "page": "home", "tooltipTarget": "top", "width": 1320, "height": 800, "railOpen": True, "wait": 1400},
                    {"out": str(out / "light-pt_BR-tooltip-rail-1320x800.png"), "page": "home", "tooltipTarget": "rail", "width": 1320, "height": 800, "railOpen": False, "wait": 1400},
                    {"out": str(out / "light-pt_BR-settings-1320x800.png"), "page": "settings", "width": 1320, "height": 800, "railOpen": True, "wait": 1400},
                    {"out": str(out / "light-pt_BR-settings-engine-1320x800.png"), "page": "settings", "scrollRatio": 0.6, "width": 1320, "height": 800, "railOpen": True, "wait": 1400},
                ]),
                ("light-de-empty", False, "de_DE", False, "outdated", [
                    {"out": str(out / "light-de_DE-library-900x640.png"), "page": "library", "grid": True, "width": 900, "height": 640, "railOpen": False, "wait": 1800},
                ]),
                ("dark-empty", True, "en_US", True, "installed", [
                    {"out": str(out / "dark-en_US-empty-1320x800.png"), "page": "home", "width": 1320, "height": 800, "empty": True, "wait": 1200},
                ]),
                ("engine-dark-ready", True, "en_US", False, "installed", [
                    {"out": str(out / "engine-dark-ready-1320.png"), "page": "settings", "scrollRatio": 0.9, "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "engine-dark-ready-520.png"), "page": "settings", "scrollRatio": 0.74, "width": 520, "height": 700, "wait": 1200},
                ]),
                ("engine-light-ready", False, "en_US", False, "ready_built", [
                    {"out": str(out / "engine-light-built-1320.png"), "page": "settings", "scrollRatio": 0.9, "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "engine-light-built-520.png"), "page": "settings", "scrollRatio": 0.74, "width": 520, "height": 700, "wait": 1200},
                ]),
                ("engine-dark-installing", True, "en_US", False, "installing", [
                    {"out": str(out / "engine-dark-installing-1320.png"), "page": "settings", "scrollRatio": 0.9, "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                    {"out": str(out / "engine-dark-installing-520.png"), "page": "settings", "scrollRatio": 0.74, "width": 520, "height": 700, "wait": 1000},
                ]),
                ("engine-light-offline", False, "en_US", False, "mpv_missing", [
                    {"out": str(out / "engine-light-offline-1320.png"), "page": "settings", "scrollRatio": 0.9, "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "engine-light-offline-520.png"), "page": "settings", "scrollRatio": 0.74, "width": 520, "height": 700, "wait": 1200},
                ]),
            ]
            with ThreadPoolExecutor(max_workers=3) as ex:
                futs = [
                    ex.submit(_run_group, g[0], g[1], g[2], g[5], entries, folders, display, g[3], g[4])
                    for g in groups
                ]
                for fut in as_completed(futs):
                    res = fut.result()
                    total_shots += res["count"]
                    all_warnings.extend([f"[{res['group']}] {w}" for w in res["warnings"]])
                    all_errors.extend([f"[{res['group']}] {e}" for e in res["errors"]])
        elif args.suite == "motion":
            groups = [
                ("motion-a", True, "en_US", False, "installed", [
                    {"out": str(out / "motion-long-tile-1320.png"), "page": "library", "grid": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "motion-long-list-1320.png"), "page": "library", "grid": False, "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                    {"out": str(out / "motion-long-shelf-1320.png"), "page": "home", "width": 1320, "height": 800, "railOpen": True, "wait": 1200},
                    {"out": str(out / "motion-long-tile-760.png"), "page": "library", "grid": True, "width": 760, "height": 700, "railOpen": False, "wait": 1000},
                    {"out": str(out / "motion-long-list-760.png"), "page": "library", "grid": False, "width": 760, "height": 700, "railOpen": False, "wait": 1000},
                    {"out": str(out / "motion-long-tile-520.png"), "page": "library", "grid": True, "width": 520, "height": 700, "wait": 1000},
                    {"out": str(out / "motion-long-list-520.png"), "page": "library", "grid": False, "width": 520, "height": 700, "wait": 1000},
                    {"out": str(out / "motion-long-shelf-520.png"), "page": "home", "width": 520, "height": 700, "wait": 1000},
                ]),
                ("motion-b", True, "en_US", False, "installed", [
                    {"out": str(out / "motion-tile-hover-1320.png"), "page": "library", "grid": True, "hoverTile": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1100},
                    {"out": str(out / "motion-menu-open-1320.png"), "page": "library", "grid": True, "openTileMenu": True, "width": 1320, "height": 800, "railOpen": True, "wait": 1100},
                    {"out": str(out / "motion-mid-page-1320.png"), "page": "home", "midPageChange": True, "width": 1320, "height": 800, "railOpen": True, "wait": 580},
                ]),
                ("motion-c", True, "en_US", False, "installed", [
                    {"out": str(out / "motion-folder-cover-1320.png"), "page": "library", "grid": True, "openFolderPath": folders[0], "width": 1320, "height": 800, "railOpen": True, "wait": 1000},
                    {"out": str(out / "motion-mid-folder-1320.png"), "page": "library", "grid": True, "midFolderChange": folders[0], "width": 1320, "height": 800, "railOpen": True, "wait": 580},
                    {"out": str(out / "motion-mid-menu-1320.png"), "page": "library", "grid": True, "midMenuOpen": True, "width": 1320, "height": 800, "railOpen": True, "wait": 580},
                ]),
            ]
            with ThreadPoolExecutor(max_workers=3) as ex:
                futs = [
                    ex.submit(_run_group, g[0], g[1], g[2], g[5], entries, folders, display, g[3], g[4])
                    for g in groups
                ]
                for fut in as_completed(futs):
                    res = fut.result()
                    total_shots += res["count"]
                    all_warnings.extend([f"[{res['group']}] {w}" for w in res["warnings"]])
                    all_errors.extend([f"[{res['group']}] {e}" for e in res["errors"]])
        else:
            mode = "dark" if args.dark else "light"
            shots = []
            if args.empty:
                shots.append({"out": str(out / f"{mode}-{args.lang}-empty.png"), "page": "home", "width": 1320, "height": 800, "empty": True, "wait": 1200})
            else:
                for size in args.sizes.split(","):
                    w, h = map(int, size.split("x"))
                    for idx, page in enumerate(args.pages.split(",")):
                        shots.append({
                            "out": str(out / f"{mode}-{args.lang}-{page}-{w}x{h}.png"),
                            "page": page,
                            "width": w,
                            "height": h,
                            "railOpen": w >= 1100,
                            "wait": 2000 if idx == 0 else 1300,
                        })
            res = _run_group("single", args.dark, args.lang, shots, entries, folders, display, args.empty)
            total_shots = res["count"]
            all_warnings = res["warnings"]
            all_errors = res["errors"]

        for w in all_warnings:
            print("WARN:", w)
        for e in all_errors:
            print("FAIL:", e)
        print(f"RESULT: {total_shots - len(all_errors)}/{total_shots} valid pictures in {out}")
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)
    return 1 if all_errors else 0


if __name__ == "__main__":
    sys.exit(main())
