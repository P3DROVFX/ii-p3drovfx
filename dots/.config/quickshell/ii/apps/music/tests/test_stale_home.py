"""The saved home, offline and sign-in states (stale_home.qml)."""
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "stale_home.qml"], capture_output=True, text=True, check=False,
                     env={**os.environ, "MUSIC_TIMEOUT": "30", "II_SANDBOX": "1"})
out = run.stdout + run.stderr
bad = [x for x in out.splitlines() if any(n in x for n in ("FAIL", "TypeError", "ReferenceError"))]
if run.returncode or bad or "RESULT PASS" not in out:
    sys.exit(f"stale home failed ({run.returncode})\n" + "\n".join(bad or out.splitlines()[-30:]))
print(f"stale home OK ({out.count('PASS ')} checks)")
