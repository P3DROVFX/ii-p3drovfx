#!/usr/bin/env python3
"""The phone's wallpaper on disk (scripts/iiLink/phone_wall.sh; PROTOCOL.md, "Phone wallpaper").

index.json is read by other processes, and everything here comes from a phone: these pin
that it never names a file that is not there, that nothing but the named image is filed,
and that images do not outlive their use.
"""

import hashlib
import json
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "scripts/iiLink/phone_wall.sh"
DEV, OTHER = "0123456789ab", "ffeeddccbbaa"


def jpeg(seed: str, size: int = 64) -> bytes:
    return b"\xff\xd8\xff" + seed.encode() * size


def md5(data: bytes) -> str:
    return hashlib.md5(data).hexdigest()


class PhoneWall(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "phonewall"
        self.incoming = Path(tmp.name) / "incoming.jpg"

    def run_script(self, *args):
        return subprocess.run([SCRIPT, *map(str, args)], capture_output=True, text=True)

    def add(self, data: bytes, key: str | None = None, dev: str = DEV) -> int:
        self.incoming.write_bytes(data)
        return self.run_script("add", self.root / dev, self.incoming, key or md5(data)).returncode

    def point(self, home: str, lock: str = "", why: str = "", dev: str = DEV) -> list[str]:
        out = self.run_script("set", self.root / dev, home, lock, why)
        self.assertEqual((out.returncode, out.stderr), (0, ""))
        return out.stdout.split()

    def index(self, dev: str = DEV) -> dict:
        return json.loads((self.root / dev / "index.json").read_text())

    def files(self, dev: str = DEV) -> set[str]:
        return {p.name for p in (self.root / dev).iterdir()}

    def test_index_waits_for_every_image(self):
        a, b = jpeg("a"), jpeg("b")
        self.assertEqual(self.point(md5(a), md5(b)), [md5(a), md5(b)])
        self.assertEqual(self.add(a), 0)
        self.assertEqual(self.point(md5(a), md5(b)), [md5(b)])
        self.assertNotIn("index.json", self.files())
        self.assertEqual(self.add(b), 0)
        self.assertEqual(self.point(md5(a), md5(b)), [])
        self.assertEqual(self.index(), {"home": f"{md5(a)}.jpg", "lock": f"{md5(b)}.jpg", "why": ""})

    def test_a_change_replaces_and_deletes(self):
        a, b = jpeg("a"), jpeg("b")
        self.add(a)
        self.point(md5(a))
        self.point(md5(b))
        self.assertEqual(self.index()["home"], f"{md5(a)}.jpg")
        self.add(b)
        self.point(md5(b))
        self.assertEqual(self.files(), {"index.json", f"{md5(b)}.jpg"})

    def test_reasons_without_an_image(self):
        a = jpeg("a")
        self.point("", why="permission")
        self.assertEqual(self.index(), {"home": "", "lock": "", "why": "permission"})
        self.add(a)
        self.point(md5(a))
        self.point("", why="permission")
        self.assertEqual(self.index(), {"home": f"{md5(a)}.jpg", "lock": "", "why": "permission"})
        self.assertIn(f"{md5(a)}.jpg", self.files())
        self.point("", why="live")
        self.assertEqual(self.index(), {"home": "", "lock": "", "why": "live"})
        self.assertEqual(self.files(), {"index.json"})

    def test_refuses_anything_but_the_named_jpeg(self):
        self.assertEqual(self.add(jpeg("a"), key=md5(b"other")), 1)
        self.assertEqual(self.add(b"\x89PNG" + b"x" * 64), 1)
        self.assertEqual(self.add(jpeg("a", 9 << 20)), 2)
        self.assertFalse((self.root / DEV).exists())

    def test_private_to_the_user(self):
        a = jpeg("a")
        self.incoming.touch(mode=0o600)
        self.add(a)
        self.point(md5(a))
        self.assertEqual(stat.S_IMODE((self.root / DEV).stat().st_mode), 0o700)
        for name in self.files():
            self.assertEqual(stat.S_IMODE((self.root / DEV / name).stat().st_mode), 0o600)

    def test_unpaired_phones_are_forgotten(self):
        for dev in (DEV, OTHER):
            self.point("", dev=dev)
        self.run_script("keep", self.root, DEV)
        self.assertEqual({p.name for p in self.root.iterdir()}, {DEV})
        self.run_script("keep", self.root)
        self.assertEqual(list(self.root.iterdir()), [])
        self.assertEqual(self.run_script("keep", self.root / "missing", DEV).returncode, 0)


if __name__ == "__main__":
    unittest.main()
