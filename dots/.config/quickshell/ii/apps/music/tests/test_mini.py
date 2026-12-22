"""The mini player surface and its corners. Needs a layer-shell compositor (MUSIC_KWIN). Offline, isolated state."""
import os
import subprocess
import sys
from pathlib import Path

if not os.environ.get("MUSIC_KWIN"):
    print("mini skipped (no MUSIC_KWIN)")
    sys.exit(0)
HERE = Path(__file__).resolve().parent
run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "mini.qml"], capture_output=True, text=True, check=False,
                     env={**os.environ, "MUSIC_TIMEOUT": "30"})
out = run.stdout + run.stderr
for line in out.splitlines():
    if "PASS " in line or "FAIL " in line:
        print(line)
bad = [x for x in out.splitlines() if any(n in x for n in ("FAIL ", "TypeError", "ReferenceError", "Binding loop"))]
if run.returncode or bad or "DONE" not in out or out.count("PASS ") != 5:
    sys.exit(f"mini failed ({run.returncode}, {out.count('PASS ')} passed)\n{out[-4000:]}")
print("mini OK")
