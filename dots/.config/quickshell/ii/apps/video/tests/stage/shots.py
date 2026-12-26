#!/usr/bin/env python3
"""Stage screenshots & behaviour tests in an isolated virtual KWin session."""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
II_ROOT = HERE.parents[3]
APPS = II_ROOT / "apps"
STRINGS_DIR = Path.home() / ".cache/ii-video-work/strings"
AURORA_MEDIA = Path.home() / ".cache/ii-video-work/media/Aurora S01E02.mkv"
PRAIA_MEDIA = Path.home() / ".cache/ii-video-work/media/Praia do Rosa.mp4"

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


def png_size(path: Path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"Not a PNG: {path}")
    w, h = struct.unpack(">II", data[16:24])
    return w, h


def palette(dark: bool):
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    return {k: v[n] for k, n in KEYS.items()} | {"darkmode": dark}


def make_translations_copy(dest: Path):
    src = APPS / "translations"
    dest.mkdir(parents=True, exist_ok=True)
    for item in src.iterdir():
        if item.name in ("pt_BR.json", "de_DE.json"):
            continue
        (dest / item.name).symlink_to(item)
    merged_pt = {}
    base_pt = src / "pt_BR.json"
    if base_pt.exists():
        merged_pt = json.loads(base_pt.read_text())
    if STRINGS_DIR.exists():
        for jf in sorted(STRINGS_DIR.glob("*.json")):
            try:
                data = json.loads(jf.read_text())
                if isinstance(data, dict):
                    merged_pt.update(data)
            except Exception:
                pass
    (dest / "pt_BR.json").write_text(json.dumps(merged_pt, ensure_ascii=False, indent=2))
    base_de = src / "de_DE.json"
    if base_de.exists():
        (dest / "de_DE.json").write_text(base_de.read_text())


def make_sandbox(root: Path, dark: bool, lang: str):
    for name in ("scripts", "services", "modules", "assets", "GlobalStates.qml", "video"):
        src = APPS / name
        if src.exists():
            (root / name).symlink_to(src)
    make_translations_copy(root / "translations")

    user = root / "state/quickshell/user"
    (user / "generated").mkdir(parents=True, exist_ok=True)
    (user / "generated/colors.json").write_text(json.dumps(palette(dark)))
    # Pre-seed video.json so hwdec=no from the very first load
    apps_state = user / "apps"
    apps_state.mkdir(parents=True, exist_ok=True)
    (apps_state / "video.json").write_text(json.dumps({"hwdec": "no", "hideControls": False}))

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
        "II_VIDEO_AO": "null",
        "XDG_STATE_HOME": str(root / "state"),
        "XDG_CONFIG_HOME": str(root / "config"),
        "XDG_CACHE_HOME": str(root / "cache"),
        "QT_QPA_PLATFORM": "wayland",
        "QT_SCALE_FACTOR": "1",
    }


def make_test_video(path: Path):
    if path.exists():
        return
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=12",
        "-f", "lavfi", "-i", "sine=frequency=440:duration=12",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "30", "-c:a", "aac",
        "-shortest", str(path),
    ]
    subprocess.run(cmd, check=True, timeout=45)


def make_portrait_video(path: Path):
    if path.exists():
        return
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-f", "lavfi", "-i", "testsrc2=size=270x480:rate=30:duration=6",
        "-f", "lavfi", "-i", "sine=frequency=440:duration=6",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-g", "30", "-c:a", "aac",
        "-shortest", str(path),
    ]
    subprocess.run(cmd, check=True, timeout=45)


def _write_fake_plugin_script(path: Path, mode: str) -> Path:
    if mode == "ok":
        body = 'echo \'{"state":"ok","origin":"prebuilt","dir":"/fake/MpvPlayer"}\''
    elif mode == "installing":
        body = (
            'if [[ "${1:-}" == "status" ]]; then echo \'{"state":"missing","origin":"","dir":""}\'; exit 0; fi\n'
            'sleep 4\n'
            'echo \'{"ok":false,"state":"missing","error":"offline"}\''
        )
    else:
        body = (
            'if [[ "${1:-}" == "status" ]]; then echo \'{"state":"missing","origin":"","dir":""}\'; exit 0; fi\n'
            'echo \'{"ok":false,"state":"missing","error":"offline"}\''
        )
    path.write_text("#!/usr/bin/env bash\n" + body + "\n", encoding="utf-8")
    path.chmod(0o755)
    return path


def run_shots(display: str, media: Path, shots: list, dark: bool, lang: str, qml_import: str, plugin_mode: str = "ok"):
    with tempfile.TemporaryDirectory(prefix="ii-video-stage-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark, lang)
        env["WAYLAND_DISPLAY"] = display
        env["VIDEO_TEST_FILE"] = str(media)
        env["VIDEO_STAGE_SHOTS"] = json.dumps(shots)
        env["II_VIDEO_PLUGIN_SCRIPT"] = str(_write_fake_plugin_script(root / "fake-plugin.sh", plugin_mode))
        if qml_import:
            env["QML_IMPORT_PATH"] = qml_import
        shutil.copyfile(HERE / "shot.qml", root / "shot.qml")
        p = subprocess.run(
            ["qs", "-p", str(root / "shot.qml")],
            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=55
        )
        print(f"[shots dark={dark} lang={lang}] rc={p.returncode}")
        for line in p.stdout.splitlines():
            if any(k in line for k in ("SHOT ", "ERROR", "WARN", "TypeError", "ReferenceError", "Cannot load")):
                if "portal" not in line.lower():
                    print(" ", line)
        ok = (p.returncode == 0)
        for s in shots:
            out_p = Path(s["out"])
            if not out_p.exists():
                print(f"  MISSING {out_p}")
                ok = False
                continue
            w, h = png_size(out_p)
            exp_w, exp_h = int(s["width"]), int(s["height"])
            if w != exp_w or h != exp_h:
                print(f"  SIZE MISMATCH {out_p.name}: got {w}x{h}, expected {exp_w}x{exp_h}")
                ok = False
        return ok


def run_behaviour(display: str, media: Path, mode: str, qml_import: str):
    with tempfile.TemporaryDirectory(prefix="ii-video-sbeh-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=True, lang="en_US")
        env["WAYLAND_DISPLAY"] = display
        env["VIDEO_TEST_FILE"] = str(media)
        env["VIDEO_BEH_MODE"] = mode
        env["II_VIDEO_PLUGIN_SCRIPT"] = str(_write_fake_plugin_script(root / "fake-plugin.sh", "ok" if qml_import else "offline"))
        if qml_import:
            env["QML_IMPORT_PATH"] = qml_import
        else:
            env.pop("QML_IMPORT_PATH", None)
        shutil.copyfile(HERE / "behaviour.qml", root / "behaviour.qml")
        p = subprocess.run(
            ["qs", "-p", str(root / "behaviour.qml")],
            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=50
        )
        print(f"[behaviour {mode}] rc={p.returncode}")
        for line in p.stdout.splitlines():
            if any(k in line for k in ("PASS ", "FAIL ", "MEM ", "ERROR", "WARN", "TypeError", "ReferenceError")):
                if "portal" not in line.lower():
                    print(" ", line)
        return p.returncode == 0


def run_motion_test(display: str, media: Path, qml_import: str, reduced: bool = False):
    with tempfile.TemporaryDirectory(prefix="ii-video-smot-") as tmp:
        root = Path(tmp)
        env = make_sandbox(root, dark=True, lang="en_US")
        if reduced:
            cfg_path = root / "config/illogical-impulse/config.json"
            cfg = json.loads(cfg_path.read_text())
            cfg.setdefault("appearance", {})["animationMultiplier"] = 0
            cfg_path.write_text(json.dumps(cfg))
        env["WAYLAND_DISPLAY"] = display
        env["VIDEO_TEST_FILE"] = str(media)
        env["II_VIDEO_PLUGIN_SCRIPT"] = str(_write_fake_plugin_script(root / "fake-plugin.sh", "ok" if qml_import else "offline"))
        if qml_import:
            env["QML_IMPORT_PATH"] = qml_import
        else:
            env.pop("QML_IMPORT_PATH", None)
        shutil.copyfile(HERE / "motion_test.qml", root / "motion_test.qml")
        p = subprocess.run(
            ["qs", "-p", str(root / "motion_test.qml")],
            env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=50
        )
        print(f"[motion_test reduced={reduced}] rc={p.returncode}")
        for line in p.stdout.splitlines():
            if any(k in line for k in ("PASS ", "FAIL ", "IDLE ", "PLAY ", "ERROR", "WARN", "TypeError", "ReferenceError")):
                if "portal" not in line.lower():
                    print(" ", line)
        return p.returncode == 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path.home() / ".cache/ii-video-work/shots-stage"))
    ap.add_argument("--suite", default="all", choices=["all", "sheets-a", "sheets-b", "sheets-light", "core", "motion", "motion-beh"])
    args = ap.parse_args()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    if AURORA_MEDIA.exists():
        media = AURORA_MEDIA
    else:
        media = out_dir / "sample_stage.mp4"
        make_test_video(media)
    extra = [str(PRAIA_MEDIA)] if PRAIA_MEDIA.exists() else [str(media)]
    portrait_media = out_dir / "sample_portrait.mp4"
    make_portrait_video(portrait_media)

    mpv_dir = Path.home() / ".cache/ii-video-work/qml/MpvPlayer"
    qml_import = str(mpv_dir.parent) if mpv_dir.exists() else ""

    display = f"ii-stage-{os.getpid()}"
    kwin = subprocess.Popen(
        ["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts",
         "--width", "1920", "--height", "1200", "--socket", display],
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

        fake_audio = [
            {"name": "auto", "description": "Automatic"},
            {"name": "pipewire/alsa_output.pci-0000_00_1f.3.hdmi-stereo", "description": "700 Series Chipset Family HD Audio HDMI / DisplayPort 1 Output"},
            {"name": "pipewire/alsa_output.pci-0000_00_1f.3.hdmi-stereo-extra1", "description": "700 Series Chipset Family HD Audio HDMI / DisplayPort 2 Output"},
            {"name": "pipewire/alsa_output.pci-0000_00_1f.3.analog-stereo", "description": "700 Series Chipset Family HD Audio Analog Stereo Headphones"},
        ]
        dark_main = [
            {"out": str(out_dir / "stage-dark-1280.png"), "width": 1280, "height": 760, "wait": 450, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-menu.png"), "width": 1280, "height": 760, "menu": True, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-queue.png"), "width": 1280, "height": 760, "sheet": "queue", "wait": 450, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-subtitles.png"), "width": 1280, "height": 760, "sheet": "subtitles", "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-audio.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 300, "queueExtra": extra, "startAt": 40, "fakeAudioDevices": fake_audio},
        ]
        dark_sheets = [
            {"out": str(out_dir / "stage-sheet-picture.png"), "width": 1280, "height": 760, "sheet": "picture", "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-playback.png"), "width": 1280, "height": 760, "sheet": "playback", "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-info.png"), "width": 1280, "height": 760, "sheet": "info", "wait": 350, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-sheet-shortcuts.png"), "width": 1280, "height": 760, "sheet": "shortcuts", "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-error.png"), "width": 1280, "height": 760, "case": "error", "wait": 250},
        ]
        dark_sizes = [
            {"out": str(out_dir / "stage-dark-760.png"), "width": 760, "height": 520, "wait": 450, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-dark-760-sheet.png"), "width": 760, "height": 520, "sheet": "playback", "wait": 300, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-dark-480.png"), "width": 480, "height": 360, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-pip.png"), "width": 440, "height": 248, "pip": True, "pipHover": True, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-pip-260.png"), "width": 260, "height": 146, "pip": True, "pipHover": True, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-pip-portrait.png"), "width": 240, "height": 427, "pip": True, "pipHover": True, "mediaFile": str(portrait_media), "wait": 250, "startAt": 1},
            {"out": str(out_dir / "stage-dark-fs.png"), "width": 1920, "height": 1080, "fullscreen": True, "sheet": "picture", "wait": 300, "queueExtra": extra, "startAt": 40},
        ]
        light_shots = [
            {"out": str(out_dir / "stage-light-1280.png"), "width": 1280, "height": 760, "wait": 450, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "stage-light-picture.png"), "width": 1280, "height": 760, "sheet": "picture", "wait": 300, "queueExtra": extra, "startAt": 40},
        ]
        pt_shots = [
            {"out": str(out_dir / "stage-pt-760.png"), "width": 760, "height": 520, "sheet": "playback", "wait": 300, "queueExtra": extra, "startAt": 40},
        ]
        de_shots = [
            {"out": str(out_dir / "stage-de-760.png"), "width": 760, "height": 520, "sheet": "playback", "wait": 300, "queueExtra": extra, "startAt": 40},
        ]
        sub_and_overlays = [
            {"out": str(out_dir / "stage-sub-1280.png"), "width": 1280, "height": 760, "startAt": 40, "subTrack": 1, "wait": 500, "queueExtra": extra},
            {"out": str(out_dir / "stage-sub-fs.png"), "width": 1920, "height": 1080, "fullscreen": True, "startAt": 40, "subTrack": 1, "wait": 500, "queueExtra": extra},
            {"out": str(out_dir / "stage-overlays-1280.png"), "width": 1280, "height": 760, "startAt": 40, "subTrack": 1, "seekHover": True, "showOsd": True, "showResume": True, "showUpNext": True, "wait": 350, "queueExtra": extra},
            {"out": str(out_dir / "stage-overlays-760.png"), "width": 760, "height": 520, "startAt": 40, "subTrack": 1, "seekHover": True, "showOsd": True, "showResume": True, "showUpNext": True, "wait": 350, "queueExtra": extra},
            {"out": str(out_dir / "stage-seek-760.png"), "width": 760, "height": 520, "startAt": 40, "subTrack": 1, "seekHover": True, "wait": 350, "queueExtra": extra},
            {"out": str(out_dir / "stage-ended-1280.png"), "width": 1280, "height": 760, "case": "ended", "wait": 350},
        ]

        preparing_shots = [
            {"out": str(out_dir / "stage-preparing-1280.png"), "width": 1280, "height": 760, "wait": 900, "noWaitEngine": True},
        ]

        sub_4_tracks = [
            {"id": 1, "lang": "por", "title": "Português (Brasil)", "codec": "ass", "default": True},
            {"id": 2, "lang": "eng", "title": "English Full", "codec": "subrip", "hearingImpaired": True},
            {"id": 3, "lang": "eng", "title": "Signs & Songs (Forced)", "codec": "ass", "forced": True},
            {"id": 4, "lang": "jpn", "title": "External fan translation", "codec": "srt", "external": True},
        ]
        audio_2_tracks = [
            {"id": 1, "lang": "jpn", "title": "Original Japanese", "codec": "flac", "channels": 2, "default": True},
            {"id": 2, "lang": "eng", "title": "Director Commentary", "codec": "eac3", "channels": 6},
        ]
        tracks_14 = [
            {"id": i + 1, "lang": lang, "title": title, "codec": codec, "channels": 2 if i % 2 == 0 else 6, "default": i == 0}
            for i, (lang, title, codec) in enumerate([
                ("jpn", "Original", "flac"), ("eng", "English Dub", "ac3"), ("por", "Dublagem BR", "aac"),
                ("spa", "Español Latino", "aac"), ("fra", "Français", "eac3"), ("deu", "Deutsch", "aac"),
                ("ita", "Italiano", "aac"), ("kor", "Korean", "opus"), ("zho", "Mandarin", "aac"),
                ("rus", "Russian", "ac3"), ("ara", "Arabic", "aac"), ("hin", "Hindi", "aac"),
                ("pol", "Polish", "aac"), ("tur", "Turkish Commentary", "aac"),
            ])
        ]
        dark_sheets_a = [
            {"out": str(out_dir / "sheet-sub-4.png"), "width": 1280, "height": 760, "sheet": "subtitles", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": sub_4_tracks, "fakeActiveTrack": 1, "fakeOffSelected": False},
            {"out": str(out_dir / "sheet-sub-mid.png"), "width": 1280, "height": 760, "sheet": "subtitles", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": sub_4_tracks, "fakeActiveTrack": 1, "fakeOffSelected": False, "scrollFrac": 0.5},
            {"out": str(out_dir / "sheet-sub-end.png"), "width": 1280, "height": 760, "sheet": "subtitles", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": sub_4_tracks, "fakeActiveTrack": 1, "fakeOffSelected": False, "scrollFrac": 1.0},
            {"out": str(out_dir / "sheet-audio-2.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 450, "queueExtra": extra, "startAt": 40, "fakeTracks": audio_2_tracks, "fakeActiveTrack": 2},
            {"out": str(out_dir / "sheet-audio-end.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 450, "queueExtra": extra, "startAt": 40, "fakeTracks": audio_2_tracks, "fakeActiveTrack": 2, "scrollFrac": 1.0},
        ]
        dark_sheets_b = [
            {"out": str(out_dir / "sheet-14-collapsed.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": tracks_14, "fakeActiveTrack": 10, "expandTracks": False},
            {"out": str(out_dir / "sheet-14-expanded.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": tracks_14, "fakeActiveTrack": 10, "expandTracks": True},
            {"out": str(out_dir / "sheet-picture-moved.png"), "width": 1280, "height": 760, "sheet": "picture", "wait": 350, "queueExtra": extra, "startAt": 40, "fakePicture": {"brightness": 35, "contrast": -20, "zoom": 0.4}},
            {"out": str(out_dir / "sheet-vol-normal.png"), "width": 1280, "height": 760, "wait": 350, "queueExtra": extra, "startAt": 40, "volumeUnfold": {"volume": 72, "boost": False}},
            {"out": str(out_dir / "sheet-vol-boost.png"), "width": 1280, "height": 760, "wait": 350, "queueExtra": extra, "startAt": 40, "volumeUnfold": {"volume": 135, "boost": True}},
        ]
        light_sheets = [
            {"out": str(out_dir / "light-sub-4.png"), "width": 1280, "height": 760, "sheet": "subtitles", "wait": 350, "queueExtra": extra, "startAt": 40, "fakeTracks": sub_4_tracks, "fakeActiveTrack": 2, "fakeOffSelected": False},
            {"out": str(out_dir / "light-audio-2.png"), "width": 1280, "height": 760, "sheet": "audio", "wait": 450, "queueExtra": extra, "startAt": 40, "fakeTracks": audio_2_tracks, "fakeActiveTrack": 1},
            {"out": str(out_dir / "light-picture-moved.png"), "width": 1280, "height": 760, "sheet": "picture", "wait": 350, "queueExtra": extra, "startAt": 40, "fakePicture": {"brightness": -30, "contrast": 25}},
            {"out": str(out_dir / "light-vol-boost.png"), "width": 1280, "height": 760, "wait": 350, "queueExtra": extra, "startAt": 40, "volumeUnfold": {"volume": 135, "boost": True}},
        ]

        motion_shots = [
            {"out": str(out_dir / "motion-tab-mid.png"), "width": 1280, "height": 760, "sheet": "subtitles", "motionCase": "tab", "captureDelay": 80, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "motion-tab-settled.png"), "width": 1280, "height": 760, "sheet": "subtitles", "motionCase": "tab", "captureDelay": 600, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "motion-menu-mid.png"), "width": 1280, "height": 760, "motionCase": "menu", "captureDelay": 80, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "motion-menu-settled.png"), "width": 1280, "height": 760, "motionCase": "menu", "captureDelay": 600, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "motion-chrome-mid.png"), "width": 1280, "height": 760, "motionCase": "chrome", "captureDelay": 80, "wait": 250, "queueExtra": extra, "startAt": 40},
            {"out": str(out_dir / "motion-chrome-settled.png"), "width": 1280, "height": 760, "motionCase": "chrome", "captureDelay": 600, "wait": 250, "queueExtra": extra, "startAt": 40},
        ]

        if args.suite == "sheets-a":
            jobs = [lambda: run_shots(display, media, dark_sheets_a, dark=True, lang="en_US", qml_import=qml_import)]
        elif args.suite == "sheets-b":
            jobs = [lambda: run_shots(display, media, dark_sheets_b, dark=True, lang="en_US", qml_import=qml_import)]
        elif args.suite == "sheets-light":
            jobs = [lambda: run_shots(display, media, light_sheets, dark=False, lang="en_US", qml_import=qml_import)]
        elif args.suite == "motion":
            jobs = [
                lambda: run_shots(display, media, motion_shots, dark=True, lang="en_US", qml_import=qml_import),
                lambda: run_motion_test(display, media, qml_import=qml_import),
            ]
        elif args.suite == "motion-beh":
            jobs = [
                lambda: run_motion_test(display, media, qml_import=qml_import, reduced=False),
                lambda: run_motion_test(display, media, qml_import=qml_import, reduced=True),
            ]
        else:
            jobs = [
                lambda: run_shots(display, media, dark_main, dark=True, lang="en_US", qml_import=qml_import),
                lambda: run_shots(display, media, dark_sheets, dark=True, lang="en_US", qml_import=qml_import),
                lambda: run_shots(display, media, dark_sizes, dark=True, lang="en_US", qml_import=qml_import),
                lambda: run_shots(display, media, light_shots, dark=False, lang="en_US", qml_import=qml_import),
                lambda: run_shots(display, media, pt_shots, dark=True, lang="pt_BR", qml_import=qml_import),
                lambda: run_shots(display, media, de_shots, dark=True, lang="de_DE", qml_import=qml_import),
                lambda: run_shots(display, media, sub_and_overlays, dark=True, lang="en_US", qml_import=qml_import),
                lambda: run_shots(display, media, preparing_shots, dark=True, lang="en_US", qml_import="", plugin_mode="installing"),
                lambda: run_behaviour(display, media, "stage", qml_import=qml_import),
                lambda: run_behaviour(display, media, "fallback", qml_import=""),
            ]
        with ThreadPoolExecutor(max_workers=4) as ex:
            futs = [ex.submit(j) for j in jobs]
            for f in as_completed(futs):
                ok &= bool(f.result())
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
