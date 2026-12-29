"""Distribution detection, install commands and the daemon's fresh look for new packages."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from mix_install import detect_family, install_plan

HERE = Path(__file__).resolve().parent


def nothing(_name):
    return None


def command(plan, family):
    return next(o["command"] for o in plan["options"] if o["id"] == family)


class DetectTest(unittest.TestCase):
    def test_families_and_derivatives(self):
        for expected, distro, like in (
            ("fedora", "fedora", ""), ("fedora", "nobara", "fedora"), ("arch", "arch", ""),
            ("arch", "cachyos", "arch"), ("arch", "endeavouros", "arch"), ("debian", "ubuntu", "debian"),
            ("debian", "linuxmint", "ubuntu debian"), ("opensuse", "opensuse-tumbleweed", "opensuse suse"),
            ("opensuse", "opensuse-leap", "suse opensuse"), ("nixos", "nixos", ""), ("gentoo", "gentoo", ""),
            ("void", "void", ""), ("alpine", "alpine", ""), ("rhel", "rocky", "rhel centos fedora"),
            ("rhel", "centos", "rhel fedora"), ("", "unheard-of", ""),
        ):
            self.assertEqual(detect_family({"ID": distro, "ID_LIKE": like}, False, nothing), expected, distro)

    def test_atomic_and_package_manager_fallback(self):
        self.assertEqual(detect_family({"ID": "bazzite", "ID_LIKE": "fedora"}, True, nothing), "fedora-atomic")
        self.assertEqual(detect_family({}, False, lambda b: "/x" if b == "pacman" else None), "arch")


class PlanTest(unittest.TestCase):
    def plan(self, missing, optional=(), distro="fedora", prefix="/usr", which=nothing):
        return install_plan(list(missing), list(optional), fields={"ID": distro, "NAME": distro}, ostree=False,
                            which=which, python="/opt/py/bin/python3", python_prefix=prefix)

    def test_only_what_is_missing(self):
        plan = self.plan(["scipy"])
        self.assertEqual(command(plan, "fedora"), "sudo dnf install python3-scipy")
        self.assertEqual(command(plan, "arch"), "sudo pacman -S --needed python-scipy")
        self.assertEqual(command(plan, "debian"), "sudo apt install python3-scipy")
        self.assertIn("p.scipy", command(plan, "nixos"))
        self.assertNotIn("p.numpy", command(plan, "nixos"))

    def test_every_family_covers_every_required_package(self):
        for option in self.plan(["numpy", "scipy", "ffmpeg", "libpulse"])["options"]:
            for word in ("numpy", "scipy", "ffmpeg", "pulse"):
                self.assertIn(word, option["command"], option["id"])

    def test_optional_doas_and_foreign_python(self):
        plan = self.plan(["scipy"], ["rubberband"])
        self.assertTrue(command(plan, "debian").endswith("rubberband-cli"))
        doas = self.plan(["scipy"], distro="alpine", which=lambda b: "/x" if b == "doas" else None)
        self.assertEqual(command(doas, "alpine"), "doas apk add py3-scipy")
        foreign = self.plan(["scipy", "ffmpeg"], prefix="/opt/py")
        self.assertEqual(command(foreign, "fedora"),
                         "sudo dnf install ffmpeg-free && /opt/py/bin/python3 -m pip install scipy")


class RecheckTest(unittest.TestCase):
    def test_daemon_sees_a_package_installed_while_it_runs(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = {**os.environ, "PYTHONPATH": tmp, "II_MIX_SIMULATE_MISSING_DEPS": "scipy"}
            daemon = subprocess.Popen(
                [sys.executable, str(HERE / "mix_daemon.py"), "--silent", "--playlists-dir", f"{tmp}/lists"],
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
            try:
                first = json.loads(daemon.stdout.readline())
                self.assertIn("scipy", first["dependencies"]["missingRequired"])
                self.assertIn("scipy", first["dependencies"]["installHint"] + str(first["dependencies"]["install"]))
                daemon.stdin.write('{"id": 1, "op": "recheckDependencies"}\n')
                daemon.stdin.flush()
                self.assertTrue(json.loads(daemon.stdout.readline())["result"]["restarting"])
                self.assertEqual(json.loads(daemon.stdout.readline())["event"], "ready")
                daemon.stdin.write('{"id": 2, "op": "ping"}\n')
                daemon.stdin.flush()
                self.assertEqual(json.loads(daemon.stdout.readline())["id"], 2)
            finally:
                daemon.stdin.close()
                daemon.wait(10)
                daemon.stdout.close()


if __name__ == "__main__":
    unittest.main()
