"""Exercise Gallery associations with real xdg-mime in a temporary XDG home."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "gallery/set_default_viewer.sh"


class GalleryDefaults(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.env = dict(PATH=os.environ["PATH"], HOME=str(home), XDG_CURRENT_DESKTOP="ii-test",
                        XDG_CONFIG_HOME=str(home / "config"), XDG_CONFIG_DIRS=str(home / "etc"),
                        XDG_DATA_HOME=str(home / "data"), XDG_DATA_DIRS=str(home / "share"),
                        XDG_STATE_HOME=str(home / "state"))
        apps = home / "data/applications"
        apps.mkdir(parents=True)
        (home / "config").mkdir()
        self.desktop = apps / "ii-gallery.desktop"
        for name in ("photos", "player", "other"):
            (apps / f"{name}.desktop").write_text(
                f"[Desktop Entry]\nName={name}\nType=Application\nExec=/bin/true %f\n")
        self.command("xdg-mime", "default", "player.desktop", "video/mp4", "video/webm")
        self.command("xdg-mime", "default", "photos.desktop", "image/png", "image/jpeg")

    def command(self, *args):
        return subprocess.check_output(args, env=self.env, text=True, timeout=20).strip()

    def check_state(self, photos, videos, *args):
        result = json.loads(self.command("bash", SCRIPT, *args))
        self.assertEqual((result["isDefault"], result["isDefaultVideo"]), (photos, videos))
        self.assertEqual(self.desktop.exists(), photos or videos)
        if self.desktop.exists():
            entry = self.desktop.read_text()
            self.assertEqual("image/png;" in entry, photos)
            self.assertEqual("video/mp4;" in entry, videos)
            self.assertIn("open_in_gallery.sh", entry)

    def test_restore_video_only(self):
        self.check_state(True, False, "enable")
        self.check_state(True, True, "toggle", "video")
        self.command("xdg-mime", "default", "other.desktop", "video/webm")
        self.check_state(True, False, "disable", "video")
        self.assertEqual(self.command("xdg-mime", "query", "default", "video/mp4"), "player.desktop")
        self.assertEqual(self.command("xdg-mime", "query", "default", "video/webm"), "other.desktop")

    def test_restore_images_first(self):
        self.check_state(False, True, "enable", "video")
        self.check_state(True, True, "enable", "image")
        self.check_state(False, True, "disable")
        self.assertEqual(self.command("xdg-mime", "query", "default", "image/png"), "photos.desktop")
        self.check_state(False, False, "toggle", "video")


if __name__ == "__main__":
    unittest.main()
