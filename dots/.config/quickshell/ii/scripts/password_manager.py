#!/usr/bin/env python3
"""Password manager bridge for the bar's Passwords widget.

One small adapter per password manager CLI, one JSON line out per call. The
shell only ever sees names, usernames and hosts: passwords and TOTP codes go
from the CLI straight to `wl-copy` or `wtype` from here and never come back
on stdout, so they never land in QML memory or in a Process buffer.

Commands (all print one JSON object):
    detect                         which CLIs exist, plus wtype for auto-type
    status  --provider P           missing | unauthenticated | locked | unlocked
    unlock  --provider P           master password on stdin (bitwarden only)
    lock    --provider P
    list    --provider P           items without secrets
    sync    --provider P
    copy    --provider P --id ID --field password|username|totp --clear SECONDS
    type    --provider P --id ID --mode password|username|login

Bitwarden's session key lives in $XDG_RUNTIME_DIR/ii-passwords (0700/0600):
a tmpfs that dies with the login session, so a reboot always comes back
locked. It reaches `bw` through BW_SESSION, never through argv, and the master
password goes through BW_PASSWORD for the same reason (/proc/PID/cmdline is
world-readable, /proc/PID/environ is not).
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import secrets
import shutil
import stat
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import urlparse

def _extend_path() -> None:
    """Find CLIs installed per user, outside the session PATH.

    The shell is started by the compositor, so it never sees what a login
    shell adds: `npm i -g @bitwarden/cli` under nvm/volta/fnm, `cargo install
    rbw`, snaps. bw is a node script (`#!/usr/bin/env node`), so its directory
    must be on PATH for the child too, not just found by which().
    """
    home = Path.home()
    candidates: list[Path] = []
    nvm = Path(os.environ.get("NVM_DIR") or home / ".nvm") / "versions" / "node"
    if nvm.is_dir():
        def version_key(p: Path):
            parts = p.name.lstrip("v").split(".")
            return tuple(int(x) if x.isdigit() else 0 for x in parts)
        candidates += [p / "bin" for p in sorted(nvm.iterdir(), key=version_key, reverse=True)]
    fnm = home / ".local" / "share" / "fnm" / "node-versions"
    if fnm.is_dir():
        candidates += sorted(fnm.glob("*/installation/bin"), reverse=True)
    candidates += [home / ".volta" / "bin", home / ".npm-global" / "bin",
                   home / ".local" / "share" / "npm" / "bin", home / ".bun" / "bin",
                   home / ".cargo" / "bin", home / ".local" / "bin", Path("/snap/bin")]
    current = os.environ.get("PATH", "").split(os.pathsep)
    extra = [str(p) for p in candidates if p.is_dir() and str(p) not in current]
    if extra:
        os.environ["PATH"] = os.pathsep.join(current + extra)


_extend_path()

PROVIDERS = ("bitwarden", "rbw", "pass")
BINARIES = {"bitwarden": "bw", "rbw": "rbw", "pass": "pass"}
CLI_TIMEOUT = 60


class BridgeError(Exception):
    def __init__(self, message: str, code: str = "error"):
        super().__init__(message)
        self.code = code


# ── Helpers ─────────────────────────────────────────────────────────────────

def emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def _ensure_private_dir(path: Path) -> Path:
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    st = os.lstat(path)
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
        raise BridgeError("Refusing to use untrusted private directory", "runtime")
    os.chmod(path, 0o700)
    return path


def _read_private_file(path: Path) -> str:
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(path, flags)
    except FileNotFoundError:
        return ""
    except OSError:
        # Symlink or unreadable file: drop it if possible and refuse to trust it.
        path.unlink(missing_ok=True)
        return ""
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or (stat.S_IMODE(st.st_mode) & 0o077):
            path.unlink(missing_ok=True)
            return ""
        with os.fdopen(fd, "r", encoding="utf-8") as handle:
            fd = -1
            return handle.read()
    finally:
        if fd >= 0:
            os.close(fd)


def _write_private_file(path: Path, content: str) -> None:
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(tmp, flags, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            fd = -1
            handle.write(content)
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except BaseException:
        if fd >= 0:
            os.close(fd)
        tmp.unlink(missing_ok=True)
        raise


def runtime_dir() -> Path:
    # Test harnesses point this elsewhere so they never touch the real session.
    override = os.environ.get("II_PASSWORDS_RUNTIME_DIR")
    if override:
        return _ensure_private_dir(Path(override))
    base = os.environ.get("XDG_RUNTIME_DIR")
    if not base:
        # No fallback on purpose: anywhere else could be readable by others.
        raise BridgeError("XDG_RUNTIME_DIR is not set", "runtime")
    return _ensure_private_dir(Path(base) / "ii-passwords")


def state_dir() -> Path:
    override = os.environ.get("II_PASSWORDS_STATE_DIR")
    if override:
        return _ensure_private_dir(Path(override))
    base = os.environ.get("XDG_STATE_HOME")
    root = Path(base) if base else (Path.home() / ".local" / "state")
    return _ensure_private_dir(root / "ii-passwords")


PIN_PBKDF2_ITERATIONS = 600_000
PIN_MIN_LENGTH = 4
PIN_MAX_LENGTH = 64
MAX_PIN_ATTEMPTS = 5


def _pin_file() -> Path:
    return state_dir() / "pin.json"


def _pin_failures_file() -> Path:
    return runtime_dir() / "pin-failures"


def _read_pin_failures() -> int:
    try:
        raw = _read_private_file(_pin_failures_file()).strip()
        return max(0, int(raw)) if raw else 0
    except (BridgeError, ValueError):
        return 0


def _write_pin_failures(count: int) -> None:
    try:
        path = _pin_failures_file()
        if count <= 0:
            path.unlink(missing_ok=True)
        else:
            _write_private_file(path, str(count))
    except BridgeError:
        pass


def pin_configured() -> bool:
    try:
        raw = _read_private_file(_pin_file())
        if not raw:
            return False
        data = json.loads(raw)
        return bool(data.get("salt") and data.get("hash"))
    except (BridgeError, json.JSONDecodeError, AttributeError):
        return False


def pin_status() -> dict:
    failures = _read_pin_failures()
    return {
        "configured": pin_configured(),
        "attemptsLeft": max(0, MAX_PIN_ATTEMPTS - failures),
    }


def pin_set(pin: str) -> dict:
    if len(pin) < PIN_MIN_LENGTH:
        raise BridgeError(f"PIN must be at least {PIN_MIN_LENGTH} characters", "invalid")
    if len(pin) > PIN_MAX_LENGTH:
        raise BridgeError(f"PIN must be at most {PIN_MAX_LENGTH} characters", "invalid")
    if has_control_chars(pin):
        raise BridgeError("PIN cannot contain control characters", "invalid")
    salt = secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", pin.encode("utf-8"), salt, PIN_PBKDF2_ITERATIONS)
    payload = {
        "algo": "pbkdf2_hmac_sha256",
        "iterations": PIN_PBKDF2_ITERATIONS,
        "salt": salt.hex(),
        "hash": digest.hex(),
    }
    _write_private_file(_pin_file(), json.dumps(payload, separators=(",", ":")))
    _write_pin_failures(0)
    return {"configured": True, "attemptsLeft": MAX_PIN_ATTEMPTS}


def pin_clear() -> dict:
    try:
        _pin_file().unlink(missing_ok=True)
    except BridgeError:
        pass
    _write_pin_failures(0)
    return {"configured": False, "attemptsLeft": MAX_PIN_ATTEMPTS}


def pin_verify(pin: str) -> dict:
    raw = _read_private_file(_pin_file())
    if not raw:
        raise BridgeError("No PIN is configured", "unconfigured")
    try:
        data = json.loads(raw)
        salt = bytes.fromhex(data["salt"])
        expected = bytes.fromhex(data["hash"])
        iterations = int(data.get("iterations", PIN_PBKDF2_ITERATIONS))
    except (json.JSONDecodeError, KeyError, ValueError) as exc:
        raise BridgeError("Stored PIN data is invalid", "error") from exc
    if iterations < 100_000:
        raise BridgeError("Stored PIN parameters are too weak", "error")
    candidate = hashlib.pbkdf2_hmac("sha256", pin.encode("utf-8"), salt, iterations)
    if hmac.compare_digest(candidate, expected):
        _write_pin_failures(0)
        return {"verified": True, "attemptsLeft": MAX_PIN_ATTEMPTS}
    failures = _read_pin_failures() + 1
    if failures >= MAX_PIN_ATTEMPTS:
        _write_pin_failures(0)
        raise BridgeError("Too many failed attempts — vault locked", "hard_lock")
    _write_pin_failures(failures)
    left = MAX_PIN_ATTEMPTS - failures
    raise BridgeError(f"Wrong PIN ({left} left)", "auth")


def run(cmd: list[str], env: dict | None = None, stdin: str | None = None,
        timeout: int = CLI_TIMEOUT) -> subprocess.CompletedProcess:
    full_env = os.environ.copy()
    full_env.update(env or {})
    # Keep CLIs from prompting on a terminal we do not have.
    full_env.setdefault("BW_NOINTERACTION", "true")
    try:
        return subprocess.run(cmd, input=stdin, capture_output=True, text=True,
                              env=full_env, timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise BridgeError(f"{cmd[0]} timed out", "timeout") from exc
    except FileNotFoundError as exc:
        raise BridgeError(f"{cmd[0]} is not installed", "missing") from exc


def last_line(text: str) -> str:
    lines = [line.strip() for line in (text or "").splitlines() if line.strip()]
    return lines[-1] if lines else ""


def host_of(uri: str) -> str:
    if not uri:
        return ""
    candidate = uri if "://" in uri else "https://" + uri
    try:
        host = urlparse(candidate).hostname or ""
    except ValueError:
        return ""
    return host[4:] if host.startswith("www.") else host


def has_control_chars(text: str) -> bool:
    return any(ord(ch) < 32 or ord(ch) == 127 for ch in text)


def _clip_token_file() -> Path:
    return runtime_dir() / "clip-token"


def _read_clip_token() -> str:
    try:
        return _read_private_file(_clip_token_file()).strip()
    except BridgeError:
        return ""


def _write_clip_token(token: str) -> None:
    try:
        _write_private_file(_clip_token_file(), token)
    except BridgeError:
        pass


def _clipboard_matches_hash(expected_hash: bytes) -> bool:
    if not shutil.which("wl-paste"):
        return False
    try:
        result = subprocess.run(
            ["wl-paste", "--no-newline", "--type", "text/plain"],
            capture_output=True,
            timeout=2,
        )
    except (subprocess.TimeoutExpired, OSError):
        return False
    if result.returncode != 0:
        return False
    actual = hashlib.sha256(result.stdout).digest()
    return hmac.compare_digest(actual, expected_hash)


def _clear_clipboard(wl_proc: subprocess.Popen | None = None) -> None:
    """Clear the clipboard, including clipboard persistence daemons like wl-clip-persist.

    Merely killing `wl-copy` (or calling `wl-copy --clear` directly) sends a
    NULL Wayland selection, which causes `wl-clip-persist` to immediately
    re-offer the cached password. Overwriting first with an empty `--sensitive`
    selection flushes any persistence daemon's buffer without landing in
    cliphist, and `wl-copy --clear` then drops the selection cleanly.
    """
    if shutil.which("wl-copy"):
        try:
            subprocess.run(
                ["wl-copy", "--sensitive", "--type", "text/plain"],
                input=b"",
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=5,
            )
        except (subprocess.TimeoutExpired, OSError):
            pass
    if wl_proc is not None and wl_proc.poll() is None:
        try:
            wl_proc.wait(timeout=0.5)
        except subprocess.TimeoutExpired:
            wl_proc.terminate()
            try:
                wl_proc.wait(timeout=1)
            except subprocess.TimeoutExpired:
                wl_proc.kill()
                wl_proc.wait()
    if shutil.which("wl-copy"):
        time.sleep(0.15)
        try:
            subprocess.run(
                ["wl-copy", "--clear"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=5,
            )
        except (subprocess.TimeoutExpired, OSError):
            pass


def _clip_hold(clear_after: int, token: str) -> int:
    """Serve stdin via wl-copy and explicitly clear the clipboard after `clear_after` s."""
    secret = sys.stdin.read()
    if not secret:
        return 0
    secret_bytes = secret.encode("utf-8")
    secret_hash = hashlib.sha256(secret_bytes).digest()
    secret = ""

    wl_proc = subprocess.Popen(
        ["wl-copy", "--foreground", "--sensitive", "--type", "text/plain"],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    assert wl_proc.stdin is not None
    try:
        wl_proc.stdin.write(secret_bytes)
        wl_proc.stdin.close()
    except BrokenPipeError:
        pass
    secret_bytes = b""

    if clear_after <= 0:
        return 0

    deadline = time.monotonic() + clear_after
    try:
        wl_proc.wait(timeout=clear_after)
    except subprocess.TimeoutExpired:
        # Still owning the clipboard when the timer expired.
        if not token or _read_clip_token() == token:
            _clear_clipboard(wl_proc)
        else:
            wl_proc.terminate()
            try:
                wl_proc.wait(timeout=1)
            except subprocess.TimeoutExpired:
                wl_proc.kill()
                wl_proc.wait()
        return 0

    # wl-copy exited before the deadline: either the user copied something else,
    # or a clipboard persistence daemon took ownership of the selection.
    if token and _read_clip_token() != token:
        return 0
    time.sleep(0.1)
    if not _clipboard_matches_hash(secret_hash):
        return 0
    remaining = deadline - time.monotonic()
    if remaining > 0:
        time.sleep(remaining)
    if (not token or _read_clip_token() == token) and _clipboard_matches_hash(secret_hash):
        _clear_clipboard(None)
    return 0


def copy_to_clipboard(secret: str, clear_after: int) -> None:
    """Serve `secret` from a detached wl-copy and clear it after `clear_after` s.

    `--sensitive` lets clipboard history (cliphist) skip the entry. When
    `clear_after > 0`, a detached `_clip-hold` watcher manages `wl-copy` and
    explicitly overwrites + clears the clipboard on expiry so persistence
    daemons such as `wl-clip-persist` cannot keep the secret alive.
    """
    if not secret:
        raise BridgeError("Nothing to copy", "empty")
    if not shutil.which("wl-copy"):
        raise BridgeError("wl-copy is not installed", "missing")
    token = secrets.token_hex(16)
    _write_clip_token(token)
    if clear_after > 0:
        cmd = [
            sys.executable,
            str(Path(__file__).resolve()),
            "_clip-hold",
            "--clear",
            str(int(clear_after)),
            "--token",
            token,
        ]
    else:
        cmd = ["wl-copy", "--foreground", "--sensitive", "--type", "text/plain"]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True,
                            text=True)
    assert proc.stdin is not None
    proc.stdin.write(secret)
    proc.stdin.close()


def type_text(parts: list[tuple[str, str]]) -> None:
    """Type into the focused window. parts: ("text", s) or ("key", name)."""
    if not shutil.which("wtype"):
        raise BridgeError("wtype is not installed", "missing")
    for kind, value in parts:
        if kind == "text" and has_control_chars(value):
            # wtype would press these as keys (Return, Tab, Backspace…).
            raise BridgeError("Refusing to type a value with control characters", "unsafe")
    # Let the popup unmap and the previous window take the keyboard back.
    time.sleep(0.25)
    for kind, value in parts:
        if kind == "key":
            subprocess.run(["wtype", "-k", value], check=False, timeout=10)
        elif value:
            subprocess.run(["wtype", "-d", "12", "-"], input=value, text=True,
                           check=False, timeout=60)


# ── Bitwarden (official `bw` CLI) ────────────────────────────────────────────

class Bitwarden:
    name = "bitwarden"

    def __init__(self):
        self.session_file = None

    def _session_path(self) -> Path:
        if self.session_file is None:
            self.session_file = runtime_dir() / "bw-session"
        return self.session_file

    def _session(self) -> str:
        return _read_private_file(self._session_path()).strip()

    def _store_session(self, key: str) -> None:
        _write_private_file(self._session_path(), key)

    def _env(self) -> dict:
        key = self._session()
        return {"BW_SESSION": key} if key else {}

    def _bw(self, *args: str, stdin: str | None = None,
            extra_env: dict | None = None) -> subprocess.CompletedProcess:
        env = self._env()
        env.update(extra_env or {})
        return run(["bw", *args], env=env, stdin=stdin)

    def status(self) -> dict:
        result = self._bw("status")
        try:
            data = json.loads(last_line(result.stdout) or "{}")
        except json.JSONDecodeError:
            data = {}
        state = data.get("status") or "locked"
        if state not in ("unauthenticated", "locked", "unlocked"):
            state = "locked"
        if state != "unlocked" and self._session():
            # A stale key (bw lock from a terminal, server logout).
            self._session_path().unlink(missing_ok=True)
        return {"state": state, "account": data.get("userEmail") or "",
                "server": data.get("serverUrl") or ""}

    def unlock(self, password: str) -> dict:
        if not password:
            raise BridgeError("Enter your master password", "empty")
        result = run(["bw", "unlock", "--passwordenv", "BW_PASSWORD", "--raw"],
                     env={"BW_PASSWORD": password})
        key = last_line(result.stdout)
        if result.returncode != 0 or not key:
            message = last_line(result.stderr) or "Unlock failed"
            code = "auth" if "invalid master password" in message.lower() else "error"
            if "not logged in" in message.lower():
                code = "unauthenticated"
            raise BridgeError(message, code)
        self._store_session(key)
        return {"state": "unlocked"}

    def lock(self) -> dict:
        self._bw("lock")
        self._session_path().unlink(missing_ok=True)
        return {"state": "locked"}

    def sync(self) -> dict:
        result = self._bw("sync")
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Sync failed")
        return {}

    def list(self) -> dict:
        result = self._bw("list", "items")
        if result.returncode != 0:
            message = last_line(result.stderr) or "Could not read the vault"
            code = "locked" if "locked" in message.lower() else "error"
            raise BridgeError(message, code)
        try:
            raw = json.loads(result.stdout or "[]")
        except json.JSONDecodeError as exc:
            raise BridgeError("Unexpected output from bw") from exc
        folders = {}
        folder_result = self._bw("list", "folders")
        if folder_result.returncode == 0:
            try:
                folders = {f.get("id"): f.get("name", "") for f in json.loads(folder_result.stdout or "[]")}
            except json.JSONDecodeError:
                folders = {}
        items = []
        for entry in raw:
            if entry.get("type") != 1:  # logins only
                continue
            login = entry.get("login") or {}
            uris = [u.get("uri", "") for u in (login.get("uris") or []) if u.get("uri")]
            items.append({
                "id": entry.get("id", ""),
                "name": entry.get("name", ""),
                "user": login.get("username") or "",
                "host": host_of(uris[0]) if uris else "",
                "hosts": [h for h in (host_of(u) for u in uris) if h][:4],
                "folder": folders.get(entry.get("folderId"), "") or "",
                "totp": bool(login.get("totp")),
                "favorite": bool(entry.get("favorite")),
            })
            # The raw entry carried the password: drop our only reference.
            entry.clear()
        return {"items": items}

    def secret(self, item_id: str, field: str) -> str:
        what = {"password": "password", "username": "username", "totp": "totp"}[field]
        result = self._bw("get", what, item_id)
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or f"No {field} on this item")
        return result.stdout.rstrip("\n")


# ── rbw (unofficial Bitwarden client with its own agent) ─────────────────────

class Rbw:
    name = "rbw"

    def status(self) -> dict:
        if run(["rbw", "unlocked"]).returncode == 0:
            return {"state": "unlocked", "account": self._email()}
        config = run(["rbw", "config", "show"])
        try:
            email = json.loads(config.stdout or "{}").get("email") or ""
        except json.JSONDecodeError:
            email = ""
        return {"state": "locked" if email else "unauthenticated", "account": email}

    def _email(self) -> str:
        config = run(["rbw", "config", "show"])
        try:
            return json.loads(config.stdout or "{}").get("email") or ""
        except json.JSONDecodeError:
            return ""

    def unlock(self, _password: str) -> dict:
        # rbw asks through its own pinentry; the master password never passes here.
        result = run(["rbw", "unlock"], timeout=300)
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Unlock cancelled", "auth")
        return {"state": "unlocked"}

    def lock(self) -> dict:
        run(["rbw", "lock"])
        return {"state": "locked"}

    def sync(self) -> dict:
        result = run(["rbw", "sync"])
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Sync failed")
        return {}

    def list(self) -> dict:
        result = run(["rbw", "list", "--fields", "id,name,user,folder"])
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Could not read the vault", "locked")
        items = []
        for line in result.stdout.splitlines():
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            parts += [""] * (4 - len(parts))
            item_id, name, user, folder = parts[:4]
            items.append({"id": item_id, "name": name, "user": user,
                          "host": host_of(name) if "." in name else "", "hosts": [],
                          "folder": folder, "totp": None, "favorite": False})
        return {"items": items}

    def secret(self, item_id: str, field: str) -> str:
        if field == "totp":
            result = run(["rbw", "code", item_id])
            if result.returncode != 0:
                raise BridgeError(last_line(result.stderr) or "No TOTP on this item")
            return result.stdout.strip()
        result = run(["rbw", "get", "--raw", item_id])
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Item not found")
        try:
            data = (json.loads(result.stdout) or {}).get("data") or {}
        except json.JSONDecodeError as exc:
            raise BridgeError("Unexpected output from rbw") from exc
        value = data.get("password" if field == "password" else "username") or ""
        if not value:
            raise BridgeError(f"No {field} on this item", "empty")
        return value


# ── pass (the standard unix password manager) ────────────────────────────────

class Pass:
    name = "pass"

    def _store(self) -> Path:
        return Path(os.environ.get("PASSWORD_STORE_DIR") or Path.home() / ".password-store")

    def status(self) -> dict:
        store = self._store()
        if not (store / ".gpg-id").exists():
            return {"state": "unauthenticated", "account": ""}
        # gpg-agent asks for the passphrase on first use; the store is "open".
        return {"state": "unlocked", "account": str(store)}

    def unlock(self, _password: str) -> dict:
        return {"state": "unlocked"}

    def lock(self) -> dict:
        run(["gpgconf", "--reload", "gpg-agent"])
        return {"state": "unlocked"}

    def sync(self) -> dict:
        if (self._store() / ".git").exists():
            result = run(["pass", "git", "pull", "--rebase"])
            if result.returncode != 0:
                raise BridgeError(last_line(result.stderr) or "git pull failed")
        return {}

    def list(self) -> dict:
        store = self._store()
        items = []
        for path in sorted(store.rglob("*.gpg")):
            rel = path.relative_to(store).with_suffix("")
            if any(part.startswith(".") for part in rel.parts):
                continue
            entry = str(rel)
            parts = rel.parts
            host = next((p for p in reversed(parts) if "." in p), "")
            items.append({"id": entry, "name": parts[-1], "user": "",
                          "host": host_of(host), "hosts": [],
                          "folder": "/".join(parts[:-1]), "totp": None, "favorite": False})
        return {"items": items}

    def _decrypt(self, item_id: str) -> list[str]:
        result = run(["pass", "show", item_id], timeout=300)
        if result.returncode != 0:
            raise BridgeError(last_line(result.stderr) or "Could not decrypt", "auth")
        return result.stdout.splitlines()

    def secret(self, item_id: str, field: str) -> str:
        if field == "totp":
            result = run(["pass", "otp", item_id], timeout=300)
            if result.returncode != 0:
                raise BridgeError(last_line(result.stderr) or "No TOTP on this entry")
            return result.stdout.strip()
        lines = self._decrypt(item_id)
        if field == "password":
            return lines[0] if lines else ""
        for line in lines[1:]:
            key, _, value = line.partition(":")
            if key.strip().lower() in ("user", "username", "login", "email") and value.strip():
                return value.strip()
        # The common layout names the file after the login.
        return Path(item_id).name


ADAPTERS = {"bitwarden": Bitwarden, "rbw": Rbw, "pass": Pass}


BITWARDEN_SERVERS = {
    "1": ("bitwarden.com (US)", "https://vault.bitwarden.com"),
    "2": ("bitwarden.eu (EU)", "https://vault.bitwarden.eu"),
}


def server_label(url: str) -> str:
    host = host_of(url)
    if host.endswith("bitwarden.eu"):
        return "bitwarden.eu (EU)"
    if host.endswith("bitwarden.com") or not host:
        return "bitwarden.com (US)"
    return url


def choose_bitwarden_server() -> bool:
    """Ask which server to sign in to; Enter keeps the current one.

    `bw config server` only works while signed out, which is exactly when
    this runs. Returns False if the user cancels or the URL is refused.
    """
    current = last_line(run(["bw", "config", "server"]).stdout) or "https://bitwarden.com"
    print(f"Bitwarden server — now: {server_label(current)}\n")
    for key, (label, _url) in BITWARDEN_SERVERS.items():
        print(f"  {key}) {label}")
    print("  3) Self-hosted (enter its URL)\n")
    choice = input("Choose [Enter = keep]: ").strip()
    if not choice:
        return True
    if choice in BITWARDEN_SERVERS:
        url = BITWARDEN_SERVERS[choice][1]
    elif choice == "3":
        url = input("Server URL (https://…): ").strip()
        if not url:
            return False
        if "://" not in url:
            url = "https://" + url
    else:
        print("Unknown choice.")
        return False
    if host_of(url) == host_of(current):
        return True
    result = run(["bw", "config", "server", url])
    if result.returncode != 0:
        print(last_line(result.stderr) or "Could not change the server.")
        return False
    print(f"Server set to {server_label(url)}.\n")
    return True


def _bw_tty(args: list[str], extra_env: dict | None = None) -> subprocess.CompletedProcess:
    """bw with prompts on the terminal and only stdout (the session key) captured.

    NODE_NO_WARNINGS hides node's punycode deprecation noise between prompts.
    """
    env = os.environ.copy()
    env.pop("BW_NOINTERACTION", None)
    env["NODE_NO_WARNINGS"] = "1"
    env.update(extra_env or {})
    return subprocess.run(["bw", *args], stdout=subprocess.PIPE, text=True, env=env)


def _finish_with_session(adapter, result: subprocess.CompletedProcess) -> bool:
    key = last_line(result.stdout)
    if result.returncode == 0 and key and " " not in key:
        adapter._store_session(key)
        print("\nSigned in. The vault is unlocked in the shell.")
        return True
    return False


def _login_with_api_key(adapter) -> bool:
    """Personal API key login, then unlock with the master password.

    Bitwarden refuses some CLI password logins (new-device protection,
    captcha, 503s) that the API key gets through. The key comes from the web
    vault: Settings → Security → Keys → View API key. It reaches bw through
    BW_CLIENTID / BW_CLIENTSECRET, never argv.
    """
    import getpass
    print("\nWeb vault → Settings → Security → Keys → View API key.")
    client_id = input("client_id: ").strip()
    client_secret = getpass.getpass("client_secret (hidden): ").strip()
    if not client_id or not client_secret:
        return False
    result = _bw_tty(["login", "--apikey"],
                     {"BW_CLIENTID": client_id, "BW_CLIENTSECRET": client_secret})
    client_secret = ""
    if result.returncode != 0:
        print("\nAPI key login failed.")
        return False
    print("\nSigned in. Now unlock with your master password:")
    return _finish_with_session(adapter, _bw_tty(["unlock", "--raw"]))


def bitwarden_terminal_login(adapter) -> None:
    if not choose_bitwarden_server():
        raise KeyboardInterrupt
    print("\nSign in with:\n  1) E-mail and master password\n  2) Personal API key (when 1 is refused)\n")
    method = input("Choose [1]: ").strip() or "1"
    if method == "2":
        if not _login_with_api_key(adapter):
            print("\nSign-in did not finish.")
        return
    debug = {"BITWARDENCLI_DEBUG": "true"} if os.environ.get("II_PASSWORDS_DEBUG") else {}
    result = _bw_tty(["login", "--raw"], debug)
    if _finish_with_session(adapter, result):
        return
    if "already logged in" in (result.stdout or "").lower():
        print("\nAlready signed in: unlock from the bar.")
        return
    print("\nBitwarden refused the e-mail login (a 503 here is usually its new-device")
    print("protection for the CLI, not an outage).")
    if input("Try the personal API key instead? [Y/n] ").strip().lower() in ("", "y", "s", "yes", "sim"):
        if not _login_with_api_key(adapter):
            print("\nSign-in did not finish.")


def interactive_login(adapter) -> int:
    """Run in a terminal: the CLI's own prompts (e-mail, password, 2FA).

    For bw, `--raw` prints only the session key on stdout while every prompt
    stays on the terminal, so the key goes straight to the session file and
    the vault comes back unlocked — no second password just to get in.
    """
    try:
        if adapter.name == "bitwarden":
            bitwarden_terminal_login(adapter)
        elif adapter.name == "rbw":
            subprocess.run(["rbw", "register"])
            subprocess.run(["rbw", "login"])
        else:
            print("pass needs no sign-in: run `pass init <gpg-id>` once.")
    except KeyboardInterrupt:
        print("\nCancelled.")
    try:
        input("\nPress Enter to close")
    except (EOFError, KeyboardInterrupt):
        pass
    return 0


def available() -> dict:
    return {name: bool(shutil.which(BINARIES[name])) for name in PROVIDERS}


def resolve(provider: str) -> str:
    found = available()
    if provider in PROVIDERS:
        if not found[provider]:
            raise BridgeError(f"{BINARIES[provider]} is not installed", "missing")
        return provider
    for name in PROVIDERS:
        if found[name]:
            return name
    raise BridgeError("No password manager CLI found", "missing")


# ── Entry point ─────────────────────────────────────────────────────────────

def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", choices=["detect", "status", "unlock", "lock", "list",
                                            "sync", "copy", "type", "login", "_clip-hold",
                                            "pin-status", "pin-set", "pin-clear", "pin-verify"])
    parser.add_argument("--provider", default="auto")
    parser.add_argument("--id", default="")
    parser.add_argument("--field", default="password", choices=["password", "username", "totp"])
    parser.add_argument("--mode", default="password", choices=["password", "username", "login"])
    parser.add_argument("--clear", type=int, default=30)
    parser.add_argument("--token", default="")
    args = parser.parse_args(argv)

    if args.command == "_clip-hold":
        return _clip_hold(max(0, args.clear), args.token)

    if args.command == "detect":
        emit({
            "ok": True,
            "providers": available(),
            "wtype": bool(shutil.which("wtype")),
            "pinConfigured": pin_configured(),
        })
        return 0

    if args.command in ("pin-status", "pin-set", "pin-clear", "pin-verify"):
        try:
            if args.command == "pin-status":
                out = pin_status()
            elif args.command == "pin-set":
                pin = sys.stdin.readline().rstrip("\n")
                out = pin_set(pin)
                pin = ""
            elif args.command == "pin-clear":
                out = pin_clear()
            else:
                pin = sys.stdin.readline().rstrip("\n")
                out = pin_verify(pin)
                pin = ""
        except BridgeError as err:
            emit({"ok": False, "error": str(err), "code": err.code,
                  "attemptsLeft": max(0, MAX_PIN_ATTEMPTS - _read_pin_failures())})
            return 0
        out["ok"] = True
        emit(out)
        return 0

    try:
        name = resolve(args.provider)
    except BridgeError as err:
        if args.command == "status":
            emit({"ok": True, "provider": "", "state": "missing", "account": ""})
            return 0
        emit({"ok": False, "error": str(err), "code": err.code})
        return 0

    adapter = ADAPTERS[name]()
    if args.command == "login":
        return interactive_login(adapter)
    try:
        if args.command == "status":
            out = adapter.status()
        elif args.command == "unlock":
            password = sys.stdin.readline().rstrip("\n") if name == "bitwarden" else ""
            out = adapter.unlock(password)
            password = ""
        elif args.command == "lock":
            out = adapter.lock()
        elif args.command == "sync":
            out = adapter.sync()
        elif args.command == "list":
            out = adapter.list()
        elif args.command == "copy":
            if not args.id:
                raise BridgeError("No item", "empty")
            secret = adapter.secret(args.id, args.field)
            copy_to_clipboard(secret, max(0, args.clear))
            secret = ""
            out = {"field": args.field, "clear": max(0, args.clear)}
        else:  # type
            if not args.id:
                raise BridgeError("No item", "empty")
            parts: list[tuple[str, str]] = []
            if args.mode in ("username", "login"):
                parts.append(("text", adapter.secret(args.id, "username")))
            if args.mode == "login":
                parts.append(("key", "Tab"))
            if args.mode in ("password", "login"):
                parts.append(("text", adapter.secret(args.id, "password")))
            type_text(parts)
            parts.clear()
            out = {"mode": args.mode}
    except BridgeError as err:
        emit({"ok": False, "provider": name, "error": str(err), "code": err.code})
        return 0

    out.update({"ok": True, "provider": name})
    emit(out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
