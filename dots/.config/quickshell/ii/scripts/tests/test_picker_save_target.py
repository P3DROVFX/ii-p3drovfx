"""The file chooser must never hand an app an existing path by default."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "filemanager" / "save_target.py"


class SaveTargetTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)

    def check(self, *names):
        out = subprocess.run([sys.executable, str(SCRIPT), *(str(self.dir / n) for n in names)],
                             check=True, capture_output=True, text=True).stdout
        return json.loads(out)["targets"]

    def free(self, *names):
        return [os.path.basename(t["free"]) for t in self.check(*names)]

    def test_free_name_is_kept(self):
        target = self.check("a.png")[0]
        self.assertFalse(target["exists"])
        self.assertEqual(target["free"], target["path"])

    def test_numbers_until_free(self):
        (self.dir / "a b.png").touch()
        self.assertEqual(self.free("a b.png"), ["a b (2).png"])
        (self.dir / "a b (2).png").touch()
        self.assertEqual(self.free("a b.png"), ["a b (3).png"])

    def test_extensions(self):
        for name in (".env", "README", "x.tar.gz"):
            (self.dir / name).touch()
        self.assertEqual(self.free(".env", "README", "x.tar.gz"),
                         [".env (2)", "README (2)", "x (2).tar.gz"])

    def test_folder_and_dangling_symlink_are_taken(self):
        (self.dir / "d").mkdir()
        (self.dir / "l.txt").symlink_to(self.dir / "missing")
        folder, link = self.check("d", "l.txt")
        self.assertTrue(folder["isDir"])
        self.assertTrue(link["exists"])
        self.assertEqual(os.path.basename(link["free"]), "l (2).txt")

    def test_repeated_names_in_one_request(self):
        self.assertEqual(self.free("a.png", "a.png"), ["a.png", "a (2).png"])


if __name__ == "__main__":
    unittest.main()
