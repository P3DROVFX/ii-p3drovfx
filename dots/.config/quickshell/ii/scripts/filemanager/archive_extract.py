#!/usr/bin/env python3
"""Archive extraction for the File Manager (transfer worker and automation rules).

The format comes from the file's first bytes, then from its name, so a mislabelled
archive still opens. Each format has a list of tools to try, and libarchive (called
through ctypes, in a child process) closes every list: it is already on any system
with pacman, dnf, mpv or GVfs, and reads RAR where 7-Zip was built without it (Fedora).

Everything is unpacked into a hidden folder next to the destination and moved out
only when complete: one top-level item goes straight in, several get a folder.
"""

from __future__ import annotations

import ctypes
import ctypes.util
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path
from typing import Callable

from save_target import free_path


class ExtractError(Exception):
    """Extraction failed; the message is meant for the user."""


class PasswordNeeded(Exception):
    """The archive is encrypted and no password, or a wrong one, was given."""


class Cancelled(Exception):
    pass


MAGIC = (
    (b"PK\x03\x04", "zip"), (b"PK\x05\x06", "zip"), (b"PK\x07\x08", "zip"),
    (b"7z\xbc\xaf\x27\x1c", "7z"), (b"Rar!\x1a\x07", "rar"),
    (b"\x1f\x8b", "gz"), (b"BZh", "bz2"), (b"\xfd7zXZ\x00", "xz"),
    (b"\x28\xb5\x2f\xfd", "zst"), (b"\x04\x22\x4d\x18", "lz4"),
    (b"LZIP", "lz"), (b"\x1f\x9d", "z"),
)
STREAMS = {"gz", "bz2", "xz", "zst", "lz4", "lz", "z", "lzma"}
STREAM_TOOLS = {"gz": "gzip", "bz2": "bzip2", "xz": "xz", "lzma": "xz", "zst": "zstd", "lz4": "lz4"}
ZIP_LIKE = (".zip", ".jar", ".apk", ".cbz", ".epub", ".xpi")
TAR_RE = re.compile(r"\.(tar(\.(gz|bz2|xz|zst|lz4|lzma|lz|z))?|tgz|tbz2?|txz|tzst|tlz)$", re.I)
VOLUME_RE = re.compile(r"\.\d{3}$")
# What 7-Zip, unzip, unrar, unar and libarchive print for a missing or wrong password.
PASSWORD_RE = re.compile(
    r"enter password|wrong password|incorrect password|password is incorrect|unable to get password"
    r"|requires? a password|passphrase|encrypted (file|archive|header)|encryption support", re.I)


def is_tar_name(name: str) -> bool:
    return TAR_RE.search(name) is not None


def detect(path: str) -> str | None:
    """'zip', '7z', 'rar', 'tar', a compressed stream, 'other', or None (not an archive)."""
    lower = path.lower()
    try:
        with open(path, "rb") as f:
            head = f.read(265)
    except OSError as exc:
        raise ExtractError(exc.strerror or str(exc)) from exc
    kind = next((k for magic, k in MAGIC if head.startswith(magic)), None)
    if VOLUME_RE.search(lower):
        return "other"  # 7-Zip joins the numbered parts itself
    if kind in ("zip", "7z", "rar"):
        return kind
    if head[257:262] == b"ustar":
        return "tar"
    if kind is None and lower.endswith((".lzma", ".tlz")):
        kind = "lzma"
    if kind in STREAMS:
        if is_tar_name(lower):
            return "tar"
        try:
            # A tarball saved as plain "name.gz".
            return "tar" if tarfile.is_tarfile(path) else kind
        except (OSError, EOFError, ValueError):
            return kind
    if is_tar_name(lower):
        return "tar"
    if lower.endswith(ZIP_LIKE):
        return "zip"
    if lower.endswith((".7z", ".rar", ".cbr", ".cab", ".lzh", ".lha")):
        return "other"
    return None


def first_volume(path: str) -> str:
    """The volume that opens a split archive, whichever part was picked."""
    folder, name = os.path.split(path)
    for pattern, repl in (
        (r"\.part(\d+)\.rar$", lambda m: ".part" + "1".zfill(len(m[1])) + ".rar"),
        (r"\.r\d{2}$", lambda m: ".rar"),
        (r"\.z\d{2}$", lambda m: ".zip"),
        (r"\.\d{3}$", lambda m: ".001"),
    ):
        other = re.sub(pattern, repl, name, flags=re.I)
        if other != name:
            candidate = os.path.join(folder, other)
            return candidate if os.path.isfile(candidate) else path
    return path


def base_name(path: str) -> str:
    """Folder name for an archive: "a.tar.gz", "a.7z.001" and "a.part1.rar" all give "a"."""
    name = os.path.basename(path)
    stem = VOLUME_RE.sub("", name)
    if is_tar_name(stem):
        stem = TAR_RE.sub("", stem)
    else:
        stem = os.path.splitext(stem)[0]
    stem = re.sub(r"\.part\d+$", "", stem, flags=re.I)
    return stem or name + "_extracted"


def _which(*names: str) -> str | None:
    return next((n for n in names if shutil.which(n)), None)


def _run(cmd: list[str], poll: Callable[[], bool], password: str | None = None,
         stdout=None) -> tuple[int, str]:
    """Run a tool to the end, draining its output. Raises Cancelled when poll() is true."""
    # Own session: without a terminal the tools can't stop to ask, and cancelling
    # reaches the decompressors tar starts.
    proc = subprocess.Popen(
        cmd, stdin=subprocess.PIPE, stdout=stdout or subprocess.PIPE, stderr=subprocess.PIPE,
        start_new_session=True, env={**os.environ, "LC_ALL": "C.UTF-8"})
    data: bytes | None = (password + "\n").encode() if password is not None else b""
    while True:
        try:
            out, err = proc.communicate(data, timeout=0.2)
            break
        except subprocess.TimeoutExpired:
            data = None
            if poll():
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                proc.communicate()
                raise Cancelled()
    return proc.returncode, ((err or b"") + b"\n" + (out or b"")).decode("utf-8", "replace")


def _brief(output: str, path: str) -> str:
    """The one line of a tool's output that says what went wrong."""
    lines = [ln.strip() for ln in output.replace(path, os.path.basename(path)).splitlines() if ln.strip()]
    telling = [ln for ln in lines if re.search(
        r"error|cannot|can't|unexpected|no space|denied|unsupported|invalid|corrupt|truncated|not a", ln, re.I)
        and not re.fullmatch(r"(sub items )?errors?:?( \d+)?", ln, re.I)]
    return (telling or lines or [""])[0][:300]


def _candidates(kind: str, path: str, stage: str, link_dir: str, password: str | None) -> list[tuple[str, list[str]]]:
    sevenzip = _which("7z", "7zz", "7za")
    out: list[tuple[str, list[str]]] = []
    seven = ("7z", [sevenzip, "x", "-y", "-spd", "-bd", f"-o{stage}", path]) if sevenzip else None
    if kind == "tar":
        if shutil.which("tar"):
            # macOS tarballs carry one unknown keyword per file.
            out.append(("tar", ["tar", "--warning=no-unknown-keyword", "-xf", path, "-C", stage]))
    elif kind == "zip":
        # unzip would need the password on its command line, so 7-Zip takes over there.
        if password is None and shutil.which("unzip"):
            src = path
            if re.search(r"[\[\]*?\\]", path):
                # unzip reads these as wildcards: "a[1].zip" would open "a1.zip".
                src = os.path.join(link_dir, "archive.zip")
                os.symlink(path, src)
            out.append(("unzip", ["unzip", "-q", "-o", src, "-d", stage]))
        if seven:
            out.append(seven)
    elif kind == "rar":
        if shutil.which("unrar"):
            out.append(("unrar", ["unrar", "x", "-o+", "-y", path, stage + "/"]))
        if seven:
            out.append(seven)
        if password is None and shutil.which("unar"):
            out.append(("unar", ["unar", "-q", "-f", "-D", "-o", stage, path]))
    elif seven:
        out.append(seven)
    out.append(("libarchive", [sys.executable or "python3", os.path.abspath(__file__), "--libarchive", path, stage]))
    return out


# Exit codes that mean "done, with warnings".
SOFT_OK = {"unzip": {1}, "7z": {1}, "unrar": {1}, "gzip": {2}}


def _reset(stage: str) -> None:
    _remove(stage)
    os.mkdir(stage)


def _remove(tree: str) -> None:
    """rmtree that also gets through read-only folders."""
    if not os.path.isdir(tree):
        return
    os.chmod(tree, 0o700)
    for root, dirs, _files in os.walk(tree):
        for d in dirs:
            p = os.path.join(root, d)
            if not os.path.islink(p):
                try:
                    os.chmod(p, 0o700)
                except OSError:
                    pass
    shutil.rmtree(tree, ignore_errors=True)


def _can_decrypt_rar() -> bool:
    if shutil.which("unrar"):
        return True
    tool = _which("7z", "7zz", "7za")
    if not tool:
        return False
    r = subprocess.run([tool, "i"], capture_output=True, stdin=subprocess.DEVNULL)
    return re.search(rb"\brar", r.stdout, re.I) is not None


def _tidy_names(stage: str, kind: str) -> None:
    """Names Qt can't open: legacy 8-bit encodings, and Windows '\\' separators in ZIPs."""
    for root, dirs, files in os.walk(os.fsencode(stage), topdown=False):
        for name in dirs + files:
            try:
                name.decode("utf-8")
            except UnicodeDecodeError:
                fixed = free_path(os.path.join(os.fsdecode(root), name.decode("cp1252", "replace")), set())
                os.rename(os.path.join(root, name), fixed)
    if kind != "zip":
        return
    for name in os.listdir(stage):
        if "\\" not in name:
            continue
        parts = [p for p in name.split("\\") if p not in ("", ".", "..")]
        if not parts:
            continue
        folder = os.path.join(stage, *parts[:-1])
        try:
            os.makedirs(folder, exist_ok=True)
            os.rename(os.path.join(stage, name), free_path(os.path.join(folder, parts[-1]), set()))
        except OSError:
            pass  # the odd name still opens; better than failing the extraction


def _move_out(src: str, dest: str, name: str) -> str:
    """Rename into dest under a free name, whatever the folder's own permissions."""
    target = os.path.join(dest, name)
    if not os.path.isdir(src) or os.path.islink(src):
        target = free_path(target, set())
        os.rename(src, target)
        return target
    base, i = target, 2
    while os.path.lexists(target):
        target, i = f"{base} ({i})", i + 1
    # Moving a folder rewrites its "..", which needs write permission on it.
    mode = stat.S_IMODE(os.stat(src).st_mode)
    os.chmod(src, mode | 0o700)
    os.rename(src, target)
    if mode != mode | 0o700:
        os.chmod(target, mode)
    return target


def _extract_stream(kind: str, path: str, out_file: str, poll: Callable[[], bool]) -> None:
    errors = []
    tool = STREAM_TOOLS.get(kind)
    cmds: list[tuple[str, list[str]]] = []
    if tool and shutil.which(tool):
        fmt = ["--format=lzma"] if kind == "lzma" else []
        cmds.append((tool, [tool, *fmt, "-dc", path]))
    cmds.append(("libarchive", [sys.executable or "python3", os.path.abspath(__file__), "--libarchive-raw", path]))
    for name, cmd in cmds:
        with open(out_file, "wb") as f:
            rc, output = _run(cmd, poll, stdout=f)
        if rc == 0 or rc in SOFT_OK.get(name, ()):
            return
        errors.append(_brief(output, path))
    raise ExtractError(next((e for e in errors if e), "Extraction failed"))


def extract(path: str, dest: str, password: str | None = None,
            poll: Callable[[], bool] = lambda: False) -> str:
    """Extract path into dest and return the created file or folder.

    poll() is called a few times a second; returning True cancels.
    """
    path = first_volume(os.path.abspath(os.path.expanduser(path)))
    dest = os.path.abspath(os.path.expanduser(dest))
    kind = detect(path) or "other"
    try:
        os.makedirs(dest, exist_ok=True)
        work = tempfile.mkdtemp(prefix=".fm-extract-", dir=dest)
    except OSError as exc:
        raise ExtractError(f"{exc.strerror}: {dest}") from exc
    # Inside the 0700 work folder, with ordinary permissions, since it may become the result.
    stage = os.path.join(work, "out")
    try:
        os.mkdir(stage)
        if kind in STREAMS:
            name = os.path.splitext(os.path.basename(path))[0]
            out_file = os.path.join(work, "stream")
            _extract_stream(kind, path, out_file, poll)
            return _move_out(out_file, dest, name)

        errors: list[str] = []
        for tool, cmd in _candidates(kind, path, stage, work, password):
            rc, output = _run(cmd, poll, password)
            if (rc == 0 or rc in SOFT_OK.get(tool, ())) and os.listdir(stage):
                break
            if rc == 0:
                raise ExtractError("Archive is empty")
            if PASSWORD_RE.search(output.replace(path, "")):
                if kind == "rar" and not _can_decrypt_rar():
                    raise ExtractError("Install unrar to open password-protected RAR archives")
                if kind == "7z" and not _which("7z", "7zz", "7za"):
                    raise ExtractError("Install 7zip to open password-protected 7z archives")
                raise PasswordNeeded()
            errors.append(_brief(output, path))
            _reset(stage)
        else:
            message = next((e for e in errors if e), "Extraction failed")
            if kind == "rar" and not _which("unrar", "unar"):
                message += " (installing unrar may help)"
            raise ExtractError(message)

        _tidy_names(stage, kind)
        entries = os.listdir(stage)
        if len(entries) == 1:
            return _move_out(os.path.join(stage, entries[0]), dest, entries[0])
        return _move_out(stage, dest, base_name(path))
    except OSError as exc:
        raise ExtractError(exc.strerror or str(exc)) from exc
    finally:
        _remove(work)


# ── libarchive child process ────────────────────────────────────────────────
def _libarchive(path: str, stage: str | None) -> int:
    name = ctypes.util.find_library("archive") or "libarchive.so.13"
    try:
        lib = ctypes.CDLL(name)
    except OSError:
        print("libarchive not found", file=sys.stderr)
        return 127
    import locale
    locale.setlocale(locale.LC_ALL, "")
    lib.archive_read_new.restype = ctypes.c_void_p
    lib.archive_error_string.restype = ctypes.c_char_p
    lib.archive_error_string.argtypes = [ctypes.c_void_p]
    a = ctypes.c_void_p(lib.archive_read_new())
    entry = ctypes.c_void_p()

    def fail() -> int:
        print((lib.archive_error_string(a) or b"Extraction failed").decode("utf-8", "replace"), file=sys.stderr)
        return 2

    lib.archive_read_support_filter_all(a)
    if stage is None:
        lib.archive_read_support_format_raw(a)
    else:
        lib.archive_read_support_format_all(a)
        password = sys.stdin.buffer.readline().rstrip(b"\n")
        if password:
            lib.archive_read_add_passphrase(a, password)
    if lib.archive_read_open_filename(a, os.fsencode(path), ctypes.c_size_t(65536)) < 0:
        return fail()
    if stage is None:
        if lib.archive_read_next_header(a, ctypes.byref(entry)) < -20:
            return fail()
        return 0 if lib.archive_read_data_into_fd(a, 1) in (0, 1) else fail()
    os.chdir(stage)
    # PERM | TIME | SECURE_SYMLINKS | SECURE_NODOTDOT | SECURE_NOABSOLUTEPATHS
    flags = 0x2 | 0x4 | 0x100 | 0x200 | 0x10000
    while True:
        rc = lib.archive_read_next_header(a, ctypes.byref(entry))
        if rc == 1:
            break
        # -20 is ARCHIVE_WARN; anything below is a failure.
        if rc < -20 or lib.archive_read_extract(a, entry, flags) < -20:
            return fail()
    # Applies the deferred folder permissions.
    return 0 if lib.archive_read_free(a) >= -20 else 2


def _main(argv: list[str]) -> int:
    if len(argv) == 3 and argv[0] == "--libarchive":
        return _libarchive(argv[1], argv[2])
    if len(argv) == 2 and argv[0] == "--libarchive-raw":
        return _libarchive(argv[1], None)
    if len(argv) != 2:
        print("Usage: archive_extract.py ARCHIVE DEST", file=sys.stderr)
        return 2
    try:
        print(extract(argv[0], argv[1]))
        return 0
    except PasswordNeeded:
        print("Password needed", file=sys.stderr)
        return 3
    except ExtractError as exc:
        print(exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(_main(sys.argv[1:]))
