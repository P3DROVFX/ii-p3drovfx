#!/usr/bin/env python3
"""One-shot GVFS network mount/unmount helper for Samba (smb://), SFTP (sftp://), and FTP/FTPS (ftp://, ftps://, ftpis://).

Exits immediately after completing (0 idle processes).
Outputs single-line JSON: {"ok": bool, "mount": str, "uri": str, "error": str}
"""
import argparse
import errno
import json
import os
import pty
import select
import socket
import subprocess
import time
from urllib.parse import quote, unquote, urlsplit


SUPPORTED_SCHEMES = ("smb://", "sftp://", "ftp://", "ftps://", "ftpis://")

GVFS_MOUNT_FILES = {
    "smb": ("smb.mount",),
    "sftp": ("sftp.mount",),
    "ftp": ("ftp.mount",),
    "ftps": ("ftps.mount", "ftpis.mount"),
    "ftpis": ("ftpis.mount", "ftps.mount"),
}


def _gvfs_mount_dirs() -> list[str]:
    dirs: list[str] = []
    xdg_data = os.environ.get("XDG_DATA_DIRS", "")
    candidates = [os.path.join(d, "gvfs", "mounts") for d in xdg_data.split(":") if d]
    candidates.extend(["/usr/share/gvfs/mounts", "/usr/local/share/gvfs/mounts"])
    seen: set[str] = set()
    for path in candidates:
        norm = os.path.normpath(path)
        if norm not in seen and os.path.isdir(norm):
            seen.add(norm)
            dirs.append(norm)
    return dirs


def _has_gvfs_backend(scheme: str) -> bool | None:
    """Return True/False if GVFS mounts dir is present, or None if unknown."""
    expected = GVFS_MOUNT_FILES.get(scheme.lower())
    if not expected:
        return None
    dirs = _gvfs_mount_dirs()
    if not dirs:
        return None
    for d in dirs:
        for fn in expected:
            if os.path.isfile(os.path.join(d, fn)):
                return True
    return False


def _missing_backend_message(scheme: str) -> str:
    s = scheme.lower()
    if s == "smb":
        return (
            "GVFS Samba backend (gvfs-smb) is not installed. "
            "Install gvfs-smb (Arch/Fedora) or gvfs-backends (Debian/Ubuntu) and retry."
        )
    if s == "sftp":
        return (
            "GVFS SFTP backend is not installed. "
            "Install gvfs (Arch/Fedora) or gvfs-backends (Debian/Ubuntu) and retry."
        )
    return (
        f"GVFS {s.upper()} backend is not installed. "
        "Install gvfs (Arch/Fedora) or gvfs-backends (Debian/Ubuntu) and retry."
    )


def _parse_smb_uri(uri: str) -> tuple[str, str, str]:
    """Return (host, share, subpath) for an smb:// URI."""
    rest = uri.split("://", 1)[1] if "://" in uri else uri
    authority, _sep, tail = rest.partition("/")
    hostport = authority.split("@")[-1]
    if hostport.startswith("[") and "]" in hostport:
        host = hostport[1:hostport.index("]")]
    else:
        host = hostport.split(":")[0]
    parts = [p for p in tail.split("/") if p]
    share = unquote(parts[0]) if parts else ""
    subpath = "/".join(unquote(p) for p in parts[1:]) if len(parts) > 1 else ""
    return host.strip(), share.strip(), subpath


def _list_smb_shares(host: str, username: str, domain: str, password: str, anonymous: bool) -> list[str]:
    """Best-effort discovery of non-hidden SMB shares on host."""
    if not host:
        return []
    shares: list[str] = []
    seen: set[str] = set()

    def _add(name: str) -> None:
        clean = name.strip().strip("/")
        if not clean or clean.endswith("$"):
            return
        key = clean.lower()
        if key not in seen:
            seen.add(key)
            shares.append(clean)

    # 1. Prefer smbclient -g -L //host when available (supports explicit credentials without PTY).
    try:
        cmd = ["smbclient", "-g", "-L", f"//{host}"]
        if anonymous or not username:
            cmd.append("-N")
        else:
            cred = f"{username}%{password}" if password else username
            cmd.extend(["-U", cred])
            if domain:
                cmd.extend(["-W", domain])
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=5)
        for line in (res.stdout or "").splitlines():
            parts = line.split("|")
            if len(parts) >= 2 and parts[0].strip().lower() == "disk":
                _add(parts[1])
        if shares:
            return shares
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        pass

    # 2. Fallback: gio list smb://host/ (works when gvfsd-smb-browse can browse anonymously or cached).
    try:
        res = subprocess.run(["gio", "list", f"smb://{host}/"], capture_output=True, text=True, timeout=5)
        if res.returncode == 0:
            for line in (res.stdout or "").splitlines():
                _add(line)
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        pass

    return shares


def _inject_username(uri: str, username: str, anonymous: bool) -> str:
    """Embed username into FTP/SFTP URI authority when not already present."""
    if anonymous or not username or "://" not in uri:
        return uri
    scheme, rest = uri.split("://", 1)
    scheme_low = scheme.lower()
    if scheme_low not in ("ftp", "ftps", "ftpis", "sftp"):
        return uri
    authority, sep, tail = rest.partition("/")
    if "@" in authority or not authority:
        return uri
    encoded_user = quote(username, safe="")
    return f"{scheme}://{encoded_user}@{authority}{sep}{tail}"


def find_gvfs_mount(uri: str) -> str:
    """Resolve the local /run/user/$UID/gvfs/... path for a mounted GIO URI."""
    try:
        out = subprocess.check_output(
            ["gio", "info", "-a", "standard::*", uri],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        )
        for line in out.splitlines():
            line = line.strip()
            if line.startswith("local path:"):
                p = line.split(":", 1)[1].strip()
                if p and os.path.isdir(p):
                    return p
    except Exception:
        pass

    gvfs_dir = f"/run/user/{os.getuid()}/gvfs"
    if not os.path.isdir(gvfs_dir):
        return ""
    scheme, host, port, user, path = _split_uri(uri)
    if not host:
        return ""
    smb_share = smb_subpath = ""
    if scheme == "smb":
        _h, raw_share, smb_subpath = _parse_smb_uri(uri)
        smb_share = raw_share.lower()
    kinds = {"smb": ("smb-share",), "ftps": ("ftps", "ftpis"), "ftpis": ("ftpis", "ftps")}.get(scheme, (scheme,))
    fallback = ""
    for name in sorted(os.listdir(gvfs_dir)):
        kind, _sep, meta = name.partition(":")
        if kind.lower() not in kinds:
            continue
        tokens = {k.lower(): unquote(v) for k, v in (i.split("=", 1) for i in meta.split(",") if "=" in i)}
        # The whole name: 192.168.0.1 must not find the mount of 192.168.0.10.
        if tokens.get("server" if scheme == "smb" else "host", "").strip("[]").lower() != host:
            continue
        if scheme == "smb" and smb_share and tokens.get("share", "").lower() != smb_share:
            continue
        if user and tokens.get("user", user).lower() != user.lower():
            continue
        has_port = tokens.get("port", "")
        if has_port and has_port != (port or DEFAULT_PORTS.get(scheme, "")):
            continue
        candidate = os.path.join(gvfs_dir, name)
        sub = smb_subpath if scheme == "smb" else path
        if sub and os.path.isdir(os.path.join(candidate, sub)):
            candidate = os.path.join(candidate, sub)
        if (port or "") == has_port:
            return candidate
        fallback = fallback or candidate
    return fallback


DEFAULT_PORTS = {"smb": "445", "sftp": "22", "ftp": "21", "ftps": "21", "ftpis": "990"}


def _split_uri(uri: str) -> tuple[str, str, str, str, str]:
    """(scheme, host, port, user, path) of a server address."""
    parts = urlsplit(uri)
    try:
        port = str(parts.port or "")
    except ValueError:
        port = ""
    user = unquote(parts.username or "")
    return parts.scheme.lower(), (parts.hostname or "").lower(), port, user, unquote(parts.path).strip("/")


def _unreachable(uri: str, wait: float = 4.0) -> str:
    """Why the server does not answer, or "". GVFS alone waits up to minutes to say it."""
    scheme, host, port, _user, _path = _split_uri(uri)
    ports = [port] if port else ["445", "139"] if scheme == "smb" else [DEFAULT_PORTS[scheme]]
    try:
        found = socket.getaddrinfo(host, int(ports[0]), type=socket.SOCK_STREAM)
    except (OSError, UnicodeError):
        return ""  # an alias of ~/.ssh/config or a Windows name: only GVFS knows
    addresses = list(dict.fromkeys(f[4][0] for f in found))[:4]
    refused = False
    socks = []
    try:
        for address in addresses:
            for p in ports:
                sock = socket.socket(socket.AF_INET6 if ":" in address else socket.AF_INET)
                sock.setblocking(False)
                code = sock.connect_ex((address, int(p)))
                if code in (0, errno.EINPROGRESS):
                    socks.append(sock)
                else:
                    sock.close()
        deadline = time.monotonic() + wait
        while socks and time.monotonic() < deadline:
            _r, ready, _x = select.select([], socks, [], max(0.0, deadline - time.monotonic()))
            for sock in ready:
                code = sock.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR)
                if code == 0:
                    return ""
                refused = refused or code == errno.ECONNREFUSED
                socks.remove(sock)
                sock.close()
    finally:
        for sock in socks:
            sock.close()
    if refused:
        return f"{host} refused the connection: is the {scheme.upper()} service running on port {ports[0]}?"
    return f"{host} does not answer. Check the address and that the server is on."


def _mount_gio(target_uri: str, username: str, domain: str, password: str, anonymous: bool, timeout: float, save: bool = False) -> dict | None:
    """Mounts through GIO itself: no terminal prompts to guess at. None without PyGObject.

    GVFS looks in the keyring before it asks, so a saved password needs no question; `save`
    keeps the one typed here there, for the next time.
    """
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
    except (ImportError, ValueError):
        return None
    gfile = Gio.File.new_for_uri(target_uri)
    op = Gio.MountOperation()
    loop = GLib.MainLoop()
    cancel = Gio.Cancellable()
    state = {"asked": 0, "needs": False, "error": None, "timed_out": False}

    def on_password(op, _message, default_user, default_domain, flags):
        state["asked"] += 1
        need = Gio.AskPasswordFlags
        # Asked again: it was wrong. Nothing to answer with: the person has to type it.
        if state["asked"] > 1 or (flags & need.NEED_PASSWORD and not password and not anonymous):
            state["needs"] = True
            op.reply(Gio.MountOperationResult.ABORTED)
            return
        if anonymous and flags & need.ANONYMOUS_SUPPORTED:
            op.set_anonymous(True)
        else:
            if flags & need.NEED_USERNAME:
                op.set_username(username or default_user or "")
            if flags & need.NEED_DOMAIN:
                op.set_domain(domain or default_domain or "")
            op.set_password(password)
            if save and password and flags & need.SAVING_SUPPORTED:
                op.set_password_save(Gio.PasswordSave.PERMANENTLY)
        op.reply(Gio.MountOperationResult.HANDLED)

    def on_question(op, _message, _choices):
        # A host key or a certificate seen for the first time. As before, it is taken.
        op.set_choice(0)
        op.reply(Gio.MountOperationResult.HANDLED)

    def on_done(source, result):
        try:
            source.mount_enclosing_volume_finish(result)
        except GLib.Error as exc:
            if not exc.matches(Gio.io_error_quark(), Gio.IOErrorEnum.ALREADY_MOUNTED):
                state["error"] = exc
        loop.quit()

    def on_timeout():
        state["timed_out"] = True
        cancel.cancel()
        loop.quit()
        return GLib.SOURCE_REMOVE

    op.connect("ask-password", on_password)
    op.connect("ask-question", on_question)
    GLib.timeout_add(int(timeout * 1000), on_timeout)
    gfile.mount_enclosing_volume(Gio.MountMountFlags.NONE, op, cancel, on_done)
    loop.run()
    if state["timed_out"]:
        return {"ok": False, "error": "Connection timed out"}
    if state["needs"]:
        wrong = state["asked"] > 1 and password
        return {"ok": False, "needsPassword": True, "error": "Wrong user or password" if wrong else "This server asks for a password"}
    if state["error"] is not None:
        return {"ok": False, "error": state["error"].message}
    return {"ok": True}


def _mount_terminal(target_uri: str, username: str, domain: str, password: str, anonymous: bool, timeout: float) -> dict:
    """The same through `gio mount`, answering its prompts, where PyGObject is not installed."""
    args = ["gio", "mount"]
    if anonymous:
        args.append("-a")
    args.append(target_uri)

    master_fd, slave_fd = pty.openpty()
    try:
        proc = subprocess.Popen(
            args,
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            close_fds=True,
        )
    except FileNotFoundError:
        os.close(master_fd)
        os.close(slave_fd)
        return {"ok": False, "error": "gio is not installed"}

    os.close(slave_fd)
    buf = ""
    all_out = ""
    deadline = time.monotonic() + timeout
    sent_user = False
    sent_domain = False
    sent_pass = False
    needs_pass = False

    try:
        while time.monotonic() < deadline:
            r, _, _ = select.select([master_fd], [], [], 0.2)
            if r:
                try:
                    chunk = os.read(master_fd, 4096).decode("utf-8", errors="replace")
                except OSError:
                    break
                if not chunk:
                    break
                buf += chunk
                all_out += chunk
                # Only a line that waits for an answer: "Password required for share…" comes before
                # the question about the user, and was answered as if it were one.
                low = buf.rsplit("\n", 1)[-1].lower()
                if not low.rstrip().endswith((":", "]", "?", ")")):
                    continue
                if "user" in low and not sent_user:
                    os.write(master_fd, ((username or "") + "\n").encode())
                    sent_user = True
                    buf = ""
                elif "domain" in low and not sent_domain:
                    os.write(master_fd, ((domain or "") + "\n").encode())
                    sent_domain = True
                    buf = ""
                elif "password" in low or "passphrase" in low:
                    if sent_pass or not password:
                        needs_pass = True
                        break
                    os.write(master_fd, (password + "\n").encode())
                    sent_pass = True
                    buf = ""
                elif "(yes/no" in low or "continue connecting" in low:
                    os.write(master_fd, b"yes\n")
                    buf = ""
                elif "continue anyway" in low or "(y/n" in low or "[y/n]" in low:
                    os.write(master_fd, b"y\n")
                    buf = ""
            if proc.poll() is not None:
                break

        if proc.poll() is None:
            try:
                proc.wait(timeout=0 if needs_pass else max(0.0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2)
                if not needs_pass:
                    return {"ok": False, "error": "Connection timed out"}
    finally:
        try:
            os.close(master_fd)
        except OSError:
            pass

    if needs_pass:
        return {"ok": False, "needsPassword": True, "error": "Wrong user or password" if sent_pass else "This server asks for a password"}
    if proc.returncode == 0:
        return {"ok": True}
    said = all_out.strip().splitlines()
    return {"ok": False, "error": said[-1] if said else f"gio mount failed (code {proc.returncode})"}


def mount_uri(uri: str, username: str, domain: str, password: str, anonymous: bool, timeout: float = 20.0, save: bool = False):
    low_uri = uri.lower()
    if not any(low_uri.startswith(s) for s in SUPPORTED_SCHEMES):
        return {"ok": False, "error": "Only smb://, sftp://, ftp://, and ftps:// URIs are supported"}

    scheme = low_uri.split("://", 1)[0]
    if _has_gvfs_backend(scheme) is False:
        return {"ok": False, "error": _missing_backend_message(scheme)}

    if scheme == "smb":
        host, share, _subpath = _parse_smb_uri(uri)
        if not host:
            return {"ok": False, "error": "Enter a Samba server address (e.g. smb://192.168.1.10/share)."}
        if not share:
            shares = _list_smb_shares(host, username, domain, password, anonymous)
            msg = (
                f"Select a share on {host} below or include /sharename in the address."
                if shares
                else f"Samba requires a share name (e.g. smb://{host}/share)."
            )
            return {"ok": False, "needsShare": True, "shares": shares, "error": msg}

    target_uri = _inject_username(uri, username, anonymous)

    # Already mounted?
    existing = find_gvfs_mount(target_uri) or (find_gvfs_mount(uri) if target_uri != uri else "")
    if existing:
        return {"ok": True, "mount": existing, "uri": uri, "alreadyMounted": True}

    down = _unreachable(target_uri)
    if down:
        return {"ok": False, "error": down}

    done = _mount_gio(target_uri, username, domain, password, anonymous, timeout, save)
    if done is None:
        done = _mount_terminal(target_uri, username, domain, password, anonymous, timeout)

    mnt = find_gvfs_mount(target_uri) or (find_gvfs_mount(uri) if target_uri != uri else "")
    if mnt and low_uri.startswith("sftp://"):
        android_storage = os.path.join(mnt, "storage", "emulated", "0")
        if os.path.isdir(android_storage):
            mnt = android_storage
    if mnt:
        return {"ok": True, "mount": mnt, "uri": uri}
    if done["ok"]:
        return {"ok": False, "error": "Connected, but the folder did not show up. Is gvfs-fuse installed?"}
    if done.get("needsPassword"):
        return done
    err = done["error"]
    err_low = err.lower()
    if (
        "location is not mountable" in err_low
        or "doesn't implement mount" in err_low
        or "doesn\u2019t implement mount" in err_low
        or "operation not supported" in err_low
    ) and _has_gvfs_backend(scheme) is not True:
        err = _missing_backend_message(scheme)
    return {"ok": False, "error": err}


def unmount_uri(target: str):
    if not target:
        return {"ok": False, "error": "No mount target specified"}
    res = subprocess.run(["gio", "mount", "-u", target], capture_output=True, text=True, timeout=10)
    if res.returncode == 0:
        return {"ok": True}
    err = (res.stderr or res.stdout or "").strip() or f"Unmount failed (code {res.returncode})"
    return {"ok": False, "error": err}


def _rclone_mounts() -> dict:
    """Return {remote_name: mount_point} for all currently active fuse.rclone mounts."""
    mounts = {}
    try:
        with open("/proc/mounts", "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) < 3:
                    continue
                src, target, fstype = parts[0], parts[1], parts[2]
                if fstype == "fuse.rclone" or fstype == "rclone":
                    remote = src.split(":", 1)[0].strip()
                    if remote:
                        mounts[remote] = target.replace("\\040", " ")
    except OSError:
        pass
    return mounts


def list_rclone():
    """List configured rclone remotes, their types, and whether they are mounted."""
    installed = False
    version = ""
    remotes = []
    try:
        ver = subprocess.run(["rclone", "version"], capture_output=True, text=True, timeout=5)
        if ver.returncode == 0:
            installed = True
            lines = (ver.stdout or "").strip().splitlines()
            version = lines[0] if lines else "rclone"
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        return {"ok": True, "installed": False, "version": "", "remotes": []}

    active = _rclone_mounts()
    try:
        res = subprocess.run(["rclone", "listremotes", "--long"], capture_output=True, text=True, timeout=8)
        if res.returncode == 0:
            for raw in (res.stdout or "").splitlines():
                line = raw.strip()
                if not line or ":" not in line:
                    continue
                name, rest = line.split(":", 1)
                name = name.strip()
                rtype = rest.strip()
                if not name:
                    continue
                mount_path = active.get(name, "")
                is_ii_gdrive = (name == "ii-gdrive")
                label = "Google Drive" if is_ii_gdrive else name
                remotes.append({
                    "name": name,
                    "label": label,
                    "type": rtype or "cloud",
                    "mounted": bool(mount_path),
                    "mount": mount_path,
                    "isShellDrive": is_ii_gdrive,
                })
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        pass

    return {"ok": True, "installed": installed, "version": version, "remotes": remotes}


def mount_rclone(remote: str, timeout: float = 15.0):
    remote = remote.strip().rstrip(":")
    if not remote:
        return {"ok": False, "error": "No rclone remote specified"}
    active = _rclone_mounts()
    if remote in active:
        return {"ok": True, "mount": active[remote], "remote": remote}

    base_dir = f"/run/user/{os.getuid()}/ii-rclone"
    mount_dir = os.path.join(base_dir, remote)
    try:
        os.makedirs(mount_dir, exist_ok=True)
    except OSError as exc:
        return {"ok": False, "error": f"Cannot create mount directory: {exc}"}

    try:
        res = subprocess.run(
            [
                "rclone", "mount", f"{remote}:", mount_dir,
                "--vfs-cache-mode", "writes",
                "--dir-cache-time", "30s",
                "--daemon",
                "--daemon-wait", "10s",
            ],
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except FileNotFoundError:
        return {"ok": False, "error": "rclone is not installed"}
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": "rclone mount timed out"}
    except OSError as exc:
        return {"ok": False, "error": str(exc)}

    if res.returncode == 0:
        # Verify mount appeared in /proc/mounts
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline:
            if remote in _rclone_mounts():
                return {"ok": True, "mount": mount_dir, "remote": remote}
            time.sleep(0.15)
        return {"ok": True, "mount": mount_dir, "remote": remote}

    err = (res.stderr or res.stdout or "").strip() or f"rclone mount failed (code {res.returncode})"
    return {"ok": False, "error": err.splitlines()[-1]}


def unmount_rclone(target: str):
    target = target.strip()
    if not target:
        return {"ok": False, "error": "No mount target specified"}
    for cmd in (["fusermount3", "-u", target], ["fusermount", "-u", target], ["umount", target]):
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            if res.returncode == 0:
                return {"ok": True}
        except FileNotFoundError:
            continue
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
    return {"ok": False, "error": "Failed to unmount rclone remote"}


def main():
    p = argparse.ArgumentParser()
    p.add_argument(
        "--action",
        choices=["mount", "unmount", "list-rclone", "mount-rclone", "unmount-rclone"],
        required=True,
    )
    p.add_argument("--uri", default="")
    p.add_argument("--username", default="")
    p.add_argument("--domain", default="")
    p.add_argument("--password", default="")
    p.add_argument("--anonymous", action="store_true")
    p.add_argument("--save-password", action="store_true")
    args = p.parse_args()

    if args.action == "mount":
        res = mount_uri(args.uri.strip(), args.username, args.domain, args.password, args.anonymous, save=args.save_password)
    elif args.action == "unmount":
        res = unmount_uri(args.uri.strip())
    elif args.action == "list-rclone":
        res = list_rclone()
    elif args.action == "mount-rclone":
        res = mount_rclone(args.uri.strip())
    else:
        res = unmount_rclone(args.uri.strip())
    print(json.dumps(res, ensure_ascii=False))

if __name__ == "__main__":
    main()
