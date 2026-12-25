#!/usr/bin/env python3
"""Pictures of ii System Monitor, off screen: a virtual KWin, a private state folder, no real data.

    shots.py FRAMES.json FIXTURES_DIR OUT_DIR [frame ...]   frames of the design prototype
    shots.py --live OUT_DIR [page ...]                      this machine, through the real backend

Options: --dark, --size WxH, --lang xx_XX, --range 1h, --extra '{"filter": "root"}'
Needs kwin_wayland. The software renderer would drop the shader based parts.
"""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
APPS = HERE.parents[1]
# The prototype's blue scheme, so a picture can be laid over a frame of it.
KEYS = {"background": "bg", "surface": "bg", "surface_container_low": "l1", "surface_container": "l2", "surface_container_high": "hi",
        "surface_container_highest": "hst", "on_surface": "tx", "on_background": "tx", "on_surface_variant": "sub", "outline_variant": "ol", "outline": "ol",
        "primary": "p", "on_primary": "onp", "primary_container": "pc", "on_primary_container": "onpc", "secondary": "p", "on_secondary": "onp",
        "secondary_container": "sc", "on_secondary_container": "onsc", "tertiary": "t", "on_tertiary": "ont", "tertiary_container": "tc",
        "on_tertiary_container": "ontc", "error": "er", "on_error": "onp", "error_container": "erc", "on_error_container": "tx"}
LIGHT = "bg:#f3f9fe;l1:#ebf4fc;l2:#e1eefa;hi:#dceaf6;hst:#d5e4f1;tx:#121a21;sub:#58646f;ol:#b3c8db;p:#045fae;onp:#ffffff;pc:#0075db;onpc:#ffffff;sc:#c5e2fc;onsc:#0b2841;t:#a0520d;ont:#ffffff;tc:#fbd9bb;ontc:#442204;er:#ba1a1a;erc:#ffdad6"
DARK = "bg:#101316;l1:#171b1f;l2:#1e2327;hi:#23292e;hst:#2d3339;tx:#dfe6ec;sub:#a9b3bc;ol:#49525a;p:#9ccffc;onp:#042b4e;pc:#045195;onpc:#cfe7fc;sc:#2e4456;onsc:#d4e7f7;t:#f3bf91;ont:#442204;tc:#683a12;ontc:#fae4d1;er:#ffb4ab;erc:#93000a"


def palette(dark):
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    return {k: v[n] for k, n in KEYS.items()} | {"darkmode": dark}


def run(shots, fixture, dark, lang, display):
    with tempfile.TemporaryDirectory(prefix="ii-monitor-shot-") as tmp:
        root = Path(tmp)
        for name in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml", "monitor", "monitor.qml"):
            (root / name).symlink_to(APPS / name)
        shutil.copyfile(HERE / "shot.qml", root / "shot.qml")
        user = root / "state/quickshell/user"
        (user / "generated").mkdir(parents=True)
        (user / "generated/colors.json").write_text(json.dumps(palette(dark)))
        conf = root / "config/illogical-impulse"
        conf.mkdir(parents=True)
        # The fonts and roundings of this machine, opaque and in the language asked for.
        real = Path.home() / ".config/illogical-impulse/config.json"
        for name in ("qt6ct", "kdeglobals"): # the icon theme
            if (Path.home() / ".config" / name).exists():
                (root / "config" / name).symlink_to(Path.home() / ".config" / name)
        config = json.loads(real.read_text()) if real.exists() else {}
        config.setdefault("language", {})["ui"] = lang
        config.setdefault("appearance", {}).setdefault("transparency", {})["enable"] = False
        config["appearance"]["animationMultiplier"] = 1
        (conf / "config.json").write_text(json.dumps(config))
        env = {**os.environ, "II_SANDBOX": "1", "XDG_STATE_HOME": str(root / "state"), "XDG_CONFIG_HOME": str(root / "config"),
               "QT_QPA_PLATFORM": "wayland", "WAYLAND_DISPLAY": display, "MON_SHOTS": json.dumps(shots), "QT_SCALE_FACTOR": "1"}
        env.pop("II_MONITOR_FIXTURE", None)
        if fixture:
            env["II_MONITOR_FIXTURE"] = str(fixture)
        try:
            p = subprocess.run(["qs", "-p", str(root / "shot.qml")], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30 + 4 * len(shots))
            text = p.stdout
        except subprocess.TimeoutExpired as e:
            text = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT"
        bad = [l for l in text.splitlines() if ("WARN" in l or "ERROR" in l or "SHOT-ERROR" in l or "TIMEOUT" in l) and "SHOT /" not in l and "portal" not in l.lower()]
        return [l.replace(str(root), "") for l in bad]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("args", nargs="*")
    ap.add_argument("--live", action="store_true")
    ap.add_argument("--dark", action="store_true")
    ap.add_argument("--size", default="")
    ap.add_argument("--lang", default="pt_BR")
    ap.add_argument("--range", default="")
    ap.add_argument("--extra", default="{}")
    o = ap.parse_args()
    more = json.loads(o.extra)
    if o.size:
        more["width"], more["height"] = map(int, o.size.split("x"))
    if o.range:
        more["range"] = o.range
    groups = defaultdict(list)
    if o.live:
        out = Path(o.args[0]).resolve()
        for page in o.args[1:] or ["home", "proc", "cpu", "mem", "gpu", "disk", "net", "bat", "hw", "sys"]:
            groups[(None, o.dark)].append({"out": str(out / f"live-{page}.png"), "page": page, "wait": 4000, **more})
    else:
        frames, fixtures, out = json.loads(Path(o.args[0]).read_text()), Path(o.args[1]).resolve(), Path(o.args[2]).resolve()
        for name in o.args[3:] or frames:
            f = frames[name]
            groups[(fixtures / f["fixture"], o.dark or f["dark"])].append({**f, "out": str(out / f"{name}.png"), **more})
    out.mkdir(parents=True, exist_ok=True)

    display = f"ii-monitor-{os.getpid()}"
    kwin = subprocess.Popen(["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts", "--width", "1920", "--height", "1200", "--socket", display],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env={k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")})
    try:
        sock = Path(os.environ["XDG_RUNTIME_DIR"]) / display
        for _ in range(100):
            if sock.exists():
                break
            time.sleep(0.1)
        seen = set()
        for (fixture, dark), shots in groups.items():
            for line in run(shots, fixture, dark, o.lang, display):
                key = line.split(": ", 1)[-1]
                if key not in seen:
                    seen.add(key)
                    print(line)
        made = [s["out"] for g in groups.values() for s in g if Path(s["out"]).exists()]
        print(f"{len(made)} pictures in {out}")
    finally:
        kwin.send_signal(signal.SIGTERM)
        kwin.wait(10)


if __name__ == "__main__":
    sys.exit(main())
