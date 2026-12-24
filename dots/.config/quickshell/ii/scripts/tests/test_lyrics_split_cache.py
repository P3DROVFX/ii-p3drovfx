import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "lyrics" / "split-cache.py"


class SplitCacheTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)

    def run_split(self):
        subprocess.run([sys.executable, str(SCRIPT), str(self.dir), "lyrics"], check=True)

    def entry(self, key):
        return self.dir / "lyrics" / (hashlib.md5(key.encode()).hexdigest() + ".json")

    def test_every_track_gets_its_file(self):
        old = {"a||b||1": {"lines": [1]}, "スカイ||é||193": {"lines": [], "plainLyrics": "夕闇"}}
        (self.dir / "lyrics.json").write_text(json.dumps(old), encoding="utf-8")
        self.run_split()
        for key, data in old.items():
            self.assertEqual(json.loads(self.entry(key).read_text(encoding="utf-8")), {"key": key, "data": data})
        self.assertFalse((self.dir / "lyrics.json").exists())
        self.assertTrue((self.dir / "lyrics" / ".split").exists())

    def test_newer_entry_is_kept(self):
        self.entry("k").parent.mkdir()
        self.entry("k").write_text('{"key":"k","data":"new"}')
        (self.dir / "lyrics.json").write_text('{"k": "old"}')
        self.run_split()
        self.assertEqual(json.loads(self.entry("k").read_text())["data"], "new")

    def test_missing_or_broken_file_still_marks_done(self):
        self.run_split()
        self.assertTrue((self.dir / "lyrics" / ".split").exists())
        (self.dir / "lyrics.json").write_text("{broken")
        self.run_split()
        self.assertTrue((self.dir / "lyrics.json").exists())


if __name__ == "__main__":
    unittest.main()
