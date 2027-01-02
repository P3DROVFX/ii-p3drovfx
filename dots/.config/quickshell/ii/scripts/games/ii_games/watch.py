#!/usr/bin/env python3
"""Starts one game and stays until it ends. Run by launch.py as `python3 -I -S watch.py SPEC`.

A file of its own that imports nothing of the rest: it is the only part that is in memory
while somebody plays, and it has to outlive the shell, which restarts when the gaming mode
opens or closes. Once the game is found it sleeps in the kernel until the game's process
ends, and does not look around every so often.

What it knows goes to sessions.json, which the interface watches:
    starting  asked for, no process yet        running  there is a process
    updating  Steam is changing its files      ended    it closed
    failed    it never opened, with `code` and `error`
"""

import fcntl
import json
import os
import re
import select
import signal
import sys
import time

# They stay for a while after a game closes, or belong to no game.
HELPERS = {"wineserver", "winedevice.exe", "services.exe", "plugplay.exe", "svchost.exe", "rpcss.exe", "explorer.exe", "tabtip.exe",
           "xalia.exe", "conhost.exe", "gamemoded", "dbus-daemon", "dbus-launch", "steam", "steamwebhelper", "heroic", "lutris"}
SHORT = 10  # seconds: a game that lasts less than this did not open properly


# ── Processes ───────────────────────────────────────────────────────────────

def read(pid, name):
    try:
        with open(f"/proc/{pid}/{name}", "rb") as file:
            return file.read()
    except OSError:
        return b""


def stat(pid):
    """(parent, start in clock ticks, state). The name in it may have spaces and brackets."""
    fields = read(pid, "stat").rpartition(b")")[2].split()
    return (int(fields[1]), int(fields[19]), fields[0].decode()) if len(fields) > 19 else (0, 0, "")


def comm(pid):
    return read(pid, "comm").decode("utf-8", "replace").strip()


def pids():
    """Everybody of this user, and not the ones that are already dead."""
    me = os.getuid()
    for entry in os.scandir("/proc"):
        if entry.name.isdigit():
            try:
                if entry.stat().st_uid == me:
                    yield int(entry.name)
            except OSError:
                continue


def now_ticks():
    """The same clock as the start of a process in /proc."""
    return int(time.clock_gettime(time.CLOCK_BOOTTIME) * os.sysconf("SC_CLK_TCK"))


def matches(pid, rules, since):
    """Whether a process is the game's. `since` keeps out a terminal that was already in its folder."""
    line = read(pid, "cmdline")
    if not line or comm(pid) in HELPERS:
        return False
    args = line.decode("utf-8", "replace").rstrip("\0").split("\0")
    for rule in rules:
        if "args" in rule and all(a in args for a in rule["args"]):
            return True
        if "env" in rule:
            key, value = rule["env"]
            if f"\0{key}={value}\0".encode() in b"\0" + read(pid, "environ") + b"\0":
                return True
        if stat(pid)[1] < since:
            continue
        if "text" in rule and all(t in " ".join(args) for t in rule["text"]):
            return True
        if "under" in rule and _under(pid, args, rule["under"].rstrip("/") + "/"):
            return True
    return False


def _under(pid, args, folder):
    for link in ("cwd", "exe"):
        try:
            if (os.readlink(f"/proc/{pid}/{link}") + "/").startswith(folder):
                return True
        except OSError:
            continue
    return any(a.startswith(folder) for a in args[:3])


def find(rules, since):
    """The game's processes, the oldest first."""
    me = os.getpid()
    found = [(stat(p)[1], p) for p in pids() if p != me and matches(p, rules, since)]
    return [p for start, p in sorted(found) if start]


def tree(roots):
    """These processes and all that came from them."""
    children = {}
    for pid in pids():
        children.setdefault(stat(pid)[0], []).append(pid)
    out, todo = [], list(roots)
    while todo:
        pid = todo.pop()
        if pid not in out:
            out.append(pid)
            todo += children.get(pid, [])
    return out


def wait_for(pid, timeout=None):
    """Sleeps until that process ends. True when it did."""
    try:
        fd = os.pidfd_open(pid)
    except OSError:
        return True
    try:
        poll = select.poll()
        poll.register(fd, select.POLLIN)
        return bool(poll.poll(None if timeout is None else int(timeout * 1000)))
    finally:
        os.close(fd)


# ── What others read ────────────────────────────────────────────────────────

def update(path, change):
    """Changes sessions.json in one step. Two games may be open, each with its own watcher."""
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    with open(path + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(path, encoding="utf-8") as file:
                sessions = json.load(file)["sessions"]
        except (OSError, ValueError, KeyError, TypeError):
            sessions = []
        sessions = change([s for s in sessions if alive(s)])
        tmp = f"{path}.{os.getpid()}.tmp"
        with open(tmp, "w", encoding="utf-8") as file:
            json.dump({"sessions": sessions}, file, ensure_ascii=False)
        os.replace(tmp, path)
    return sessions


def alive(session):
    """Whether what a session says still holds: one whose watcher was killed would be running for ever."""
    if session.get("state") in ("ended", "failed"):
        return True
    watcher = session.get("watcher") or [0, 0]
    _parent, start, state = stat(watcher[0])
    return bool(watcher[1]) and start == watcher[1] and state != "Z"


class Watcher:
    def __init__(self, spec):
        self.spec = spec
        self.session = {"key": spec["key"], "id": spec["id"], "title": spec["title"], "source": spec["source"], "state": "starting", "asked": ms(),
                        "start": 0, "end": 0, "pid": 0, "code": "", "error": "", "log": spec["log"], "watcher": [os.getpid(), stat(os.getpid())[1]],
                        "rules": spec["rules"], "since": spec["since"]}
        signal.signal(signal.SIGTERM, self.leave)
        signal.signal(signal.SIGHUP, signal.SIG_IGN)

    def say(self, state, **more):
        self.session.update(more, state=state)
        mine = self.session

        def change(sessions):
            # Of the closed ones only the last is kept, for the summary after a game.
            return [s for s in sessions if s["key"] != mine["key"] and s["state"] not in ("ended", "failed")] + [mine]
        update(self.spec["sessions"], change)

    def leave(self, *_):
        """The computer is turning off with the game open. What was played counts."""
        self.finish()
        os._exit(0)

    def finish(self, **more):
        if self.session["state"] != "running":
            return
        end = ms()
        # Before it is told: whoever hears that it ended reads the history again.
        if end - self.session["start"] >= SHORT * 1000:
            os.makedirs(os.path.dirname(self.spec["history"]), exist_ok=True)
            with open(self.spec["history"], "a", encoding="utf-8") as file:
                file.write(json.dumps({"id": self.session["id"], "start": self.session["start"], "end": end}) + "\n")
        self.say("ended", end=end, **more)

    def spawn(self, argv, cwd=None):
        """In a session of its own, so that stopping the game never stops this."""
        pid = os.fork()
        if pid:
            return pid
        try:
            os.setsid()
            signal.signal(signal.SIGTERM, signal.SIG_DFL)
            signal.signal(signal.SIGHUP, signal.SIG_DFL)
            null = os.open(os.devnull, os.O_RDONLY)
            log = os.open(self.spec["log"], os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            os.dup2(null, 0)
            os.dup2(log, 1)
            os.dup2(log, 2)
            if cwd and os.path.isdir(cwd):
                os.chdir(cwd)
            os.execvp(argv[0], argv)
        except OSError as exc:
            os.write(2, f"{argv[0]}: {exc.strerror}\n".encode())
        finally:
            os._exit(127)

    def last_words(self):
        try:
            with open(self.spec["log"], "rb") as file:
                file.seek(max(0, os.path.getsize(self.spec["log"]) - 4096))
                lines = [x.strip() for x in file.read().decode("utf-8", "replace").splitlines() if x.strip()]
            return lines[-1][:200] if lines else ""
        except OSError:
            return ""

    # A program that is run here: an emulator, a game of its own, Wine.
    def child(self):
        """The kernel hands over the orphans of this process, so a game that forks and leaves is still seen."""
        subreaper()
        main = self.spawn(self.spec["argv"], self.spec["cwd"])
        self.say("running", start=ms(), pid=main)
        code = None
        while True:
            if code is not None and not [p for p in tree([os.getpid()])[1:] if comm(p) not in HELPERS and stat(p)[2] != "Z"]:
                break
            try:
                pid, status = os.waitpid(-1, 0 if code is None else os.WNOHANG)
            except ChildProcessError:
                break
            if pid == main:
                code = os.waitstatus_to_exitcode(status)
            elif pid == 0:
                time.sleep(2)
        lasted = ms() - self.session["start"]
        if code not in (0, None, -signal.SIGTERM, -signal.SIGKILL) and lasted < SHORT * 1000:
            self.say("failed", end=ms(), code="closed", exit=code, error=self.last_words())
        else:
            self.finish(exit=code)

    # A launcher runs it: the game is not a child of ours, and has to be found.
    def other(self):
        first = self.spawn(self.spec["argv"])
        self.say("starting")
        found = self.look(first)
        if not found:
            return
        self.say("running", start=ms(), pid=found[0])
        while found:
            wait_for(found[0])
            # Launchers' own windows before a game close and open another process.
            for _ in range(4):
                time.sleep(1)
                found = find(self.spec["rules"], self.spec["since"])
                if found:
                    break
        self.finish()

    def look(self, first):
        client, asked_again, limit = 0.0, False, time.monotonic() + self.spec["patience"]
        while True:
            found = find(self.spec["rules"], self.spec["since"])
            if found:
                return found
            now = time.monotonic()
            state = "updating" if busy(self.spec.get("manifest")) else "starting"
            if state != self.session["state"]:
                self.say(state)
            if state == "updating":
                limit = max(limit, now + self.spec["patience"])
            try:
                pid, status = os.waitpid(first, os.WNOHANG) if first else (0, 0)
                if pid:
                    first = 0
                    if os.waitstatus_to_exitcode(status) not in (0, -signal.SIGTERM):
                        self.say("failed", end=ms(), code="launcher", exit=os.waitstatus_to_exitcode(status), error=self.last_words())
                        return []
            except ChildProcessError:
                first = 0
            if self.spec.get("again") and not asked_again:
                # Steam that was closed may lose the link while it signs in. Ask once more when it is up.
                if not client and any(comm(p) == "steamwebhelper" for p in pids()):
                    client = now
                if client and state == "starting" and now - client > 25:
                    asked_again = True
                    self.spawn(self.spec["again"])
                    limit = max(limit, now + self.spec["patience"])
            if now > limit:
                self.say("failed", end=ms(), code="timeout", error="")
                return []
            time.sleep(1)


def busy(manifest):
    """Whether Steam is downloading or checking this game: it opens after, and that takes as long as it takes."""
    if not manifest:
        return False
    try:
        with open(manifest, encoding="utf-8", errors="replace") as file:
            m = re.search(r'"StateFlags"\s+"(\d+)"', file.read())
        return bool(m) and bool(int(m.group(1)) & (256 | 1024 | 65536 | 131072 | 262144 | 524288 | 1048576 | 2097152 | 4194304))
    except OSError:
        return False


def subreaper():
    import ctypes
    ctypes.CDLL(None, use_errno=True).prctl(36, 1, 0, 0, 0)  # PR_SET_CHILD_SUBREAPER


def ms():
    return int(time.time() * 1000)


def main():
    with open(sys.argv[1], encoding="utf-8") as file:
        spec = json.load(file)
    os.unlink(sys.argv[1])
    watcher = Watcher(spec)
    if spec["rules"]:
        watcher.other()
    else:
        watcher.child()


if __name__ == "__main__":
    main()
