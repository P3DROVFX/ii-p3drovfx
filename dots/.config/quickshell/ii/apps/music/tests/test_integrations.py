"""Run standalone PreferencesPage + MusicIntegrations test offscreen.

Uses only a temporary local JSONL fake worker in place of scripts/ytmusic/music.
No Wayland/X11, no network, no login, no real user data, no screenshots, no IPC.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]

FAKE_WORKER = '''#!/usr/bin/env python3
import json
import os
import sys
import time
from pathlib import Path

LOG_PATH = Path(os.environ["INTEGRATIONS_TEST_LOG"])

BOOL_KEYS = {
    "discord",
    "lastfm",
    "private",
    "podcasts",
    "uploads",
    "cover",
    "album",
    "progress",
    "button",
    "hidePaused",
    "nowPlaying",
    "scrobble",
    "offline",
}

prefs = {
    "discord": False,
    "lastfm": False,
    "private": False,
    "podcasts": False,
    "uploads": False,
    "cover": True,
    "album": True,
    "progress": True,
    "button": True,
    "hidePaused": True,
    "nowPlaying": True,
    "scrobble": True,
    "offline": True,
    "discordId": "123456789012345678",
}

state = {
    "discordStatus": "off",
    "lastfmStatus": "signedOut",
    "username": "",
    "pending": 0,
    "lastSync": 0,
    "ignored": 0,
    "silent": False,
}

lastfm_pending_auth = False
finish_attempts = 0
login_attempts = 0


def sync_statuses():
    if prefs["private"]:
        state["discordStatus"] = "paused"
    elif prefs["discord"] and prefs["discordId"]:
        state["discordStatus"] = "idle"
    elif prefs["discord"]:
        state["discordStatus"] = "missing_id"
    else:
        state["discordStatus"] = "off"

    if lastfm_pending_auth:
        state["lastfmStatus"] = "authorizing"
    elif state["username"]:
        state["lastfmStatus"] = "ready"
    else:
        state["lastfmStatus"] = "signedOut"


def snapshot():
    sync_statuses()
    return {
        "preferences": dict(prefs),
        "discordStatus": state["discordStatus"],
        "lastfmStatus": state["lastfmStatus"],
        "username": state["username"],
        "pending": state["pending"],
        "lastSync": state["lastSync"],
        "ignored": state["ignored"],
        "silent": state["silent"],
    }


def record(entry):
    with LOG_PATH.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry) + "\\n")


def respond(msg):
    print(json.dumps(msg), flush=True)


def main():
    global lastfm_pending_auth, finish_attempts, login_attempts
    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        req_id = req.get("id")
        op = req.get("op", "")
        record({"op": op, "preferences": req.get("preferences")})

        if op == "integrations":
            respond({"id": req_id, "result": snapshot()})
        elif op == "integrationsSet":
            changes = req.get("preferences") or {}
            for key, value in changes.items():
                if key in BOOL_KEYS and isinstance(value, bool):
                    prefs[key] = value
                elif key == "discordId" and isinstance(value, str):
                    trimmed = value.strip()
                    if trimmed == "" or (trimmed.isdigit() and 16 <= len(trimmed) <= 20):
                        prefs["discordId"] = trimmed
            respond({"id": req_id, "result": snapshot()})
        elif op == "lastfmLogin":
            login_attempts += 1
            finish_attempts = 0
            if login_attempts == 1:
                lastfm_pending_auth = False
                respond({"id": req_id, "error": "lastfm_not_configured"})
            elif login_attempts == 2:
                lastfm_pending_auth = False
                respond({"id": req_id, "error": "keyring_unavailable"})
            else:
                lastfm_pending_auth = True
                respond({"id": req_id, "result": snapshot()})
        elif op == "lastfmFinish":
            finish_attempts += 1
            if not lastfm_pending_auth:
                respond({"id": req_id, "error": "login_required"})
            elif finish_attempts == 1:
                respond({"id": req_id, "error": "authorization_pending"})
            else:
                lastfm_pending_auth = False
                state["username"] = "demo-user"
                state["lastfmStatus"] = "ready"
                respond({"id": req_id, "result": snapshot()})
        elif op == "lastfmSync":
            state["lastSync"] = int(time.time())
            state["pending"] = 0
            respond({"id": req_id, "result": snapshot()})
        elif op == "lastfmLogout":
            lastfm_pending_auth = False
            finish_attempts = 0
            state["username"] = ""
            state["lastfmStatus"] = "signedOut"
            state["pending"] = 0
            prefs["lastfm"] = False
            respond({"id": req_id, "result": snapshot()})
        elif op == "account":
            respond({"id": req_id, "result": {"signedIn": False}})
        elif op == "home":
            respond({"id": req_id, "result": {"sections": [], "filters": []}})
        elif op in ("status", "stop"):
            respond({"id": req_id, "result": {"ok": True}})
        else:
            respond({"id": req_id, "error": "not_found"})


if __name__ == "__main__":
    main()
'''

EXPECTED_PASS_MARKERS = [
    "PASS integrations load narrow 720",
    "PASS integrations discord on",
    "PASS integrations discord off",
    "PASS integrations lastfm lastfm_not_configured",
    "PASS integrations lastfm keyring_unavailable",
    "PASS integrations lastfm login",
    "PASS integrations lastfm authorization_pending",
    "PASS integrations lastfm finish",
    "PASS integrations lastfm logout",
    "PASS integrations cancelLogin",
    "PASS integrations responsive wide 1280",
    "PASS integrations responsive narrow 720",
]


def prepare_root(root: Path) -> Path:
    for name in ("translations", "assets", "GlobalStates.qml"):
        (root / name).symlink_to(APPS / name)
    # Dereference symlinks so relative links (e.g. nowplaying shaders/components)
    # remain valid inside the isolated temporary root.
    for name in ("services", "modules", "calculator", "weather", "music"):
        shutil.copytree(APPS / name, root / name, symlinks=False)

    worker = root / "scripts/ytmusic/music"
    worker.parent.mkdir(parents=True)
    worker.write_text(FAKE_WORKER, encoding="utf-8")
    worker.chmod(0o700)

    shutil.copyfile(TESTS_DIR / "integrations.qml", root / "integrations.qml")

    for subdir in ("state/quickshell/user/generated", "state/quickshell/user/apps", "config", "cache", "data"):
        (root / subdir).mkdir(parents=True, exist_ok=True)
    runtime = root / "runtime"
    runtime.mkdir(mode=0o700, parents=True, exist_ok=True)

    (root / "state/quickshell/user/generated/colors.json").write_text("{}", encoding="utf-8")
    ui_lang = os.environ.get("INTEGRATIONS_TEST_LANG", "en_US")
    config_dir = root / "config/illogical-impulse"
    config_dir.mkdir(parents=True, exist_ok=True)
    (config_dir / "config.json").write_text(
        json.dumps(
            {
                "language": {"ui": ui_lang},
                "appearance": {
                    "extraBackgroundTint": True,
                    "roundingValue": 24,
                    "fonts": {
                        "main": "sans-serif",
                        "numbers": "sans-serif",
                        "title": "sans-serif",
                        "iconNerd": "sans-serif",
                        "monospace": "monospace",
                        "reading": "sans-serif",
                        "expressive": "sans-serif",
                        "roundnessFull": False,
                    },
                },
                "search": {
                    "appearance": {
                        "accentPanels": False,
                        "accentStrength": 0.0,
                    }
                },
                "bar": {
                    "verbose": True,
                    "sizes": {"height": 40, "width": 44},
                    "tooltips": {"enableTooltips": False},
                },
                "dock": {"height": 60},
            }
        ),
        encoding="utf-8",
    )
    (root / "state/quickshell/user/apps/music.json").write_text(
        json.dumps(
            {
                "version": 1,
                "homeStyle": "rail",
                "volume": 0.8,
                "railCollapsed": False,
                "muted": False,
                "recentSearches": [],
                "lyricsProvider": "auto",
            }
        ),
        encoding="utf-8",
    )
    return root / "fake_backend.log"


def verify_harness_no_ipc(qml_path: Path) -> None:
    text = qml_path.read_text(encoding="utf-8")
    for forbidden in ("IpcHandler", "ipc call", "execDetached", "web-login.py"):
        if forbidden in text:
            raise AssertionError(f"Harness must not reference {forbidden!r}: {qml_path}")


def main() -> None:
    qml_src = TESTS_DIR / "integrations.qml"
    verify_harness_no_ipc(qml_src)

    with tempfile.TemporaryDirectory(prefix="ii-music-integrations-test-") as tmp:
        root = Path(tmp)
        log_path = prepare_root(root)

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=true",
            "XDG_STATE_HOME": str(root / "state"),
            "XDG_CONFIG_HOME": str(root / "config"),
            "XDG_CACHE_HOME": str(root / "cache"),
            "XDG_DATA_HOME": str(root / "data"),
            "XDG_RUNTIME_DIR": str(root / "runtime"),
            "INTEGRATIONS_TEST_LOG": str(log_path),
        }
        for key in (
            "WAYLAND_DISPLAY",
            "DISPLAY",
            "SWAYSOCK",
            "HYPRLAND_INSTANCE_SIGNATURE",
            "DBUS_SESSION_BUS_ADDRESS",
            "MUSIC_FAKE",
            "MUSIC_FIXTURE",
            "MUSIC_FIXTURE_DIR",
            "MUSIC_SHOT",
            "MUSIC_CAPS_ALL",
        ):
            env.pop(key, None)

        result = subprocess.run(
            ["qs", "-p", str(root / "integrations.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
        output = result.stdout + result.stderr

        if result.returncode != 0 or "WARN" in output or "ERROR" in output or "FAIL" in output:
            raise AssertionError(f"qs exited {result.returncode}:\n{output}")

        for marker in EXPECTED_PASS_MARKERS:
            if marker not in output:
                raise AssertionError(f"Missing marker {marker!r}:\n{output}")

        entries = [
            json.loads(line)
            for line in log_path.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        ops = [entry["op"] for entry in entries]

        assert ops.count("integrations") >= 1, ops
        assert any(
            e["op"] == "integrationsSet" and (e.get("preferences") or {}).get("discord") is True
            for e in entries
        ), entries
        assert any(
            e["op"] == "integrationsSet" and (e.get("preferences") or {}).get("discord") is False
            for e in entries
        ), entries
        assert ops.count("lastfmLogin") >= 4, ops
        assert ops.count("lastfmFinish") >= 2, ops
        assert any(
            e["op"] == "integrationsSet" and (e.get("preferences") or {}).get("lastfm") is True
            for e in entries
        ), entries
        assert ops.count("lastfmLogout") == 1, ops

        print("integrations OK", flush=True)


if __name__ == "__main__":
    sys.exit(main())
