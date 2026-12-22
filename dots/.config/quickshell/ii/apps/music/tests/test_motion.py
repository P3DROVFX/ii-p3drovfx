"""Hover shapes, growing lists, the source pill and the Now playing panel, with a synthetic pointer."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from test_home_feed import fixtures  # noqa: E402

with tempfile.TemporaryDirectory(prefix="ii-music-motion-") as tmp:
    fixtures(Path(tmp))
    env = {**os.environ, "MUSIC_FAKE": "fixture", "MUSIC_FIXTURE": f"{tmp}/home.json", "MUSIC_FIXTURE_DIR": tmp,
           "MUSIC_TIMEOUT": "50", "II_SANDBOX": "1"}
    run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "motion.qml"], env=env, capture_output=True, text=True, check=False)
out = run.stdout + run.stderr
for line in out.splitlines():
    if "PASS " in line or "FAIL " in line:
        print(line)
bad = [x for x in out.splitlines() if any(n in x for n in ("FAIL ", "TypeError", "ReferenceError"))]
if run.returncode or bad or "DONE" not in out or out.count("PASS ") != 23:
    sys.exit(f"motion failed ({run.returncode}, {out.count('PASS ')} passed)\n" + "\n".join(bad) + out[-3000:])
print("motion OK")
