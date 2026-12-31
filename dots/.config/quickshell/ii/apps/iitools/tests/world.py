"""A shell and a phone nobody sees, for the tests: the real services in a folder of their own."""

import json
import os
import shutil
import signal
import socket
import subprocess
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
SHELL = HERE.parents[2]

# Only what the app needs of the shell: its link, its phone services and the socket.
ENTRY = """import QtQuick
import Quickshell
import qs.services
ShellRoot {
    Component.onCompleted: { IiLinkService.enabled; KdeConnectService.devices; PhoneAppLink.enabled; }
}
"""


class World:
    """`with World(env) as w:` runs the shell; `w.env` is what an app beside it needs."""

    def __init__(self, base_env):
        self.dir = Path(tempfile.mkdtemp(prefix="ii-tools-world-"))
        root = self.root = self.dir / "shell"
        root.mkdir()
        for f in SHELL.iterdir():
            if f.name not in ("shell.qml", "scripts"):
                (root / f.name).symlink_to(f)
        # The helper's folder is a real one, so the simulated phone can stand in it.
        (root / "scripts").mkdir()
        for f in (SHELL / "scripts").iterdir():
            if f.name != "iiLink":
                (root / "scripts" / f.name).symlink_to(f)
        (root / "scripts/iiLink").mkdir()
        for f in (SHELL / "scripts/iiLink").iterdir():
            if f.name not in ("ii_link", ".ii_link.stamp"):
                (root / "scripts/iiLink" / f.name).symlink_to(f)
        (root / "scripts/iiLink/ii_link").symlink_to(HERE / "fake_link.py")
        # "Built here", so the shell does not download the real one over it.
        (root / "scripts/iiLink/.ii_link.stamp").write_text("0 0 built\n")
        (root / "shell.qml").write_text(ENTRY)
        home = self.dir / "home"
        config = home / ".config/illogical-impulse"
        config.mkdir(parents=True)
        real = Path.home() / ".config/illogical-impulse/config.json"  # this machine's look
        chosen = json.loads(real.read_text()) if real.exists() else {}
        chosen.setdefault("phone", {})["service"] = "iiTools"
        (config / "config.json").write_text(json.dumps(chosen))
        fonts = Path.home() / ".local/share/fonts"
        if fonts.exists():
            (home / ".local/share").mkdir(parents=True, exist_ok=True)
            (home / ".local/share/fonts").symlink_to(fonts)
        self.config = config / "config.json"
        # A paired phone, or the link would not start its helper.
        state = home / ".local/state/quickshell/user/iilink"
        state.mkdir(parents=True)
        (state / "peers.json").write_text(json.dumps([{"id": "demo", "name": "Pixel 10 Pro", "model": "Pixel 10 Pro", "pairedAt": 1, "lastSeen": 1}]))
        self.log = self.dir / "asked.jsonl"
        self.log.touch()
        self.out = self.dir / "shell.log"
        self.env = {**base_env, "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"), "XDG_STATE_HOME": str(home / ".local/state"), "XDG_CACHE_HOME": str(home / ".cache"),
                    "XDG_DATA_HOME": str(home / ".local/share"), "II_FAKE_LINK_LOG": str(self.log), "PYTHONPATH": str(HERE), "QT_QPA_PLATFORM": "wayland"}
        self.socket = Path(self.env["XDG_RUNTIME_DIR"]) / "ii-tools-app.sock"

    def __enter__(self):
        self.shell = subprocess.Popen(["qs", "-p", str(self.root / "shell.qml")], env=self.env, stdout=self.out.open("w"), stderr=subprocess.STDOUT, start_new_session=True)
        for _ in range(300):
            if self.socket.exists():
                return self
            if self.shell.poll() is not None:
                break
            time.sleep(0.1)
        text = self.out.read_text(errors="replace")
        self.__exit__()
        raise SystemExit(f"the shell did not open its socket\n{text[-3000:]}")

    def __exit__(self, *_):
        if self.shell.poll() is None:
            os.killpg(self.shell.pid, signal.SIGTERM)
            try:
                self.shell.wait(10)
            except subprocess.TimeoutExpired:
                os.killpg(self.shell.pid, signal.SIGKILL)
        shutil.rmtree(self.dir, ignore_errors=True)

    def asked(self, **want):
        """The last thing the shell asked of the phone that has these values."""
        for line in reversed(self.log.read_text().splitlines()):
            message = json.loads(line)
            if all(message.get(k) == v for k, v in want.items()):
                return message
        return None


class App:
    """The app's end of the socket."""

    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(str(path))
        self.rest = b""
        self.topics, self.toasts = {}, []

    def send(self, **message):
        self.sock.sendall(json.dumps(message).encode() + b"\n")

    def read(self, seconds):
        self.sock.settimeout(max(0.01, seconds))
        try:
            self.rest += self.sock.recv(1 << 20)
        except TimeoutError:
            return
        *lines, self.rest = self.rest.split(b"\n")
        for line in lines:
            message = json.loads(line)
            if "topic" in message:
                self.topics[message["topic"]] = message["data"]
            else:
                self.toasts.append(message)

    def until(self, check, seconds=10):
        end = time.time() + seconds
        while time.time() < end:
            try:
                if value := check(self.topics):
                    return value
            except (KeyError, IndexError, TypeError):
                pass
            self.read(0.2)
        return None

    def close(self):
        self.sock.close()
