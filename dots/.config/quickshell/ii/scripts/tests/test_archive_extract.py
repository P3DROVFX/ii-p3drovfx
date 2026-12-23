"""Archives that users reported as not extracting, against the real tools."""

import gzip
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
import zipfile
import zlib

HELPERS = Path(__file__).resolve().parents[1] / "filemanager"
sys.path.insert(0, str(HELPERS))
import archive_extract as ax  # noqa: E402

SEVENZIP = shutil.which("7z")


def rar5(files: dict[bytes, bytes]) -> bytes:
    """A stored RAR5 archive (nothing free writes the format)."""
    def v(n):
        out = b""
        while True:
            n, low = n >> 7, n & 127
            out += bytes([low | (128 if n else 0)])
            if not n:
                return out

    def block(body, data=b""):
        head = v(len(body)) + body
        return zlib.crc32(head).to_bytes(4, "little") + head + data

    out = b"Rar!\x1a\x07\x01\x00" + block(v(1) + v(0) + v(0))
    for name, data in files.items():
        out += block(v(2) + v(2) + v(len(data)) + v(4) + v(len(data)) + v(0o100644)
                     + zlib.crc32(data).to_bytes(4, "little") + v(0) + v(1) + v(len(name)) + name, data)
    return out + block(v(5) + v(0) + v(0))


class ArchiveExtractTests(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.addCleanup(ax._remove, str(self.dir))
        self.out = self.dir / "out"

    def zip(self, name, files):
        path = self.dir / name
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            for k, data in files.items():
                z.writestr(k, data)
        return path

    def extract(self, path, password=None):
        created = Path(ax.extract(str(path), str(self.out), password))
        self.assertEqual([p.name for p in self.out.iterdir() if p.name.startswith(".fm-")], [])
        return created

    def test_one_item_goes_direct_and_several_get_a_folder(self):
        self.assertEqual(self.extract(self.zip("a.zip", {"d/x": "1", "d/y": "2"})), self.out / "d")
        made = self.extract(self.zip("b.zip", {"x": "1", "y": "2"}))
        self.assertEqual(made, self.out / "b")
        self.assertTrue(made.stat().st_mode & 0o055, "result kept the private staging mode")
        self.assertEqual(self.extract(self.dir / "b.zip"), self.out / "b (2)")

    def test_brackets_in_the_name_do_not_open_another_archive(self):
        self.zip("a1.zip", {"wrong.txt": "1"})
        self.assertEqual(self.extract(self.zip("a[1].zip", {"right.txt": "1"})).name, "right.txt")

    def test_macos_tarball_with_a_warning_per_file(self):
        path = self.dir / "mac.tar.gz"
        with tarfile.open(path, "w:gz", format=tarfile.PAX_FORMAT) as t:
            for n in range(2000):
                info = tarfile.TarInfo(f"m/{n}")
                info.pax_headers = {"LIBARCHIVE.xattr.com.apple.quarantine": "x"}
                t.addfile(info, io.BytesIO())
        self.assertEqual(len(list(self.extract(path).iterdir())), 2000)

    def test_read_only_folder(self):
        path = self.dir / "ro.tar"
        with tarfile.open(path, "w") as t:
            folder = tarfile.TarInfo("ro")
            folder.type, folder.mode = tarfile.DIRTYPE, 0o555
            t.addfile(folder)
            t.addfile(tarfile.TarInfo("ro/f"), io.BytesIO())
        made = self.extract(path)
        self.assertTrue((made / "f").exists())
        self.assertEqual(made.stat().st_mode & 0o777, 0o555)

    def test_streams(self):
        plain = self.dir / "n.txt.gz"
        plain.write_bytes(gzip.compress(b"hello") + b"garbage")
        self.assertEqual(self.extract(plain).read_text(), "hello")
        tarball = self.dir / "t.gz"
        with tarfile.open(tarball, "w:gz") as t:
            t.addfile(tarfile.TarInfo("inner"), io.BytesIO())
        self.assertEqual(self.extract(tarball).name, "inner")

    def test_rar(self):
        path = self.dir / "a.rar"
        path.write_bytes(rar5({b"r/a.txt": b"hello", b"r/b.txt": b"yo"}))
        self.assertEqual((self.extract(path) / "a.txt").read_text(), "hello")

    def test_wrong_extension(self):
        path = self.zip("a.zip", {"x": "1"})
        self.assertEqual(self.extract(path.rename(self.dir / "a.rar")).name, "x")

    def test_damaged_archive_fails_and_leaves_nothing(self):
        path = self.zip("a.zip", {"d/x": os.urandom(5000)})
        path.write_bytes(path.read_bytes()[:2500])
        with self.assertRaises(ax.ExtractError):
            self.extract(path)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_names_from_other_systems(self):
        path = self.zip("w.zip", {"dir/XY.txt": "1"})
        path.write_bytes(path.read_bytes().replace(b"dir/XY", b"dir\\\xe7\xe3"))
        self.assertEqual([p.name for p in self.extract(path).iterdir()], ["çã.txt"])

    def test_volume_and_folder_names(self):
        for name, stem in (("a.tar.gz", "a"), ("a.7z.001", "a"), ("a.part1.rar", "a"), ("a.b.zip", "a.b")):
            self.assertEqual(ax.base_name(name), stem)

    @unittest.skipUnless(SEVENZIP, "7z not installed")
    def test_split_archive_from_any_part(self):
        (self.dir / "big").write_bytes(os.urandom(3000))
        subprocess.run([SEVENZIP, "a", "-v1000b", "v.7z", "big"], cwd=self.dir, check=True, capture_output=True)
        self.assertEqual(self.extract(self.dir / "v.7z.002").stat().st_size, 3000)

    @unittest.skipUnless(SEVENZIP, "7z not installed")
    def test_passwords(self):
        (self.dir / "f.txt").write_text("hi")
        for name, password, flags in (
            ("a.7z", "secret ç", []), ("h.7z", "secret ç", ["-mhe=on"]),
            ("c.zip", "secret 1", []), ("e.zip", "secret 1", ["-mem=AES256"]),
        ):
            with self.subTest(name=name, flags=flags):
                subprocess.run([SEVENZIP, "a", f"-p{password}", *flags, name, "f.txt"], cwd=self.dir, check=True, capture_output=True)
                for bad in (None, "nope"):
                    with self.assertRaises(ax.PasswordNeeded):
                        self.extract(self.dir / name, bad)
                self.assertEqual(self.extract(self.dir / name, password).read_text(), "hi")

    @unittest.skipUnless(SEVENZIP, "7z not installed")
    def test_worker_asks_for_the_password(self):
        (self.dir / "f.txt").write_text("hi")
        subprocess.run([SEVENZIP, "a", "-pK", "a.7z", "f.txt"], cwd=self.dir, check=True, capture_output=True)
        proc = subprocess.Popen(
            [sys.executable, str(HELPERS / "transfer_worker.py"), "--op", "extract",
             "--paths-json", json.dumps([str(self.dir / "a.7z")]), "--dest", str(self.out)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        answers = iter(["nope", "K"])
        events = []
        for line in proc.stdout:
            msg = json.loads(line)
            if msg["event"] == "progress":
                continue
            events.append((msg["event"], msg.get("wrong")))
            if msg["event"] == "password":
                proc.stdin.write("password " + json.dumps(next(answers)) + "\n")
                proc.stdin.flush()
        proc.stdin.close()
        proc.stdout.close()
        proc.wait()
        self.assertEqual(events, [("password", False), ("password", True), ("done", None)])
        self.assertEqual((self.out / "f.txt").read_text(), "hi")


if __name__ == "__main__":
    unittest.main()
