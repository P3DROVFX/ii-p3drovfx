#!/usr/bin/env python3
"""
Real Space Lens storage analyzer backend for Expressive File Manager (Phase 13C).
Uses native `du -x -B1 --max-depth=3` for fast, complete, exact directory breakdown
of all Home / drive folders (Downloads, Projects, Pictures, Videos, .cache, .local,
.config, etc.), grouping into "System (outside Home)" ONLY bytes outside $HOME.
Also scans real user folders for SHA-256 verified duplicates, huge files (>= 1 GB),
and forgotten files (> 1 year untouched). Zero mock data.
"""

import hashlib
import json
import os
import subprocess
import sys
import time
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

SKIP_DIR_NAMES = {
    ".git", "node_modules", "__pycache__", ".venv", "venv",
    ".Trash-1000", "Trash", ".cache", ".local", ".config", ".mozilla",
}
CACHE_DIR = Path.home() / ".cache" / "ii-filemanager"
CACHE_TTL = 600  # 10 minutes
HUE_CYCLE = ["primary", "tertiary", "blue", "amber", "violet", "rose", "secondary"]
GB = 1024 ** 3
MB = 1024 ** 2
YEAR_SEC = 365 * 86400

EXT_KIND = {
    "png": "image", "jpg": "image", "jpeg": "image", "webp": "image", "gif": "image", "bmp": "image", "svg": "image",
    "mp4": "video", "mkv": "video", "webm": "video", "mov": "video", "avi": "video",
    "mp3": "audio", "flac": "audio", "ogg": "audio", "opus": "audio", "wav": "audio",
    "pdf": "pdf", "doc": "doc", "docx": "doc", "xls": "sheet", "xlsx": "sheet", "ppt": "slides", "pptx": "slides",
    "zip": "archive", "tar": "archive", "gz": "archive", "xz": "archive", "zst": "archive", "7z": "archive", "rar": "archive",
    "iso": "iso", "img": "iso", "appimage": "app", "exe": "app", "deb": "app", "rpm": "app",
    "py": "code", "js": "code", "ts": "code", "tsx": "code", "qml": "code", "cpp": "code", "rs": "code", "go": "code",
}


def kind_of(name: str) -> str:
    low = name.lower()
    if "." not in low:
        return "text"
    return EXT_KIND.get(low.rsplit(".", 1)[-1], "text")


def partial_hash(path: str, chunk: int = 16384) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read(chunk))
    return h.hexdigest()


def full_hash(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            buf = f.read(262144)
            if not buf:
                break
            h.update(buf)
    return h.hexdigest()


def cache_path_for(mount: str) -> Path:
    key = hashlib.md5(f"v2:{mount}".encode("utf-8")).hexdigest()[:12]
    return CACHE_DIR / f"spacelens-{key}.json"


def _du_single(entry_path: str, max_depth: int) -> dict[str, int]:
    out: dict[str, int] = {}
    try:
        proc = subprocess.run(
            ["du", "-x", "-B1", f"--max-depth={max_depth}", entry_path],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=25,
            check=False,
        )
        for line in proc.stdout.splitlines():
            if "\t" not in line:
                continue
            sz_s, p = line.split("\t", 1)
            try:
                sz = int(sz_s.strip())
            except ValueError:
                continue
            out[os.path.normpath(p)] = sz
    except Exception:
        pass
    return out


def du_tree(root_path: str, max_depth: int = 3) -> dict[str, int]:
    """Run parallel native `du -x -B1` across top-level entries for fast, complete folder breakdown."""
    root_norm = os.path.normpath(root_path)
    sizes: dict[str, int] = {}
    top_dirs: list[str] = []
    direct_files_bytes = 0

    try:
        root_dev = os.stat(root_norm).st_dev
    except OSError:
        root_dev = -1

    try:
        with os.scandir(root_norm) as it:
            for entry in it:
                try:
                    st = entry.stat(follow_symlinks=False)
                    if root_dev >= 0 and st.st_dev != root_dev:
                        continue
                    if entry.is_dir(follow_symlinks=False):
                        top_dirs.append(os.path.normpath(entry.path))
                    elif entry.is_file(follow_symlinks=False):
                        direct_files_bytes += int(st.st_size)
                except OSError:
                    continue
    except OSError:
        return sizes

    sub_depth = max(0, max_depth - 1)
    total = direct_files_bytes
    with ThreadPoolExecutor(max_workers=8) as pool:
        futs = [pool.submit(_du_single, d, sub_depth) for d in top_dirs]
        for fut in as_completed(futs):
            res = fut.result()
            sizes.update(res)
    for d in top_dirs:
        total += sizes.get(d, 0)
    sizes[root_norm] = total
    return sizes


def build_tree_from_du(root_path: str, sizes: dict[str, int]) -> dict:
    root_norm = os.path.normpath(root_path)
    children_map: dict[str, list[str]] = defaultdict(list)

    for p in sizes:
        if p == root_norm:
            continue
        parent = os.path.dirname(p)
        if parent in sizes:
            children_map[parent].append(p)

    def make_node(path: str, depth: int, hue_idx: int) -> dict:
        name = os.path.basename(path) or path
        kids_paths = children_map.get(path, [])
        kids_paths.sort(key=lambda cp: sizes.get(cp, 0), reverse=True)
        nodes = []
        if depth < 3:
            for idx, cp in enumerate(kids_paths[:12]):
                sz = sizes.get(cp, 0)
                if sz <= 0:
                    continue
                ch_hue_idx = idx if depth == 0 else hue_idx
                node = make_node(cp, depth + 1, ch_hue_idx)
                node["hue"] = HUE_CYCLE[ch_hue_idx % len(HUE_CYCLE)]
                nodes.append(node)
        return {
            "id": path,
            "name": name,
            "size": int(sizes.get(path, 0)),
            "isDir": True,
            "hue": HUE_CYCLE[hue_idx % len(HUE_CYCLE)],
            "children": nodes,
        }

    return make_node(root_norm, 0, 0)


def scan_user_waste(roots: list[str], root_dev: int) -> tuple[list[dict], list[dict], list[dict], int]:
    """Scan user directories for verified duplicates, huge files (>=1GB), and forgotten (>1yr)."""
    deadline = time.monotonic() + 3.5
    now_sec = time.time()
    by_size: dict[int, list[dict]] = defaultdict(list)
    huge_files: list[dict] = []
    forgotten_files: list[dict] = []
    scanned = 0

    for r in roots:
        if not os.path.isdir(r) or time.monotonic() > deadline:
            continue
        for dirpath, dirnames, filenames in os.walk(r, followlinks=False):
            if time.monotonic() > deadline:
                break
            kept = []
            for d in dirnames:
                if d in SKIP_DIR_NAMES or d.startswith("."):
                    continue
                full_d = os.path.join(dirpath, d)
                try:
                    st = os.lstat(full_d)
                    if root_dev >= 0 and st.st_dev != root_dev:
                        continue
                except OSError:
                    continue
                kept.append(d)
            dirnames[:] = kept

            for fname in filenames:
                if fname.startswith("."):
                    continue
                scanned += 1
                if scanned % 512 == 0 and time.monotonic() > deadline:
                    break
                full_f = os.path.join(dirpath, fname)
                try:
                    st = os.lstat(full_f)
                    if not os.path.isfile(full_f) or os.path.islink(full_f):
                        continue
                except OSError:
                    continue
                sz = int(st.st_size)
                if sz < MB:
                    continue
                mtime = float(st.st_mtime)
                rec = {
                    "path": full_f,
                    "name": fname,
                    "parent": dirpath,
                    "parentName": os.path.basename(dirpath) or "/",
                    "size": sz,
                    "mtimeMs": int(mtime * 1000),
                    "kind": kind_of(fname),
                }
                by_size[sz].append(rec)
                if sz >= GB:
                    huge_files.append(rec)
                if (now_sec - mtime) > YEAR_SEC and sz >= 5 * MB:
                    forgotten_files.append(rec)

    dup_groups = []
    hash_deadline = time.monotonic() + 2.0
    size_candidates = sorted(
        ((sz, grp) for sz, grp in by_size.items() if len(grp) > 1),
        key=lambda x: x[0] * (len(x[1]) - 1),
        reverse=True,
    )
    for sz, grp in size_candidates[:40]:
        if time.monotonic() > hash_deadline or len(dup_groups) >= 6:
            break
        partial_buckets = defaultdict(list)
        for item in grp:
            try:
                partial_buckets[partial_hash(item["path"])].append(item)
            except OSError:
                continue
        for pgrp in partial_buckets.values():
            if len(pgrp) < 2:
                continue
            full_buckets = defaultdict(list)
            for item in pgrp:
                if time.monotonic() > hash_deadline:
                    break
                try:
                    full_buckets[full_hash(item["path"])].append(item)
                except OSError:
                    continue
            for fgrp in full_buckets.values():
                if len(fgrp) > 1:
                    fgrp.sort(key=lambda x: x["mtimeMs"], reverse=True)
                    dup_groups.append({
                        "size": sz,
                        "wasted": sz * (len(fgrp) - 1),
                        "files": fgrp,
                    })

    dup_groups.sort(key=lambda g: g["wasted"], reverse=True)
    huge_files.sort(key=lambda x: x["size"], reverse=True)
    forgotten_files.sort(key=lambda x: x["size"], reverse=True)
    return dup_groups[:6], huge_files[:6], forgotten_files[:6], scanned


def scan_mount(mount: str) -> dict:
    mount_abs = os.path.abspath(mount)
    try:
        stv = os.statvfs(mount_abs)
        total_bytes = int(stv.f_frsize * stv.f_blocks)
        free_bytes = int(stv.f_frsize * stv.f_bavail)
        used_bytes = max(0, total_bytes - int(stv.f_frsize * stv.f_bfree))
    except OSError:
        total_bytes = used_bytes = free_bytes = 0

    home_path = str(Path.home())
    is_sys = (mount_abs == "/" and os.path.isdir(home_path))
    is_remote_or_phone = (
        mount_abs.startswith("/run/user/")
        or "/gvfs/" in mount_abs
        or "/ii-tools/" in mount_abs
    )
    scan_root = home_path if is_sys else mount_abs

    try:
        root_dev = os.stat(scan_root).st_dev
    except OSError:
        root_dev = -1

    # Keep FUSE/phone/network mounts fast (depth 1) so Wi-Fi/SFTP never stalls
    du_depth = 1 if is_remote_or_phone else 3
    sizes = du_tree(scan_root, max_depth=du_depth)
    tree = build_tree_from_du(scan_root, sizes)

    # Also include large direct files sitting at the top level of external drives
    if not is_sys:
        try:
            with os.scandir(scan_root) as it:
                for entry in it:
                    if entry.is_file(follow_symlinks=False):
                        try:
                            sz = int(entry.stat(follow_symlinks=False).st_size)
                        except OSError:
                            continue
                        if sz >= 10 * MB:
                            tree["children"].append({
                                "id": os.path.normpath(entry.path),
                                "name": entry.name,
                                "size": sz,
                                "isDir": False,
                                "hue": HUE_CYCLE[len(tree["children"]) % len(HUE_CYCLE)],
                                "children": [],
                            })
            tree["children"].sort(key=lambda c: c["size"], reverse=True)
            tree["children"] = tree["children"][:12]
        except OSError:
            pass

    home_total = int(sizes.get(os.path.normpath(scan_root), tree.get("size", 0)))

    if is_sys:
        # Group into "System (outside Home)" ONLY bytes outside $HOME; keep all Home folders broken down in detail
        outside_home = max(0, used_bytes - home_total)
        if outside_home > 0:
            tree["children"].append({
                "id": "__system_os",
                "name": "System (outside Home)",
                "size": outside_home,
                "isDir": False,
                "hue": "outline",
                "children": [],
            })
        tree["children"].sort(key=lambda c: c["size"], reverse=True)
        tree["size"] = max(used_bytes, home_total)
        tree["name"] = "System"
    else:
        tree["size"] = max(tree.get("size", 0), used_bytes) if tree.get("size", 0) == 0 else tree.get("size", 0)

    if is_remote_or_phone:
        # Skip heavy SHA-256 duplicate hashing over SFTP/Wi-Fi phone mounts
        dup_groups, huge_files, forgotten_files, scanned_files = [], [], [], 0
    elif is_sys:
        waste_roots = [
            os.path.join(home_path, d)
            for d in ("Downloads", "Documents", "Pictures", "Videos", "Music", "Projects", "Desktop")
            if os.path.isdir(os.path.join(home_path, d))
        ]
        dup_groups, huge_files, forgotten_files, scanned_files = scan_user_waste(waste_roots, root_dev)
    else:
        dup_groups, huge_files, forgotten_files, scanned_files = scan_user_waste([mount_abs], root_dev)

    wasted_bytes = sum(g["wasted"] for g in dup_groups)
    stale_bytes = sum(f["size"] for f in forgotten_files)

    return {
        "ok": True,
        "mount": mount_abs,
        "scanRoot": scan_root,
        "total": total_bytes,
        "used": used_bytes,
        "free": free_bytes,
        "homeBytes": home_total,
        "scannedFiles": scanned_files,
        "tree": tree,
        "dupGroups": dup_groups,
        "huge": huge_files,
        "forgotten": forgotten_files,
        "wastedBytes": wasted_bytes,
        "staleBytes": stale_bytes,
        "reclaimableBytes": wasted_bytes + stale_bytes,
        "ts": int(time.time()),
    }


def scan_folder(folder: str) -> dict:
    """Size breakdown of one folder for the "space in this folder" page: no waste scan."""
    root_abs = os.path.normpath(os.path.abspath(folder))
    if not os.path.isdir(root_abs):
        return {"ok": False, "error": f"Not a folder: {root_abs}"}
    is_remote_or_phone = (
        root_abs.startswith("/run/user/")
        or "/gvfs/" in root_abs
        or "/ii-tools/" in root_abs
    )
    sizes = du_tree(root_abs, max_depth=1 if is_remote_or_phone else 3)
    tree = build_tree_from_du(root_abs, sizes)
    total = int(sizes.get(root_abs, 0))

    # du without -a lists folders only; the folder's own big files are what
    # people usually look for, so they get slices of their own.
    try:
        root_dev = os.stat(root_abs).st_dev
        with os.scandir(root_abs) as it:
            for entry in it:
                try:
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                if not entry.is_file(follow_symlinks=False) or st.st_dev != root_dev:
                    continue
                if total > 0 and st.st_size >= total * 0.01:
                    tree["children"].append({
                        "id": os.path.normpath(entry.path),
                        "name": entry.name,
                        "size": int(st.st_size),
                        "isDir": False,
                        "children": [],
                    })
    except OSError:
        pass

    # Colours are assigned by the page, which also re-roots on cached subtrees.
    kids = sorted(tree["children"], key=lambda c: c["size"], reverse=True)[:12]
    # One neutral slice for everything not shown, so the rings and tiles add
    # up to the folder's real size instead of leaving an unexplained gap.
    rest = total - sum(c["size"] for c in kids)
    if total > 0 and rest >= total * 0.005:
        kids.append({
            "id": "__rest",
            "name": "Smaller items",
            "size": rest,
            "isDir": False,
            "children": [],
        })
    tree["children"] = kids
    tree["size"] = total

    try:
        stv = os.statvfs(root_abs)
        free_bytes = int(stv.f_frsize * stv.f_bavail)
    except OSError:
        free_bytes = 0

    return {
        "ok": True,
        "path": root_abs,
        "total": total,
        "free": free_bytes,
        "shallow": is_remote_or_phone,
        "tree": tree,
        "ts": int(time.time()),
    }


def main() -> int:
    mount = sys.argv[1] if len(sys.argv) > 1 else "/"
    force = "--force" in sys.argv[2:]
    tree_only = "--tree-only" in sys.argv[2:]
    cpath = cache_path_for(("tree:" if tree_only else "") + os.path.abspath(mount))

    if not force and cpath.is_file():
        try:
            cached = json.loads(cpath.read_text(encoding="utf-8"))
            if time.time() - float(cached.get("ts", 0)) < CACHE_TTL and cached.get("ok"):
                print(json.dumps(cached))
                return 0
        except Exception:
            pass

    data = scan_folder(mount) if tree_only else scan_mount(mount)
    if not data.get("ok"):
        print(json.dumps(data))
        return 1
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        tmp = cpath.with_suffix(".tmp")
        tmp.write_text(json.dumps(data), encoding="utf-8")
        os.replace(tmp, cpath)
    except Exception:
        pass
    print(json.dumps(data))
    return 0


if __name__ == "__main__":
    sys.exit(main())
