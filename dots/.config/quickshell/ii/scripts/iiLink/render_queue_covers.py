#!/usr/bin/env python3
"""Small covers for the PC's queue on the phone (PROTOCOL.md, "The PC's queue").

  render_queue_covers.py <cache_dir>

One JSON line on stdin, [{"key": "<md5>", "src": "<http(s) or file URL>"}, …]: not in argv,
where a media server's token in a URL would show. Prints each key once
<cache_dir>/<key>.jpg is there; a cover that fails is only left out.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

SIZE = 160
MAX_BATCH = 64
MAX_BYTES = 16 * 1024 * 1024
KEEP = 600
KEY_RE = re.compile(r"^[0-9a-f]{32}$")


def read(src: str) -> bytes:
    url = urllib.parse.urlsplit(src)
    if url.scheme in ("http", "https"):
        with urllib.request.urlopen(src, timeout=10) as reply:
            data = reply.read(MAX_BYTES + 1)
    else:
        path = urllib.parse.unquote(url.path) if url.scheme == "file" else src
        with open(path, "rb") as f:
            data = f.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("too large")
    return data


def render(cache_dir: str, key: str, src: str, magick: str) -> bool:
    dest = os.path.join(cache_dir, f"{key}.jpg")
    if os.path.isfile(dest) and os.path.getsize(dest) > 0:
        os.utime(dest)
        return True
    fd, tmp = tempfile.mkstemp(prefix=".tmp-", suffix=".jpg", dir=cache_dir)
    os.close(fd)
    try:
        done = subprocess.run(
            [magick, "-[0]", "-auto-orient", "-thumbnail", f"{SIZE}x{SIZE}^", "-gravity", "center",
             "-extent", f"{SIZE}x{SIZE}", "-quality", "82", f"jpg:{tmp}"],
            input=read(src), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20,
        )
        if done.returncode != 0 or os.path.getsize(tmp) == 0:
            return False
        os.replace(tmp, dest)
        return True
    except (OSError, ValueError, subprocess.SubprocessError):
        return False
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def prune(cache_dir: str) -> None:
    files = sorted((e for e in os.scandir(cache_dir) if e.name.endswith(".jpg")),
                   key=lambda e: e.stat().st_mtime, reverse=True)
    for entry in files[KEEP:]:
        os.unlink(entry.path)


def main() -> int:
    cache_dir = sys.argv[1]
    jobs = {str(j["key"]): str(j["src"]) for j in json.loads(sys.stdin.readline())[:MAX_BATCH]}
    magick = shutil.which("magick") or shutil.which("convert")
    if not magick:
        return 1
    os.makedirs(cache_dir, mode=0o700, exist_ok=True)
    with ThreadPoolExecutor(4) as pool:
        work = {pool.submit(render, cache_dir, k, s, magick): k for k, s in jobs.items() if KEY_RE.match(k) and s}
        for job in as_completed(work):
            if job.result():
                print(work[job], flush=True)
    prune(cache_dir)
    return 0


if __name__ == "__main__":
    sys.exit(main())
