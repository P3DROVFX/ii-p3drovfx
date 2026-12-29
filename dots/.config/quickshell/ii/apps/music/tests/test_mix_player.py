"""The music player with the real mixing engine (silent), over generated songs."""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS = Path(__file__).resolve().parent
NEEDLES = ("FAIL ", "TypeError:", "ReferenceError:", "is not a type", "Unable to assign")


def main():
    with tempfile.TemporaryDirectory(prefix="ii-mix-player-") as tmp:
        for i in range(10):
            subprocess.run([
                "ffmpeg", "-v", "error", "-f", "lavfi",
                "-i", f"sine=frequency={220 + 40 * i}:beep_factor=2:duration=60:sample_rate=48000",
                "-ac", "2", f"{tmp}/t{i}.wav",
            ], check=True)
        env = {**os.environ, "MUSIC_ISOLATE_XDG": "1", "MUSIC_SEED_MIX": "1", "MUSIC_SEED_AUDIO": tmp,
               "MUSIC_FAKE": "empty", "MUSIC_TIMEOUT": "70"}
        out = subprocess.run([sys.executable, str(TESTS / "run_test.py"), "mix_player.qml"],
                             env=env, capture_output=True, text=True, check=False).stdout
    # Appearance.qml complains while the test closes; only the app's own errors count.
    lines = [line for line in out.splitlines()
             if "PASS" in line or (any(n in line for n in NEEDLES) and "Appearance.qml" not in line and "'fonts' of undefined" not in line)]
    print("\n".join(lines))
    ok = "ALL PASS" in out and not any(n in line for line in lines for n in NEEDLES)
    if not ok:
        print("\n".join(line for line in out.splitlines() if "Appearance.qml" not in line)[-1500:])
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
