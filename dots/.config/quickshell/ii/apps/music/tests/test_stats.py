"""MusicStats: play counts, periods, episode marks. Offline, isolated state, no audio."""
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "stats.qml"], capture_output=True, text=True, check=False)
out = run.stdout + run.stderr
for line in out.splitlines():
    if "PASS " in line or "FAIL " in line:
        print(line)
bad = [x for x in out.splitlines() if any(n in x for n in ("FAIL ", "TypeError", "ReferenceError", "Binding loop"))]
if run.returncode or bad or "DONE" not in out or out.count("PASS ") != 14:
    sys.exit(f"stats failed ({run.returncode}, {out.count('PASS ')} passed)\n{out[-4000:]}")
print("stats OK")
