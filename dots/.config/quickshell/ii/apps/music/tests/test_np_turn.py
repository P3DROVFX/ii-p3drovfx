#!/usr/bin/env python3
"""Every other Now Playing goes from song to song without a jump, in a skip and in a mix.

test_np_turn.py [style...]   needs MUSIC_KWIN (a virtual compositor) for the real renderer."""
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
COLOURS = {"neon": "#e0218a", "c0": "#c4551d", "c1": "#1f8a70", "c2": "#6b3fd4", "c3": "#d9a514"}
WRONG = ("TypeError", "ReferenceError", "Unable to assign", "Binding loop", "is not a type", "Cannot assign", "ShaderEffect")


def run(style, covers):
    env = {**os.environ, "RELIEF_COVERS": covers, "TURN_STYLE": style, "MUSIC_FAKE": "empty", "MUSIC_TIMEOUT": os.environ.get("MUSIC_TIMEOUT", "60"),
           "MUSIC_ISOLATE_XDG": "1", "II_SANDBOX": "1"}
    if os.environ.get("TURN_OUT"):
        env["TURN_OUT"] = f"{os.environ['TURN_OUT']}/{style}"
        os.makedirs(env["TURN_OUT"], exist_ok=True)
    done = subprocess.run([sys.executable, str(HERE / "run_test.py"), "np_turn.qml"], env=env, capture_output=True, text=True, check=False)
    out = done.stdout + done.stderr
    lines = [x for x in out.splitlines() if any(n in x for n in ("PASS", "FAIL", "fastest"))]
    bad = sorted({x for x in out.splitlines() if any(n in x for n in WRONG) and "/nowplaying/" in x})
    ok = "RESULT PASS" in out and not bad
    return ok, f"== {style}\n" + "\n".join(lines + bad[:12] + ([] if lines else out.splitlines()[-15:]))


with tempfile.TemporaryDirectory(prefix="ii-music-turn-") as tmp:
    for name, colour in COLOURS.items():
        cover = Image.new("RGB", (640, 640), colour)
        draw = ImageDraw.Draw(cover)
        draw.ellipse((120, 120, 520, 520), fill="#f4ead8")
        draw.rectangle((280, 0, 360, 640), fill="#1b1720")
        cover.save(f"{tmp}/{name}.png")
    styles = sys.argv[1:] or ["classic", "cover", "clean", "marquee", "curtain"]
    with ThreadPoolExecutor(int(os.environ.get("TURN_JOBS", "2"))) as pool:
        results = list(pool.map(lambda s: run(s, tmp), styles))
for ok, text in results:
    print(text)
sys.exit(0 if all(ok for ok, _ in results) else 1)
