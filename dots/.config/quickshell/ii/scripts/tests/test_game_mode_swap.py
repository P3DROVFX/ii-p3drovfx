"""Swapping the full shell for a light one and back, with a `qs` that only says what it was asked."""

import os
from pathlib import Path
import stat
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
SWAP = ROOT / "scripts/gameMode/swap.sh"

# `qs kill` ends the ones it names, and the others stay until they are killed.
QS = """#!/bin/bash
echo "$* ${MALLOC_CONF:-}" >> "$FAKE/calls"
case "$1" in
kill) for f in "$FAKE"/pid.*; do [ -f "$f" ] && [ "$(cat "${f/pid/args}")" = "$2 $3" ] && kill "$(cat "$f")" && rm "$f"; done; exit 0 ;;
list) exit 1 ;;
esac
[ -n "${BROKEN:-}" ] && [ "$1" = -p ] && { echo "cannot load"; exit 255; }
echo "$1 $2" > "$FAKE/args.$$"
echo $$ > "$FAKE/pid.$$"
exec sleep 30
"""


class SwapTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.state = self.dir / "run/ii-game-mode"
        bin_dir = self.dir / "bin"
        bin_dir.mkdir()
        (self.dir / "run").mkdir()
        for name, text in {"qs": QS, "pgrep": "#!/bin/sh\nexit 1\n", "killall": "#!/bin/sh\n", "notify-send": '#!/bin/sh\necho "$3 $4" >> "$FAKE/said"\n'}.items():
            path = bin_dir / name
            path.write_text(text)
            path.chmod(path.stat().st_mode | stat.S_IXUSR)
        self.env = {"PATH": f"{bin_dir}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(self.dir / "run"), "FAKE": str(self.dir)}
        self.addCleanup(self.stop)

    def stop(self):
        for file in self.dir.glob("pid.*"):
            try:
                os.kill(int(file.read_text()), 9)
            except (ProcessLookupError, ValueError):
                pass

    def swap(self, *args, **env):
        return subprocess.Popen(["bash", str(SWAP), *args], env={**self.env, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def started(self):
        calls = (self.dir / "calls").read_text().splitlines() if (self.dir / "calls").exists() else []
        return [c for c in calls if not c.startswith(("kill", "list"))]

    def until(self, check, seconds=8):
        limit = time.monotonic() + seconds
        while time.monotonic() < limit:
            if check():
                return
            time.sleep(0.05)
        self.fail(f"started: {self.started()}")

    def test_in_and_out_restarts_the_process_each_time(self):
        hub = f"-p {ROOT}/apps/gamesHub/shell.qml narenas:1"
        enter = self.swap("enter", "1", "gamesHub")
        self.until(lambda: self.started() == [hub])
        self.assertEqual((self.state / "active").read_text().strip(), "1")
        leave = self.swap("exit")
        self.until(lambda: self.started() == [hub, "-c ii narenas:1"])
        # The one that was watching the start does not take leaving for a failure.
        self.assertEqual((leave.wait(5), enter.wait(8)), (0, 0))
        self.assertEqual(len(self.started()), 2)
        # The full shell reads the marker when it boots.
        self.assertEqual((self.state / "active").read_text().strip(), "1")

    def test_from_game_mode_to_gaming_mode_keeps_what_has_to_be_undone(self):
        first = self.swap("enter", "1")
        self.until(lambda: self.started() == [f"-p {ROOT}/gameMode.qml narenas:1"])
        second = self.swap("enter", "keep", "gamesHub")
        self.until(lambda: len(self.started()) == 2)
        self.assertEqual((self.state / "active").read_text().strip(), "1")
        self.swap("exit").wait(5)
        first.wait(8)
        second.wait(8)
        self.assertEqual(self.started()[2:], ["-c ii narenas:1"])

    def test_a_gaming_mode_that_does_not_load_brings_the_shell_back(self):
        run = self.swap("enter", "0", "gamesHub", BROKEN="1")
        self.until(lambda: self.started()[-1:] == ["-c ii narenas:1"])
        self.assertEqual(run.wait(10), 1)
        self.assertIn("gamesHub.log", (self.dir / "said").read_text())
        self.assertIn("cannot load", (self.state / "gamesHub.log").read_text())

    def test_recover_leaves_no_marker(self):
        self.state.mkdir(parents=True)
        (self.state / "active").write_text("1")
        self.assertEqual(self.swap("recover").wait(5), 0)
        self.assertEqual(list(self.state.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
