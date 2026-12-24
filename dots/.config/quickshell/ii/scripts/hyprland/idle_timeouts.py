"""Read or update the two idle actions in ii's hypridle.conf. Never execute config text."""
import hashlib
import json
import os
from pathlib import Path
import re
import select
import signal
import subprocess
import sys
import tempfile

PREFIX = "# ii-idle-off "
ACTIONS = {
    "lock": {"loginctl lock-session", "$lock_cmd", "hyprlock"},
    "suspend": {"$suspend_cmd", "systemctl suspend", "loginctl suspend"},
}
TIMEOUT = re.compile(r"(\s*timeout\s*=\s*)([0-9]+)(\s*(?:#.*)?\s*)")
# Wayland idle timeouts are unsigned milliseconds.
MAX_SECONDS = 4294967


def parse(text):
    lines = text.splitlines(keepends=True)
    found = {}
    start = None
    for i, raw in enumerate(lines):
        line = raw.removeprefix(PREFIX).split("#", 1)[0].strip()
        if re.fullmatch(r"listener\s*\{", line):
            if start is not None:
                raise ValueError("unsupported")
            start = i
            commands, timers = [], []
        elif start is not None:
            key, sep, value = line.partition("=")
            if sep and key.strip() == "on-timeout":
                commands.append(" ".join(value.split()))
            if sep and key.strip() == "timeout":
                timers.append(i)
            if line != "}":
                continue
            block = lines[start:i+1]
            disabled = block[0].startswith(PREFIX)
            for name, actions in ACTIONS.items():
                if not actions.intersection(commands):
                    continue
                if (name in found or len(commands) != 1 or len(timers) != 1
                        or any(s.startswith(PREFIX) != disabled for s in block)):
                    raise ValueError("unsupported")
                timer = timers[0]
                match = TIMEOUT.fullmatch(lines[timer].removeprefix(PREFIX))
                if not match or not 1 <= int(match[2]) <= MAX_SECONDS:
                    raise ValueError("unsupported")
                # Negative seconds keep the previous duration when switched off.
                found[name] = (start, i, timer, int(match[2]) * (-1 if disabled else 1))
            start = None
    if start is not None or found.keys() != ACTIONS.keys():
        raise ValueError("unsupported")
    return lines, found


def state(text):
    _, found = parse(text)
    return dict(revision=hashlib.sha256(text.encode()).hexdigest(),
                **{key: entry[3] for key, entry in found.items()})


def edit(text, request):
    if request["revision"] != state(text)["revision"]:
        raise ValueError("changed")
    lines, found = parse(text)
    for name, (first, last, timer, old) in found.items():
        seconds = request[name]
        if type(seconds) is not int or not 1 <= abs(seconds) <= MAX_SECONDS:
            raise ValueError("invalid")
        if old == seconds:
            continue
        for i in range(first, last + 1):
            line = lines[i].removeprefix(PREFIX)
            if i == timer and abs(old) != abs(seconds):
                prefix, _, tail = TIMEOUT.fullmatch(line).groups()
                # Only update the stock duration comment, never user annotations.
                if re.fullmatch(r"\s*#\s*\d+mins?\s*", tail):
                    amount = f"{abs(seconds)//60}mins" if seconds % 60 == 0 else f"{abs(seconds)}s"
                    tail = re.sub(r"\d+mins?", amount, tail)
                line = prefix + str(abs(seconds)) + tail
            lines[i] = (PREFIX if seconds < 0 else "") + line
    return "".join(lines)


def save(path, original, updated):
    # Resolve the symlink before replacing the underlying dotfile.
    path = path.resolve(strict=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        temp = Path(tmp.name)
        try:
            tmp.write(updated.encode())
            tmp.flush()
            os.fchmod(tmp.fileno(), path.stat().st_mode & 0o777)
            os.fsync(tmp.fileno())
            if path.read_bytes() != original.encode():
                raise ValueError("changed")
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def restart():
    unit = ["systemctl", "--user"]
    if subprocess.run(unit + ["is-active", "--quiet", "hypridle.service"], timeout=4).returncode == 0:
        subprocess.run(unit + ["restart", "hypridle.service"], check=True, timeout=10)
        return True

    # execs.lua also starts hypridle directly. Only replace a single default
    # instance belonging to this user and this Wayland session.
    display = os.environ.get("WAYLAND_DISPLAY")
    if not display:
        return False
    matches = []
    for proc in Path("/proc").glob("[0-9]*"):
        try:
            if proc.stat().st_uid != os.getuid() or (proc / "comm").read_text().strip() != "hypridle":
                continue
            if f"WAYLAND_DISPLAY={display}".encode() not in (proc / "environ").read_bytes().split(b"\0"):
                continue
            matches.append(proc)
        except OSError:
            continue
    if len(matches) != 1:
        return False
    proc = matches[0]
    fd = os.pidfd_open(int(proc.name))
    try:
        exe = (proc / "exe").resolve(strict=True)
        if exe.name != "hypridle" or (proc / "cmdline").read_bytes().rstrip(b"\0").count(b"\0"):
            return False
        signal.pidfd_send_signal(fd, signal.SIGTERM)
        if not select.select([fd], [], [], 3)[0]:
            return False
        child = subprocess.Popen([exe], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
        try:
            child.wait(timeout=0.35)
            return False
        except subprocess.TimeoutExpired:
            return True
    finally:
        os.close(fd)


def main():
    path = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "hypr/hypridle.conf"
    original = path.read_bytes().decode()
    if len(sys.argv) == 1:
        return state(original)
    updated = edit(original, json.loads(sys.argv[1]))
    result = state(updated)
    if original != updated:
        save(path, original, updated)
        try:
            result["applied"] = restart()
        except (OSError, subprocess.SubprocessError):
            result["applied"] = False
    return result


if __name__ == "__main__":
    try:
        print(json.dumps(main()))
    except (ValueError, KeyError, TypeError, OSError) as error:
        reason = str(error)
        print(json.dumps({"error": reason if reason in ("unsupported", "changed") else "file"}))
