#!/usr/bin/env python3
"""One-shot GVFS network mount/unmount helper for Samba (smb://) and SFTP (sftp://).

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
    host = rest.split("/", 1)[0].split("@")[-1].split(":")[0].lower()
    for name in os.listdir(gvfs_dir):
        low = name.lower()
        if scheme == "smb" and low.startswith("smb-share:") and host and host in low:
            return os.path.join(gvfs_dir, name)
        if scheme == "sftp" and low.startswith("sftp:") and host and host in low:
            return os.path.join(gvfs_dir, name)
    return ""


def mount_uri(uri: str, username: str, domain: str, password: str, anonymous: bool, timeout: float = 20.0):
    if not (uri.startswith("smb://") or uri.startswith("sftp://")):
        return {"ok": False, "error": "Only smb:// and sftp:// URIs are supported"}

    # Already mounted?
    existing = find_gvfs_mount(uri)
    if existing:
        return {"ok": True, "mount": existing, "uri": uri, "alreadyMounted": True}

    args = ["gio", "mount"]
    if anonymous:
        args.append("-a")
    args.append(uri)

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
    mnt = find_gvfs_mount(uri)
    if mnt and uri.startswith("sftp://"):
        android_storage = os.path.join(mnt, "storage", "emulated", "0")
        if os.path.isdir(android_storage):
            mnt = android_storage
    if rc == 0 or mnt:
        return {"ok": True, "mount": mnt, "uri": uri}
    err = all_out.strip().splitlines()[-1] if all_out.strip() else f"gio mount failed (code {rc})"
    return {"ok": False, "error": err}


def unmount_uri(target: str):
    if not target:
        return {"ok": False, "error": "No mount target specified"}
    res = subprocess.run(["gio", "mount", "-u", target], capture_output=True, text=True, timeout=10)
    if res.returncode == 0:
        return {"ok": True}
    err = (res.stderr or res.stdout or "").strip() or f"Unmount failed (code {res.returncode})"
    return {"ok": False, "error": err}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--action", choices=["mount", "unmount"], required=True)
    p.add_argument("--uri", default="")
    p.add_argument("--username", default="")
    p.add_argument("--domain", default="")
    p.add_argument("--password", default="")
    p.add_argument("--anonymous", action="store_true")
    args = p.parse_args()

    if args.action == "mount":
        res = mount_uri(args.uri.strip(), args.username, args.domain, args.password, args.anonymous)
    else:
        res = unmount_uri(args.uri.strip())
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
