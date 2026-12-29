#!/usr/bin/env python3
"""The relief Now Playing goes from song to song without a jump, in a skip and in a mix."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
COLOURS = {"neon": "#e0218a", "c0": "#c4551d", "c1": "#1f8a70", "c2": "#6b3fd4", "c3": "#d9a514"}

with tempfile.TemporaryDirectory(prefix="ii-music-turn-") as tmp:
    for name, colour in COLOURS.items():
        cover = Image.new("RGB", (640, 640), colour)
        draw = ImageDraw.Draw(cover)
        draw.ellipse((120, 120, 520, 520), fill="#f4ead8")
        draw.rectangle((280, 0, 360, 640), fill="#1b1720")
        cover.save(f"{tmp}/{name}.png")
    env = {**os.environ, "RELIEF_COVERS": tmp, "MUSIC_FAKE": "empty", "MUSIC_TIMEOUT": "50", "MUSIC_ISOLATE_XDG": "1", "II_SANDBOX": "1"}
    runs = [subprocess.Popen([sys.executable, str(HERE / "run_test.py"), "relief_turn.qml"], env={**env, "TURN_TAB": tab},
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for tab in ("", "lyrics")]
    outs = [run.communicate()[0] for run in runs]
bad = []
for tab, out in zip(("cover", "lyrics"), outs):
    print("==", tab)
    print("\n".join(x for x in out.splitlines() if any(n in x for n in ("PASS", "FAIL", "fastest"))))
    bad += [x for x in out.splitlines() if any(n in x for n in ("FAIL ", "Relief", "ReferenceError"))
            and any(n in x for n in ("FAIL ", "TypeError", "ReferenceError", "Unable to assign", "Binding loop"))]
print("\n".join(bad))
sys.exit(0 if all("RESULT PASS" in out for out in outs) and not bad else 1)
