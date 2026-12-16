#!/usr/bin/env python3
"""One-shot GVFS network mount/unmount helper for Samba (smb://), SFTP (sftp://), and FTP/FTPS (ftp://, ftps://, ftpis://).

Exits immediately after completing (0 idle processes).
Outputs single-line JSON: {"ok": bool, "mount": str, "uri": str, "error": str}
"""
import argparse
import json
import os
import pty
import select
import subprocess
import time
from urllib.parse import quote, unquote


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
    scheme = uri.split("://", 1)[0].lower()
    rest = uri.split("://", 1)[1] if "://" in uri else ""
    authority = rest.split("/", 1)[0]
    hostport = authority.split("@")[-1]
    host = hostport.split(":")[0].lower()
    port = hostport.split(":")[1] if ":" in hostport else ""
    smb_share = ""
    smb_subpath = ""
    if scheme == "smb":
        _h, raw_share, smb_subpath = _parse_smb_uri(uri)
        smb_share = raw_share.lower()
    fallback = ""
    for name in os.listdir(gvfs_dir):
        low = name.lower()
        matched = False
        if scheme == "smb" and low.startswith("smb-share:") and host:
            meta = low.split(":", 1)[1]
            tokens = dict(
                item.split("=", 1) for item in meta.split(",") if "=" in item
            )
            srv = unquote(tokens.get("server", "")).lower()
            shr = unquote(tokens.get("share", "")).lower()
            if (srv == host or (not srv and host in low)) and (not smb_share or shr == smb_share):
                matched = True
        elif scheme == "sftp" and low.startswith("sftp:") and host and host in low:
            matched = True
        elif scheme in ("ftp", "ftps", "ftpis") and host and host in low:
            if low.startswith(f"{scheme}:") or (scheme == "ftps" and low.startswith("ftpis:")):
                matched = True
        if matched:
            candidate = os.path.join(gvfs_dir, name)
            if scheme == "smb" and smb_subpath:
                sub_candidate = os.path.join(candidate, smb_subpath)
                if os.path.isdir(sub_candidate):
                    candidate = sub_candidate
            if port and f"port={port}" in low:
                return candidate
            if not fallback:
                fallback = candidate
    return fallback


def mount_uri(uri: str, username: str, domain: str, password: str, anonymous: bool, timeout: float = 20.0):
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
                low = buf.lower()
                if ("user [" in low or "username:" in low or "user:" in low) and not sent_user:
                    os.write(master_fd, ((username or "") + "\n").encode())
                    sent_user = True
                    buf = ""
                elif ("domain [" in low or "domain:" in low) and not sent_domain:
                    os.write(master_fd, ((domain or "") + "\n").encode())
                    sent_domain = True
                    buf = ""
                elif ("password" in low or "passphrase" in low) and not sent_pass:
                    os.write(master_fd, ((password or "") + "\n").encode())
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
            proc.kill()
            proc.wait(timeout=2)
            return {"ok": False, "error": "Connection timed out"}
    finally:
        try:
            os.close(master_fd)
        except OSError:
            pass

    rc = proc.returncode
    mnt = find_gvfs_mount(target_uri) or (find_gvfs_mount(uri) if target_uri != uri else "")
    if mnt and low_uri.startswith("sftp://"):
        android_storage = os.path.join(mnt, "storage", "emulated", "0")
        if os.path.isdir(android_storage):
            mnt = android_storage
    if rc == 0 or mnt:
        return {"ok": True, "mount": mnt, "uri": uri}
    err = all_out.strip().splitlines()[-1] if all_out.strip() else f"gio mount failed (code {rc})"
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
    args = p.parse_args()

    if args.action == "mount":
        res = mount_uri(args.uri.strip(), args.username, args.domain, args.password, args.anonymous)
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
