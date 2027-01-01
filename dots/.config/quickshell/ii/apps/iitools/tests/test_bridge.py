#!/usr/bin/env python3
"""The app and the shell agree on what they say to each other.

    test_bridge.py            what can be read off the sources, then the real services with a made-up phone
    test_bridge.py --static   the first half only: needs nothing but Python

The second half needs Quickshell and a compositor (see shots.py).
"""

import json
import os
import re
import signal
import sys
import tempfile
from pathlib import Path

from fixture import build
from world import SHELL, App, World

APP = SHELL / "apps/iitools"
failures = []


def check(what, ok, more=""):
    print(("ok    " if ok else "FAIL  ") + what + (f"  {more}" if more and not ok else ""))
    if not ok:
        failures.append(what)


def commands():
    text = (SHELL / "services/phoneApp/PhoneAppBridge.qml").read_text()
    body = text[text.index("readonly property var _commands"):text.index("function call(")]
    return set(re.findall(r'^ {8}"([a-zA-Z.]+)":', body, re.M))


def static():
    text = "\n".join(p.read_text() for p in APP.rglob("*.qml"))
    asked = set(re.findall(r'(?:PhoneLink|root)\.ask\(\s*"([a-zA-Z.]+)"', text)) | set(re.findall(r'\? "([a-z]+\.[a-zA-Z]+)" : "[a-z]+\.[a-zA-Z]+"', text))
    known = commands()
    check("every command the app asks for exists", {a for a in asked if a.split(".")[0] in {k.split(".")[0] for k in known}} <= known, sorted(asked - known))
    check("no command that nothing asks for", {k for k in known if f'"{k}"' not in text} == set(), sorted(k for k in known if f'"{k}"' not in text))
    for folder in [APP, *(d for d in APP.iterdir() if d.is_dir() and d.name != "tests")]:
        listed = set(re.findall(r"\s(\w+\.qml)$", (folder / "qmldir").read_text(), re.M))
        there = {p.name for p in folder.glob("*.qml")}
        check(f"qmldir of {folder.relative_to(APP.parent)}", listed == there, sorted(listed ^ there))


def paths():
    """Every option the app reads or writes."""
    text = "\n".join(p.read_text() for p in APP.rglob("*.qml"))
    return set(re.findall(r'"((?:phone|iiTools|dock)\.[a-zA-Z0-9.]+[a-zA-Z0-9])"', text))


def shape(want, got, at=""):
    """What `want` (the made-up topics) has and `got` lacks."""
    if isinstance(want, dict) and isinstance(got, dict):
        return [x for k, v in want.items() for x in ([f"{at}.{k}"] if k not in got else shape(v, got[k], f"{at}.{k}"))]
    if isinstance(want, list) and isinstance(got, list) and want and got:
        return shape(want[0], got[0], f"{at}[]")
    return []


def live():
    from shots import compositor
    run = Path(tempfile.mkdtemp(prefix="ii-tools-run-"))
    run.chmod(0o700)
    os.environ["XDG_RUNTIME_DIR"] = str(run)
    comp, display = compositor()
    try:
        with World({**os.environ, "WAYLAND_DISPLAY": display}) as world:
            app = App(world.socket)
            topics = ["device", "notifs", "call", "mirror", "apps", "camera", "mic", "level", "gallery", "files", "recents", "clip", "transfers", "perf", "contacts", "link", "config"]
            app.send(sub=topics)
            check("every topic arrives", app.until(lambda t: set(topics) <= set(t)), sorted(set(topics) - set(app.topics)))
            check("the phone is there", there := app.until(lambda t: t["device"]["active"]["reachable"] and t["device"]["active"]["charge"] == 78), app.topics.get("device"))
            if not there:
                print(world.out.read_text(errors="replace")[-3000:])
                return
            check("notifications, grouped by app", app.until(lambda t: sorted(len(g["items"]) for g in t["notifs"]["groups"]) == [1, 2]), app.topics.get("notifs"))
            check("live updates", app.until(lambda t: t["notifs"]["lives"][0]["progress"] == 0.7))
            check("contacts", app.until(lambda t: len(t["contacts"]["list"]) == 16))
            check("photos", app.until(lambda t: len(t["gallery"]["items"]) == 24 and t["gallery"]["more"]))
            check("recent photos", app.until(lambda t: len(t["recents"]["items"]) > 0))
            check("performance", app.until(lambda t: t["perf"]["sample"]["cpu"]["cores"] == 8))
            check("the clipboard", app.until(lambda t: t["clip"]["items"][0]["text"] == "Copiado no celular"))
            check("lenses", app.until(lambda t: len(t["camera"]["lenses"]) == 4))
            check("apps that notify", app.until(lambda t: sum(not a["allowed"] for a in t["link"]["notifApps"]) == 1))

            with tempfile.TemporaryDirectory() as tmp:
                mock = json.loads(build(Path(tmp), SHELL).read_text())
            mock["perf"]["sample"].pop("shell")  # needs Shizuku on the phone
            mock.pop("config")
            lacking = [x for name, value in mock.items() for x in shape(value, app.topics.get(name), name)]
            check("the pictures' made-up topics have the real shape", not lacking, lacking)
            unknown = {p for p in paths() if p not in app.topics["config"]}
            check("every option the app shows exists", not unknown, sorted(unknown))

            with tempfile.TemporaryDirectory() as tmp:
                files = [Path(tmp) / n for n in ("a.bin", "full.bin", "slow.bin", "last.bin")]
                for f in files:
                    f.write_bytes(b"x")
                    app.send(call="device.sendFile", args=[str(f)])
                state = lambda t, name: next((x["state"] for x in t["transfers"]["items"] if x["name"] == name), "")
                check("files wait for their turn", app.until(lambda t: state(t, "a.bin") == "running" and state(t, "last.bin") == "queued"), app.topics.get("transfers"))
                check("a file on its way says how much", app.until(lambda t: any(0 < x["done"] < x["size"] and x["speed"] > 0 for x in t["transfers"]["items"])))
                check("and arrives", app.until(lambda t: state(t, "a.bin") == "done"), app.topics.get("transfers"))
                check("one the phone refuses has failed", app.until(lambda t: state(t, "full.bin") == "failed" and any(x["why"] == "too_large" for x in t["transfers"]["items"])), app.topics.get("transfers"))
                app.until(lambda t: state(t, "slow.bin") == "running")
                app.send(call="transfers.cancel", args=[next((x["key"] for x in app.topics["transfers"]["items"] if x["name"] == "slow.bin"), "")])
                check("a cancelled one lets the next go", app.until(lambda t: state(t, "slow.bin") == "cancelled" and state(t, "last.bin") == "done"), app.topics.get("transfers"))
                app.send(call="transfers.clear")
                check("and the finished ones are cleared", app.until(lambda t: not t["transfers"]["items"]))

            reply = next((i for g in app.topics["notifs"]["groups"] for i in g["items"] if i["reply"]), {"id": ""})
            app.send(call="notifs.reply", args=[reply["id"], "Certo!"])
            check("a reply reaches the phone", app.until(lambda _: world.asked(t="notifAct", a="reply", text="Certo!")))
            app.send(call="notifs.dismiss", args=[reply["id"]])
            check("a dismissed notification goes", app.until(lambda t: not any(i["id"] == reply["id"] for g in t["notifs"]["groups"] for i in g["items"])))
            app.send(call="device.ring")
            check("ringing", app.until(lambda t: t["device"]["ringing"]))
            app.send(call="device.ring")
            check("and not ringing", app.until(lambda t: not t["device"]["ringing"]))
            app.send(call="camera.set", args=[{"lens": "tele", "torch": True, "nonsense": 1}])
            check("the camera's options", app.until(lambda t: t["camera"]["lens"] == "tele" and t["camera"]["torch"]))
            check("only the known ones", "nonsense" not in (world.asked(t="camera", a="set") or {}))
            app.send(call="gallery.more")
            check("more photos", app.until(lambda t: len(t["gallery"]["items"]) == 40))
            app.send(call="gallery.thumbs", args=[[str(i["id"]) for i in app.topics["gallery"]["items"][:6]]])
            check("thumbnails", app.until(lambda t: len(t["files"]["thumbs"]) >= 6))
            app.send(call="notifs.allow", args=["com.exemplo.2", False])
            check("an app is kept out", app.until(lambda _: world.asked(t="notifFilter", pkg="com.exemplo.2", blocked=True)))
            app.send(call="link.pair")
            check("pairing shows its code", app.until(lambda t: t["link"]["pairing"]["qr"] and t["link"]["pairing"]["url"]))

            app.send(set={"phone.scrcpy.maxFps": 90, "iiTools.port": "no number", "bar.verbose": False, "phone.made.up": 1})
            check("an option is saved", app.until(lambda t: t["config"]["phone.scrcpy.maxFps"] == 90))
            saved = {}
            check("in the shell's own file", app.until(lambda _: saved.update(json.loads(world.config.read_text())) or saved["phone"]["scrcpy"]["maxFps"] == 90))
            check("one of another type is refused", isinstance(app.topics["config"]["iiTools.port"], (int, float)))
            check("and one that is not the phone's", saved.get("bar", {}).get("verbose") is not False)
            app.send(call="no.such.command", args=[1])
            app.send(call="constructor")
            app.sock.sendall(b"not json\n")
            app.send(sub=["device"])
            check("performance stops with nobody looking", app.until(lambda _: (world.asked(t="sub", what="phonePerf") or {}).get("on") is False))
            app.close()
            again = App(world.socket)
            again.send(sub=["device"])
            check("a window that comes back", again.until(lambda t: t["device"]["active"]))
            again.close()
            log = world.out.read_text(errors="replace")
            noise = [line for line in log.splitlines() if any(n in line for n in ("PhoneApp", "PhoneTransfers", "ProgressService")) and ("Error" in line or "undefined" in line)]
            check("no errors in the shell", not noise, "\n".join(noise[:8]))
            check("refusals are said", "refused option" in log and "unknown command" in log)
    finally:
        comp.send_signal(signal.SIGTERM)
        comp.wait(10)


if __name__ == "__main__":
    static()
    if "--static" not in sys.argv:
        live()
    print(f"{len(failures)} failed" if failures else "all good")
    sys.exit(1 if failures else 0)
