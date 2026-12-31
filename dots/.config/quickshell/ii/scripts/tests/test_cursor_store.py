"""Unit tests for scripts/hyprland/cursor_store.py."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest import mock

from PIL import Image, ImageDraw

SCRIPTS_DIR = Path(__file__).resolve().parent.parent / "hyprland"
sys.path.insert(0, str(SCRIPTS_DIR))

import cursor_store as store  # noqa: E402
import cursor_studio as cs  # noqa: E402


class CursorStoreTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ii-curstore-test-"))
        self.env_patch = mock.patch.dict(
            "os.environ",
            {
                "XDG_STATE_HOME": str(self.tmp / "state"),
                "XDG_CACHE_HOME": str(self.tmp / "cache"),
                "XDG_DATA_HOME": str(self.tmp / "data"),
            },
        )
        self.env_patch.start()

    def tearDown(self) -> None:
        self.env_patch.stop()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _make_png(self, name: str, color: tuple[int, int, int, int]) -> Path:
        p = self.tmp / name
        im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        ImageDraw.Draw(im).polygon([(8, 6), (8, 50), (26, 36), (44, 52), (50, 46), (32, 30), (50, 26)], fill=color)
        im.save(p, "PNG")
        return p

    def test_slug_and_repo_validation(self) -> None:
        self.assertEqual(store.validate_slug("TanishkMalik01/zoro-cursor"), "TanishkMalik01/zoro-cursor")
        for bad in ("", "no-slash", "a/b/c", "../evil", "a/b;rm", "-bad/repo", "owner/repo..git"):
            with self.assertRaises(ValueError, msg=f"should reject {bad!r}"):
                store.validate_slug(bad)
        self.assertEqual(store.validate_repo_name("my_cursor.pack-1"), "my_cursor.pack-1")
        with self.assertRaises(ValueError):
            store.validate_repo_name("../escape")

    def test_version_bump_and_compare(self) -> None:
        self.assertEqual(store.bump_version("1.2.3", "patch"), "1.2.4")
        self.assertEqual(store.bump_version("1.2.3", "minor"), "1.3.0")
        self.assertEqual(store.bump_version("1.2.3", "major"), "2.0.0")
        self.assertEqual(store.bump_version("weird", "patch"), "1.0.0")
        self.assertTrue(store.is_newer_version("1.2.0", "1.1.9"))
        self.assertFalse(store.is_newer_version("1.1.9", "1.2.0"))
        self.assertTrue(store.is_newer_version("1.0.0", "1.0.0", "2026-12-31T00:00:00Z", "2026-12-30T00:00:00Z"))

    def test_stage_publish_bundle_creates_clean_manifest_and_preview(self) -> None:
        n = self._make_png("normal.png", (220, 60, 40, 255))
        h = self._make_png("hand.png", (235, 235, 240, 255))
        pack_zip = self.tmp / "ZoroTest.zip"
        cs.export_cursor_pack({
            "name": "ZoroTest",
            "title": "Zoro Test",
            "author": "Tanishk",
            "comment": "Two-sword cursors",
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.05, "hotspotY": 0.05, "keepHotspot": False},
                {"role": "pointer", "path": str(h), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, pack_zip)

        stage = self.tmp / "stage"
        manifest = store.stage_publish_bundle(pack_zip, stage, description="Updated desc", version="1.1.0")
        self.assertEqual(manifest["version"], "1.1.0")
        self.assertEqual(manifest["comment"], "Updated desc")
        self.assertTrue((stage / "preview.png").is_file())
        self.assertTrue((stage / "README.md").is_file())
        written = (stage / "cursor-pack.json").read_text(encoding="utf-8")
        self.assertNotIn(str(self.tmp), written)
        self.assertTrue((stage / "assets" / "default.png").is_file())
        self.assertTrue((stage / "assets" / "pointer.png").is_file())

    def test_discover_caches_and_falls_back_to_stale_on_error(self) -> None:
        fake_payload = {
            "items": [{
                "full_name": "alice/cool-cursor",
                "name": "cool-cursor",
                "description": "Clean cursor pack",
                "default_branch": "main",
                "pushed_at": "2026-12-30T10:00:00Z",
                "stargazers_count": 42,
                "html_url": "https://github.com/alice/cool-cursor",
                "owner": {"login": "alice"},
            }]
        }
        fake_manifest = {
            "format": "ii-cursor-pack",
            "version": "1.2.0",
            "kind": "two",
            "title": "Cool Cursor",
            "author": "alice",
            "comment": "Minimal two-cursor set",
            "items": [{"role": "default", "asset": "assets/default.png"}, {"role": "pointer", "asset": "assets/pointer.png"}],
        }
        with mock.patch.object(store, "_github_get_json", return_value=fake_payload), \
             mock.patch.object(store, "_fetch_raw_json", return_value=fake_manifest):
            res = store.cmd_discover(argparse.Namespace(query="", limit=30, force=True))
        self.assertTrue(res["ok"])
        self.assertFalse(res["cached"])
        self.assertEqual(len(res["results"]), 1)
        self.assertEqual(res["results"][0]["title"], "Cool Cursor")
        self.assertEqual(res["results"][0]["kind"], "two")

        # Cached read hits disk without calling GitHub API.
        with mock.patch.object(store, "_github_get_json", side_effect=AssertionError("should use cache")):
            res_cached = store.cmd_discover(argparse.Namespace(query="", limit=30, force=False))
        self.assertTrue(res_cached["cached"])
        self.assertEqual(res_cached["results"][0]["slug"], "alice/cool-cursor")

        # Force refresh failure returns stale cached listing instead of crashing.
        with mock.patch.object(store, "_github_get_json", side_effect=RuntimeError("offline")):
            res_stale = store.cmd_discover(argparse.Namespace(query="", limit=30, force=True))
        self.assertTrue(res_stale["ok"])
        self.assertTrue(res_stale["stale"])
        self.assertEqual(res_stale["results"][0]["slug"], "alice/cool-cursor")

    def test_install_from_archive_and_unlink(self) -> None:
        n = self._make_png("n.png", (20, 120, 220, 255))
        p = self._make_png("p.png", (220, 60, 40, 255))
        pack_zip = self.tmp / "RemotePack.zip"
        cs.export_cursor_pack({
            "name": "RemotePack",
            "title": "Remote Pack",
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False},
                {"role": "pointer", "path": str(p), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, pack_zip)

        out_icons = self.tmp / "icons"
        res = store._install_from_archive("bob/remote-pack", pack_zip, "RemotePack", out_icons)
        self.assertTrue(res["ok"])
        self.assertTrue((out_icons / "RemotePack" / "cursors" / "left_ptr").is_file())
        self.assertTrue((out_icons / "RemotePack" / "cursors" / "hand2").is_file())

        store.save_index({
            "version": 1,
            "themes": {
                "RemotePack": {
                    "slug": "bob/remote-pack",
                    "version": "1.0.0",
                    "pushedAt": "2026-12-30T00:00:00Z",
                }
            },
        })
        unlinked = store.cmd_unlink(argparse.Namespace(name="RemotePack"))
        self.assertTrue(unlinked["ok"])
        self.assertEqual(store.load_index()["themes"], {})
        # Theme files remain installed after unlinking.
        self.assertTrue((out_icons / "RemotePack" / "cursors" / "left_ptr").is_file())

    def test_stage_publish_linux_theme_dir_and_symlink_guard(self) -> None:
        n = self._make_png("n.png", (209, 67, 42, 255))
        p = self._make_png("p.png", (30, 140, 210, 255))
        icons_root = self.tmp / "built-icons"
        cs.build_from_spec({
            "name": "LocalTheme",
            "title": "Local Theme",
            "formats": ["xcursor"],
            "sizes": [32, 64],
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False},
                {"role": "pointer", "path": str(p), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, target_root=icons_root)
        theme_dir = icons_root / "LocalTheme"
        stage = self.tmp / "publish-stage"
        meta = store.stage_publish_bundle(theme_dir, stage, description="My local theme", version="1.2.0")
        self.assertEqual(meta["kind"], "linux-theme")
        self.assertEqual(meta["version"], "1.2.0")
        self.assertTrue((stage / "cursors" / "left_ptr").is_file())
        self.assertTrue((stage / "cursors" / "arrow").is_symlink())
        self.assertTrue((stage / "preview.png").is_file())
        self.assertTrue((stage / "README.md").is_file())

        # Escaping symlink must be rejected.
        bad_theme = self.tmp / "BadTheme"
        (bad_theme / "cursors").mkdir(parents=True)
        (bad_theme / "cursors" / "evil").symlink_to("/etc/passwd")
        with self.assertRaises(ValueError):
            store.stage_publish_bundle(bad_theme, self.tmp / "bad-stage")


if __name__ == "__main__":
    unittest.main()
