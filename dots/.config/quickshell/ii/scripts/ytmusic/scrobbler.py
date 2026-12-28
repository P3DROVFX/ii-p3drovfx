"""Private mpris-scrobbler profile. Only status flags leave this helper."""
import configparser
import ctypes
import importlib
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

USER_DATA = Path(os.getenv("XDG_DATA_HOME") or Path.home()/".local/share")
PROFILE = USER_DATA / "ii-music/external"
CREDENTIALS = PROFILE / "mpris-scrobbler/credentials"
PAUSED = PROFILE / "paused"
LIBC = ctypes.CDLL(None)
NAME = "org.mpris.MediaPlayer2.iiMusic"


def binary(name):
    local = Path.home()/".local/lib/ii-music"/name
    return shutil.which(str(local)) or shutil.which(name)


def environment():
    PROFILE.mkdir(mode=0o700, parents=True, exist_ok=True)
    return dict(os.environ, XDG_DATA_HOME=str(PROFILE), XDG_CONFIG_HOME=str(PROFILE),
                XDG_CACHE_HOME=str(PROFILE))


def missing():
    """Everything the MPRIS path still needs, so the app can name it."""
    names = []
    if not (binary("mpris-scrobbler") and binary("mpris-scrobbler-signon")):
        names.append("mpris-scrobbler")
    if not shutil.which("dbus-daemon"):
        names.append("dbus-daemon")
    for module, package in (("dbus", "python-dbus"), ("gi.repository.GLib", "python-gobject")):
        try:
            importlib.import_module(module)
        except ImportError:
            names.append(package)
    return names


def status():
    needs = missing()
    config = configparser.ConfigParser(interpolation=None)
    config.read(CREDENTIALS)
    section = config["lastfm"] if config.has_section("lastfm") else {}
    return dict(available=not needs, missing=needs,
                connected=bool(section.get("session") and section.get("enabled") == "true"),
                paused=PAUSED.exists(),
                pending=bool(section.get("token") and not section.get("session")))


def auth(action):
    os.umask(0o077)
    if action == "pause":
        PAUSED.touch(mode=0o600)
    elif action == "resume":
        PAUSED.unlink(missing_ok=True)
    elif action == "logout":
        CREDENTIALS.unlink(missing_ok=True)
        PAUSED.unlink(missing_ok=True)
    elif action in ("token", "session"):
        env = environment()
        if action == "token":
            # Keep writes isolated, but let xdg-open find user-installed .desktop files.
            dirs = os.getenv("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
            env = dict(os.environ, XDG_DATA_HOME=str(PROFILE),
                       XDG_DATA_DIRS=f"{USER_DATA}:{dirs}")
        if action == "session":
            # Never reload a separate, desktop-wide daemon.
            env["XDG_RUNTIME_DIR"] = str(PROFILE)
        subprocess.run([binary("mpris-scrobbler-signon"), action, "lastfm"],
                       env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=90, check=True)
    result = status()
    result["failed"] = ((action == "session" and not result["connected"]) or
                        (action == "token" and not result["pending"]))
    return result


def die_with_parent():
    """The app may be killed before the stack unwinds: the kernel then ends the children too."""
    PR_SET_PDEATHSIG = 1
    LIBC.prctl(PR_SET_PDEATHSIG, signal.SIGTERM)


def run_daemon(stack):
    """Give the scrobbler its own bus so it never observes unrelated players."""
    import dbus
    directory = stack.enter_context(tempfile.TemporaryDirectory(prefix="ii-scrobble-"))
    server = stack.enter_context(subprocess.Popen(
        ["dbus-daemon", "--session", "--nofork", "--print-address=1",
         "--address=unix:path=" + directory + "/bus"],
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True, preexec_fn=die_with_parent))
    stack.callback(server.terminate)
    address = server.stdout.readline().strip()
    if not address:
        raise RuntimeError("No private bus")
    bus = dbus.bus.BusConnection(address)
    bus.set_exit_on_disconnect(False)
    stack.callback(bus.close)
    env = environment()
    env.update(DBUS_SESSION_BUS_ADDRESS=address, XDG_RUNTIME_DIR=directory)
    daemon = stack.enter_context(subprocess.Popen(
        [binary("mpris-scrobbler"), "-q"], env=env, stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, preexec_fn=die_with_parent))
    stack.callback(daemon.terminate)
    return daemon, bus


if __name__ == "__main__":
    try:
        print(json.dumps(auth(sys.argv[1])))
    except (OSError, subprocess.SubprocessError, configparser.Error, TypeError):
        print(json.dumps({"failed": True}))
