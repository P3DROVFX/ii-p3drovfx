#!/usr/bin/env python3
"""Tests for scripts/extensions.py. Clones go through git's insteadOf, so no network is used."""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[1] / "extensions.py"
MANIFEST = {"api": 1, "name": "Demo", "service": "Service.qml"}


class ExtensionsTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.repo = self.tmp / "remote" / "demo"
        self.root = self.tmp / "extensions"
        self.env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull,
                        GIT_CONFIG_COUNT="1", GIT_CONFIG_VALUE_0="https://github.com/me/",
                        GIT_CONFIG_KEY_0=f"url.file://{self.tmp}/remote/.insteadOf",
                        GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
        self.write(MANIFEST)
        (self.repo / "Service.qml").write_text("import Quickshell\nScope {}\n")
        self.git("init", "-q")
        self.commit()

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "x")
        return self.git("rev-parse", "HEAD")

    def write(self, manifest):
        self.repo.mkdir(parents=True, exist_ok=True)
        (self.repo / "extension.json").write_text(json.dumps(manifest))

    def run_helper(self, *args):
        done = subprocess.run([sys.executable, str(SCRIPT), *map(str, args)], env=self.env, capture_output=True, text=True)
        return json.loads(done.stdout)

    def install(self, source="me/demo"):
        return self.run_helper("install", source, self.root, self.tmp / "configs")

    def test_installs_a_repository_and_records_its_commit(self):
        out = self.install()
        self.assertEqual(out["status"], "ok", out)
        self.assertEqual((out["id"], out["isLocal"]), ("demo", False))
        self.assertEqual(out["commit"], self.git("rev-parse", "HEAD"))
        self.assertEqual([p.name for p in self.root.iterdir()], ["demo"])
        self.assertIn("already installed", self.install()["error"])

    def test_local_folder_is_used_in_place_and_never_deleted(self):
        out = self.install(self.repo)
        self.assertEqual((out["path"], out["isLocal"]), (str(self.repo), True))
        self.assertEqual(self.run_helper("remove", self.repo, self.root, "0")["status"], "ok")
        self.assertTrue(self.repo.is_dir())

    def test_rejects_bad_manifests_and_leaves_nothing_behind(self):
        for change, message in (
            ({"api": 99}, "API 99"),
            ({"id": "../x"}, "Invalid extension id"),
            ({"service": "../../x.qml"}, "leaves the extension folder"),
            ({"service": "/etc/passwd"}, "leaves the extension folder"),
            ({"service": "Missing.qml"}, "not found"),
            ({"service": None}, "needs a service"),
            ({"cleanup": "rm x"}, "cleanup must be"),
        ):
            with self.subTest(change=change):
                self.write({**MANIFEST, **change})
                self.commit()
                self.assertIn(message, self.install()["error"])
                self.assertEqual(list(self.root.iterdir()), [])

    def test_rejects_other_sources(self):
        self.assertEqual(self.install("--upload-pack=x")["status"], "error")
        self.assertEqual(self.install("http://example.com/x")["status"], "error")

    def test_update_moves_to_the_latest_commit(self):
        self.install()
        self.assertFalse(self.run_helper("update", "demo", self.root)["changed"])
        self.write({**MANIFEST, "version": "2"})
        head = self.commit()
        out = self.run_helper("update", "demo", self.root)
        self.assertEqual((out["changed"], out["commit"], out["manifest"]["version"]), (True, head, "2"))

    def test_a_broken_update_is_rolled_back(self):
        before = self.install()["commit"]
        self.write({**MANIFEST, "api": 99})
        self.commit()
        self.assertIn("API 99", self.run_helper("update", "demo", self.root)["error"])
        now = subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.root / "demo", capture_output=True, text=True)
        self.assertEqual(now.stdout.strip(), before)

    def test_update_keeps_local_edits(self):
        self.install()
        (self.root / "demo" / "Service.qml").write_text("mine")
        self.assertIn("local changes", self.run_helper("update", "demo", self.root)["error"])
        self.assertEqual((self.root / "demo" / "Service.qml").read_text(), "mine")

    def test_remove_runs_cleanup_only_when_it_was_enabled(self):
        mark = self.tmp / "cleaned"
        self.write({**MANIFEST, "cleanup": ["touch", str(mark)]})
        self.commit()
        for enabled in ("0", "1"):
            path = self.install()["path"]
            self.assertFalse(mark.exists())
            self.run_helper("remove", path, self.root, enabled)
            self.assertFalse(Path(path).exists())
        self.assertTrue(mark.exists())

    def test_a_failing_cleanup_is_reported_but_still_removes(self):
        self.write({**MANIFEST, "cleanup": ["false"]})
        self.commit()
        path = self.install()["path"]
        self.assertIn("Cleanup failed", self.run_helper("remove", path, self.root, "1")["warning"])
        self.assertFalse(Path(path).exists())



class DiscoverTests(unittest.TestCase):
    """The network is replaced: `self.web` maps a part of the URL to its answer."""

    def setUp(self):
        spec = importlib.util.spec_from_file_location("extensions", SCRIPT)
        self.ext = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.ext)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cache = Path(tmp.name) / "sub" / "discover.json"
        self.web = {"api.github.com": {"items": []}, "verified-extensions": []}
        patcher = mock.patch.object(self.ext, "fetch_json", self.fetch)
        patcher.start()
        self.addCleanup(patcher.stop)

    def fetch(self, url, limit=0):
        for part, answer in self.web.items():
            if part in url:
                return answer
        raise OSError("offline")

    def publish(self, repo, manifest, stars=0):
        self.web["api.github.com"]["items"].append({"full_name": repo, "stargazers_count": stars, "description": "repo"})
        self.web[f"/{repo}/HEAD/"] = manifest

    def names(self):
        return [entry["name"] for entry in self.ext.discover(str(self.cache))["extensions"]]

    def test_lists_only_what_this_shell_can_install(self):
        self.publish("a/good", MANIFEST, 3)
        self.publish("a/newer", {**MANIFEST, "api": 99})
        self.publish("a/nameless", {"api": 1})
        self.publish("a/list", [])
        self.publish("a/bad-id", {**MANIFEST, "id": "../x"})
        self.web["api.github.com"]["items"].append({"full_name": "a/no-manifest"})
        found = self.ext.discover(str(self.cache))["extensions"]
        self.assertEqual(found, [{"id": "good", "repo": "a/good", "name": "Demo", "description": "repo",
                                  "icon": "extension", "stars": 3, "verified": False}])

    def test_verified_come_first_whatever_the_case(self):
        self.publish("a/one", {**MANIFEST, "name": "One"})
        self.publish("B/Two", {**MANIFEST, "name": "Two"})
        self.web["verified-extensions"] = ["b/two"]
        self.assertEqual(self.names(), ["Two", "One"])

    def test_text_from_a_repository_carries_no_markup(self):
        self.publish("a/x", {**MANIFEST, "name": "<img src='http://x'>\nHi", "icon": "<b>"})
        entry = self.ext.discover(str(self.cache))["extensions"][0]
        self.assertEqual((entry["name"], entry["icon"]), ("img src='http://x' Hi", "extension"))

    def test_uses_the_cache_until_it_is_old_and_when_offline(self):
        self.publish("a/x", MANIFEST)
        self.assertEqual(self.names(), ["Demo"])
        self.web["/a/x/HEAD/"] = {**MANIFEST, "name": "Renamed"}
        self.assertEqual(self.names(), ["Demo"])
        os.utime(self.cache, (1, 1))
        self.assertEqual(self.names(), ["Renamed"])
        os.utime(self.cache, (1, 1))
        self.web.clear()
        self.assertEqual(self.names(), ["Renamed"])

    def test_offline_without_a_cache_is_an_error(self):
        self.web.clear()
        with self.assertRaises(self.ext.ExtensionError):
            self.ext.discover(str(self.cache))


if __name__ == "__main__":
    unittest.main()
