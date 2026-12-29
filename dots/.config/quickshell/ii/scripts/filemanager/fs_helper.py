#!/usr/bin/env python3
"""Python 3 stdlib fallback filesystem helper for the standalone ii File Manager app.

Implements the exact same CLI and JSON contract as `fs_helper.cpp` so
`FileManagerService.qml` falls back transparently whenever the native C++ binary
is missing, incompatible with the host distro ABI, or fails.
"""

from __future__ import annotations

import argparse
import json
import os
import pwd
import shutil
import stat
import struct
import subprocess
import sys
import time
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path

MD_EXTS = {"md", "mdx"}
ROM_EXTS = {"nsp", "xci", "rvz", "gcm", "chd", "cso", "gba", "gb", "gbc", "sfc", "smc", "z64", "nds"}
VEC_EXTS = {"svg", "eps", "ai"}
FNT_EXTS = {"ttf", "otf", "woff", "woff2"}
MDL_EXTS = {"obj", "glb", "gltf", "fbx", "stl", "dae", "3ds", "3mf"}
EBK_EXTS = {"epub", "mobi", "azw3", "cbz", "cbr"}
DB_EXTS = {"db", "sqlite", "sqlite3", "sqlitedb", "mdb"}
KEY_EXTS = {"pem", "key", "pub", "crt", "cer", "p12", "gpg", "asc"}
SUB_EXTS = {"srt", "vtt", "ass", "ssa", "sub"}
COD_NAMES = {
    "dockerfile", "docker-compose.yml", "makefile", "cmakelists.txt",
    "package.json", "build.gradle.kts", ".gitignore", "nginx.conf", "tailwind.config.js",
}
IMG_EXTS = {
    "jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif", "avif",
    "raw", "cr3", "nef", "arw", "dng", "tiff", "tif", "ico",
}
VID_EXTS = {"mp4", "mov", "mkv", "webm", "avi", "m4v", "flv", "wmv", "ogv", "3gp"}
AUD_EXTS = {"mp3", "flac", "wav", "ogg", "m4a", "opus", "aac", "wma", "aiff"}
DOC_EXTS = {"docx", "odt", "doc", "rtf"}
SHT_EXTS = {"xlsx", "ods", "csv", "tsv", "xls"}
SLD_EXTS = {"pptx", "odp", "ppt"}
COD_EXTS = {
    "ts", "tsx", "js", "jsx", "mjs", "cjs", "json", "py", "pyw", "ipynb", "rs", "qml", "sh", "bash", "zsh", "fish",
    "css", "scss", "sass", "html", "htm", "xml", "yaml", "yml", "toml", "conf", "ini", "lua", "c", "cc",
    "cpp", "cxx", "h", "hpp", "go", "java", "kt", "kts", "swift", "rb", "php", "cs", "dart", "sql", "r", "zig",
    "hs", "ex", "exs", "erl", "scala", "vue", "svelte", "astro", "jl", "pl", "f90", "nim", "ml", "clj", "sol",
    "wat", "wasm", "graphql", "gql", "tf", "tex", "cmake", "nix",
}
ARC_EXTS = {
    "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst", "lz4",
    "tbz", "tbz2", "txz", "tzst", "tlz", "lzma", "lz", "z", "cab", "lzh", "lha",
}
APP_EXTS = {"deb", "exe", "appimage", "flatpak", "desktop", "apk", "rpm", "msi", "dmg", "pkg"}
DES_EXTS = {"fig", "sketch", "psd", "blend", "kra", "xcf", "indd", "afdesign", "afphoto"}
ISO_EXTS = {"iso", "img", "qcow2", "vdi", "vmdk"}
REAL_FS = {
    "ext4", "ext3", "ext2", "btrfs", "bcachefs", "xfs", "zfs", "jfs", "reiserfs", "nilfs2", "ufs",
    "ntfs", "ntfs3", "ntfs-3g", "fuseblk", "fuse.ntfs", "fuse.ntfs-3g",
    "vfat", "exfat", "fuse.exfat", "fat32", "fat", "msdos", "f2fs",
    "iso9660", "udf", "hfsplus", "hfs", "apfs", "fuse.apfs", "fuse.hfsplus",
    "cifs", "smb3", "smb", "smbfs", "nfs", "nfs4", "9p", "virtiofs",
    "fuse.sshfs", "fuse.rclone", "fuse.gvfsd-fuse",
    "fuse.mergerfs", "fuse.gocryptfs", "fuse.cryfs", "fuse.encfs", "fuse.veracrypt",
    "fuse.davfs", "fuse.curlftpfs", "fuse.mtpfs", "fuse.simple-mtpfs", "fuse.jmtpfs", "fuse.ifuse",
}


def emit(obj: dict, rc: int = 0) -> int:
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    return rc


def expand_path(raw: str) -> str:
    p = (raw or "").strip()
    if p.startswith("file://"):
        p = urllib.parse.unquote(p[7:])
    if not p:
        return str(Path.home())
    p = os.path.expanduser(p)
    if len(p) > 1:
        p = p.rstrip("/")
    return p


def ext_of(name: str) -> str:
    dot = name.rfind(".")
    if dot <= 0 or dot + 1 >= len(name):
        return ""
    return name[dot + 1:]


def kind_from_name(name: str, is_dir: bool) -> str:
    if is_dir:
        return "folder"
    low = name.lower()
    e = ext_of(name).lower()
    if e in MD_EXTS:
        return "markdown"
    if e in ROM_EXTS:
        return "rom"
    if e in VEC_EXTS:
        return "vector"
    if e in FNT_EXTS:
        return "font"
    if e in MDL_EXTS:
        return "model"
    if e in EBK_EXTS:
        return "ebook"
    if e == "ics":
        return "calendar"
    if e == "vcf":
        return "contact"
    if e in DB_EXTS:
        return "database"
    if e == "log":
        return "log"
    if e in KEY_EXTS:
        return "key"
    if e in SUB_EXTS:
        return "subtitle"
    if low in COD_NAMES or e in COD_EXTS:
        return "code"
    if e in IMG_EXTS:
        return "image"
    if e in VID_EXTS:
        return "video"
    if e in AUD_EXTS:
        return "audio"
    if e == "pdf":
        return "pdf"
    if e in DOC_EXTS:
        return "doc"
    if e in SHT_EXTS:
        return "sheet"
    if e in SLD_EXTS:
        return "slides"
    if e in ARC_EXTS:
        return "archive"
    if e in APP_EXTS:
        return "app"
    if e in DES_EXTS:
        return "design"
    if e in ISO_EXTS:
        return "iso"
    return "text"


def peek_folder(dir_path: str, show_hidden: bool) -> tuple[int, list[str]]:
    count = 0
    previews: list[str] = []
    scanned = 0
    try:
        with os.scandir(dir_path) as it:
            for entry in it:
                name = entry.name
                if not show_hidden and name.startswith("."):
                    continue
                count += 1
                if len(previews) < 2 and scanned < 64:
                    if kind_from_name(name, False) == "image":
                        previews.append(entry.path)
                scanned += 1
                if scanned >= 512:
                    break
    except OSError:
        pass
    return count, previews


def serialize_item(full_path: str, name: str, lst: os.stat_result, st: os.stat_result,
                   is_dir: bool, is_symlink: bool, show_hidden: bool, do_peek: bool) -> dict:
    item = {
        "path": full_path,
        "name": name,
        "isDir": is_dir,
        "isSymlink": is_symlink,
        "hidden": name.startswith("."),
        "size": 0 if is_dir else int(st.st_size),
        "mtime": int((lst.st_mtime if is_symlink else st.st_mtime) * 1000),
        "kind": kind_from_name(name, is_dir),
        "ext": "" if is_dir else ext_of(name).upper(),
    }
    if is_dir:
        c, prev = peek_folder(full_path, show_hidden) if do_peek else (-1, [])
        item["childCount"] = c
        item["previews"] = prev
    return item


def read_image_dimensions(path: str) -> tuple[int, int] | None:
    try:
        with open(path, "rb") as f:
            hdr = f.read(32)
            if len(hdr) < 10:
                return None
            if hdr[:4] == b"\x89PNG" and len(hdr) >= 24:
                return struct.unpack(">II", hdr[16:24])
            if hdr[:3] == b"GIF":
                return struct.unpack("<HH", hdr[6:10])
            if hdr[:2] == b"BM" and len(hdr) >= 26:
                w, h = struct.unpack("<ii", hdr[18:26])
                return (w, abs(h)) if w > 0 and h != 0 else None
            if hdr[:4] == b"RIFF" and hdr[8:12] == b"WEBP" and len(hdr) >= 30:
                chunk = hdr[12:16]
                if chunk == b"VP8 ":
                    w, h = struct.unpack("<HH", hdr[26:30])
                    return (w & 0x3FFF, h & 0x3FFF)
                if chunk == b"VP8L":
                    b = struct.unpack("<I", hdr[21:25])[0]
                    return ((b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1)
                if chunk == b"VP8X":
                    w = 1 + int.from_bytes(hdr[24:27], "little")
                    h = 1 + int.from_bytes(hdr[27:30], "little")
                    return (w, h)
            if hdr[:2] == b"\xff\xd8":
                f.seek(2)
                while True:
                    b = f.read(2)
                    if len(b) < 2 or b[0] != 0xFF:
                        break
                    marker = b[1]
                    while marker == 0xFF:
                        nxt = f.read(1)
                        if not nxt:
                            return None
                        marker = nxt[0]
                    if marker in (0xD9, 0xDA):
                        break
                    lb = f.read(2)
                    if len(lb) < 2:
                        break
                    length = struct.unpack(">H", lb)[0]
                    if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                        data = f.read(5)
                        if len(data) == 5:
                            h, w = struct.unpack(">HH", data[1:5])
                            return (w, h)
                        break
                    f.seek(length - 2, os.SEEK_CUR)
    except OSError:
        return None
    return None


# File systems behind a network, where an lstat or opendir can be a round trip.
# Keep in step with is_network_fstype() in fs_helper.cpp.
NETWORK_FS = {
    "nfs", "nfs4", "cifs", "smb3", "smb", "smbfs", "9p", "ceph", "afs", "kafs", "coda", "ncpfs",
    "davfs", "lustre", "glusterfs", "beegfs", "orangefs", "pvfs2", "fuse",
}
LOCAL_FUSE = {
    "fuse.mergerfs", "fuse.unionfs", "fuse.unionfs-fuse", "fuse.fuse-overlayfs", "fuse.bindfs", "fuse.portal",
    "fuse.gocryptfs", "fuse.cryfs", "fuse.encfs", "fuse.veracrypt", "fuse.securefs", "fuse.lxcfs",
    "fuse.ntfs", "fuse.ntfs-3g", "fuse.exfat", "fuse.apfs", "fuse.hfsplus", "fuse.ext2", "fuse.squashfuse",
    "fuse.squashfuse_ll", "fuse.archivemount", "fuse.fuseiso", "fuse.dwarfs", "fuse.ratarmount", "fuse.zfs-fuse",
}


def is_network_fstype(fstype: str) -> bool:
    return fstype in NETWORK_FS or (fstype.startswith("fuse.") and fstype not in LOCAL_FUSE)


def read_mounts() -> list[tuple[str, str]]:
    """(mount point, file system type), in mount order. Never asks a server."""
    out = []
    try:
        with open(os.environ.get("II_FM_MOUNTINFO") or "/proc/self/mountinfo",
                  encoding="utf-8", errors="surrogateescape") as f:
            for line in f:
                left, _, right = line.partition(" - ")
                fields, tail = left.split(), right.split()
                if len(fields) >= 5 and tail:
                    mnt = fields[4]
                    for esc, ch in (("\\040", " "), ("\\011", "\t"), ("\\012", "\n"), ("\\134", "\\")):
                        mnt = mnt.replace(esc, ch)
                    out.append((mnt, tail[0]))
    except OSError:
        pass
    return out


def real_dir_path(path: str) -> str:
    try:
        fd = os.open(path, os.O_PATH | os.O_CLOEXEC)
    except OSError:
        return path
    try:
        return os.readlink(f"/proc/self/fd/{fd}")
    except OSError:
        return path
    finally:
        os.close(fd)


def is_network_path(real: str, mounts: list[tuple[str, str]]) -> bool:
    best = ("", "")
    for mnt, fstype in mounts:
        if (mnt == "/" or real == mnt or real.startswith(mnt + "/")) and len(mnt) >= len(best[0]):
            best = (mnt, fstype)
    return is_network_fstype(best[1])


def is_network_dir(path: str) -> bool:
    return is_network_path(real_dir_path(path), read_mounts())


def _list_gio(path: str, show_hidden: bool) -> list[dict] | None:
    """A GVFS folder from one enumeration (see fs_helper.cpp); None when GIO cannot serve it."""
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio
        folder = Gio.File.new_for_path(path)
        if folder.is_native():
            return None
        items = []
        for info in folder.enumerate_children(
                "standard::name,standard::type,standard::size,time::modified,time::modified-usec",
                Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, None):
            name = info.get_name()
            if not show_hidden and name.startswith("."):
                continue
            full = os.path.join(path, name)
            if info.get_file_type() == Gio.FileType.SYMBOLIC_LINK:
                item = _list_item(full, name, show_hidden, False)
                if item:
                    items.append(item)
                continue
            is_dir = info.get_file_type() == Gio.FileType.DIRECTORY
            item = {
                "path": full, "name": name, "isDir": is_dir, "isSymlink": False, "hidden": name.startswith("."),
                "size": 0 if is_dir else info.get_attribute_uint64("standard::size"),
                "mtime": info.get_attribute_uint64("time::modified") * 1000
                + info.get_attribute_uint32("time::modified-usec") // 1000,
                "kind": kind_from_name(name, is_dir), "ext": "" if is_dir else ext_of(name).upper(),
            }
            if is_dir:
                item.update(childCount=-1, previews=[])
            items.append(item)
        return items
    except Exception:  # no PyGObject, or the backend failed: the plain path says why
        return None


def _list_item(full: str, name: str, show_hidden: bool, peek: bool) -> dict | None:
    try:
        lst = os.lstat(full)
    except OSError:
        return None
    is_sym = stat.S_ISLNK(lst.st_mode)
    try:
        st = os.stat(full) if is_sym else lst
    except OSError:
        st = lst
    return serialize_item(full, name, lst, st, stat.S_ISDIR(st.st_mode), is_sym, show_hidden, peek)


def cmd_list(args: argparse.Namespace) -> int:
    path = expand_path(args.path)
    show_hidden = args.hidden == "1"
    real = real_dir_path(path)
    mounts = read_mounts()
    network = is_network_path(real, mounts)

    items = _list_gio(path, show_hidden) if network and "/gvfs/" in real else None
    dir_mtime = 0
    if items is None:
        try:
            with os.scandir(path) as it:
                entries = [(e.path, e.name) for e in it if show_hidden or not e.name.startswith(".")]
            dir_mtime = int(os.stat(path).st_mtime * 1000)
        except NotADirectoryError:
            return emit({"ok": False, "error": f"Not a directory: {path}"}, 1)
        except OSError as exc:
            return emit({"ok": False, "error": str(exc)}, 1)
        # Opening an automount point mounts it, and a dead server's mount never answers.
        base = "/" if real == "/" else real + "/"
        remote = {}
        for mnt, fstype in mounts:
            if mnt.startswith(base) and mnt != base and "/" not in mnt[len(base):]:
                remote[mnt[len(base):]] = fstype == "autofs" or is_network_fstype(fstype)

        def load(entry: tuple[str, str]) -> dict | None:
            full, name = entry
            return _list_item(full, name, show_hidden, not network and not remote.get(name, False))

        if network and len(entries) > 1:
            from concurrent.futures import ThreadPoolExecutor
            with ThreadPoolExecutor(max_workers=24) as pool:
                found = list(pool.map(load, entries))
        else:
            found = [load(e) for e in entries]
        items = [i for i in found if i is not None]

    total_b = free_b = 0
    try:
        vfs = os.statvfs(path)
        total_b = int(vfs.f_blocks * vfs.f_frsize)
        free_b = int(vfs.f_bavail * vfs.f_frsize)
    except OSError:
        pass

    import hashlib
    digest = sum(int.from_bytes(hashlib.blake2b(json.dumps(i, sort_keys=True).encode(), digest_size=8).digest(), "big")
                 for i in items) & 0xFFFFFFFFFFFFFFFF
    rev = f"p{len(items)}-{digest:016x}"
    out = {
        "ok": True,
        "backend": "python",
        "rev": rev,
        "dir": {
            "path": path,
            "name": "/" if path == "/" else os.path.basename(path),
            "mtime": dir_mtime,
            "network": network,
            "totalBytes": total_b,
            "freeBytes": free_b,
        },
        "items": items,
    }
    if args.rev == rev:
        out.update(unchanged=True, items=[])
    return emit(out)


def cmd_search(args: argparse.Namespace) -> int:
    root = expand_path(args.root)
    q = (args.query or "").strip().lower()
    show_hidden = args.hidden == "1"
    limit = max(1, int(args.limit))
    if not q:
        return emit({"ok": True, "backend": "python", "items": []})

    t0 = time.monotonic()
    items = []
    stack = [root]
    visited = 0
    while stack and len(items) < limit:
        visited += 1
        if visited % 128 == 0 and (time.monotonic() - t0) > 4.5:
            break
        cur = stack.pop()
        try:
            with os.scandir(cur) as it:
                for entry in it:
                    name = entry.name
                    if not show_hidden and name.startswith("."):
                        continue
                    if name in (".git", "node_modules", "__pycache__"):
                        continue
                    try:
                        lst = os.lstat(entry.path)
                    except OSError:
                        continue
                    is_sym = stat.S_ISLNK(lst.st_mode)
                    is_dir = stat.S_ISDIR(lst.st_mode)
                    if q in name.lower():
                        items.append(serialize_item(entry.path, name, lst, lst, is_dir, is_sym, show_hidden, False))
                        if len(items) >= limit:
                            break
                    if is_dir and not is_sym:
                        stack.append(entry.path)
        except OSError:
            continue
    return emit({"ok": True, "backend": "python", "items": items})


def _unescape_mount(mnt: str) -> str:
    return mnt.replace("\\040", " ").replace("\\011", "\t")


def _fmt_storage_label(size_bytes: int) -> str:
    if size_bytes >= 1_000_000_000_000:
        return f"{size_bytes / 1_000_000_000_000:.1f} TB Storage"
    if size_bytes >= 1_000_000_000:
        return f"{round(size_bytes / 1_000_000_000)} GB Storage"
    return f"{max(1, round(size_bytes / 1_000_000))} MB Storage"


def _parse_lsblk() -> list[dict]:
    try:
        res = subprocess.run(
            ["lsblk", "-J", "-b", "-o", "NAME,PKNAME,PATH,TYPE,FSTYPE,LABEL,PARTLABEL,PARTTYPE,PARTFLAGS,MOUNTPOINT,SIZE,RM,HOTPLUG,TRAN,MODEL"],
            capture_output=True, text=True, timeout=5,
        )
        if res.returncode != 0:
            return []
        data = json.loads(res.stdout or "{}")
    except (OSError, subprocess.SubprocessError, ValueError):
        return []

    flat: list[dict] = []

    def walk(nodes: list[dict], parent: dict | None, disk: dict | None) -> None:
        for n in nodes or []:
            kids = n.get("children") or []
            item = {
                "name": str(n.get("name") or ""),
                "pkname": str(n.get("pkname") or (parent["name"] if parent else "")),
                "path": str(n.get("path") or ""),
                "type": str(n.get("type") or ""),
                "fstype": str(n.get("fstype") or ""),
                "label": str(n.get("label") or ""),
                "partlabel": str(n.get("partlabel") or ""),
                "parttype": str(n.get("parttype") or "").lower(),
                "partflags": str(n.get("partflags") or "").lower(),
                "mountpoint": str(n.get("mountpoint") or ""),
                "tran": str(n.get("tran") or (parent["tran"] if parent else "")),
                "model": str(n.get("model") or (parent["model"] if parent else "")),
                "size": int(n.get("size") or 0),
                "rm": bool(n.get("rm")) or (bool(parent["rm"]) if parent else False),
                "hotplug": bool(n.get("hotplug")) or (bool(parent["hotplug"]) if parent else False),
                "has_children": len(kids) > 0,
            }
            root_disk = item if item["type"] == "disk" else disk
            item["disk_dev"] = root_disk["path"] if root_disk else ""
            item["disk_model"] = (root_disk["model"] or root_disk["path"]) if root_disk else ""
            item["disk_size"] = root_disk["size"] if root_disk else 0
            flat.append(item)
            if kids:
                walk(kids, item, root_disk)

    walk(data.get("blockdevices") or [], None, None)
    return flat


def _is_excluded_mount(m: str, fs_low: str = "") -> bool:
    if m == "/":
        return False
    if m == "/home" and fs_low != "btrfs":
        return True
    for prefix in ("/boot", "/snap", "/nix", "/tmp"):
        if m == prefix or m.startswith(prefix + "/"):
            return True
    if m.startswith("/var/"):
        if m in ("/var/mnt", "/var/media") or m.startswith(("/var/mnt/", "/var/media/")):
            return False
        return True
    return False


def _extract_subvol(opts: str) -> str:
    for tok in opts.split(","):
        if tok.startswith("subvol="):
            return tok[7:]
    return ""


def _subvol_label(subvol: str, mnt: str) -> str:
    s = subvol.lstrip("/")
    if s:
        return s
    return "@" if mnt == "/" else (os.path.basename(mnt) or mnt)


def cmd_roots(_args: argparse.Namespace) -> int:
    blks = _parse_lsblk()
    blk_by_path: dict[str, dict] = {}
    for b in blks:
        if b["path"]:
            blk_by_path[b["path"]] = b
            try:
                blk_by_path[os.path.realpath(b["path"])] = b
            except OSError:
                pass
    roots = []
    seen: set[str] = set()
    seen_devs: set[str] = set()
    dev_to_root_idx: dict[str, int] = {}
    try:
        with open("/proc/mounts", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.split()
                if len(parts) < 3:
                    continue
                dev, mnt, fstype = parts[0], _unescape_mount(parts[1]), parts[2]
                opts = parts[3] if len(parts) >= 4 else ""
                fs_low = fstype.lower()
                if fs_low == "fuse.gvfsd-fuse" or fs_low not in REAL_FS:
                    continue
                if _is_excluded_mount(mnt, fs_low):
                    continue
                if mnt in seen:
                    continue
                seen.add(mnt)
                is_net_or_fuse = (
                    fs_low in ("cifs", "smb3", "smb", "smbfs", "nfs", "nfs4", "9p", "virtiofs")
                    or fs_low.startswith("fuse.")
                )
                total = free_b = used = 0
                try:
                    vfs = os.statvfs(mnt)
                    total = int(vfs.f_blocks * vfs.f_frsize)
                    free_b = int(vfs.f_bavail * vfs.f_frsize)
                    used = max(0, total - free_b)
                except OSError:
                    if not is_net_or_fuse:
                        continue
                if total == 0 and not is_net_or_fuse:
                    continue
                blk = blk_by_path.get(dev)
                canon_dev = dev
                if dev.startswith("/"):
                    seen_devs.add(dev)
                    try:
                        canon_dev = os.path.realpath(dev)
                        seen_devs.add(canon_dev)
                        if blk is None:
                            blk = blk_by_path.get(canon_dev)
                    except OSError:
                        pass
                subvol = _extract_subvol(opts) if fs_low == "btrfs" else ""
                if fs_low == "btrfs" and dev.startswith("/dev/") and canon_dev in dev_to_root_idx:
                    existing = roots[dev_to_root_idx[canon_dev]]
                    if fs_low == "btrfs":
                        existing.setdefault("subvolumes", []).append({
                            "id": mnt,
                            "subvol": subvol,
                            "label": _subvol_label(subvol, mnt),
                            "mount": mnt,
                            "fs": fstype,
                        })
                    if mnt == "/" and existing["mount"] != "/":
                        existing["id"] = "/"
                        existing["mount"] = "/"
                        existing["label"] = "System"
                        existing["icon"] = "hard_drive_2"
                        existing["subvol"] = subvol
                    continue
                rem = mnt.startswith(("/run/media/", "/media/", "/var/media/"))
                if blk and (blk["rm"] or blk["hotplug"] or blk["tran"] in ("usb", "mmc")):
                    rem = True
                rtype, icon, ejectable = "disk", "hard_drive_2", rem
                fs_disp = blk["fstype"] if (fstype == "fuseblk" and blk and blk["fstype"]) else fstype
                open_mnt = mnt
                if fs_low in ("cifs", "smb3", "smb", "smbfs", "nfs", "nfs4", "fuse.sshfs", "fuse.davfs", "fuse.curlftpfs"):
                    rtype, icon, ejectable = "network", "lan", True
                    if fs_low == "fuse.sshfs":
                        fs_disp = "SFTP"
                        android_root = os.path.join(mnt, "storage/emulated/0")
                        has_android = os.path.isdir(android_root)
                        if has_android:
                            open_mnt = android_root
                        if dev == "ii-tools" or "/ii-tools/" in mnt or has_android:
                            rtype, icon, rem, ejectable = "phone", "smartphone", True, True
                            if used == 0 and total == 1073741824000:
                                total = used = free_b = 0
                elif fs_low == "fuse.rclone":
                    rtype, icon, ejectable = "cloud", "cloud", True
                elif fs_low in ("fuse.mtpfs", "fuse.simple-mtpfs", "fuse.jmtpfs", "fuse.ifuse"):
                    rtype, icon, rem, ejectable = "phone", "smartphone", True, True
                elif rem:
                    rtype, icon, ejectable = "external", "usb", True
                elif mnt != "/":
                    icon = "hard_drive"
                if mnt == "/":
                    label = "System"
                elif blk and blk["label"]:
                    label = blk["label"]
                else:
                    label = os.path.basename(mnt)
                model = blk["model"] if (blk and blk["model"]) else dev
                subvolumes = []
                if fs_low == "btrfs":
                    subvolumes.append({
                        "id": mnt,
                        "subvol": subvol,
                        "label": _subvol_label(subvol, mnt),
                        "mount": mnt,
                        "fs": fstype,
                    })
                if fs_low == "btrfs" and dev.startswith("/dev/"):
                    dev_to_root_idx[canon_dev] = len(roots)
                roots.append({
                    "id": mnt, "type": rtype, "label": label, "model": model, "device": dev, "icon": icon,
                    "total": total, "used": used, "free": free_b, "fs": fs_disp, "mount": open_mnt,
                    "uri": "", "subvol": subvol, "mounted": True, "removable": rem, "ejectable": ejectable,
                    "diskDevice": blk["disk_dev"] if blk else "",
                    "diskModel": blk["disk_model"] if blk else "",
                    "diskSize": blk["disk_size"] if blk else 0,
                    "subvolumes": subvolumes,
                })
    except OSError:
        pass

    hidden_parttypes = {
        "0x27", "0x12", "0x17", "0x1b", "0x1c", "0x1e", "0xef",
        "c12a7328-f81f-11d2-ba4b-00a0c93ec93b",
        "e3c9e316-0b5c-4db8-817d-f92df00215ae",
        "de94bba4-06d1-4d40-a16a-bfd50179d6ac",
        "21686148-6449-6e6f-744e-656564454649",
    }
    for b in blks:
        if not b["path"] or b["path"] in seen_devs:
            continue
        if b["type"] not in ("part", "crypt", "lvm", "md") and not (b["type"] == "disk" and not b["has_children"]):
            continue
        if b["fstype"].lower() not in REAL_FS:
            continue
        if b["name"].startswith(("zram", "loop")) or b["mountpoint"]:
            continue
        if b["size"] < 32 * 1024 * 1024 or b["parttype"] in hidden_parttypes:
            continue
        pl_low = b["partlabel"].lower()
        if any(k in pl_low for k in ("efi", "microsoft reserved", "recovery")):
            continue
        rem = b["rm"] or b["hotplug"] or b["tran"] in ("usb", "mmc")
        rtype = "external" if rem else "disk"
        icon = "usb" if rem else "hard_drive"
        if b["label"]:
            label = b["label"]
        elif b["partlabel"] and pl_low != "basic data partition":
            label = b["partlabel"]
        else:
            label = _fmt_storage_label(b["size"])
        roots.append({
            "id": "dev:" + b["path"], "type": rtype, "label": label,
            "model": b["model"] or b["path"], "device": b["path"], "icon": icon,
            "total": b["size"], "used": 0, "free": 0, "fs": b["fstype"], "mount": "",
            "uri": "", "subvol": "", "mounted": False, "removable": rem, "ejectable": False,
            "diskDevice": b["disk_dev"], "diskModel": b["disk_model"], "diskSize": b["disk_size"],
            "subvolumes": [],
        })

    # Parse `gio mount -li` to get friendly names for mounted GVFS volumes and discover unmounted MTP/PTP/AFC devices.
    gio_vols: list[dict[str, Any]] = []
    uri_to_label: dict[str, str] = {}
    try:
        res = subprocess.run(["gio", "mount", "-li"], capture_output=True, text=True, timeout=5)
        if res.returncode == 0 and res.stdout:
            in_vol = False
            cur: dict[str, Any] = {}
            def _flush_vol() -> None:
                if not in_vol or not cur.get("uri"):
                    return
                norm = cur["uri"].rstrip("/")
                if cur.get("label"):
                    uri_to_label[norm] = cur["label"]
                if cur.get("scheme") in ("mtp", "gphoto2", "afc"):
                    gio_vols.append(dict(cur))
            for raw_line in res.stdout.splitlines():
                trimmed = raw_line.strip()
                if not trimmed:
                    continue
                if trimmed.startswith("Drive("):
                    _flush_vol()
                    in_vol = False
                    cur = {}
                elif trimmed.startswith("Volume("):
                    _flush_vol()
                    in_vol = True
                    cur = {"label": "", "uri": "", "scheme": "", "mounted": False, "can_mount": False}
                    idx = trimmed.find("): ")
                    if idx >= 0:
                        cur["label"] = trimmed[idx + 3:]
                elif in_vol and trimmed.startswith("Mount("):
                    cur["mounted"] = True
                elif in_vol and trimmed.startswith("activation_root="):
                    u = trimmed[len("activation_root="):]
                    cur["uri"] = u
                    if "://" in u:
                        cur["scheme"] = u.split("://", 1)[0]
                elif in_vol and trimmed == "can_mount=1":
                    cur["can_mount"] = True
            _flush_vol()
    except (OSError, subprocess.SubprocessError):
        pass

    seen_gvfs_uris: set[str] = set()
    gvfs_dir = f"/run/user/{os.getuid()}/gvfs"
    if os.path.isdir(gvfs_dir):
        try:
            for nm in os.listdir(gvfs_dir):
                if nm.startswith("."):
                    continue
                mnt = os.path.join(gvfs_dir, nm)
                if mnt in seen:
                    continue
                seen.add(mnt)
                total = used = free_b = 0
                try:
                    vfs = os.statvfs(mnt)
                    total = int(vfs.f_blocks * vfs.f_frsize)
                    free_b = int(vfs.f_bavail * vfs.f_frsize)
                    used = max(0, total - free_b)
                except OSError:
                    pass
                rtype, icon, fs_label, rem = "network", "lan", "GVFS", False
                uri = ""
                label = nm
                if ":" in nm:
                    scheme, rest = nm.split(":", 1)
                    params = dict(p.split("=", 1) for p in rest.split(",") if "=" in p)
                    if scheme in ("mtp", "gphoto2", "afc") and params.get("host"):
                        uri = f"{scheme}://{params['host']}/"
                        norm = uri.rstrip("/")
                        seen_gvfs_uris.add(norm)
                        label = uri_to_label.get(norm) or params["host"].replace("_", " ")
                    elif scheme in ("ftp", "ftps", "ftpis") and params.get("host"):
                        host = params["host"]
                        user = params.get("user", "")
                        port = params.get("port", "")
                        uri = f"{scheme}://{f'{user}@' if user else ''}{host}{f':{port}' if port else ''}"
                        seen_gvfs_uris.add(uri.rstrip("/"))
                        base = f"{user}@{host}" if user else host
                        label = f"{base}:{port}" if port else base
                    elif scheme == "smb-share" and params.get("server"):
                        srv = params["server"]
                        share = params.get("share", "")
                        user = params.get("user", "")
                        uri = f"smb://{f'{user}@' if user else ''}{srv}/{share}"
                        seen_gvfs_uris.add(uri.rstrip("/"))
                        label = f"{share} ({srv})" if share else srv
                    elif scheme == "sftp" and params.get("host"):
                        host = params["host"]
                        user = params.get("user", "")
                        port = params.get("port", "")
                        uri = f"sftp://{f'{user}@' if user else ''}{host}{f':{port}' if port else ''}"
                        seen_gvfs_uris.add(uri.rstrip("/"))
                        label = f"{user}@{host}" if user else host
                if nm.startswith("mtp:"):
                    rtype, icon, fs_label, rem = "phone", "smartphone", "MTP", True
                elif nm.startswith("afc:"):
                    rtype, icon, fs_label, rem = "phone", "smartphone", "AFC", True
                elif nm.startswith("gphoto2:"):
                    rtype, icon, fs_label, rem = "external", "photo_camera", "PTP", True
                elif nm.startswith("google-drive:"):
                    rtype, icon, fs_label = "cloud", "cloud", "Cloud"
                elif nm.startswith("smb-share:"):
                    fs_label = "SMB"
                elif nm.startswith("ftp:"):
                    icon, fs_label = "dns", "FTP"
                elif nm.startswith("ftps:") or nm.startswith("ftpis:"):
                    icon, fs_label = "lock", "FTPS"
                elif nm.startswith("sftp:"):
                    icon, fs_label = "terminal", "SFTP"
                roots.append({
                    "id": mnt, "type": rtype, "label": label, "model": nm, "device": nm, "icon": icon,
                    "total": total, "used": used, "free": free_b, "fs": fs_label, "mount": mnt,
                    "uri": uri, "subvol": "", "mounted": True, "removable": rem, "ejectable": True,
                    "diskDevice": "", "diskModel": "", "diskSize": 0,
                    "subvolumes": [],
                })
        except OSError:
            pass

    for v in gio_vols:
        norm = v["uri"].rstrip("/")
        if not norm or norm in seen_gvfs_uris:
            continue
        if not v["can_mount"] and not v["mounted"]:
            continue
        scheme = v["scheme"]
        rtype = "external" if scheme == "gphoto2" else "phone"
        icon = "photo_camera" if scheme == "gphoto2" else "smartphone"
        fs_label = "MTP" if scheme == "mtp" else ("AFC" if scheme == "afc" else "PTP")
        lbl = v["label"] or norm
        roots.append({
            "id": v["uri"], "type": rtype, "label": lbl, "model": lbl, "device": v["uri"], "icon": icon,
            "total": 0, "used": 0, "free": 0, "fs": fs_label, "mount": "",
            "uri": v["uri"], "subvol": "", "mounted": False, "removable": True, "ejectable": False,
            "diskDevice": "", "diskModel": "", "diskSize": 0,
            "subvolumes": [],
        })
    for r in roots:
        subs = r.get("subvolumes") or []
        if len(subs) > 1:
            subs.sort(key=lambda s: (0 if s["mount"] == "/" else (1 if s["mount"] == "/home" else 2), s["mount"]))
    return emit({"ok": True, "backend": "python", "roots": roots})


def _find_mountpoint_for_device(device: str) -> str:
    if not device:
        return ""
    try:
        real_dev = os.path.realpath(device)
    except OSError:
        real_dev = device
    try:
        with open("/proc/mounts", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.split()
                if len(parts) < 3:
                    continue
                src, mnt = parts[0], _unescape_mount(parts[1])
                if src == device or src == real_dev:
                    return mnt
                if src.startswith("/"):
                    try:
                        if os.path.realpath(src) == real_dev:
                            return mnt
                    except OSError:
                        pass
    except OSError:
        pass
    for cmd in (["findmnt", "-n", "-o", "TARGET", "-S", real_dev], ["lsblk", "-dn", "-o", "MOUNTPOINT", real_dev]):
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=5)
            if res.returncode == 0 and res.stdout.strip():
                return res.stdout.strip().splitlines()[0]
        except (OSError, subprocess.SubprocessError):
            pass
    return ""


def _find_gvfs_mountpoint_for_uri(uri: str) -> str:
    target = uri.rstrip("/")
    if not target:
        return ""
    gvfs_dir = f"/run/user/{os.getuid()}/gvfs"
    if not os.path.isdir(gvfs_dir):
        return ""
    try:
        for nm in os.listdir(gvfs_dir):
            if nm.startswith(".") or ":" not in nm:
                continue
            scheme, rest = nm.split(":", 1)
            params = dict(p.split("=", 1) for p in rest.split(",") if "=" in p)
            if scheme in ("mtp", "gphoto2", "afc") and params.get("host"):
                cand = f"{scheme}://{params['host']}".rstrip("/")
                if cand == target:
                    return os.path.join(gvfs_dir, nm)
    except OSError:
        pass
    return ""


def cmd_mount_device(args: argparse.Namespace) -> int:
    device = (args.device or "").strip()
    if not device:
        return emit({"ok": False, "error": "No device specified"}, 1)

    if "://" in device:
        existing_gvfs = _find_gvfs_mountpoint_for_uri(device)
        if existing_gvfs:
            return emit({"ok": True, "backend": "python", "mount": existing_gvfs, "alreadyMounted": True})
        try:
            res = subprocess.run(["gio", "mount", device], capture_output=True, text=True, timeout=60)
        except (OSError, subprocess.SubprocessError) as exc:
            return emit({"ok": False, "error": str(exc)}, 1)
        mnt = _find_gvfs_mountpoint_for_uri(device)
        for _ in range(15):
            if mnt:
                break
            time.sleep(0.1)
            mnt = _find_gvfs_mountpoint_for_uri(device)
        if mnt:
            return emit({"ok": True, "backend": "python", "mount": mnt})
        err_txt = " ".join((res.stderr or "").strip().splitlines())
        return emit({"ok": False, "error": err_txt or f"Failed to mount {device}"}, 1)

    existing = _find_mountpoint_for_device(device)
    if existing:
        return emit({"ok": True, "backend": "python", "mount": existing, "alreadyMounted": True})

    errors: list[str] = []

    def try_cmd(cmd: list[str], wait_s: float = 0.12) -> tuple[str, int, str]:
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        except FileNotFoundError:
            return "", 127, ""
        except subprocess.SubprocessError as exc:
            return "", 1, str(exc)
        mnt = _find_mountpoint_for_device(device)
        if not mnt and res.returncode == 0:
            time.sleep(wait_s)
            mnt = _find_mountpoint_for_device(device)
        err_txt = " ".join((res.stderr or "").strip().splitlines())
        return mnt, res.returncode, err_txt

    mnt, rc, err = try_cmd(["udisksctl", "mount", "-b", device], 0.10)
    if mnt:
        return emit({"ok": True, "backend": "python", "mount": mnt})
    if rc != 127 and err:
        errors.append(err)

    mnt, rc, err = try_cmd(["gio", "mount", "-d", device], 0.15)
    if mnt:
        return emit({"ok": True, "backend": "python", "mount": mnt})
    if rc != 127 and err:
        errors.append(err)

    try:
        real_dev = os.path.realpath(device)
    except OSError:
        real_dev = device
    if real_dev.startswith("/dev/"):
        dev_base = os.path.basename(real_dev)
        if dev_base and all(c.isalnum() or c in "_-" for c in dev_base):
            mnt, rc, err = try_cmd([
                "gdbus", "call", "--system",
                "--dest", "org.freedesktop.UDisks2",
                "--object-path", f"/org/freedesktop/UDisks2/block_devices/{dev_base}",
                "--method", "org.freedesktop.UDisks2.Filesystem.Mount",
                "{}",
            ], 0.10)
            if mnt:
                return emit({"ok": True, "backend": "python", "mount": mnt})
            if rc != 127 and err:
                errors.append(err)

    return emit({"ok": False, "error": errors[0] if errors else f"Failed to mount {device}"}, 1)


def trash_base() -> Path:
    xdg = os.environ.get("XDG_DATA_HOME") or os.path.join(str(Path.home()), ".local", "share")
    return Path(xdg) / "Trash"


_PSEUDO_FS_TYPES = frozenset({
    "proc", "sysfs", "tmpfs", "devtmpfs", "devpts", "cgroup", "cgroup2",
    "pstore", "bpf", "tracefs", "debugfs", "securityfs", "configfs",
    "fusectl", "hugetlbfs", "mqueue", "ramfs", "autofs", "efivarfs",
    "nsfs", "overlay", "squashfs", "fuse.portal", "fuse.gvfsd-fuse",
    "fuse.doc", "rpc_pipefs",
})


def _unescape_mount_path(raw: str) -> str:
    out: list[str] = []
    i = 0
    n = len(raw)
    while i < n:
        if raw[i] == "\\" and i + 3 < n and all("0" <= c <= "7" for c in raw[i + 1 : i + 4]):
            out.append(chr(int(raw[i + 1 : i + 4], 8)))
            i += 4
        else:
            out.append(raw[i])
            i += 1
    return "".join(out)


def discover_trash_dirs() -> list[tuple[Path, str, bool]]:
    """Return [(base_dir, mount_root, is_home), ...] for home and all mounted volume trashes."""
    home_tr = trash_base()
    out: list[tuple[Path, str, bool]] = [(home_tr, "", True)]
    seen: set[str] = set()
    try:
        seen.add(os.path.realpath(str(home_tr)))
    except OSError:
        seen.add(str(home_tr))

    uid_str = str(os.getuid())
    try:
        with open("/proc/self/mounts", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                parts = line.split()
                if len(parts) < 3:
                    continue
                _, mp_raw, fs_type = parts[0], parts[1], parts[2]
                if fs_type in _PSEUDO_FS_TYPES:
                    continue
                mp = _unescape_mount_path(mp_raw)
                if not mp:
                    continue
                if len(mp) > 1:
                    mp = mp.rstrip("/")
                pref = "" if mp == "/" else mp
                for cand_str in (f"{pref}/.Trash-{uid_str}", f"{pref}/.Trash/{uid_str}"):
                    cand = Path(cand_str)
                    try:
                        st = os.lstat(cand)
                    except OSError:
                        continue
                    if not stat.S_ISDIR(st.st_mode):
                        continue
                    if not ((cand / "info").is_dir() or (cand / "files").is_dir()):
                        continue
                    key = os.path.realpath(cand_str)
                    if key in seen:
                        continue
                    seen.add(key)
                    out.append((cand, mp, False))
    except OSError:
        pass
    return out


def _resolve_trash_token(token: str, roots: list[tuple[Path, str, bool]]) -> tuple[tuple[Path, str, bool], str] | None:
    if not roots:
        return None
    if "::" in token:
        base_str, name = token.split("::", 1)
        if not name or "/" in name or name in (".", ".."):
            return None
        for r in roots:
            if str(r[0]) == base_str:
                return (r, name)
        return None
    if not token or "/" in token or token in (".", ".."):
        return None
    return (roots[0], token)


def _resolve_trash_orig_path(raw_orig: str, mount_root: str, is_home: bool) -> str:
    orig = raw_orig.rstrip("\r\n")
    if orig and not os.path.isabs(orig):
        rel_base = str(Path.home()) if is_home else mount_root
        orig = f"/{orig}" if rel_base == "/" else f"{rel_base}/{orig}"
    if len(orig) > 1:
        orig = orig.rstrip("/")
    return orig


def cmd_trash_list(_args: argparse.Namespace) -> int:
    roots = discover_trash_dirs()
    items = []

    def append_item(base: Path, is_home: bool, trash_name: str, file_p: Path, lst: os.stat_result, orig_path: str, del_date: str) -> None:
        is_dir = stat.S_ISDIR(lst.st_mode)
        disp_name = (os.path.basename(orig_path) if orig_path else trash_name) or trash_name
        trash_id = trash_name if is_home else f"{base}::{trash_name}"
        items.append({
            "trashName": trash_id,
            "path": str(file_p),
            "name": disp_name,
            "origPath": orig_path,
            "origDir": os.path.dirname(orig_path) if orig_path else "",
            "deletedAt": del_date,
            "isDir": is_dir,
            "size": 0 if is_dir else int(lst.st_size),
            "mtime": int(lst.st_mtime * 1000),
            "kind": kind_from_name(disp_name, is_dir),
            "ext": "" if is_dir else ext_of(disp_name).upper(),
        })

    for base, mount_root, is_home in roots:
        info_dir = base / "info"
        files_dir = base / "files"
        seen_files: set[str] = set()
        if info_dir.is_dir():
            for entry in info_dir.iterdir():
                if not entry.name.endswith(".trashinfo"):
                    continue
                trash_name = entry.name[:-10]
                orig_raw = ""
                del_date = ""
                try:
                    for line in entry.read_text(encoding="utf-8", errors="replace").splitlines():
                        line = line.rstrip("\r")
                        if line.startswith("Path="):
                            orig_raw = urllib.parse.unquote(line[5:])
                        elif line.startswith("DeletionDate="):
                            del_date = line[13:]
                except OSError:
                    continue
                file_p = files_dir / trash_name
                try:
                    lst = os.lstat(file_p)
                except OSError:
                    continue
                seen_files.add(trash_name)
                orig_path = _resolve_trash_orig_path(orig_raw, mount_root, is_home)
                append_item(base, is_home, trash_name, file_p, lst, orig_path, del_date)

        if files_dir.is_dir():
            for entry in files_dir.iterdir():
                if entry.name in seen_files:
                    continue
                try:
                    lst = os.lstat(entry)
                except OSError:
                    continue
                append_item(base, is_home, entry.name, entry, lst, "", "")

    return emit({"ok": True, "backend": "python", "items": items})


def cmd_trash(args: argparse.Namespace) -> int:
    paths = [expand_path(p) for p in json.loads(args.paths_json or "[]")]
    if not paths:
        return emit({"ok": True, "backend": "python", "count": 0})
    r = subprocess.run(["gio", "trash", *paths], capture_output=True, timeout=20)
    if r.returncode == 0:
        return emit({"ok": True, "backend": "python", "count": len(paths)})
    return emit({"ok": False, "error": r.stderr.decode("utf-8", "replace").strip() or "gio trash failed"}, 1)


def cmd_trash_restore(args: argparse.Namespace) -> int:
    names = json.loads(args.names_json or "[]")
    roots = discover_trash_dirs()
    restored = 0
    for token in names:
        resolved = _resolve_trash_token(str(token), roots)
        if not resolved:
            continue
        (base, mount_root, is_home), tn = resolved
        info_p = base / "info" / f"{tn}.trashinfo"
        file_p = base / "files" / tn
        orig_raw = ""
        try:
            for line in info_p.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.rstrip("\r")
                if line.startswith("Path="):
                    orig_raw = urllib.parse.unquote(line[5:])
        except OSError:
            pass
        orig = _resolve_trash_orig_path(orig_raw, mount_root, is_home)
        if not orig:
            rel_base = str(Path.home()) if is_home else mount_root
            orig = f"/{tn}" if rel_base == "/" else f"{rel_base}/{tn}"
        dst = Path(orig)
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.exists():
            dst = dst.with_name(f"{dst.stem} (restored){dst.suffix}")
        try:
            shutil.move(str(file_p), str(dst))
            info_p.unlink(missing_ok=True)
            restored += 1
        except OSError:
            continue
    return emit({"ok": True, "backend": "python", "restored": restored})


def cmd_trash_delete(args: argparse.Namespace) -> int:
    names = json.loads(args.names_json or "[]")
    roots = discover_trash_dirs()
    deleted = 0
    for token in names:
        resolved = _resolve_trash_token(str(token), roots)
        if not resolved:
            continue
        (base, _mount_root, _is_home), tn = resolved
        fp = base / "files" / tn
        if fp.is_dir() and not fp.is_symlink():
            shutil.rmtree(fp, ignore_errors=True)
        else:
            fp.unlink(missing_ok=True)
        (base / "info" / f"{tn}.trashinfo").unlink(missing_ok=True)
        deleted += 1
    return emit({"ok": True, "backend": "python", "deleted": deleted})


def cmd_trash_empty(_args: argparse.Namespace) -> int:
    r = subprocess.run(["gio", "trash", "--empty"], capture_output=True, timeout=20)
    if r.returncode == 0:
        return emit({"ok": True, "backend": "python"})
    for base, _mount_root, _is_home in discover_trash_dirs():
        for sub in ("files", "info"):
            d = base / sub
            if d.is_dir():
                for child in d.iterdir():
                    if child.is_dir() and not child.is_symlink():
                        shutil.rmtree(child, ignore_errors=True)
                    else:
                        child.unlink(missing_ok=True)
    return emit({"ok": True, "backend": "python"})


_RECENT_SKIP_DIRS = {
    "node_modules", "__pycache__", "venv", ".venv", "target", "build", "dist",
    "vendor", "cache", "Cache", "Caches", "Trash", ".git", ".hg", ".svn",
}
_RECENT_TEMP_SUFFIXES = (".part", ".crdownload", ".tmp", ".download", ".swp", ".swo")


def _is_recent_temp_file(name: str) -> bool:
    return (not name) or name.startswith(".") or name.endswith("~") or name.endswith(_RECENT_TEMP_SUFFIXES)


def _discover_recent_user_dirs() -> list[str]:
    home = str(Path.home())
    dirs: list[str] = []
    seen: set[str] = set()

    def add_dir(p: str) -> None:
        p = p.rstrip("/")
        if not p or p == home or p == "/":
            return
        if os.path.isdir(p) and p not in seen:
            seen.add(p)
            dirs.append(p)

    xdg_cfg = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
    ud_path = os.path.join(xdg_cfg, "user-dirs.dirs")
    want_keys = {
        "XDG_DOWNLOAD_DIR", "XDG_DOCUMENTS_DIR", "XDG_PICTURES_DIR",
        "XDG_VIDEOS_DIR", "XDG_MUSIC_DIR", "XDG_DESKTOP_DIR",
    }
    if os.path.isfile(ud_path):
        try:
            with open(ud_path, "r", encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    s = line.strip()
                    if not s or s.startswith("#") or "=" not in s:
                        continue
                    k, v = s.split("=", 1)
                    if k.strip() not in want_keys:
                        continue
                    v = v.strip().strip('"')
                    if v.startswith("$HOME/"):
                        v = home + v[5:]
                    elif v == "$HOME":
                        v = home
                    add_dir(v)
        except OSError:
            pass
    for sub in ("Downloads", "Documents", "Pictures", "Videos", "Music", "Desktop"):
        add_dir(os.path.join(home, sub))
    return dirs


def cmd_recent(args: argparse.Namespace) -> int:
    limit = max(1, int(args.limit))
    candidates: list[tuple[int, str, str, os.stat_result]] = []
    seen: set[str] = set()

    def add_candidate(p: str) -> None:
        if not p or "/.local/share/Trash/" in p or "/.cache/" in p:
            return
        name = os.path.basename(p)
        if _is_recent_temp_file(name) or p in seen:
            return
        try:
            st = os.stat(p)
            if not stat.S_ISREG(st.st_mode):
                return
        except OSError:
            return
        seen.add(p)
        candidates.append((int(st.st_mtime_ns // 1_000_000), p, name, st))

    # 1. XDG recently-used.xbel
    xdg = os.environ.get("XDG_DATA_HOME") or os.path.join(str(Path.home()), ".local", "share")
    xbel = Path(xdg) / "recently-used.xbel"
    if xbel.is_file():
        try:
            tree = ET.parse(xbel)
            for bm in tree.getroot().findall("bookmark"):
                href = bm.attrib.get("href", "")
                if href.startswith("file://"):
                    add_candidate(urllib.parse.unquote(href[7:]))
        except (ET.ParseError, OSError):
            pass

    # 2. Bounded scan of XDG user directories + top-level $HOME files
    budget = 20000

    def scan_dir(root_dir: str, max_depth: int) -> None:
        nonlocal budget
        stack: list[tuple[str, int]] = [(root_dir, 0)]
        while stack and budget > 0:
            cur, depth = stack.pop()
            try:
                with os.scandir(cur) as it:
                    for entry in it:
                        if budget <= 0:
                            break
                        budget -= 1
                        name = entry.name
                        if name.startswith("."):
                            continue
                        try:
                            st = entry.stat(follow_symlinks=False)
                        except OSError:
                            continue
                        if stat.S_ISLNK(st.st_mode):
                            continue
                        if stat.S_ISDIR(st.st_mode):
                            if depth < max_depth and name not in _RECENT_SKIP_DIRS:
                                if not os.path.exists(os.path.join(entry.path, ".git")):
                                    stack.append((entry.path, depth + 1))
                        elif stat.S_ISREG(st.st_mode) and not _is_recent_temp_file(name):
                            if entry.path not in seen:
                                seen.add(entry.path)
                                candidates.append((int(st.st_mtime_ns // 1_000_000), entry.path, name, st))
            except OSError:
                continue

    for ud in _discover_recent_user_dirs():
        scan_dir(ud, 3)
    scan_dir(str(Path.home()), 0)

    candidates.sort(key=lambda x: x[0], reverse=True)
    items = [
        serialize_item(p, name, st, st, False, False, True, False)
        for _ms, p, name, st in candidates[:limit]
    ]
    return emit({"ok": True, "backend": "python", "items": items})


def cmd_mkdir(args: argparse.Namespace) -> int:
    parent = Path(expand_path(args.parent))
    base = (args.name or "").strip() or "New folder"
    if "/" in base or base in (".", ".."):
        return emit({"ok": False, "error": "Invalid folder name"}, 1)
    name = base
    dst = parent / name
    i = 2
    while dst.exists():
        name = f"{base} {i}"
        dst = parent / name
        i += 1
    try:
        dst.mkdir()
        st = os.stat(dst)
    except OSError as exc:
        return emit({"ok": False, "error": str(exc)}, 1)
    return emit({"ok": True, "backend": "python", "item": serialize_item(str(dst), name, st, st, True, False, False, False)})


def cmd_touch(args: argparse.Namespace) -> int:
    parent = Path(expand_path(args.parent))
    base = (args.name or "").strip() or "New document.txt"
    if "/" in base or base in (".", ".."):
        return emit({"ok": False, "error": "Invalid file name"}, 1)
    bp = Path(base)
    name = base
    dst = parent / name
    i = 2
    while dst.exists():
        name = f"{bp.stem} {i}{bp.suffix}"
        dst = parent / name
        i += 1
    try:
        dst.write_bytes(b"")
        st = os.stat(dst)
    except OSError as exc:
        return emit({"ok": False, "error": str(exc)}, 1)
    return emit({"ok": True, "backend": "python", "item": serialize_item(str(dst), name, st, st, False, False, False, False)})


def cmd_rename(args: argparse.Namespace) -> int:
    path = Path(expand_path(args.path))
    new_name = (args.name or "").strip()
    if not new_name or "/" in new_name or new_name in (".", ".."):
        return emit({"ok": False, "error": "Invalid name"}, 1)
    dst = path.parent / new_name
    if dst != path and dst.exists():
        return emit({"ok": False, "error": "An item with that name already exists"}, 1)
    try:
        path.rename(dst)
    except OSError as exc:
        return emit({"ok": False, "error": str(exc)}, 1)
    return emit({"ok": True, "backend": "python", "oldPath": str(path), "newPath": str(dst), "name": new_name})


def _unique_dest(dest_dir: Path, name: str) -> Path:
    cand = dest_dir / name
    if not cand.exists():
        return cand
    p = Path(name)
    stem, ext = p.stem, p.suffix
    if not stem:
        stem, ext = name, ""
    for i in range(2, 10000):
        nxt = dest_dir / f"{stem} ({i}){ext}"
        if not nxt.exists():
            return nxt
    return dest_dir / f"{stem}-{int(time.time())}{ext}"


def _cmd_transfer(args: argparse.Namespace, is_copy: bool) -> int:
    try:
        paths = json.loads(args.paths_json or "[]")
    except json.JSONDecodeError:
        return emit({"ok": False, "error": "Invalid paths JSON"}, 1)
    dest_dir = Path(expand_path(args.dest))
    if not dest_dir.is_dir():
        return emit({"ok": False, "error": "Destination is not a folder"}, 1)
    dest_real = os.path.realpath(dest_dir)
    done = 0
    last_err = ""
    dest_paths: list[str] = []
    for raw_p in paths:
        src = Path(expand_path(raw_p))
        if not src.exists() and not src.is_symlink():
            last_err = "Source does not exist"
            continue
        if not is_copy and src.parent == dest_dir:
            continue
        src_real = os.path.realpath(src)
        if src.is_dir() and (dest_real == src_real or dest_real.startswith(src_real + os.sep)):
            last_err = "Cannot move or copy a folder into itself"
            continue
        target = _unique_dest(dest_dir, src.name)
        try:
            if is_copy:
                if src.is_dir() and not src.is_symlink():
                    shutil.copytree(src, target, symlinks=True)
                else:
                    shutil.copy2(src, target, follow_symlinks=False)
            else:
                shutil.move(str(src), str(target))
            done += 1
            dest_paths.append(str(target))
        except OSError as exc:
            last_err = str(exc)
    if done == 0 and last_err:
        return emit({"ok": False, "error": last_err}, 1)
    return emit({"ok": True, "backend": "python", "count": done, "dest": str(dest_dir), "destPaths": dest_paths})


def cmd_move(args: argparse.Namespace) -> int:
    return _cmd_transfer(args, False)


def cmd_copy(args: argparse.Namespace) -> int:
    return _cmd_transfer(args, True)


def cmd_meta(args: argparse.Namespace) -> int:
    path = expand_path(args.path)
    try:
        lst = os.lstat(path)
        st = os.stat(path) if stat.S_ISLNK(lst.st_mode) else lst
    except OSError as exc:
        return emit({"ok": False, "error": str(exc)}, 1)
    is_dir = stat.S_ISDIR(st.st_mode)
    name = os.path.basename(path)
    kind = kind_from_name(name, is_dir)
    try:
        owner = pwd.getpwuid(st.st_uid).pw_name
    except KeyError:
        owner = str(st.st_uid)
    try:
        import grp as _grp
        group = _grp.getgrgid(st.st_gid).gr_name
    except Exception:
        group = str(st.st_gid)
    is_sym = stat.S_ISLNK(lst.st_mode)
    sym_target = os.readlink(path) if is_sym else ""
    sym_resolved = os.path.realpath(path) if is_sym and os.path.exists(path) else ""
    perms = stat.S_IMODE(st.st_mode)
    mode_str = stat.filemode(st.st_mode)[1:10]
    is_exec = (not is_dir) and bool(st.st_mode & 0o111)
    can_chmod = (st.st_uid == os.getuid() or os.getuid() == 0)
    meta: dict[str, str] = {}
    if kind == "image":
        dims = read_image_dimensions(path)
        if dims:
            meta["Dimensions"] = f"{dims[0]} × {dims[1]}"
    elif kind in ("video", "audio"):
        try:
            r = subprocess.run(
                ["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=width,height",
                 "-of", "default=noprint_wrappers=1", path],
                capture_output=True, text=True, timeout=4,
            )
            if r.returncode == 0:
                vw = vh = 0
                dur = 0.0
                for line in r.stdout.splitlines():
                    if line.startswith("width="):
                        vw = int(line[6:] or 0)
                    elif line.startswith("height="):
                        vh = int(line[7:] or 0)
                    elif line.startswith("duration="):
                        dur = float(line[9:] or 0)
                if dur > 0:
                    sec = int(dur + 0.5)
                    hh, mm, ss = sec // 3600, (sec % 3600) // 60, sec % 60
                    meta["Duration"] = f"{hh}:{mm:02d}:{ss:02d}" if hh else f"{mm:02d}:{ss:02d}"
                if vw > 0 and vh > 0:
                    meta["Resolution"] = f"{vw} × {vh}"
        except (OSError, subprocess.TimeoutExpired, ValueError):
            pass
    elif kind == "pdf":
        try:
            r = subprocess.run(["pdfinfo", path], capture_output=True, text=True, timeout=3)
            if r.returncode == 0:
                for line in r.stdout.splitlines():
                    if line.startswith("Pages:"):
                        meta["Pages"] = line.split(":", 1)[1].strip()
                        break
        except (OSError, subprocess.TimeoutExpired):
            pass

    return emit({
        "ok": True,
        "backend": "python",
        "path": path,
        "size": int(st.st_size),
        "mtime": int(st.st_mtime * 1000),
        "mode": f"{perms:04o}",
        "modeStr": mode_str,
        "modeBits": int(perms),
        "owner": owner,
        "group": group,
        "isExecutable": is_exec,
        "canChmod": can_chmod,
        "isSymlink": is_sym,
        "symlinkTarget": sym_target,
        "symlinkResolved": sym_resolved,
        "symlinkBroken": bool(is_sym and not os.path.exists(path)),
        "meta": meta,
    })


def _cmd_du_fuse_parallel(path: str, limit: int) -> int:
    from concurrent.futures import ThreadPoolExecutor
    import time
    top_dirs = []
    results = []
    try:
        with os.scandir(path) as it:
            for ent in it:
                if ent.name.startswith(".") or ent.name == "Android":
                    continue
                try:
                    if ent.is_dir(follow_symlinks=False):
                        top_dirs.append(ent.path)
                    elif ent.is_file(follow_symlinks=False):
                        results.append((ent.stat(follow_symlinks=False).st_size, ent.path, False))
                except OSError:
                    pass
    except OSError:
        return emit({"ok": True, "backend": "python", "items": []})

    global_deadline = time.monotonic() + 6.5

    def scan_dir(root_dir: str):
        now = time.monotonic()
        if now >= global_deadline:
            return None
        dir_deadline = min(global_deadline, now + 2.5)
        total = 0
        stack = [root_dir]
        while stack and time.monotonic() < dir_deadline:
            cur = stack.pop()
            try:
                with os.scandir(cur) as sit:
                    for x in sit:
                        try:
                            if x.is_dir(follow_symlinks=False):
                                stack.append(x.path)
                            elif x.is_file(follow_symlinks=False):
                                total += x.stat(follow_symlinks=False).st_size
                        except OSError:
                            pass
            except OSError:
                pass
        return (total, root_dir, True) if total > 0 else None

    if top_dirs:
        with ThreadPoolExecutor(max_workers=min(6, len(top_dirs))) as ex:
            for r in ex.map(scan_dir, top_dirs):
                if r is not None:
                    results.append(r)

    results.sort(key=lambda x: x[0], reverse=True)
    items = []
    for sz, p, is_dir in results[:limit]:
        nm = os.path.basename(p)
        items.append({"path": p, "name": nm, "size": sz, "isDir": is_dir, "kind": kind_from_name(nm, is_dir)})
    return emit({"ok": True, "backend": "python", "items": items})


def cmd_du(args: argparse.Namespace) -> int:
    path = expand_path(args.path)
    limit = max(1, int(args.limit))
    if is_network_dir(path):
        return _cmd_du_fuse_parallel(path, limit)
    rows = []
    try:
        r = subprocess.run(
            ["du", "-B1", "--max-depth=1", "--one-file-system", path],
            capture_output=True, text=True, timeout=5,
        )
        for line in r.stdout.splitlines():
            if "\t" not in line:
                continue
            sz_s, p = line.split("\t", 1)
            p = p.rstrip("/") or "/"
            if p == path:
                continue
            rows.append((int(sz_s), p))
    except (OSError, subprocess.TimeoutExpired, ValueError):
        pass
    rows.sort(key=lambda x: x[0], reverse=True)
    items = []
    for sz, p in rows[:limit]:
        is_dir = os.path.isdir(p)
        nm = os.path.basename(p)
        items.append({"path": p, "name": nm, "size": sz, "isDir": is_dir, "kind": kind_from_name(nm, is_dir)})
    return emit({"ok": True, "backend": "python", "items": items})


def cmd_dirsize(args: argparse.Namespace) -> int:
    """Recursive folder size, breadth-first under an entry/time budget (see fs_helper.cpp)."""
    path = expand_path(args.path)
    try:
        root_dev = os.stat(path).st_dev
        if not os.path.isdir(path):
            raise NotADirectoryError(path)
    except OSError:
        return emit({"ok": False, "error": "Not a folder"})
    budget = max(1, int(args.budget))
    deadline = time.monotonic() + max(1, int(args.ms)) / 1000.0
    limit = int(args.limit)
    network = is_network_dir(path)  # there, one entry can be a round trip
    children = []  # [name, size, is_dir]
    level = [(path, -1)]
    total = files = dirs = seen = depth = 0
    linked = set()
    complete = True
    while level and complete:
        nxt = []
        for i, (cur, owner0) in enumerate(level):
            if seen >= budget or ((network or i % 32 == 0) and time.monotonic() >= deadline):
                complete = False
                break
            try:
                if os.stat(cur, follow_symlinks=False).st_dev != root_dev:
                    continue
                it = os.scandir(cur)
            except OSError:
                continue
            with it:
                for e in it:
                    seen += 1
                    if network and seen % 16 == 0 and time.monotonic() >= deadline:
                        complete = False
                        break
                    try:
                        is_dir = e.is_dir(follow_symlinks=False)
                        is_reg = e.is_file(follow_symlinks=False)
                        sz = 0
                        if is_reg:
                            st = e.stat(follow_symlinks=False)
                            if st.st_nlink <= 1:
                                sz = st.st_size
                            elif st.st_ino not in linked:
                                linked.add(st.st_ino)
                                sz = st.st_size
                    except OSError:
                        continue
                    owner = owner0
                    if owner < 0:
                        children.append([e.name, sz, is_dir])
                        owner = len(children) - 1
                    else:
                        children[owner][1] += sz
                    if is_dir:
                        dirs += 1
                        nxt.append((e.path, owner))
                    elif is_reg:
                        files += 1
                        total += sz
        if complete:
            depth += 1
        level = nxt
    children.sort(key=lambda c: c[1], reverse=True)
    if limit >= 0:
        children = children[:limit]
    base = "" if path == "/" else path
    return emit({
        "ok": True, "backend": "python", "path": path, "total": total, "files": files, "dirs": dirs,
        "entries": seen, "depth": depth, "complete": complete,
        "children": [{"path": f"{base}/{n}", "name": n, "size": sz, "isDir": d, "kind": kind_from_name(n, d)}
                     for n, sz, d in children],
    })


def cmd_eject(args: argparse.Namespace) -> int:
    mnt = args.mount or ""
    for cmd in (["gio", "mount", "-u", mnt], ["udisksctl", "unmount", "-b", mnt]):
        try:
            if subprocess.run(cmd, capture_output=True, timeout=10).returncode == 0:
                return emit({"ok": True, "backend": "python"})
        except (OSError, subprocess.TimeoutExpired):
            continue
    return emit({"ok": False, "error": "Failed to eject mount"}, 1)


def cmd_compress(args: argparse.Namespace) -> int:
    paths = [os.path.abspath(expand_path(p)) for p in json.loads(args.paths_json or "[]")]
    dest = os.path.abspath(expand_path(args.dest))
    if not paths:
        return emit({"ok": False, "error": "No paths provided"}, 1)
    parents = [os.path.dirname(p) or "/" for p in paths]
    try:
        base_dir = os.path.commonpath(parents) or "/"
    except ValueError:
        base_dir = "/"
    rel_paths = [os.path.relpath(p, base_dir) for p in paths]
    try:
        if os.path.exists(dest):
            os.remove(dest)
    except OSError:
        pass
    try:
        r = subprocess.run(["zip", "-r", "-q", dest, *rel_paths], cwd=base_dir, capture_output=True, text=True, timeout=120)
        if r.returncode == 0:
            return emit({"ok": True, "backend": "python", "dest": dest})
        err = (r.stderr or r.stdout or "zip failed").strip()
        return emit({"ok": False, "error": err}, 1)
    except (OSError, subprocess.TimeoutExpired) as e:
        return emit({"ok": False, "error": str(e)}, 1)


def cmd_chmod(args: argparse.Namespace) -> int:
    path = expand_path(args.path)
    try:
        val = int(args.mode, 8)
        os.chmod(path, val)
        st = os.stat(path)
        perms = stat.S_IMODE(st.st_mode)
        return emit({
            "ok": True,
            "backend": "python",
            "mode": f"{perms:04o}",
            "modeStr": stat.filemode(st.st_mode)[1:10],
            "modeBits": int(perms),
            "isExecutable": (not stat.S_ISDIR(st.st_mode)) and bool(st.st_mode & 0o111),
        })
    except (OSError, ValueError) as exc:
        return emit({"ok": False, "error": str(exc)}, 1)


def cmd_checksum(args: argparse.Namespace) -> int:
    import hashlib
    path = expand_path(args.path)
    if not os.path.isfile(path):
        return emit({"ok": False, "error": "Not a readable file"}, 1)
    h256 = hashlib.sha256()
    hmd5 = hashlib.md5()
    try:
        with open(path, "rb") as f:
            while True:
                buf = f.read(256 * 1024)
                if not buf:
                    break
                h256.update(buf)
                hmd5.update(buf)
        return emit({"ok": True, "backend": "python", "path": path, "sha256": h256.hexdigest(), "md5": hmd5.hexdigest()})
    except OSError as exc:
        return emit({"ok": False, "error": str(exc)}, 1)


def cmd_archive_list(args: argparse.Namespace) -> int:
    path = expand_path(args.path)
    lower = path.lower()
    entries: list[str] = []
    try:
        if lower.endswith((".zip", ".jar", ".apk", ".cbz")):
            import zipfile
            with zipfile.ZipFile(path, "r") as zf:
                entries = zf.namelist()
        elif lower.endswith((".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz")):
            import tarfile
            with tarfile.open(path, "r:*") as tf:
                entries = [m.name + ("/" if m.isdir() else "") for m in tf.getmembers()]
        else:
            r = subprocess.run(["7z", "l", "-slt", path], capture_output=True, text=True, timeout=15)
            if r.returncode == 0:
                in_list = False
                for line in r.stdout.splitlines():
                    if line.strip() == "----------":
                        in_list = True
                        continue
                    if in_list and line.startswith("Path = "):
                        entries.append(line[7:])
    except Exception as exc:
        return emit({"ok": False, "error": str(exc)}, 1)
    return emit({
        "ok": True,
        "backend": "python",
        "path": path,
        "totalCount": len(entries),
        "entries": [{"name": e, "isDir": e.endswith("/")} for e in entries[:500]],
    })


def cmd_complete(args: argparse.Namespace) -> int:
    prefix = expand_path(args.prefix or "") or (str(Path.home()) + "/")
    if prefix.endswith("/"):
        d, stem = prefix, ""
    else:
        d, stem = os.path.dirname(prefix) or "/", os.path.basename(prefix)
    low = stem.lower()
    show_hidden = stem.startswith(".")
    matches = []
    try:
        with os.scandir(d) as it:
            for ent in it:
                if not ent.is_dir(follow_symlinks=True):
                    continue
                if not show_hidden and ent.name.startswith("."):
                    continue
                if low and not ent.name.lower().startswith(low):
                    continue
                matches.append(ent.path.rstrip("/") + "/")
    except OSError:
        pass
    matches.sort()
    return emit({"ok": True, "backend": "python", "items": matches[:16]})


def cmd_batch_rename(args: argparse.Namespace) -> int:
    flat = json.loads(args.pairs_json or "[]")
    if len(flat) < 2 or len(flat) % 2 != 0:
        return emit({"ok": False, "error": "Invalid rename pairs"}, 1)
    tag = f"{os.getpid()}-{int(time.time())}"
    staged = []
    errs = []
    for i in range(0, len(flat), 2):
        s, d = expand_path(flat[i]), expand_path(flat[i + 1])
        if s == d:
            continue
        tmp = os.path.join(os.path.dirname(s), f".fm-br-{tag}-{i // 2}")
        try:
            os.rename(s, tmp)
            staged.append((s, d, tmp))
        except OSError as exc:
            errs.append(f"{os.path.basename(s)}: {exc}")
    done = []
    for s, d, tmp in staged:
        try:
            os.rename(tmp, d)
            done.append({"from": s, "to": d})
        except OSError as exc:
            errs.append(f"{os.path.basename(d)}: {exc}")
            try:
                os.rename(tmp, s)
            except OSError:
                pass
    return emit({"ok": bool(done or not errs), "backend": "python", "count": len(done), "renamed": done, "errors": errs}, 0 if (done or not errs) else 1)


# Weakest first: a folder shows the strongest state of what it holds.
GIT_STATES = ["committed", "untracked", "added", "staged", "modified", "conflict"]


def cmd_git_status(args: argparse.Namespace) -> int:
    path = expand_path(args.path)

    def git(*cmd: str) -> tuple[bool, str]:
        try:
            res = subprocess.run(["git", *cmd], cwd=path, capture_output=True, encoding="utf-8", errors="replace")
        except OSError:  # no git, or the folder is gone
            return False, ""
        return res.returncode == 0, res.stdout

    in_repo, where = git("rev-parse", "--absolute-git-dir", "--show-prefix")
    # Runs on every folder opened, so a downloaded repository must not get to start its fsmonitor.
    ok, status = in_repo and git("--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain", "-z",
                                 "--no-renames", "--untracked-files=normal", "--", ".") or (False, "")
    if not ok:
        return emit({"ok": True, "gitDir": "", "states": {}})
    git_dir, prefix = where.removesuffix("\n").split("\n", 1)
    # Fails before the first commit: nothing is committed then.
    committed = {name for name in git("ls-tree", "-z", "--name-only", "HEAD")[1].split("\0") if name}

    states = dict.fromkeys(committed, "committed")
    for record in status.split("\0"):
        xy, file = record[:2], record[3:]
        name, _, inside = file.removeprefix(prefix).partition("/")
        # An untracked folder is reported as itself, also from within.
        if not file.startswith(prefix) or not name:
            continue
        if "U" in xy or xy in ("AA", "DD"):
            state = "conflict"
        elif xy == "??":
            state = "untracked"
        elif xy[1] in "MDT":
            state = "modified"
        elif "A" in xy and not (inside and name in committed):
            state = "added"
        else:
            state = "staged"
        states[name] = max(states.get(name, state), state, key=GIT_STATES.index)

    base = path.rstrip("/") + "/"
    return emit({"ok": True, "gitDir": git_dir, "states": {base + n: s for n, s in states.items()}})


def cmd_watch(args: argparse.Namespace) -> int:
    import select
    is_trash = (args.path == "trash")
    path = "trash" if is_trash else expand_path(args.path)
    last_sig = None
    # Polling: over a network, less often and without listing the folder each time.
    network = not is_trash and is_network_dir(path)
    while True:
        r, _, _ = select.select([sys.stdin], [], [], 5.0 if network else 1.0)
        if r:
            line = sys.stdin.readline()
            if not line or "stop" in line or "quit" in line:
                return 0
        if is_trash:
            sigs = []
            for base, _mp, _ih in discover_trash_dirs():
                for sub in ("info", "files"):
                    p = str(base / sub)
                    try:
                        st = os.stat(p)
                        sigs.append((p, st.st_mtime_ns, len(os.listdir(p))))
                    except OSError:
                        sigs.append((p, None, 0))
            sig = tuple(sigs)
        else:
            try:
                st = os.stat(path)
                sig = (st.st_mtime_ns, 0 if network else len(os.listdir(path)))
            except OSError:
                sig = None
        if last_sig is not None and sig != last_sig:
            sys.stdout.write(json.dumps({"event": "changed", "path": path}) + "\n")
            sys.stdout.flush()
        last_sig = sig


def main() -> int:
    ap = argparse.ArgumentParser(add_help=False)
    sub = ap.add_subparsers(dest="cmd")

    sub.add_parser("ping")
    p_list = sub.add_parser("list")
    p_list.add_argument("--path", default=str(Path.home()))
    p_list.add_argument("--hidden", default="0")
    p_list.add_argument("--rev", default="")
    # Only the C++ helper prints partial listings; here they are accepted and ignored.
    p_list.add_argument("--stream", default="0")
    p_list.add_argument("--snapshot", default="0")

    p_search = sub.add_parser("search")
    p_search.add_argument("--root", default=str(Path.home()))
    p_search.add_argument("--query", default="")
    p_search.add_argument("--hidden", default="0")
    p_search.add_argument("--limit", default="200")

    sub.add_parser("roots")
    sub.add_parser("trash-list")
    p_tr = sub.add_parser("trash")
    p_tr.add_argument("--paths-json", default="[]")
    p_res = sub.add_parser("trash-restore")
    p_res.add_argument("--names-json", default="[]")
    p_del = sub.add_parser("trash-delete")
    p_del.add_argument("--names-json", default="[]")
    sub.add_parser("trash-empty")

    p_rec = sub.add_parser("recent")
    p_rec.add_argument("--limit", default="36")

    p_mk = sub.add_parser("mkdir")
    p_mk.add_argument("--parent", default=str(Path.home()))
    p_mk.add_argument("--name", default="")

    p_tc = sub.add_parser("touch")
    p_tc.add_argument("--parent", default=str(Path.home()))
    p_tc.add_argument("--name", default="New document.txt")

    p_rn = sub.add_parser("rename")
    p_rn.add_argument("--path", default="")
    p_rn.add_argument("--name", default="")

    p_br = sub.add_parser("batch-rename")
    p_br.add_argument("--pairs-json", default="[]")

    p_mt = sub.add_parser("meta")
    p_mt.add_argument("--path", default="")

    p_cm = sub.add_parser("chmod")
    p_cm.add_argument("--path", default="")
    p_cm.add_argument("--mode", default="")

    p_cs = sub.add_parser("checksum")
    p_cs.add_argument("--path", default="")

    p_al = sub.add_parser("archive-list")
    p_al.add_argument("--path", default="")

    p_co = sub.add_parser("complete")
    p_co.add_argument("--prefix", default="")

    p_wa = sub.add_parser("watch")
    p_wa.add_argument("--path", default=str(Path.home()))

    p_gs = sub.add_parser("git-status")
    p_gs.add_argument("--path", default=str(Path.home()))

    p_ds = sub.add_parser("dirsize")
    p_ds.add_argument("--path", default=str(Path.home()))
    p_ds.add_argument("--budget", default="200000")
    p_ds.add_argument("--ms", default="1500")
    p_ds.add_argument("--limit", default="8")

    p_du = sub.add_parser("du")
    p_du.add_argument("--path", default=str(Path.home()))
    p_du.add_argument("--limit", default="6")

    p_md = sub.add_parser("mount-device")
    p_md.add_argument("--device", default="")

    p_ej = sub.add_parser("eject")
    p_ej.add_argument("--mount", default="")

    p_cp = sub.add_parser("compress")
    p_cp.add_argument("--paths-json", default="[]")
    p_cp.add_argument("--dest", default="")


    p_mv = sub.add_parser("move")
    p_mv.add_argument("--paths-json", default="[]")
    p_mv.add_argument("--dest", default="")

    p_cy = sub.add_parser("copy")
    p_cy.add_argument("--paths-json", default="[]")
    p_cy.add_argument("--dest", default="")

    args, _unknown = ap.parse_known_args()
    handlers = {
        "ping": lambda _a: emit({"ok": True, "backend": "python", "version": 2}),
        "list": cmd_list,
        "search": cmd_search,
        "roots": cmd_roots,
        "trash-list": cmd_trash_list,
        "trash": cmd_trash,
        "trash-restore": cmd_trash_restore,
        "trash-delete": cmd_trash_delete,
        "trash-empty": cmd_trash_empty,
        "recent": cmd_recent,
        "mkdir": cmd_mkdir,
        "touch": cmd_touch,
        "rename": cmd_rename,
        "batch-rename": cmd_batch_rename,
        "meta": cmd_meta,
        "chmod": cmd_chmod,
        "checksum": cmd_checksum,
        "archive-list": cmd_archive_list,
        "complete": cmd_complete,
        "watch": cmd_watch,
        "git-status": cmd_git_status,
        "du": cmd_du,
        "dirsize": cmd_dirsize,
        "mount-device": cmd_mount_device,
        "eject": cmd_eject,
        "compress": cmd_compress,
        "move": cmd_move,
        "copy": cmd_copy,
    }
    fn = handlers.get(args.cmd)
    if not fn:
        return emit({"ok": False, "error": f"Unknown command: {args.cmd}"}, 1)
    return fn(args)


if __name__ == "__main__":
    raise SystemExit(main())
