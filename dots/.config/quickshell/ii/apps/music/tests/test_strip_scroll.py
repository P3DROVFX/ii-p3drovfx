"""Sideways, Shift and vertical wheel over card strips and paged blocks, with a synthetic wheel."""
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "strip_scroll.qml"],
                     env={**os.environ, "MUSIC_FAKE": "empty", "II_SANDBOX": "1"}, capture_output=True, text=True, check=False)
out = run.stdout + run.stderr
bad = [x for x in out.splitlines() if any(n in x for n in ("_FAIL", "TypeError", "ReferenceError", "is not a type"))]
if run.returncode or bad or "STRIP_SCROLL_OK" not in out:
    sys.exit(f"strip scroll failed ({run.returncode})\n" + "\n".join(bad) + out[-3000:])
print("strip scroll OK")
