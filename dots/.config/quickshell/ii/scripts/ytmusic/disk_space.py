#!/usr/bin/env python3
"""Report available and total disk space for a target path using pure stdlib.

Walks up to the nearest existing parent directory so not-yet-created download
folders still report the correct filesystem stats.
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path


def probe_disk(raw_path: str) -> dict[str, object]:
    text = str(raw_path or "").strip()
    if not text:
        text = str(Path.home() / "Music" / "ii-music")
    target = Path(text).expanduser()
    if not target.is_absolute():
        target = Path.home() / target
    probe = target
    # Walk upward until we hit an existing directory (avoids FileNotFoundError
    # when the download folder or its parent does not exist yet).
    while not probe.exists():
        parent = probe.parent
        if parent == probe:
            break
        probe = parent
    if probe.is_file() or (not probe.is_dir() and probe.parent != probe):
        probe = probe.parent
    st = os.statvfs(probe)
    free_bytes = int(st.f_bavail * st.f_frsize)
    total_bytes = int(st.f_blocks * st.f_frsize)
    mount = probe
    while not os.path.ismount(mount) and mount.parent != mount:
        mount = mount.parent
    return {
        "ok": True,
        "freeBytes": free_bytes,
        "totalBytes": total_bytes,
        "checkedPath": str(probe),
        "mountPoint": str(mount),
    }


def main() -> int:
    raw = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        info = probe_disk(raw)
    except OSError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1
    print(json.dumps(info, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
