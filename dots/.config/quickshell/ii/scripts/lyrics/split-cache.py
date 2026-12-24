#!/usr/bin/env python3
"""Split a provider's old single-file lyrics cache into one file per track.

usage: split-cache.py CACHE_DIR SOURCE

CACHE_DIR/SOURCE.json ({track key: lyrics}) becomes CACHE_DIR/SOURCE/<md5 of key>.json,
read by modules/common/utils/LyricsCache.qml. The old file is removed only once every
entry is on disk. The .split marker keeps the shell from running this again.
"""
import hashlib
import json
import os
import sys
import tempfile


def write(path, text):
    # The shell and the music app may both be splitting: never leave a partial file.
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def split(cache_dir, source):
    folder = os.path.join(cache_dir, source)
    old = os.path.join(cache_dir, source + ".json")
    os.makedirs(folder, exist_ok=True)
    try:
        with open(old, encoding="utf-8") as f:
            entries = json.load(f)
    except FileNotFoundError:
        entries = None
    except ValueError:
        entries = None  # unreadable for the shell as well; left where it is
    if isinstance(entries, dict):
        for key, data in entries.items():
            path = os.path.join(folder, hashlib.md5(key.encode("utf-8", "surrogatepass")).hexdigest() + ".json")
            if not os.path.exists(path):
                write(path, json.dumps({"key": key, "data": data}, ensure_ascii=False, separators=(",", ":")))
        try:
            os.unlink(old)
        except FileNotFoundError:
            pass
    write(os.path.join(folder, ".split"), "1\n")


if __name__ == "__main__":
    split(sys.argv[1], sys.argv[2])
