#!/usr/bin/env python3
"""Stands in for scripts/iiLink/ii_link: a phone that is always there, for tests without one.

Speaks the helper's side of IiLinkService (one JSON object per line) and answers like the ii tools
app would (scripts/iiLink/PROTOCOL.md). What the shell asks of the phone is written to
$II_FAKE_LINK_LOG, one message per line.
"""

import json
import os
import sys
import threading
import time
from pathlib import Path

from fixture import APPS, PEOPLE, SKIES, png

DEV = "demo"
LOG = open(os.environ.get("II_FAKE_LINK_LOG", os.devnull), "a", buffering=1)
THUMBS = Path(os.environ["XDG_CACHE_HOME"]) / "quickshell/phone_gallery" / DEV / "thumbs"
lock = threading.Lock()
now = lambda: int(time.time() * 1000)


def out(**event):
    with lock:
        print(json.dumps(event), flush=True)


def phone(**message):
    out(ev="msg", dev=DEV, m=message)


ITEMS = [{"id": 100 + i, "name": f"IMG_{i:04d}.jpg", "kind": "video" if i % 6 == 1 else "image", "taken": now() - i * 7_200_000, "w": [4032, 3024][i % 2], "h": [3024, 4032][i % 2], "dur": 42_000 if i % 6 == 1 else 0, "size": 3_000_000, "album": "cam"} for i in range(40)]
camera = {"state": "idle", "error": "", "lens": "main", "lenses": ["front", "main", "wide", "tele"], "aspect": "16:9", "quality": "1080p", "w": 1920, "h": 1080, "fps": 30, "zoom": 1, "zoomMin": 1, "zoomMax": 8, "torch": False, "hasTorch": True, "stabilize": False, "mirror": False, "rotation": 0}
watching = threading.Event()


def performance():
    while True:
        watching.wait()
        phone(t="phonePerf", device={"model": "Pixel 10 Pro", "maker": "Google", "android": "17"}, uptime=273_600_000, ram={"total": 12 * 2**30, "avail": 5 * 2**30, "low": False}, storage={"total": 256 * 2**30, "free": 96 * 2**30},
              thermal={"status": 0, "headroom": 0.6}, battery={"level": 78, "charging": True, "temp": 31.4, "mv": 9000, "ma": 2000}, net={"rx": 2_400_000, "tx": 180_000}, cpu={"cores": 8, "freq": [2100] * 8, "max": [3000] * 8})
        time.sleep(2)


def note(key, app, title, text, ago, **more):
    return {"key": key, "pkg": f"com.exemplo.{key}", "app": app, "title": title, "text": text, "time": now() - ago * 60_000, "actions": [], **more}


def arrive():
    out(ev="ready", fp="ab" * 32, name="pc", addrs=["192.0.2.10"], wake=[], discovery=False)
    out(ev="peers", list=[{"id": DEV, "name": "Pixel 10 Pro", "model": "Pixel 10 Pro", "pairedAt": now(), "lastSeen": now()}])
    out(ev="connected", dev=DEV, name="Pixel 10 Pro", model="Pixel 10 Pro", addr="192.0.2.50")
    phone(t="caps", caps=["calls", "notifs", "notifFilter", "status", "contacts", "gallery", "phonePerf", "camera", "mic", "clip"], have={})
    phone(t="status", battery={"level": 78, "charging": True, "plug": "ac", "temp": 31.4, "health": "good"}, net={"type": "5G", "signal": 4}, ringer="normal", alarm=None, peripherals=[{"id": "a", "name": "Fones", "kind": "earbuds", "level": 64}])
    phone(t="notifs", list=[note("1", "Mensagens", "Alice Exemplo", "Vou chegar às 15h.", 2, actions=[{"i": 0, "label": "Marcar como lida", "reply": False}, {"i": 1, "label": "Responder", "reply": True, "hint": "Mensagem"}]),
                            note("2", "Mensagens", "Bruno Modelo", "Até logo", 9), note("3", "Vídeos", "Novo vídeo", "Canal Modelo", 24)])
    phone(t="notifApps", list=[{"pkg": f"com.exemplo.{i}", "name": name, "blocked": i == 5} for i, name in enumerate(APPS)])
    phone(t="live", p={"id": "l1", "app": "Entregas", "title": "Chega em 12 min", "text": "A 2,1 km de você", "progress": 70, "max": 100})
    phone(t="contacts", hash="1", list=[{"id": f"c{i}", "displayName": name, "givenName": name.split()[0], "familyName": name.split()[-1], "organization": "", "phones": [{"value": f"(00) 00000-{i:04d}", "normalized": f"0000000{i:04d}", "type": "cell"}], "emails": [], "photo": ""} for i, name in enumerate(PEOPLE)])
    phone(t="camera", status=camera)
    phone(t="mic", status={"state": "idle", "error": "", "muted": False, "rate": 48000})
    phone(t="cmd", id=1, a="clip", arg={"text": "Copiado no celular"})


def answer(m):
    kind, act = m.get("t"), m.get("a")
    if kind == "act" and act == "ring":
        phone(t="act", ringing=m.get("on", True) is not False)
    elif kind == "sub" and m.get("what") == "phonePerf":
        watching.set() if m.get("on") else watching.clear()
    elif kind == "notifAct" and act == "dismiss":
        phone(t="notifGone", key=m["key"])
    elif kind == "camera" and act == "set":
        camera.update({k: v for k, v in m.items() if k in camera})
        phone(t="camera", status=camera)
    elif kind == "camera" and act == "request":
        phone(t="camera", asking=True)
    elif kind == "gallery" and act == "albums":
        phone(t="gallery", a="albums", list=[{"id": "cam", "name": "Câmera", "count": 40, "cover": 100}])
    elif kind == "gallery" and act == "list":
        before = (m.get("before") or {}).get("id")
        rest = ITEMS[next((i + 1 for i, it in enumerate(ITEMS) if it["id"] == before), 0):]
        n = min(m.get("n", 200), 24)
        phone(t="gallery", a="list", req=m["req"], album=m.get("album", ""), items=rest[:n], more=len(rest) > n)
    elif kind == "gallery" and act == "thumbs":
        THUMBS.mkdir(parents=True, exist_ok=True)
        for i in m["ids"]:
            png(THUMBS / f"{i}.jpg", 64, 64, *SKIES[int(i) % len(SKIES)])
        out(ev="galleryThumbs", dev=DEV, ids=[str(i) for i in m["ids"]])


stopped = set()


def take_file(order):
    """A file that arrives in a second; one called "full" finds no room, one called "slow" takes long."""
    i, name = order["id"], Path(order["path"]).name
    size, steps = 10_000_000, 200 if "slow" in name else 5
    out(ev="fileSendStart", dev=DEV, id=i, size=size)
    for n in range(1, steps + 1):
        time.sleep(0.25)
        if i in stopped:
            return out(ev="fileSendFailed", dev=DEV, id=i)
        out(ev="fileSendProgress", dev=DEV, id=i, sent=size * n // steps, size=size)
    out(ev="fileSent", dev=DEV, id=i)
    phone(**({"t": "err", "id": i, "code": "too_large"} if "full" in name else {"t": "ok", "id": i}))


def main():
    threading.Thread(target=performance, daemon=True).start()
    arrive()
    for line in sys.stdin:
        order = json.loads(line)
        message = order.get("m") if isinstance(order.get("m"), dict) else {}
        LOG.write(json.dumps(message or order) + "\n")
        if order.get("op") == "pair":
            out(ev="pairing", url="iitools://pair?x=1", qr=["101", "010", "101"], expires=now() + 120_000)
        elif order.get("op") in ("unpair", "pairCancel", "cancelPair"):
            out(ev="pairingEnd")
        elif order.get("op") == "sendFile":
            threading.Thread(target=take_file, args=(order,), daemon=True).start()
        elif order.get("op") == "cancelFile":
            stopped.add(order["id"])
        elif message:
            answer(message)


if __name__ == "__main__":
    main()
