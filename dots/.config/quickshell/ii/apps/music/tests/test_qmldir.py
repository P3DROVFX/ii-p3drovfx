#!/usr/bin/env python3
"""Every component of the app is in its qmldir, and every type it names can be found.

Stock Quickshell resolves the files of apps/music only through the qmldir. Our patched build
also finds unlisted files beside the one that uses them, so a missing entry opens here and
keeps the whole app from opening for everybody else.
"""

import re
import sys
from pathlib import Path

MUSIC = Path(__file__).resolve().parents[1]
CODE = re.compile(r"/\*.*?\*/|//[^\n]*|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'", re.S)


def code(path):
    # A comment marker inside a string is part of the string, and the other way round.
    return CODE.sub(lambda m: '""' if m[0][0] in "\"'" else " ", path.read_text(encoding="utf-8"))


def main():
    listed = {}
    for line in (MUSIC / "qmldir").read_text().splitlines():
        parts = line.split()
        if parts and parts[-1].endswith(".qml"):
            listed[parts[-1]] = parts[-3]
    files = [p for p in MUSIC.rglob("*.qml") if p.relative_to(MUSIC).parts[0] != "tests"]
    present = {str(p.relative_to(MUSIC)) for p in files}
    errors = [f"listed, but there is no such file: {f}" for f in sorted(set(listed) - present)]
    names = set(listed.values())
    for path in files:
        rel = str(path.relative_to(MUSIC))
        used = set(re.findall(r"\b([A-Z]\w*)\s*(?:\{|\.\w)", code(path)))
        for other in files:
            if other.stem in used and other != path and other.stem not in names:
                errors.append(f"{rel} uses {other.stem}, which is not in the qmldir")
    for error in sorted(errors):
        print("FAIL", error)
    if errors:
        return 1
    print(f"qmldir OK ({len(listed)} components)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
