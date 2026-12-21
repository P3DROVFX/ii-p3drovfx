#!/usr/bin/env python3
"""Read ahead the file pages the shell needs at login, before it faults them in.

A boot trace showed the shell's GUI thread waiting ~1-1.4 s on page faults while
the bar built: libraries, fonts and QML caches came off a cold disk one fault at a
time. `warm` asks the kernel to read the pages the previous session used, all at
once and asynchronously (posix_fadvise WILLNEED: no root, returns immediately),
while the shell is still loading its config. `record <pid>` writes that list from a
running shell: the pages of every file it maps that it has touched.

  preload.py warm              # qs-guard.sh, just before starting the shell
  preload.py record <pid>      # qs-guard.sh, once the shell has settled
"""

import mmap
import os
import sys
from pathlib import Path

MANIFEST = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "quickshell" / "preload.list"
PAGE = mmap.PAGESIZE
# Shared by every process, and a few pages of it are always cached already.
SKIP = ("/usr/lib/locale/locale-archive",)
GAP = 64  # pages: merge ranges closer than this, fewer and larger reads


def touched_ranges(pid):
    """{path: [(offset, length)]} of file pages mapped *and present* in `pid`.

    Page-cache residency would list whole libraries (LLVM alone is 140 MB) since
    the cache keeps them once anything read them; the process's own page tables
    (pagemap bit 63) say which pages the shell itself touched.
    """
    pages = {}
    with open(f"/proc/{pid}/maps") as maps, open(f"/proc/{pid}/pagemap", "rb") as pagemap:
        for line in maps:
            parts = line.split(maxsplit=5)
            if len(parts) < 6:
                continue
            path = parts[5].rstrip("\n")
            if not path.startswith("/") or path.startswith(("/dev/", "/memfd:")) or path in SKIP:
                continue
            lo, hi = (int(x, 16) for x in parts[0].split("-"))
            base = int(parts[2], 16) // PAGE
            pagemap.seek(lo // PAGE * 8)
            raw = pagemap.read((hi - lo) // PAGE * 8)
            present = pages.setdefault(path, set())
            for i in range(len(raw) // 8):
                if raw[i * 8 + 7] & 0x80:
                    present.add(base + i)
    out = {}
    for path, present in pages.items():
        if not present or not os.path.isfile(path):
            continue
        ranges, start, last = [], None, None
        for i in sorted(present):
            if start is None:
                start = i
            elif i - last > GAP:
                ranges.append((start, last + 1))
                start = i
            last = i
        ranges.append((start, last + 1))
        out[path] = [(a * PAGE, (b - a) * PAGE) for a, b in ranges]
    return out


def loaded_sources(mapped):
    """QML/JS sources and qmldirs behind the .qmlc files the shell mapped.

    The QML loader still opens each source (through its filevfs symlink) and reads
    every qmldir with read(), not mmap, so they never show up in the page tables:
    at login that was the loader blocked in read() for ~2 s after the bar. A .qmlc
    is named sha1(<filevfs path>), which maps it back to its source.
    """
    import hashlib
    qmlc = {Path(p).name for p in mapped if p.endswith(".qmlc")}
    vfs = MANIFEST.parent / "filevfs"
    out = []
    for root in vfs.glob("*/qs"):
        hits, qmldirs = [], []
        for d, _, files in os.walk(root):
            for f in files:
                path = os.path.join(d, f)
                if f == "qmldir":
                    qmldirs.append(path)
                elif f.endswith((".qml", ".js", ".mjs")) and hashlib.sha1(path.encode()).hexdigest() + ".qmlc" in qmlc:
                    hits.append(path)
        if hits:  # only the shell that is running: other configs have their own filevfs
            out += hits + qmldirs
    return out


def record(pid):
    lines, total = [], 0
    touched = touched_ranges(pid)
    for path, ranges in sorted(touched.items()):
        for off, length in ranges:
            lines.append(f"{off}\t{length}\t{path}")
            total += length
    sources = loaded_sources(touched)
    lines += [f"0\t0\t{path}" for path in sources]  # length 0: the whole file
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    tmp = MANIFEST.with_suffix(".tmp")
    tmp.write_text("\n".join(lines) + "\n")
    tmp.replace(MANIFEST)
    print(f"{len(lines)} ranges, {total / 1048576:.0f} MB mapped + {len(sources)} sources -> {MANIFEST}")


def warm():
    """One request at a time, in manifest order: mapped pages, then QML sources.

    Eight threads opening files at once saturated the disk right as Hyprland brought
    up the GPU at login, and it stalled ~1.7 s (boot trace 2026-12-11 00:24); the
    serial version left the start calm.
    """
    try:
        lines = MANIFEST.read_text().splitlines()
    except OSError:
        return
    fds = {}
    for line in lines:
        try:
            off, length, path = line.split("\t", 2)
            if path not in fds:
                fds[path] = os.open(path, os.O_RDONLY)
            os.posix_fadvise(fds[path], int(off), int(length), os.POSIX_FADV_WILLNEED)
        except (OSError, ValueError):
            continue
    for fd in fds.values():
        os.close(fd)


if __name__ == "__main__":
    if sys.argv[1:2] == ["record"] and len(sys.argv) == 3:
        record(int(sys.argv[2]))
    elif sys.argv[1:] == ["warm"]:
        warm()
    else:
        sys.exit(__doc__)
