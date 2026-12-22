"""F5 and Ctrl+R on made-up data (the fixtures of test_home_feed)."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from test_home_feed import fixtures

HERE = Path(__file__).resolve().parent
with tempfile.TemporaryDirectory(prefix="ii-music-refresh-") as tmp:
    fixtures(Path(tmp))
    run = subprocess.run([sys.executable, str(HERE / "run_test.py"), "refresh.qml"], capture_output=True, text=True, check=False,
                         env={**os.environ, "MUSIC_FAKE": "fixture", "MUSIC_FIXTURE": f"{tmp}/home.json",
                              "MUSIC_FIXTURE_DIR": tmp, "MUSIC_TIMEOUT": "40", "II_SANDBOX": "1"})
out = run.stdout + run.stderr
bad = [x for x in out.splitlines() if any(n in x for n in ("FAIL", "TypeError", "ReferenceError"))]
if run.returncode or bad or "RESULT PASS" not in out:
    sys.exit(f"refresh failed ({run.returncode})\n" + "\n".join(bad or out.splitlines()[-30:]))
print(f"refresh OK ({out.count('PASS ')} checks)")
