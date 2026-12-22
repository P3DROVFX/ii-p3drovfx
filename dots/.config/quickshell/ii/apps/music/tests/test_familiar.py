"""Shelves of known songs and pull to refresh, with made-up data, in the three layouts."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from test_home_feed import TESTS, fixtures


def songs(group, count):
    return [{"type": "song", "videoId": f"{group}{n:03d}".rjust(11, "x"), "title": f"Song {group}{n}", "thumbnail": "",
             "artists": [f"Singer {n % 17}"], "artistIds": [f"UC{n % 17}"], "album": f"Album {group}{n // 3}",
             "albumId": f"ALB{group}{n // 3}", "duration": 180} for n in range(count)]


class FamiliarTest(unittest.TestCase):
    def run_style(self, style):
        with tempfile.TemporaryDirectory(prefix="ii-music-familiar-") as tmp:
            folder = Path(tmp)
            fixtures(folder)
            for name, group, count in (("liked", "o", 200), ("history", "p", 60), ("songs", "q", 100), ("listenAgain", "r", 77)):
                (folder / f"page_{name}.json").write_text(json.dumps({"result": {"items": songs(group, count)}}))
            env = {**os.environ, "MUSIC_FAKE": "fixture", "MUSIC_FIXTURE": str(folder / "home.json"),
                   "MUSIC_FIXTURE_DIR": tmp, "MUSIC_STYLE": style, "MUSIC_TIMEOUT": "40", "II_SANDBOX": "1"}
            run = subprocess.run([sys.executable, str(TESTS / "run_test.py"), "familiar.qml"],
                                 env=env, capture_output=True, text=True, check=False)
            self.assertIn("RESULT PASS", run.stdout, run.stdout[-3000:])
            self.assertNotIn("TypeError", run.stdout)

    def test_rail(self):
        self.run_style("rail")

    def test_dock(self):
        self.run_style("dock")

    def test_immersive(self):
        self.run_style("immersive")


if __name__ == "__main__":
    unittest.main()
