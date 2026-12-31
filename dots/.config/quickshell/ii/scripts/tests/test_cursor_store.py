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
        self.assertEqual(store.split_slug("TanishkMalik01/ii-cursors:zoro-cursor"), ("TanishkMalik01/ii-cursors", "zoro-cursor"))
        self.assertEqual(store.split_slug("TanishkMalik01/zoro-cursor"), ("TanishkMalik01/zoro-cursor", ""))
        for bad in ("", "no-slash", "a/b/c", "../evil", "a/b;rm", "-bad/repo", "owner/repo..git"):
            with self.assertRaises(ValueError, msg=f"should reject {bad!r}"):
                store.validate_slug(bad)
        for bad_cid in ("", "../etc", "a/b", "a\\b", "-bad", "foo..bar"):
            with self.assertRaises(ValueError, msg=f"should reject cursor id {bad_cid!r}"):
                store.validate_cursor_id(bad_cid)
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

        def fake_raw(_slug: str, _branch: str, filename: str):
            return fake_manifest if filename == store.MANIFEST_NAME else None

        with mock.patch.object(store, "_github_get_json", return_value=fake_payload), \
             mock.patch.object(store, "_fetch_raw_json", side_effect=fake_raw):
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

    def test_discover_expands_collection_index_and_filters_query(self) -> None:
        fake_payload = {
            "items": [{
                "full_name": "tanishk/ii-cursors",
                "name": "ii-cursors",
                "description": "Collection",
                "default_branch": "main",
                "pushed_at": "2026-12-31T10:00:00Z",
                "stargazers_count": 7,
                "html_url": "https://github.com/tanishk/ii-cursors",
                "owner": {"login": "tanishk"},
            }]
        }
        col_index = {
            "schema": 1,
            "author": "tanishk",
            "cursors": {
                "zoro-cursor": {
                    "id": "zoro-cursor",
                    "name": "ZoroCursor",
                    "title": "Zoro Cursor",
                    "author": "tanishk",
                    "description": "Green katana",
                    "version": "1.0.0",
                    "kind": "linux-theme",
                    "path": "cursors/zoro-cursor",
                    "preview": "cursors/zoro-cursor/preview.png",
                },
                "whitebeard": {
                    "id": "whitebeard",
                    "name": "Whitebeard",
                    "title": "Whitebeard Naginata",
                    "author": "tanishk",
                    "description": "Murakumogiri polearm",
                    "version": "2.0.0",
                    "kind": "two",
                    "path": "cursors/whitebeard",
                },
            },
        }
        with mock.patch.object(store, "_github_get_json", return_value=fake_payload), \
             mock.patch.object(store, "_fetch_raw_json", return_value=col_index):
            res = store.cmd_discover(argparse.Namespace(query="", limit=30, force=True))
        self.assertEqual(len(res["results"]), 2)
        slugs = {r["slug"] for r in res["results"]}
        self.assertEqual(slugs, {"tanishk/ii-cursors:zoro-cursor", "tanishk/ii-cursors:whitebeard"})
        zoro = next(r for r in res["results"] if r["cursorId"] == "zoro-cursor")
        self.assertIn("/cursors/zoro-cursor/preview.png", zoro["previewUrl"])
        self.assertEqual(zoro["kind"], "linux-theme")

        with mock.patch.object(store, "_github_get_json", return_value=fake_payload), \
             mock.patch.object(store, "_fetch_raw_json", return_value=col_index):
            filtered = store.cmd_discover(argparse.Namespace(query="zoro", limit=30, force=True))
        self.assertEqual([r["cursorId"] for r in filtered["results"]], ["zoro-cursor"])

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

    def test_install_single_cursor_from_collection_tarball(self) -> None:
        import tarfile

        n = self._make_png("z_n.png", (40, 180, 90, 255))
        p = self._make_png("z_p.png", (240, 220, 60, 255))
        repo_tree = self.tmp / "ii-cursors-main"
        zoro_pack = repo_tree / "cursors" / "zoro-cursor"
        zoro_pack.mkdir(parents=True)
        zoro_zip = self.tmp / "zoro.zip"
        cs.export_cursor_pack({
            "name": "ZoroCursor",
            "title": "Zoro Cursor",
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False},
                {"role": "pointer", "path": str(p), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, zoro_zip)
        cs.safe_extract_zip(zoro_zip, zoro_pack)
        (repo_tree / "cursors" / "other-cursor").mkdir(parents=True)
        (repo_tree / "cursors" / "other-cursor" / "README.md").write_text("other", encoding="utf-8")

        tar_path = self.tmp / "ii-cursors-main.tar.gz"
        with tarfile.open(tar_path, "w:gz") as tf:
            tf.add(repo_tree, arcname="ii-cursors-main")

        out_icons = self.tmp / "col-icons"
        res = store._install_from_archive("alice/ii-cursors:zoro-cursor", tar_path, "", out_icons)
        self.assertTrue(res["ok"])
        self.assertEqual(res["slug"], "alice/ii-cursors:zoro-cursor")
        self.assertEqual(res["cursorId"], "zoro-cursor")
        self.assertTrue((out_icons / "ZoroCursor" / "cursors" / "left_ptr").is_file())

    def test_publish_reuses_existing_collection_repo_and_guards_duplicates(self) -> None:
        import subprocess

        # Set up a bare git remote representing alice/ii-cursors already on GitHub.
        remote_bare = self.tmp / "ii-cursors.git"
        subprocess.run(["git", "init", "--bare", "-b", "main", str(remote_bare)], check=True, stdout=subprocess.DEVNULL)

        n = self._make_png("pub_n.png", (209, 67, 42, 255))
        p = self._make_png("pub_p.png", (30, 140, 210, 255))
        icons_root = self.tmp / "pub-icons"
        cs.build_from_spec({
            "name": "ZoroCursor",
            "title": "Zoro Cursor",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [
                {"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False},
                {"role": "pointer", "path": str(p), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, target_root=icons_root)
        cs.build_from_spec({
            "name": "Whitebeard",
            "title": "Whitebeard",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [
                {"role": "default", "path": str(p), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False},
                {"role": "pointer", "path": str(n), "hotspotX": 0.25, "hotspotY": 0.05, "keepHotspot": False},
            ],
        }, target_root=icons_root)

        repo_exists = False
        gh_calls: list[list[str]] = []

        def fake_gh(args: list[str], cwd: Path | None = None, timeout: int = 30) -> subprocess.CompletedProcess:
            nonlocal repo_exists
            gh_calls.append(args)
            if args[:2] == ["repo", "view"]:
                return subprocess.CompletedProcess(
                    args,
                    0 if repo_exists else 1,
                    '{"name":"ii-cursors","visibility":"PUBLIC","isPrivate":false,"isEmpty":false}' if repo_exists else "",
                    "",
                )
            if args[:2] == ["repo", "create"]:
                src = Path(args[args.index("--source") + 1])
                subprocess.run(["git", "remote", "add", "origin", str(remote_bare)], cwd=str(src), check=True)
                subprocess.run(["git", "push", "-u", "origin", "main"], cwd=str(src), check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                repo_exists = True
                return subprocess.CompletedProcess(args, 0, "", "")
            if args[:2] == ["repo", "clone"]:
                dest = args[3]
                res = subprocess.run(["git", "clone", str(remote_bare), dest], capture_output=True, text=True)
                return res
            if args[:2] == ["repo", "edit"]:
                return subprocess.CompletedProcess(args, 0, "", "")
            raise AssertionError(f"Unexpected gh call: {args}")

        with mock.patch.object(store, "get_auth_status", return_value={"ok": True, "authenticated": True, "login": "alice"}), \
             mock.patch.object(store, "_gh_available", return_value=True), \
             mock.patch.object(store, "_run_gh", side_effect=fake_gh):
            first = store.cmd_publish(argparse.Namespace(
                pack=str(icons_root / "ZoroCursor"),
                repo="ii-cursors",
                cursor_id="zoro-cursor",
                description="Zoro blades",
                version="1.0.0",
                private=False,
                overwrite=False,
                init_collection=False,
            ))
            second = store.cmd_publish(argparse.Namespace(
                pack=str(icons_root / "Whitebeard"),
                repo="ii-cursors",
                cursor_id="whitebeard",
                description="Naginata",
                version="1.0.0",
                private=False,
                overwrite=False,
                init_collection=False,
            ))
            with self.assertRaises(ValueError):
                store.cmd_publish(argparse.Namespace(
                    pack=str(icons_root / "ZoroCursor"),
                    repo="ii-cursors",
                    cursor_id="zoro-cursor",
                    description="Dup",
                    version="1.1.0",
                    private=False,
                    overwrite=False,
                    init_collection=False,
                ))
            replaced = store.cmd_publish(argparse.Namespace(
                pack=str(icons_root / "ZoroCursor"),
                repo="ii-cursors",
                cursor_id="zoro-cursor",
                description="Zoro v2",
                version="1.1.0",
                private=False,
                overwrite=True,
                init_collection=False,
            ))

        self.assertFalse(first["reusedRepo"])
        self.assertTrue(second["reusedRepo"])
        self.assertTrue(replaced["reusedRepo"])
        self.assertEqual(sum(1 for c in gh_calls if c[:2] == ["repo", "create"]), 1)
        self.assertEqual(second["slug"], "alice/ii-cursors:whitebeard")

        check_clone = self.tmp / "verify-clone"
        subprocess.run(["git", "clone", str(remote_bare), str(check_clone)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        col_index = json.loads((check_clone / "index.json").read_text(encoding="utf-8"))
        self.assertEqual(col_index["format"], store.COLLECTION_FORMAT)
        self.assertEqual(set(col_index["cursors"].keys()), {"zoro-cursor", "whitebeard"})
        self.assertEqual(col_index["cursors"]["zoro-cursor"]["version"], "1.1.0")
        self.assertTrue((check_clone / "cursors" / "zoro-cursor" / "cursors" / "left_ptr").is_file())
        self.assertTrue((check_clone / "cursors" / "whitebeard" / "cursors" / "left_ptr").is_file())
        readme = (check_clone / "README.md").read_text(encoding="utf-8")
        self.assertIn(store.README_MARKER, readme)
        self.assertIn("zoro-cursor", readme)
        self.assertIn("whitebeard", readme)

    def test_publish_rejects_visibility_mismatch_both_directions(self) -> None:
        n = self._make_png("vis_n.png", (10, 120, 220, 255))
        icons_root = self.tmp / "vis-icons"
        cs.build_from_spec({
            "name": "VisTheme",
            "title": "Vis Theme",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [{"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False}],
        }, target_root=icons_root)

        def fail_if_mutated(*_args, **_kwargs):
            raise AssertionError("Should never clone or push when visibility conflicts")

        # 1. Private publish against existing PUBLIC repo -> blocked.
        with mock.patch.object(store, "get_auth_status", return_value={"ok": True, "authenticated": True, "login": "alice"}), \
             mock.patch.object(store, "_get_remote_repo_info", return_value={"name": "ii-cursors", "visibility": "PUBLIC", "isPrivate": False}), \
             mock.patch.object(store, "_run_gh", side_effect=fail_if_mutated):
            with self.assertRaises(store.StoreError) as ctx1:
                store.cmd_publish(argparse.Namespace(
                    pack=str(icons_root / "VisTheme"),
                    repo="ii-cursors",
                    cursor_id="vis-theme",
                    description="Secret",
                    version="1.0.0",
                    private=True,
                    overwrite=False,
                    init_collection=False,
                ))
            self.assertTrue(ctx1.exception.payload.get("visibilityConflict"))

        # 2. Public publish against existing PRIVATE repo -> blocked.
        with mock.patch.object(store, "get_auth_status", return_value={"ok": True, "authenticated": True, "login": "alice"}), \
             mock.patch.object(store, "_get_remote_repo_info", return_value={"name": "ii-cursors", "visibility": "PRIVATE", "isPrivate": True}), \
             mock.patch.object(store, "_run_gh", side_effect=fail_if_mutated):
            with self.assertRaises(store.StoreError) as ctx2:
                store.cmd_publish(argparse.Namespace(
                    pack=str(icons_root / "VisTheme"),
                    repo="ii-cursors",
                    cursor_id="vis-theme",
                    description="Public",
                    version="1.0.0",
                    private=False,
                    overwrite=False,
                    init_collection=False,
                ))
            self.assertTrue(ctx2.exception.payload.get("visibilityConflict"))

    def test_publish_protects_unrelated_repos_and_preserves_custom_readme(self) -> None:
        import subprocess

        remote_bare = self.tmp / "project.git"
        seed = self.tmp / "seed-project"
        subprocess.run(["git", "init", "--bare", "-b", "main", str(remote_bare)], check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["git", "clone", str(remote_bare), str(seed)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["git", "config", "user.name", "Alice"], cwd=str(seed), check=True)
        subprocess.run(["git", "config", "user.email", "alice@example.com"], cwd=str(seed), check=True)
        (seed / "README.md").write_text("# My Unrelated App\nDo not overwrite me!\n", encoding="utf-8")
        (seed / "main.py").write_text("print('hi')\n", encoding="utf-8")
        subprocess.run(["git", "add", "."], cwd=str(seed), check=True)
        subprocess.run(["git", "commit", "-m", "initial"], cwd=str(seed), check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["git", "push", "origin", "main"], cwd=str(seed), check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

        n = self._make_png("unrel_n.png", (180, 90, 20, 255))
        icons_root = self.tmp / "unrel-icons"
        cs.build_from_spec({
            "name": "MyCursor",
            "title": "My Cursor",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [{"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False}],
        }, target_root=icons_root)

        def fake_gh(args: list[str], cwd: Path | None = None, timeout: int = 30) -> subprocess.CompletedProcess:
            if args[:2] == ["repo", "view"]:
                return subprocess.CompletedProcess(args, 0, '{"name":"project","visibility":"PUBLIC","isPrivate":false,"isEmpty":false}', "")
            if args[:2] == ["repo", "clone"]:
                return subprocess.run(["git", "clone", str(remote_bare), args[3]], capture_output=True, text=True)
            if args[:2] == ["repo", "edit"]:
                return subprocess.CompletedProcess(args, 0, "", "")
            raise AssertionError(f"Unexpected gh call: {args}")

        with mock.patch.object(store, "get_auth_status", return_value={"ok": True, "authenticated": True, "login": "alice"}), \
             mock.patch.object(store, "_gh_available", return_value=True), \
             mock.patch.object(store, "_run_gh", side_effect=fake_gh):
            # Without --init-collection -> rejected.
            with self.assertRaises(store.StoreError) as ctx:
                store.cmd_publish(argparse.Namespace(
                    pack=str(icons_root / "MyCursor"),
                    repo="project",
                    cursor_id="my-cursor",
                    description="desc",
                    version="1.0.0",
                    private=False,
                    overwrite=False,
                    init_collection=False,
                ))
            self.assertTrue(ctx.exception.payload.get("needsInitConfirm"))

            # With --init-collection -> succeeds and preserves custom README.md!
            store.cmd_publish(argparse.Namespace(
                pack=str(icons_root / "MyCursor"),
                repo="project",
                cursor_id="my-cursor",
                description="desc",
                version="1.0.0",
                private=False,
                overwrite=False,
                init_collection=True,
            ))

        verify = self.tmp / "verify-project"
        subprocess.run(["git", "clone", str(remote_bare), str(verify)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.assertEqual((verify / "README.md").read_text(encoding="utf-8"), "# My Unrelated App\nDo not overwrite me!\n")
        self.assertTrue((verify / "main.py").is_file())
        self.assertTrue((verify / "cursors" / "my-cursor" / "cursors" / "left_ptr").is_file())

        # Malformed index.json must be rejected even with init_collection=True.
        (verify / "index.json").write_text("{not valid json", encoding="utf-8")
        subprocess.run(["git", "config", "user.name", "Alice"], cwd=str(verify), check=True)
        subprocess.run(["git", "config", "user.email", "alice@example.com"], cwd=str(verify), check=True)
        subprocess.run(["git", "add", "index.json"], cwd=str(verify), check=True)
        subprocess.run(["git", "commit", "-m", "corrupt"], cwd=str(verify), check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["git", "push", "origin", "main"], cwd=str(verify), check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        with mock.patch.object(store, "get_auth_status", return_value={"ok": True, "authenticated": True, "login": "alice"}), \
             mock.patch.object(store, "_gh_available", return_value=True), \
             mock.patch.object(store, "_run_gh", side_effect=fake_gh):
            with self.assertRaises(ValueError):
                store.cmd_publish(argparse.Namespace(
                    pack=str(icons_root / "MyCursor"),
                    repo="project",
                    cursor_id="my-cursor-2",
                    description="desc",
                    version="1.0.0",
                    private=False,
                    overwrite=False,
                    init_collection=True,
                ))

    def test_install_refuses_silent_overwrite_for_pack_and_linux_theme(self) -> None:
        n = self._make_png("ov_n.png", (30, 120, 210, 255))
        icons_root = self.tmp / "ov-icons"
        cs.build_from_spec({
            "name": "Existing",
            "title": "Existing",
            "formats": ["xcursor"],
            "sizes": [32],
            "items": [{"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False}],
        }, target_root=icons_root)
        marker = icons_root / "Existing" / "custom-keep.txt"
        marker.write_text("keep me", encoding="utf-8")

        pack_zip = self.tmp / "Existing.zip"
        cs.export_cursor_pack({
            "name": "Existing",
            "title": "Existing",
            "items": [{"role": "default", "path": str(n), "hotspotX": 0.0, "hotspotY": 0.0, "keepHotspot": False}],
        }, pack_zip)

        with self.assertRaises(store.StoreError) as ctx:
            store._install_from_archive("bob/existing", pack_zip, "Existing", icons_root, overwrite=False)
        self.assertTrue(ctx.exception.payload.get("conflict"))
        self.assertEqual(ctx.exception.payload.get("suggestedRename"), "Existing-2")
        self.assertTrue(marker.is_file())

        # Rename installs safely without touching the existing theme.
        renamed = store._install_from_archive("bob/existing", pack_zip, "Existing-2", icons_root, overwrite=False)
        self.assertTrue(renamed["ok"])
        self.assertTrue(marker.is_file())
        self.assertTrue((icons_root / "Existing-2" / "cursors" / "left_ptr").is_file())

        # Linux theme install-theme also refuses overwrite unless explicitly set.
        with self.assertRaises(FileExistsError):
            cs.cmd_install_theme(argparse.Namespace(
                theme_dir=str(icons_root / "Existing-2"),
                name="Existing",
                out_dir=str(icons_root),
                overwrite=False,
            ))
        self.assertTrue(marker.is_file())

    def test_discover_queries_topic_only_so_collection_cursors_are_searchable(self) -> None:
        from urllib.parse import parse_qs, urlparse

        col_index = {
            "format": store.COLLECTION_FORMAT,
            "schema": 1,
            "author": "alice",
            "cursors": {
                "zoro": {"id": "zoro", "name": "Zoro", "title": "Zoro Blades", "description": "Three swords", "version": "1.0.0"},
                "whitebeard": {"id": "whitebeard", "name": "Whitebeard", "title": "Naginata", "description": "Polearm", "version": "1.0.0"},
            },
        }

        def realistic_github_search(endpoint: str):
            q = (parse_qs(urlparse(endpoint).query).get("q") or [""])[0]
            # Mimic real GitHub repo search: "zoro" isn't in repo metadata, so only bare topic search returns ii-cursors.
            if q.strip() != f"topic:{store.TOPIC}":
                return {"items": []}
            return {
                "items": [{
                    "full_name": "alice/ii-cursors",
                    "name": "ii-cursors",
                    "description": "Cursor collection",
                    "default_branch": "main",
                    "pushed_at": "2026-12-31T10:00:00Z",
                    "stargazers_count": 3,
                    "html_url": "https://github.com/alice/ii-cursors",
                    "owner": {"login": "alice"},
                }]
            }

        with mock.patch.object(store, "_github_get_json", side_effect=realistic_github_search), \
             mock.patch.object(store, "_fetch_raw_json", return_value=col_index):
            res = store.cmd_discover(argparse.Namespace(query="zoro", limit=30, force=True))
        self.assertEqual([r["slug"] for r in res["results"]], ["alice/ii-cursors:zoro"])

    def test_remove_deletes_only_selected_twin_and_syncs_store_index(self) -> None:
        root_a = self.tmp / "home_icons"
        root_b = self.tmp / "data_icons"
        for root in (root_a, root_b):
            (root / "Twin" / "cursors").mkdir(parents=True)
            (root / "Twin" / "cursors" / "left_ptr").write_bytes(b"fake")

        store.save_index({
            "version": 1,
            "themes": {
                "Twin": {
                    "slug": "alice/ii-cursors:twin",
                    "version": "1.0.0",
                    "installDir": str(root_b / "Twin"),
                }
            },
        })

        with mock.patch.object(cs, "user_icon_roots", return_value=[root_a, root_b]):
            # Ambiguous delete without --dir must refuse to delete both.
            with self.assertRaises(ValueError):
                cs.cmd_remove(argparse.Namespace(name="Twin", dir="", icons_dir=""))
            self.assertTrue((root_a / "Twin").is_dir())
            self.assertTrue((root_b / "Twin").is_dir())

            # Deleting root_b/Twin removes ONLY root_b/Twin and drops the matching Store index entry.
            res = cs.cmd_remove(argparse.Namespace(name="Twin", dir=str(root_b / "Twin"), icons_dir=""))
            self.assertTrue(res["ok"])
            self.assertEqual(res["removed"], [str((root_b / "Twin").resolve())])
            self.assertTrue(res["storeSynced"])
            self.assertTrue((root_a / "Twin").is_dir())
            self.assertFalse((root_b / "Twin").exists())
            self.assertEqual(store.load_index()["themes"], {})

    def test_private_repo_download_and_raw_fetch_use_gh_auth(self) -> None:
        import subprocess

        fake_tar = b"\x1f\x8bFAKE_TARBALL"
        with mock.patch.object(store, "_gh_available", return_value=True), \
             mock.patch.object(store, "_run_gh_bytes", return_value=subprocess.CompletedProcess([], 0, fake_tar, b"")) as m_bytes, \
             mock.patch.object(cs, "fetch_url_to_file", side_effect=AssertionError("must use gh api for private repo")):
            out = store._download_repo_tarball("alice/private-cursors", "main", self.tmp / "priv_dl", is_private=True)
            self.assertEqual(out.read_bytes(), fake_tar)
            m_bytes.assert_called_once()

        with mock.patch.object(store, "_gh_available", return_value=True), \
             mock.patch.object(store, "_run_gh", return_value=subprocess.CompletedProcess([], 0, '{"schema": 1, "cursors": {}}', "")) as m_gh:
            data = store._fetch_raw_json("alice/private-cursors", "main", "index.json")
            self.assertEqual(data, {"schema": 1, "cursors": {}})
            self.assertIn("repos/alice/private-cursors/contents/index.json", m_gh.call_args[0][0][1])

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
