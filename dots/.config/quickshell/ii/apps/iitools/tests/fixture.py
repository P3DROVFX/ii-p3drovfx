"""Made-up topics for ii tools: a phone with everything on, in the shape PhoneAppBridge sends."""

import json
import math
import struct
import time
import zlib
from pathlib import Path

NOW = time.time() * 1000
MIN = 60_000


def png(path, w, h, top, low, spot=None):
    """A gradient with a disc on it: enough to tell one picture from the other."""
    rows = bytearray()
    for y in range(h):
        k = y / h
        base = [round(a + (b - a) * k) for a, b in zip(top, low)]
        rows.append(0)
        for x in range(w):
            on = spot and math.hypot(x - w * 0.68, y - h * 0.34) < min(w, h) * 0.13
            rows += bytes(spot if on else base)
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


SKIES = [((243, 154, 107), (74, 58, 114), (255, 226, 168)), ((169, 215, 238), (47, 107, 77), None), ((95, 184, 221), (233, 211, 164), None), ((47, 90, 69), (239, 109, 141), (255, 212, 92)),
         ((20, 26, 53), (192, 102, 127), None), ((139, 106, 76), (91, 52, 32), (244, 239, 230)), ((127, 168, 207), (84, 113, 140), (232, 238, 244)), ((12, 19, 48), (44, 63, 115), (246, 241, 220))]
APPS = ["Mensagens", "Mapas", "Música", "Fotos", "Agenda", "Notas", "Correio", "Clima", "Câmera", "Relógio", "Arquivos", "Calculadora", "Navegador", "Banco", "Leitor", "Vídeos", "Tarefas", "Saúde"]
HUES = ["#2f62c9", "#1f7a4d", "#b3266a", "#b0511a", "#5b3fa8", "#8a6a00", "#8a5a12", "#17749c", "#4a5160"]
PEOPLE = ["Alice Exemplo", "Artur Teste", "Beatriz Amostra", "Bruno Modelo", "Caio Exemplo", "Carla Protótipo", "Davi Amostra", "Elisa Teste", "Enzo Modelo", "Fernanda Exemplo", "Gabriel Amostra", "Helena Modelo", "Igor Teste", "Joana Exemplo", "Lucas Amostra", "Marina Teste"]


def options():
    """This machine's options of the phone, flat, as the shell sends them."""
    file, flat = Path.home() / ".config/illogical-impulse/config.json", {"phone.scrcpy.appMode.favoritePackages": ["com.exemplo.0", "com.exemplo.1", "com.exemplo.2", "com.exemplo.3"]}

    def walk(value, path):
        if isinstance(value, dict):
            for key, v in value.items():
                walk(v, f"{path}.{key}")
        else:
            flat.setdefault(path, value)
    config = json.loads(file.read_text()) if file.exists() else {}
    for section in ("phone", "iiTools"):
        walk(config.get(section, {}), section)
    return flat


def build(folder: Path, shell: Path, live=False, state="on", backend="ii"):
    """Writes the pictures and topics.json in `folder`; `shell` is the shell's folder (for the drawings)."""
    thumbs = folder / "thumbs"
    thumbs.mkdir(parents=True, exist_ok=True)
    items = []
    for i in range(31):
        w, h = [(168, 126), (126, 168), (190, 126), (126, 126), (94, 168)][i % 5]
        png(thumbs / f"{i}.jpg", w, h, *SKIES[i % len(SKIES)])
        day = 0 if i < 7 else 1 if i < 16 else 2 if i < 24 else 3
        items.append({"id": str(i), "name": f"IMG_2026{1231 - day:04d}_{i:04d}.jpg" if i % 6 != 1 else f"VID_2026{1231 - day:04d}_{i:04d}.mp4", "kind": "video" if i % 6 == 1 else "image",
                      "taken": NOW - day * 86_400_000 - i * MIN, "w": w * 24, "h": h * 24, "duration": 42_000 if i % 6 == 1 else 0, "album": "cam"})
    icons = []
    for i, hue in enumerate(HUES):
        png(folder / f"icon{i}.png", 96, 96, [int(hue[j:j + 2], 16) for j in (1, 3, 5)], [int(hue[j:j + 2], 16) * 3 // 4 for j in (1, 3, 5)], (255, 255, 255))
        icons.append(str(folder / f"icon{i}.png"))
    png(folder / "wall.png", 270, 600, (240, 170, 130), (120, 80, 170), (255, 236, 200))
    on = state == "on"
    phone = {"id": "iitools:demo", "name": "Pixel 10 Pro", "model": "Pixel 10 Pro", "type": "smartphone", "reachable": on, "charge": 78, "charging": True, "network": "5G", "signal": 4,
             "peripherals": [{"name": "Fones", "kind": "earbuds", "icon": "headphones", "level": 64}, {"name": "Relógio", "kind": "watch", "icon": "watch", "level": 51}],
             "can": [f"kdeconnect_{x}" for x in ("findmyphone", "ping", "clipboard", "share", "sftp")], "route": "wifi", "address": "192.168.0.50", "picture": str(shell / "assets/icons/phone/phone-google-pixel-10-pro.png")}
    note = lambda i, title, body, ago, **more: {"id": f"n{i}", "title": title, "body": body, "time": NOW - ago * MIN, "image": "", "avatar": "", "actions": [], "reply": "", "dismissable": True, **more}
    topics = {
        "device": {"service": "off" if state == "off" else "iiTools" if backend == "ii" else "kdeconnect", "backend": "ii tools" if backend == "ii" else "KDE Connect", "isIi": backend == "ii", "available": True,
                   "active": None if state in ("unpaired", "off") else phone, "others": [] if state == "unpaired" else [{"id": "iitools:demo", "name": "Pixel 10 Pro", "type": "smartphone", "reachable": on}, {"id": "iitools:moto", "name": "Moto G84", "type": "smartphone", "reachable": True}, {"id": "iitools:tab", "name": "Tablet da sala", "type": "tablet", "reachable": False}],
                   "recent": ["iitools:demo", "iitools:moto"], "ringing": False, "requests": [], "adb": "192.168.0.50:5555", "wireless": "192.168.0.50", "pinned": "192.168.0.50:5555", "distro": "arch", "transfer": None},
        "notifs": {"groups": [
            {"app": "Mensagens", "icon": icons[0], "items": [note(1, "Alice Exemplo", "Vou chegar às 15h. Você consegue levar o carregador?", 2, reply="Responder", actions=[{"key": "0", "label": "Marcar como lida"}]), note(2, "Seu código de verificação", "Use 000 000 para entrar. Não compartilhe este código.", 9, actions=[{"key": "0", "label": "Copiar código"}])]},
            {"app": "Vídeos", "icon": icons[2], "items": [note(3, "Novo vídeo no Canal Modelo", "Montando um desktop minimalista do zero", 24, image=str(thumbs / "7.jpg"))]},
            {"app": "Correio", "icon": icons[6], "items": [note(4, "Equipe Exemplo", "Resumo da semana: três tarefas concluídas e uma pendente.", 60)]},
            {"app": "Agenda", "icon": icons[4], "items": [note(5, "Reunião de exemplo às 16:00", "Sala 2 · 45 min", 120)]}],
            "lives": [{"id": "l1", "publicId": "l1", "appName": "Entregas", "iconPath": icons[1], "status": "Chega em 12 min", "detail": "O entregador está a 2,1 km de você.", "chipLabel": "", "chipValue": "12 min", "progress": 0.7, "indeterminate": False, "chrono": 0, "countdown": False}]},
        "call": {"state": "idle"},
        "mirror": {"available": True, "missing": [], "version": "4.0", "window": "live" if live else "idle", "embed": "idle", "attached": False, "error": "", "since": NOW - 4 * MIN, "width": 1080, "height": 2410, "aspect": 0.448, "recording": False, "recordingSince": 0, "recordingPath": ""},
        "apps": {"supported": True, "version": "4.0", "loading": False, "error": "", "list": [{"id": f"com.exemplo.{i}", "name": n, "icon": icons[i % len(icons)]} for i, n in enumerate(APPS)], "running": ["com.exemplo.1"] if live else [], "fetched": 0, "fetching": 0},
        "camera": {"backend": "ii" if backend == "ii" else "droidcam", "state": "live" if live else "idle", "available": True, "missing": [], "error": "", "since": NOW - 4 * MIN, "device": "/dev/video9", "output": "v4l2", "mirrored": False, "lens": "front", "lenses": ["front", "main", "wide", "tele"], "aspect": "16:9", "quality": "1080p", "stabilize": True, "hasTorch": False, "torch": False},
        "mic": {"backend": "ii" if backend == "ii" else "other", "state": "live" if live else "idle", "available": True, "missing": [], "error": "", "since": NOW - MIN, "muted": False, "hearing": False, "gain": 100, "isDefault": True},
        "level": {"peak": 46},
        "gallery": {"state": "ready", "error": "", "loading": False, "more": True, "album": "", "total": 1284, "files": True, "items": items, "thumbs": str(thumbs),
                    "albums": [{"id": "cam", "name": "Câmera", "count": 842, "cover": "0"}, {"id": "shot", "name": "Capturas", "count": 216, "cover": "4"}, {"id": "trip", "name": "Viagem", "count": 148, "cover": "8"}, {"id": "dl", "name": "Downloads", "count": 52, "cover": "13"}]},
        "files": {"thumbs": [str(i) for i in range(31)], "full": {}, "progress": {}, "errors": {}, "saved": []},
        "recents": {"state": "ready", "thumbs": str(thumbs), "items": items[:6]},
        "transfers": {"open": 2, "items": [
            {"key": "a", "dir": "out", "device": "Pixel de Exemplo", "name": "ferias-na-praia-completo.mp4", "size": 1_932_735_283, "done": 811_748_818, "speed": 48_234_496, "state": "running", "why": "", "at": NOW},
            {"key": "b", "dir": "out", "device": "Pixel de Exemplo", "name": "contrato.pdf", "size": 0, "done": 0, "speed": 0, "state": "queued", "why": "", "at": NOW},
            {"key": "c", "dir": "in", "device": "Pixel de Exemplo", "name": "IMG_20261231_0004.jpg", "size": 4_404_019, "done": 4_404_019, "speed": 0, "state": "done", "why": "", "at": NOW - 4 * MIN},
            {"key": "d", "dir": "out", "device": "Pixel de Exemplo", "name": "backup.zip", "size": 9_404_019_000, "done": 0, "speed": 0, "state": "failed", "why": "too_large", "at": NOW - 9 * MIN}]},
        "clip": {"enabled": True, "items": [{"kind": "text", "text": "Endereço de exemplo, Rua Modelo, 100", "path": "", "at": NOW - 10_000}, {"kind": "image", "text": "Captura de tela", "path": str(thumbs / "4.jpg"), "at": NOW - 6 * MIN}, {"kind": "text", "text": "https://exemplo.com/receita", "path": "", "at": NOW - 20 * MIN}]},
        "perf": {"available": True, "live": True, "ram": [0.52 + 0.1 * math.sin(i / 3) for i in range(30)], "sample": {
            "dev": "demo", "name": "Pixel 10 Pro", "device": {"model": "Pixel 10 Pro", "android": "17"}, "uptime": 76 * 3_600_000, "at": NOW,
            "ram": {"total": 12 * 2**30, "avail": 4.8 * 2**30, "low": False}, "storage": {"total": 256 * 2**30, "free": 96 * 2**30}, "thermal": {"status": 0, "headroom": 0.62},
            "battery": {"level": 78, "charging": True, "temp": 31.4, "mv": 9000, "ma": 2000}, "net": {"rx": 2.4 * 2**20, "tx": 180 * 1024}, "cpu": {"cores": 8, "freq": [2100] * 8, "max": [3000] * 8},
            "shell": {"cpu": {"usage": 0.42, "cores": [0.34, 0.22, 0.41, 0.18, 0.63, 0.57, 0.28, 0.8]}, "gpu": 0.12, "health": 98, "temps": {"skin": 33, "cpu": 47, "gpu": 42, "ram": 38, "modem": 36, "usb": 30},
                      "storage": {"apps": 74 * 2**30, "photos": 31 * 2**30, "videos": 28 * 2**30, "system": 14 * 2**30, "audio": 6 * 2**30, "other": 7 * 2**30}, "procs": [{"name": "Navegador", "rssKb": 912_000, "cpu": 0.14}, {"name": "Fotos", "rssKb": 402_000, "cpu": 0.09}, {"name": "ii tools", "rssKb": 160_000, "cpu": 0.03}]}}},
        "contacts": {"enabled": True, "ready": True, "error": "", "hidden": 37, "favorites": ["c0", "c3", "c6", "c9"], "list": [{"id": f"c{i}", "name": n, "org": "Estúdio Modelo" if i % 2 == 0 else "", "photo": "", "phones": [{"value": f"(00) 00000-{i + 1:04d}", "type": "cell"}], "mails": ["alice@exemplo.com"] if i == 0 else []} for i, n in enumerate(PEOPLE)]},
        "link": {"running": True, "present": True, "pid": 4242, "port": 47210, "addresses": ["192.168.0.20"], "fingerprint": "ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56", "error": "", "pairing": None, "asked": False, "peers": [{"id": "demo", "name": "Pixel 10 Pro", "online": on, "address": "192.168.0.50", "seen": NOW}],
                 "pcs": [], "pcCode": "", "pcFound": [], "pcLooking": False, "pcJoin": None, "build": {"state": "ok", "busy": False, "prebuilt": True, "cargo": True, "result": ""}, "notifApps": [{"id": f"com.exemplo.{i}", "name": n, "allowed": i not in (5, 9)} for i, n in enumerate(APPS)], "usb": "",
                 "web": {"devices": 0, "peers": [], "state": "", "origin": "", "problem": "", "pairing": None}},
        "config": options(),
    }
    if backend != "ii":
        phone["id"] = "kde-demo"
    (folder / "topics.json").write_text(json.dumps(topics, ensure_ascii=False))
    return folder / "topics.json"
