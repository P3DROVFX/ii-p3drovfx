"""scripts/ytmusic/default_music.py in isolated XDG dirs, and the launcher's file arguments."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

MUSIC = Path(__file__).resolve().parents[1] / "ytmusic"


class MusicDefaultTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.apps = self.home / "data/applications"
        self.apps.mkdir(parents=True)
        (self.home / "config").mkdir()
        # An icon in place, so nothing is rendered.
        icon = self.home / "data/icons/hicolor/scalable/apps/ii-music.svg"
        icon.parent.mkdir(parents=True)
        icon.touch()
        self.mimeapps = self.home / "config/mimeapps.list"
        self.entry = self.apps / "ii-music.desktop"
        self.env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.home),
            "XDG_CURRENT_DESKTOP": "ii-test",
            "XDG_CONFIG_HOME": str(self.home / "config"),
            "XDG_CONFIG_DIRS": str(self.home / "etc"),
            "XDG_DATA_HOME": str(self.home / "data"),
            "XDG_DATA_DIRS": str(self.home / "share"),
            "XDG_STATE_HOME": str(self.home / "state"),
        }

    def run_script(self, command):
        out = subprocess.run(
            ["python3", str(MUSIC / "default_music.py"), command],
            env=self.env, capture_output=True, text=True, check=True,
        )
        return json.loads(out.stdout)

    def test_enable_then_disable_gives_back_the_previous_player(self):
        (self.apps / "other.desktop").write_text("[Desktop Entry]\nType=Application\nName=Other\nExec=true\n")
        before = "[Default Applications]\naudio/mpeg=other.desktop;\nimage/png=pics.desktop;\n"
        self.mimeapps.write_text(before)
        self.assertTrue(self.run_script("enable")["isDefault"])
        self.assertIn("audio/flac=ii-music.desktop;", self.mimeapps.read_text())
        self.assertFalse(self.run_script("disable")["isDefault"])
        self.assertEqual(self.mimeapps.read_text(), before)

    def test_disable_without_another_player_does_not_stay_default(self):
        self.run_script("enable")
        self.assertFalse(self.run_script("disable")["isDefault"])
        self.assertTrue(self.entry.is_file())

    def test_exec_is_not_quoted(self):
        # Outside GNOME and KDE xdg-open never strips quotes.
        self.run_script("install")
        line = next(l for l in self.entry.read_text().splitlines() if l.startswith("Exec="))
        self.assertEqual(line, f"Exec={MUSIC / 'open_in_music.sh'} %F")

    def test_launcher_passes_the_files_untouched(self):
        fake = self.home / "bin"
        fake.mkdir()
        (fake / "qs").write_text('#!/bin/sh\ncat "$II_MUSIC_OPEN" > "$HOME/got"\n')
        (fake / "qs").chmod(0o755)
        runtime = self.home / "rt"
        runtime.mkdir()
        env = {**self.env, "PATH": f"{fake}:{self.env['PATH']}", "XDG_RUNTIME_DIR": str(runtime)}
        plain = "/m/it's 100% a\\b $1.mp3"
        subprocess.run([str(MUSIC / "open_in_music.sh"), plain, "file:///m/a%20%C3%A7%25.flac"], env=env, check=True)
        self.assertEqual((self.home / "got").read_text().split("\0"), [plain, "/m/a ç%.flac", ""])


if __name__ == "__main__":
    unittest.main()
