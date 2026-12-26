"""Unit tests for scripts/video/default_player.py in isolated XDG dirs."""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "video/default_player.py"


class VideoDefaultsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.env = dict(
            PATH=os.environ["PATH"],
            HOME=str(self.home),
            XDG_CURRENT_DESKTOP="ii-test",
            XDG_CONFIG_HOME=str(self.home / "config"),
            XDG_CONFIG_DIRS=str(self.home / "etc"),
            XDG_DATA_HOME=str(self.home / "data"),
            XDG_DATA_DIRS=str(self.home / "share"),
            XDG_STATE_HOME=str(self.home / "state"),
        )
        self.apps = self.home / "data/applications"
        self.sys_apps = self.home / "share/applications"
        self.cfg = self.home / "config"
        self.state_dir = self.home / "state/quickshell/user/generated/apps"
        self.apps.mkdir(parents=True)
        self.sys_apps.mkdir(parents=True)
        self.cfg.mkdir(parents=True)
        (self.home / "etc").mkdir(parents=True)
        self.mimeapps = self.cfg / "mimeapps.list"
        self.video_desktop = self.apps / "ii-video.desktop"
        self.gallery_desktop = self.apps / "ii-gallery.desktop"

        for name, mimes in (
            ("mpv", "video/mp4;video/webm;video/x-matroska;"),
            ("vlc", "video/mp4;video/x-matroska;"),
            ("photos", "image/png;image/jpeg;"),
            ("music", "audio/mpeg;"),
        ):
            (self.apps / f"{name}.desktop").write_text(
                f"[Desktop Entry]\nType=Application\nName={name.title()}\nExec=/bin/true %f\nMimeType={mimes}\n",
                encoding="utf-8",
            )

        self.mimeapps.write_text(
            "# user comment\n"
            "[Default Applications]\n"
            "image/png=photos.desktop;\n"
            "audio/mpeg=music.desktop;\n"
            "video/mp4=mpv.desktop;\n"
            "video/webm=mpv.desktop;\n"
            "\n"
            "[Added Associations]\n"
            "video/mp4=mpv.desktop;vlc.desktop;\n",
            encoding="utf-8",
        )

    def run_cmd(self, *args, check=True):
        proc = subprocess.run(
            ["python3", str(SCRIPT), *args],
            env=self.env,
            text=True,
            capture_output=True,
            timeout=15,
        )
        if check:
            self.assertEqual(proc.returncode, 0, f"stderr={proc.stderr} stdout={proc.stdout}")
        return proc.returncode, json.loads(proc.stdout)

    def xdg_query(self, mime):
        return subprocess.check_output(
            ["xdg-mime", "query", "default", mime],
            env=self.env,
            text=True,
            timeout=10,
        ).strip()

    def test_status_and_matches_xdg_mime(self):
        _, st = self.run_cmd("status")
        self.assertTrue(st["ok"])
        self.assertEqual(st["current"], "mpv.desktop")
        self.assertEqual(st["owner"], "other")
        self.assertFalse(st["video"]["isDefault"])
        self.assertFalse(st["video"]["desktopInstalled"])
        self.assertFalse(st["gallery"]["isDefault"])
        ids = [p["id"] for p in st["players"]]
        self.assertEqual(ids, ["mpv.desktop", "vlc.desktop"])
        self.assertEqual(st["current"], self.xdg_query("video/mp4"))

        # Desktop-prefixed override in config dirs
        (self.cfg / "ii-test-mimeapps.list").write_text(
            "[Default Applications]\nvideo/mp4=vlc.desktop;\n", encoding="utf-8"
        )
        _, st2 = self.run_cmd("status")
        self.assertEqual(st2["current"], "vlc.desktop")
        self.assertEqual(st2["current"], self.xdg_query("video/mp4"))

    def test_switch_orders_and_no_circular_restore(self):
        _, st = self.run_cmd("enable", "video")
        self.assertTrue(st["video"]["isDefault"])
        self.assertTrue(st["video"]["desktopInstalled"])
        self.assertEqual(st["owner"], "video")

        # Validate generated desktop entry if tool exists
        if shutil.which("desktop-file-validate"):
            val = subprocess.run(
                ["desktop-file-validate", str(self.video_desktop)],
                text=True,
                capture_output=True,
                timeout=10,
            )
            self.assertEqual(val.returncode, 0, val.stdout + val.stderr)

        # Switch video -> gallery -> video -> disable video
        _, st = self.run_cmd("enable", "gallery")
        self.assertTrue(st["gallery"]["isDefault"])
        self.assertFalse(st["video"]["isDefault"])
        self.assertEqual(st["owner"], "gallery")

        _, st = self.run_cmd("enable", "video")
        self.assertTrue(st["video"]["isDefault"])

        _, st = self.run_cmd("disable", "video")
        self.assertFalse(st["video"]["isDefault"])
        self.assertFalse(st["gallery"]["isDefault"])
        self.assertFalse(self.video_desktop.exists())
        self.assertEqual(self.xdg_query("video/mp4"), "mpv.desktop")
        self.assertEqual(self.xdg_query("video/webm"), "mpv.desktop")
        # video/x-matroska resolves back to mpv.desktop (system cache default);
        # video/x-flv had no previous default or handler, so our entry is dropped
        self.assertEqual(self.xdg_query("video/x-matroska"), "mpv.desktop")
        self.assertEqual(self.xdg_query("video/x-flv"), "")
        # images and audio untouched + comments and sections preserved
        content = self.mimeapps.read_text(encoding="utf-8")
        self.assertIn("# user comment", content)
        self.assertIn("[Added Associations]", content)
        self.assertEqual(self.xdg_query("image/png"), "photos.desktop")
        self.assertEqual(self.xdg_query("audio/mpeg"), "music.desktop")

    def test_external_change_and_uninstalled_previous(self):
        self.run_cmd("enable", "video")
        # External user changes video/webm to vlc
        subprocess.check_call(
            ["xdg-mime", "default", "vlc.desktop", "video/webm"], env=self.env, timeout=10
        )
        # Uninstall mpv.desktop before disabling
        (self.apps / "mpv.desktop").unlink()

        self.run_cmd("disable", "video")
        self.assertEqual(self.xdg_query("video/webm"), "vlc.desktop")
        # video/mp4 falls back to vlc.desktop from [Added Associations] since mpv was uninstalled
        self.assertEqual(self.xdg_query("video/mp4"), "vlc.desktop")

    def test_import_old_gallery_backup_once(self):
        self.state_dir.mkdir(parents=True)
        (self.state_dir / "gallery-prev-video-mime.json").write_text(
            json.dumps({"video/x-matroska": "vlc.desktop", "video/mp4": "ii-gallery.desktop"}),
            encoding="utf-8",
        )
        self.run_cmd("enable", "video")
        self.run_cmd("disable", "video")
        self.assertEqual(self.xdg_query("video/x-matroska"), "vlc.desktop")
        self.assertEqual(self.xdg_query("video/mp4"), "mpv.desktop")

    def test_open_with_install_and_remove_entry(self):
        _, st = self.run_cmd("install-entry")
        self.assertTrue(st["video"]["desktopInstalled"])
        self.assertFalse(st["video"]["isDefault"])
        self.assertEqual(self.xdg_query("video/mp4"), "mpv.desktop")

        # Keep entry on disable while openWith is true
        self.run_cmd("enable", "video")
        _, st = self.run_cmd("disable", "video")
        self.assertTrue(st["video"]["desktopInstalled"])

        # Remove entry now that it is not default
        _, st = self.run_cmd("remove-entry")
        self.assertFalse(st["video"]["desktopInstalled"])

    def test_set_and_refresh_icon(self):
        ii_cfg = self.cfg / "illogical-impulse"
        ii_cfg.mkdir(parents=True)
        (ii_cfg / "config.json").write_text(
            json.dumps({"appIcons": {"video": "custom-video-icon"}}), encoding="utf-8"
        )
        self.run_cmd("enable", "video")
        self.assertIn("Icon=custom-video-icon", self.video_desktop.read_text(encoding="utf-8"))

        rc, err = self.run_cmd("set", "missing.desktop", check=False)
        self.assertNotEqual(rc, 0)
        self.assertFalse(err["ok"])

        _, st = self.run_cmd("set", "vlc.desktop")
        self.assertEqual(st["current"], "vlc.desktop")
        self.assertEqual(self.xdg_query("video/webm"), "vlc.desktop")

    def test_unwritable_mimeapps_dir_fails_cleanly(self):
        if os.geteuid() == 0:
            self.skipTest("chmod does not block root")
        orig_mode = self.cfg.stat().st_mode
        self.addCleanup(lambda: self.cfg.chmod(orig_mode))
        self.cfg.chmod(stat.S_IRUSR | stat.S_IXUSR)
        rc, res = self.run_cmd("enable", "video", check=False)
        self.assertNotEqual(rc, 0)
        self.assertFalse(res["ok"])
        self.assertFalse(self.video_desktop.exists())

    def test_unwritable_mimeapps_dir_restores_previous_desktop_entry(self):
        if os.geteuid() == 0:
            self.skipTest("chmod does not block root")
        prev_content = "[Desktop Entry]\nType=Application\nName=Custom\n"
        self.video_desktop.write_text(prev_content, encoding="utf-8")
        self.video_desktop.chmod(0o600)
        orig_mode = self.cfg.stat().st_mode
        self.addCleanup(lambda: self.cfg.chmod(orig_mode))
        self.cfg.chmod(stat.S_IRUSR | stat.S_IXUSR)
        rc, res = self.run_cmd("enable", "video", check=False)
        self.assertNotEqual(rc, 0)
        self.assertFalse(res["ok"])
        self.assertEqual(self.video_desktop.read_text(encoding="utf-8"), prev_content)
        self.assertEqual(stat.S_IMODE(self.video_desktop.stat().st_mode), 0o600)

    def test_unwritable_apps_dir_leaves_mimeapps_unchanged(self):
        if os.geteuid() == 0:
            self.skipTest("chmod does not block root")
        before = self.mimeapps.read_text(encoding="utf-8")
        orig_mode = self.apps.stat().st_mode
        self.addCleanup(lambda: self.apps.chmod(orig_mode))
        self.apps.chmod(stat.S_IRUSR | stat.S_IXUSR)
        rc, res = self.run_cmd("enable", "video", check=False)
        self.assertNotEqual(rc, 0)
        self.assertFalse(res["ok"])
        self.assertEqual(self.mimeapps.read_text(encoding="utf-8"), before)

    def test_mimeapps_symlink_preserved_and_mode_kept(self):
        dotfiles = self.home / "dotfiles"
        dotfiles.mkdir()
        target = dotfiles / "mimeapps.list"
        target.write_text(self.mimeapps.read_text(encoding="utf-8"), encoding="utf-8")
        target.chmod(0o600)
        self.mimeapps.unlink()
        self.mimeapps.symlink_to(target)

        self.run_cmd("enable", "video")
        self.assertTrue(self.mimeapps.is_symlink())
        self.assertEqual(self.mimeapps.resolve(), target.resolve())
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)
        self.assertIn("video/mp4=ii-video.desktop;", target.read_text(encoding="utf-8"))

    def test_mimeapps_dangling_symlink_creates_target(self):
        dotfiles = self.home / "dotfiles"
        dotfiles.mkdir()
        target = dotfiles / "mimeapps.list"
        self.mimeapps.unlink()
        self.mimeapps.symlink_to(target)
        self.assertFalse(target.exists())

        self.run_cmd("enable", "video")
        self.assertTrue(self.mimeapps.is_symlink())
        self.assertTrue(target.exists())
        self.assertIn("video/mp4=ii-video.desktop;", target.read_text(encoding="utf-8"))

    def test_refresh_keeps_full_video_mimes_and_removes_unused_gallery_desktop(self):
        self.run_cmd("enable", "gallery")
        self.state_dir.mkdir(parents=True, exist_ok=True)
        (self.state_dir / "gallery-prev-mime.json").write_text("{}", encoding="utf-8")
        self.run_cmd("refresh")
        entry = self.gallery_desktop.read_text(encoding="utf-8")
        self.assertIn("image/png;", entry)
        self.assertIn("video/x-ms-asf;", entry)

        (self.state_dir / "gallery-prev-mime.json").unlink()
        self.run_cmd("disable", "gallery")
        self.assertFalse(self.gallery_desktop.exists())

        self.gallery_desktop.write_text("[Desktop Entry]\nName=Stale\n", encoding="utf-8")
        self.run_cmd("refresh")
        self.assertFalse(self.gallery_desktop.exists())

    def exec_line(self, path):
        return next(l for l in path.read_text(encoding="utf-8").splitlines() if l.startswith("Exec="))

    def test_exec_is_found_by_generic_xdg_open(self):
        self.run_cmd("enable", "video")
        self.run_cmd("install-entry")
        self.assertEqual(self.exec_line(self.video_desktop), f"Exec={SCRIPT.parent / 'open_in_video.sh'} %F")
        self.run_cmd("enable", "gallery")
        self.assertEqual(
            self.exec_line(self.gallery_desktop), f"Exec={SCRIPT.parents[1] / 'gallery/open_in_gallery.sh'} %f"
        )

    def test_exec_quotes_only_special_paths(self):
        spec = importlib.util.spec_from_file_location("default_player", SCRIPT)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        self.assertEqual(mod.desktop_exec(Path("/home/joão/a.sh"), "%f"), "Exec=/home/joão/a.sh %f")
        self.assertEqual(mod.desktop_exec(Path("/home/a b/a.sh"), "%f"), 'Exec="/home/a b/a.sh" %f')
        self.assertEqual(mod.desktop_exec(Path("/a $b/x"), "%f"), 'Exec="/a \\\\$b/x" %f')

    def test_repair_only_rewrites_quoted_exec(self):
        _, out = self.run_cmd("repair")
        self.assertEqual(out["repaired"], [])
        self.assertFalse(self.gallery_desktop.exists())

        before = self.mimeapps.read_text(encoding="utf-8")
        old = '[Desktop Entry]\nName=Gallery\nExec="/old/open_in_gallery.sh" %f\nIcon=custom\nMimeType=image/png;\n'
        self.gallery_desktop.write_text(old, encoding="utf-8")
        _, out = self.run_cmd("repair")
        self.assertEqual(out["repaired"], ["ii-gallery.desktop"])
        script = SCRIPT.parents[1] / "gallery/open_in_gallery.sh"
        self.assertEqual(
            self.gallery_desktop.read_text(encoding="utf-8"), old.replace('"/old/open_in_gallery.sh"', str(script))
        )
        self.assertEqual(self.mimeapps.read_text(encoding="utf-8"), before)
        _, out = self.run_cmd("repair")
        self.assertEqual(out["repaired"], [])


if __name__ == "__main__":
    unittest.main()
