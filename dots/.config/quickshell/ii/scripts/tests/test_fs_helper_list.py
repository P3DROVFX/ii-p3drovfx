"""Folder listings of the File Manager's helper, native and Python, over local and network folders."""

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


class ListTests(unittest.TestCase):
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
        self.dir = Path(tempfile.mkdtemp()).resolve()
        self.addCleanup(shutil.rmtree, self.dir)
        self.run_dir = self.dir / "run"
        self.run_dir.mkdir(mode=0o700)
        self.root = self.dir / "folder with space"
        (self.root / "sub").mkdir(parents=True)
        (self.root / "sub" / "a.png").write_bytes(b"x")
        (self.root / "sub" / "b.txt").write_bytes(b"x")
        (self.root / "file.TXT").write_bytes(b"12345")
        (self.root / ".hidden").write_bytes(b"")
        (self.root / "link").symlink_to("sub")
        (self.root / "broken").symlink_to("nowhere")
        self.mounts = self.dir / "mountinfo"
        self.set_mounts()

    def set_mounts(self, *extra):
        rows = [("/", "ext4"), *extra]
        self.mounts.write_text("".join(
            f"{i} 1 0:1 / {str(m).replace(' ', chr(92) + '040')} rw shared:1 - {t} src rw\n"
            for i, (m, t) in enumerate(rows)))

    def lines(self, backend, path, *args):
        env = os.environ | {"II_FM_MOUNTINFO": str(self.mounts), "XDG_RUNTIME_DIR": str(self.run_dir)}
        out = subprocess.run([*self.backends[backend], "list", "--path", str(path), *args],
                             capture_output=True, text=True, env=env, timeout=30).stdout
        return [json.loads(line) for line in out.splitlines()]

    def items(self, res):
        return {i["name"]: i for i in res["items"]}

    def each(self):
        for backend in self.backends:
            with self.subTest(backend=backend):
                yield backend

    def test_local_folder(self):
        for b in self.each():
            res = self.lines(b, self.root)[-1]
            items = self.items(res)
            self.assertEqual(set(items), {"sub", "file.TXT", "link", "broken"})
            self.assertFalse(res["dir"]["network"])
            self.assertEqual((items["sub"]["childCount"], items["sub"]["previews"]), (2, [f"{self.root}/sub/a.png"]))
            self.assertEqual((items["file.TXT"]["size"], items["file.TXT"]["ext"]), (5, "TXT"))
            self.assertEqual((items["link"]["isDir"], items["link"]["isSymlink"]), (True, True))
            self.assertFalse(items["broken"]["isDir"])
            self.assertIn(".hidden", self.items(self.lines(b, self.root, "--hidden", "1")[-1]))

    def test_backends_agree(self):
        if len(self.backends) < 2:
            self.skipTest("no C++ compiler")
        for mounts in ((), ((self.root, "cifs"),)):
            self.set_mounts(*mounts)
            py, cpp = (self.items(self.lines(b, self.root, "--hidden", "1")[-1]) for b in ("python", "cpp"))
            self.assertEqual(py, cpp)

    def test_network_subfolders_are_not_opened(self):
        for fstype in ("nfs4", "cifs", "fuse.sshfs", "fuse.rclone"):
            self.set_mounts((self.root, fstype))
            for b in self.each():
                res = self.lines(b, self.root)[-1]
                items = self.items(res)
                self.assertTrue(res["dir"]["network"], fstype)
                self.assertEqual((items["sub"]["childCount"], items["sub"]["previews"]), (-1, []))
                self.assertEqual(items["file.TXT"]["size"], 5)
        self.set_mounts((self.root, "fuse.mergerfs"))
        for b in self.each():
            self.assertFalse(self.lines(b, self.root)[-1]["dir"]["network"])

    def test_network_reached_through_a_symlink(self):
        self.set_mounts((self.root, "nfs"))
        (self.dir / "nas").symlink_to(self.root)
        for b in self.each():
            res = self.lines(b, self.dir / "nas")[-1]
            self.assertTrue(res["dir"]["network"])
            self.assertEqual(self.items(res)["sub"]["path"], f"{self.dir}/nas/sub")

    def test_mount_points_in_a_local_folder(self):
        # Opening an automount point would mount it; the disk mounted over one is local.
        for name in ("auto", "disk", "nas"):
            (self.root / name).mkdir()
            (self.root / name / "f").write_bytes(b"")
        self.set_mounts((self.root / "auto", "autofs"), (self.root / "disk", "autofs"),
                        (self.root / "disk", "ntfs3"), (self.root / "nas", "nfs"))
        for b in self.each():
            items = self.items(self.lines(b, self.root)[-1])
            self.assertEqual([items[n]["childCount"] for n in ("auto", "disk", "nas", "sub")], [-1, 1, -1, 2])

    def test_rev(self):
        for b in self.each():
            first = self.lines(b, self.root)[-1]
            same = self.lines(b, self.root, "--rev", first["rev"])[-1]
            self.assertEqual((same.get("unchanged"), same["items"], same["rev"]), (True, [], first["rev"]))
            (self.root / "file.TXT").write_bytes(b"x" * (len(b) + 20))
            changed = self.lines(b, self.root, "--rev", first["rev"])[-1]
            self.assertNotIn("unchanged", changed)
            self.assertNotEqual(changed["rev"], first["rev"])

    def test_errors(self):
        for b in self.each():
            for path in (self.dir / "nope", self.root / "file.TXT"):
                res = self.lines(b, path)[-1]
                self.assertFalse(res["ok"])
                self.assertTrue(res["error"])

    def test_snapshot_of_a_network_folder(self):
        if "cpp" not in self.backends:
            self.skipTest("no C++ compiler")
        args = ("--stream", "1", "--snapshot", "1")
        self.lines("cpp", self.root, *args)
        self.assertFalse((self.run_dir / "ii-filemanager").exists())   # local: nothing kept
        self.set_mounts((self.root, "nfs"))
        first = self.lines("cpp", self.root, *args)
        (self.root / "new").write_bytes(b"")
        kept, final = self.lines("cpp", self.root, *args)
        self.assertEqual((kept["partial"], kept["snapshot"], kept["rev"]), (True, True, first[-1]["rev"]))
        self.assertNotIn("new", self.items(kept))
        self.assertIn("new", self.items(final))
        self.assertNotIn("partial", final)
        for f in (self.run_dir / "ii-filemanager" / "dirs").iterdir():
            self.assertEqual(f.stat().st_mode & 0o77, 0)


if __name__ == "__main__":
    unittest.main()
