#!/usr/bin/env python3
"""scripts/filemanager/icon_pack.py: which file each name, extension and folder gets."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "filemanager/icon_pack.py"


class IconPackTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.home = Path(self._tmp.name)
        self.data = self.home / ".local/share"
        mime = self.data / "mime"
        mime.mkdir(parents=True)
        (mime / "globs2").write_text("50:application/gzip:*.gz\n50:application/x-tar-gz:*.tar.gz\n"
                                     "50:text/x-foo:*.foo\n50:text/x-make:makefile\n50:application/x-none:*.none\n")
        (mime / "generic-icons").write_text("application/x-tar-gz:package-x-generic\n")
        (mime / "subclasses").write_text("text/x-foo text/x-base\n")

    def icon(self, theme, sub, name):
        path = self.data / "icons" / theme / sub / f"{name}.svg"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("<svg/>")
        return str(path)

    def theme(self, name, inherits, *dirs):
        root = self.data / "icons" / name
        root.mkdir(parents=True, exist_ok=True)
        (root / "index.theme").write_text(f"[Icon Theme]\nName=The {name}\nInherits={inherits}\nDirectories={','.join(dirs)}\n")

    def resolve(self, theme):
        env = {"HOME": str(self.home), "PATH": os.environ["PATH"], "XDG_DATA_DIRS": str(self.home / "none")}
        return json.loads(subprocess.run([sys.executable, str(SCRIPT), theme], env=env,
                                         capture_output=True, text=True, check=True).stdout)

    def test_pack_wins_over_its_parent_and_large_icons_over_small(self):
        self.theme("Child", "Parent", "16/places", "scalable/places")
        self.theme("Parent", "Child", "64/mimetypes", "64/places")  # a loop must end
        self.icon("Child", "16/places", "folder")
        folder = self.icon("Child", "scalable/places", "folder")
        self.icon("Parent", "64/places", "folder")
        downloads = self.icon("Parent", "64/places", "folder-download")
        base = self.icon("Parent", "64/mimetypes", "text-x-base")
        package = self.icon("Parent", "64/mimetypes", "package-x-generic")
        make = self.icon("Parent", "64/mimetypes", "text-x-make")
        got = self.resolve("Child")
        self.assertEqual(got["title"], "The Child")
        self.assertEqual(got["folder"], folder)
        self.assertEqual(got["folders"][str(self.home / "Downloads")], downloads)
        self.assertEqual(got["extensions"]["foo"], base)
        self.assertEqual(got["extensions"]["tar.gz"], package)
        self.assertEqual(got["names"]["makefile"], make)
        self.assertNotIn("none", got["extensions"])

    def test_missing_pack_leaves_the_app_its_own_art(self):
        got = self.resolve("Nope")
        self.assertEqual((got["folder"], got["extensions"]), ("", {}))


if __name__ == "__main__":
    unittest.main()
