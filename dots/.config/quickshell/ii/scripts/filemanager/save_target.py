#!/usr/bin/env python3
"""Check the file chooser's save targets against the disk.

Usage: save_target.py PATH...
Prints one JSON object per call: {"targets": [{"path", "exists", "isDir", "free"}]}.
"free" is PATH itself when nothing is there, otherwise the first "name (N).ext"
that is, with the same numbering the file manager uses for copies. The disk is
asked rather than the picker's listing, which leaves out hidden files and knows
nothing about a typed path in another folder.
"""

import json
import os
import sys
import time


def split_name(name: str) -> tuple[str, str]:
    stem, ext = os.path.splitext(name)
    if stem.lower().endswith(".tar") and len(stem) > 4:
        return stem[:-4], stem[-4:] + ext
    return stem, ext


def free_path(path: str, taken: set[str]) -> str:
    def is_free(candidate: str) -> bool:
        # lexists: a dangling symlink still occupies the name.
        return candidate not in taken and not os.path.lexists(candidate)

    if is_free(path):
        return path
    folder, name = os.path.split(path)
    stem, ext = split_name(name)
    for i in range(2, 10000):
        candidate = os.path.join(folder, f"{stem} ({i}){ext}")
        if is_free(candidate):
            return candidate
    return os.path.join(folder, f"{stem}-{time.time_ns()}{ext}")


def check(paths: list[str]) -> list[dict]:
    taken: set[str] = set()
    out = []
    for raw in paths:
        path = os.path.normpath(raw)
        free = free_path(path, taken)
        taken.add(free)
        out.append({
            "path": path,
            "exists": os.path.lexists(path),
            "isDir": os.path.isdir(path),
            "free": free,
        })
    return out


if __name__ == "__main__":
    print(json.dumps({"targets": check(sys.argv[1:])}))
