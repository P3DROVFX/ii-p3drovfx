"""Git badges of the File Manager: the state its helper, native and Python, gives each entry of a folder."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HELPERS = Path(__file__).resolve().parents[1] / "filemanager"
CXX = shutil.which("g++") or shutil.which("clang++")


class GitStatusTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.build = Path(tempfile.mkdtemp())
        cls.addClassCleanup(shutil.rmtree, cls.build)
        cls.backends = {"python": [sys.executable, str(HELPERS / "fs_helper.py")]}
        if CXX:
            exe = cls.build / "fs_helper"
            subprocess.run([CXX, "-std=c++20", "-O0", "-o", exe, HELPERS / "fs_helper.cpp"], check=True)
            cls.backends["cpp"] = [str(exe)]

    def setUp(self):
        self.repo = Path(tempfile.mkdtemp()).resolve() / "repo with space"
        self.addCleanup(shutil.rmtree, self.repo.parent)
        self.repo.mkdir()
        self.env = os.environ | {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"}
        self.git("init", "-q", "-b", "main")

    def git(self, *args, check=True):
        subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args],
                       cwd=self.repo, env=self.env, check=check, capture_output=True)

    def write(self, *paths, text="x\n"):
        for path in paths:
            f = self.repo / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)

    def commit(self, *paths, text="x\n"):
        self.write(*paths, text=text)
        self.git("add", "-A")
        self.git("commit", "-qm", "c")

    def ask(self, folder):
        """The answer of every backend, which must be the same one."""
        answers = [json.loads(subprocess.run([*cmd, "git-status", "--path", str(folder)], env=self.env,
                                             capture_output=True, text=True, check=True).stdout)
                   for cmd in self.backends.values()]
        for answer in answers[1:]:
            self.assertEqual(answer, answers[0])
        return answers[0]

    def states(self, sub=""):
        folder = self.repo / sub
        return {str(Path(p).relative_to(folder)): s for p, s in self.ask(folder)["states"].items()}

    def test_files(self):
        self.commit("clean", "edited", "staged", "é ü", "gone")
        self.write("edited", "staged", text="y\n")
        self.git("add", "staged")
        self.git("mv", "gone", "renamed")
        self.write("new", "both", "loose")
        self.git("add", "new", "both")
        self.write("both", text="y\n")
        got = self.states()
        got.pop("gone")
        self.assertEqual(got, {"clean": "committed", "é ü": "committed", "edited": "modified", "staged": "staged",
                               "renamed": "added", "new": "added", "both": "modified", "loose": "untracked"})

    def test_folder_takes_the_strongest_state_inside(self):
        self.commit("clean/a", "edited/deep/a", "edited/b", "grown/a", "loose/a", "removed/a", "removed/b")
        self.write("edited/deep/a", text="y\n")
        self.write("edited/new", "grown/new", "fresh/new")
        self.git("add", "edited/new", "grown/new", "fresh/new")
        self.write("edited/loose", "loose/new")
        (self.repo / "removed/a").unlink()
        self.assertEqual(self.states(), {"clean": "committed", "edited": "modified", "grown": "staged",
                                         "fresh": "added", "loose": "untracked", "removed": "modified"})

    def test_subfolder_reports_only_its_own_entries(self):
        self.commit("top", "sub/a", "sub/in/b", "subway/c")
        self.write("top", "sub/in/b", "subway/c", text="y\n")
        self.assertEqual(self.states("sub"), {"a": "committed", "in": "modified"})

    def test_what_is_not_in_the_repository_has_no_check(self):
        self.commit("a", ".gitignore", text="*.o\nbuild/\n")
        self.write("x.o", "build/out", "objects/y.o", "loose/in/a")
        (self.repo / "empty").mkdir()
        self.assertEqual(self.states(), {"a": "committed", ".gitignore": "committed", "loose": "untracked"})
        self.assertEqual(self.states("build"), {})
        self.assertEqual(self.states("loose"), {})

    def test_conflict(self):
        self.commit("d/f")
        self.git("checkout", "-qb", "other")
        self.commit("d/f", text="other\n")
        self.git("checkout", "-q", "main")
        self.commit("d/f", text="main\n")
        self.git("merge", "other", check=False)
        self.assertEqual(self.states(), {"d": "conflict"})
        self.assertEqual(self.states("d"), {"f": "conflict"})

    def test_before_the_first_commit(self):
        self.write("a", "b")
        self.git("add", "a")
        self.assertEqual(self.states(), {"a": "added", "b": "untracked"})

    def test_outside_a_repository(self):
        self.assertEqual(self.ask(self.repo.parent), {"ok": True, "gitDir": "", "states": {}})

    def test_repository_cannot_start_a_command(self):
        self.commit("a")
        mark = self.repo.parent / "ran"
        self.git("config", "core.fsmonitor", f"touch '{mark}'; false")
        self.assertEqual(self.states(), {"a": "committed"})
        self.assertFalse(mark.exists())


if __name__ == "__main__":
    unittest.main()
