#!/usr/bin/env python3
"""Pictures of ii tools, off screen: a virtual compositor, a private state folder, a made-up phone.

    shots.py OUT_DIR [page | page:sheet | state ...]      pages: home screen camera gallery people settings
                                                          states: off unpaired away noshell

Options: --light, --size WxH (repeat for several), --lang xx_XX, --live (mirror, camera and mic on),
--kde (a KDE Connect phone), --edit, --cards "use:0 perf:0", --category av, --scroll Y, --wait MS
Needs kwin_wayland or sway. The software renderer would drop the shader based parts.
"""

import argparse
import importlib.util
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from fixture import build

HERE = Path(__file__).resolve().parent
APPS = HERE.parents[1]
# The short names of the design, as palette keys: the monitor's tests know them.
spec = importlib.util.spec_from_file_location("monitor_shots", APPS / "monitor/tests/shots.py")
monitor_shots = importlib.util.module_from_spec(spec)
spec.loader.exec_module(monitor_shots)
KEYS = monitor_shots.KEYS

# The prototype's purple scheme, so a picture can be laid beside a frame of it.
LIGHT = "bg:#f8f3fe;l1:#f3ebfc;l2:#ece1fa;hi:#e8dcf6;hst:#e2d5f1;tx:#191221;sub:#655a72;ol:#c6b3db;p:#5404ae;onp:#ffffff;pc:#6600db;onpc:#ffffff;sc:#dfc5fc;onsc:#240b41;t:#a00d57;ont:#ffffff;tc:#fbbbdb;ontc:#440424;er:#ba1a1a;erc:#ffdad6"
DARK = "bg:#131016;l1:#1b171f;l2:#221e27;hi:#28232e;hst:#332d39;tx:#e5dfec;sub:#b2a9bc;ol:#51495a;p:#c99cfc;onp:#26044e;pc:#480495;onpc:#e4cffc;sc:#412e56;onsc:#e4d4f7;t:#f391c2;ont:#440424;tc:#68123d;ontc:#fad1e6;er:#ffb4ab;erc:#93000a"
STATES = ("off", "unpaired", "away", "noshell")


def palette(dark):
    v = dict(x.split(":", 1) for x in (DARK if dark else LIGHT).split(";"))
    more = {"outline": "#948a9f" if dark else "#7c718a", "surface_container_lowest": "#000000" if dark else "#ffffff", "inverse_primary": "#7a2fd6" if dark else "#c99cfc", "inverse_surface": "#e5dfec" if dark else "#211035", "inverse_on_surface": "#28232e" if dark else "#f8f3fe", "shadow": "#000000"}
    return {k: v[n] for k, n in KEYS.items()} | more | {"darkmode": dark}


def sandbox(root: Path, dark, lang, entry):
    """A copy of apps/ made of links, with a state and a config of its own."""
    for f in APPS.iterdir():
        if f.name != "iitools.qml":
            (root / f.name).symlink_to(f)
    (root / "iitools.qml").symlink_to(APPS / "iitools.qml")
    shutil.copyfile(HERE / entry, root / entry)
    user = root / "state/quickshell/user"
    (user / "generated").mkdir(parents=True)
    (user / "generated/colors.json").write_text(json.dumps(palette(dark)))
    conf = root / "config/illogical-impulse"
    conf.mkdir(parents=True)
    # The fonts and roundings of this machine, opaque and in the language asked for.
    real = Path.home() / ".config/illogical-impulse/config.json"
    config = json.loads(real.read_text()) if real.exists() else {}
    config.setdefault("language", {})["ui"] = lang
    config.setdefault("appearance", {}).setdefault("transparency", {})["enable"] = False
    config["appearance"]["animationMultiplier"] = 1
    config["modes"] = {"enable": True, "modes": [{"id": "dnd", "name": "Não perturbe", "icon": "do_not_disturb_on"}, {"id": "focus", "name": "Foco", "icon": "center_focus_strong"}]}
    (conf / "config.json").write_text(json.dumps(config))
    return {**os.environ, "II_SANDBOX": "1", "XDG_STATE_HOME": str(root / "state"), "XDG_CONFIG_HOME": str(root / "config"), "QT_QPA_PLATFORM": "wayland", "QT_SCALE_FACTOR": "1"}


def compositor():
    """Starts one nobody sees; returns it and its display."""
    display = f"ii-tools-{os.getpid()}"
    env = {k: v for k, v in os.environ.items() if k not in ("WAYLAND_DISPLAY", "DISPLAY")}
    if shutil.which("kwin_wayland"):
        p = subprocess.Popen(["kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts", "--width", "1920", "--height", "1200", "--socket", display], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
        socket = Path(env["XDG_RUNTIME_DIR"]) / display
        for _ in range(100):
            if socket.exists():
                return p, display
            time.sleep(0.1)
        raise SystemExit("no compositor")
    # sway picks the name of its display, so it is asked to write it down.
    conf = Path(tempfile.mkdtemp(prefix=display)) / "config"
    said = conf.with_name("display")
    conf.write_text(f'output * resolution 1920x1200\nfor_window [app_id=".*"] floating enable, border none\nexec sh -c \'echo "$WAYLAND_DISPLAY" > {said}\'\n')
    p = subprocess.Popen(["sway", "-c", str(conf)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env={**env, "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1"})
    for _ in range(100):
        if said.exists() and (name := said.read_text().strip()):
            return p, name
        time.sleep(0.1)
    raise SystemExit("no compositor")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("out")
    ap.add_argument("what", nargs="*")
    ap.add_argument("--light", action="store_true")
    ap.add_argument("--live", action="store_true")
    ap.add_argument("--kde", action="store_true")
    ap.add_argument("--edit", action="store_true")
    ap.add_argument("--size", action="append", default=[])
    ap.add_argument("--cards", default="")
    ap.add_argument("--category", default="")
    ap.add_argument("--set", default="{}", help="JSON laid over the fixture's topics")
    ap.add_argument("--scroll", type=int, default=0)
    ap.add_argument("--wait", type=int, default=1500)
    ap.add_argument("--lang", default="pt_BR")
    ap.add_argument("--name", default="")
    o = ap.parse_args()
    out = Path(o.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    comp, display = compositor()
    made = 0
    seen = set()
    try:
        time.sleep(0.5)
        what = o.what or ["home", "screen", "camera", "gallery", "people", "settings"]
        groups = {}
        for w in what:
            groups.setdefault(w if w in STATES else "on", []).append(w)
        for state, names in groups.items():
            with tempfile.TemporaryDirectory(prefix="ii-tools-shot-") as tmp:
                root = Path(tmp)
                env = sandbox(root, not o.light, o.lang, "shot.qml")
                (root / "phone").mkdir()
                env["II_TOOLS_FIXTURE"] = str(build(root / "phone", APPS.parent, live=o.live, state=state, backend="kde" if o.kde else "ii"))
                topics = json.loads(Path(env["II_TOOLS_FIXTURE"]).read_text())
                for topic, values in json.loads(o.set).items():
                    topics[topic] = {**topics.get(topic, {}), **values}
                Path(env["II_TOOLS_FIXTURE"]).write_text(json.dumps(topics))
                if state == "noshell":  # the real socket, which nobody listens on here
                    del env["II_TOOLS_FIXTURE"]
                wall = root / "state/quickshell/user/iilink/phonewall/demo"
                wall.mkdir(parents=True)
                shutil.copyfile(root / "phone/wall.png", wall / "home.png")
                (wall / "index.json").write_text('{"home": "home.png", "lock": "", "why": ""}')
                usage = root / "state/quickshell/user/iilink/phone_usage"
                usage.mkdir(parents=True)
                for back, hours in enumerate([3.2, 3, 2.6, 3.4, 1.9, 2.6, 2.9]):
                    day = time.strftime("%Y-%m-%d", time.localtime(time.time() - back * 86400))
                    (usage / f"{day}.json").write_text(json.dumps({"apps": [{"pkg": "a", "name": "Vídeos", "h": [hours * 1500]}, {"pkg": "b", "name": "Mensagens", "h": [hours * 900]}, {"pkg": "c", "name": "Outros", "h": [hours * 1200]}]}))
                shots = []
                for name in names:
                    page, _, sheet = name.partition(":")
                    for size in o.size or ["1540x770"]:
                        w, h = map(int, size.split("x"))
                        file = "-".join(filter(None, [o.name, page, sheet, o.category if page == "settings" else "", size if o.size else "", "live" if o.live else "", "light" if o.light else ""]))
                        shots.append({"out": str(out / f"{file}.png"), "page": "home" if state != "on" else page, "sheet": sheet, "width": w, "height": h, "edit": o.edit, "cards": o.cards.split(), "category": o.category, "scroll": o.scroll, "wait": o.wait})
                env |= {"TOOLS_SHOTS": json.dumps(shots), "WAYLAND_DISPLAY": display}
                try:
                    text = subprocess.run(["qs", "-p", str(root / "shot.qml")], env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30 + 5 * len(shots)).stdout
                except subprocess.TimeoutExpired as e:
                    text = (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT"
                for line in text.splitlines():
                    line = line.replace(str(root), "")
                    key = line.split(": ", 1)[-1]
                    if any(x in line for x in ("WARN", "ERROR", "TIMEOUT")) and "portal" not in line.lower() and key not in seen:
                        seen.add(key)
                        print(line)
                made += sum(Path(s["out"]).exists() for s in shots)
        print(f"{made} pictures in {out}")
        return 1 if any("ERROR" in s or "is not" in s for s in seen) else 0
    finally:
        comp.send_signal(signal.SIGTERM)
        comp.wait(10)


if __name__ == "__main__":
    sys.exit(main())
