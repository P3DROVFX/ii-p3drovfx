"""Unit and contract tests for SMB/network mount helper and ConnectServerSheet."""

from pathlib import Path
from unittest import mock
import importlib.util
import os
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
HELPER_PATH = ROOT / "scripts/filemanager/net_mount_helper.py"


def load_helper():
    spec = importlib.util.spec_from_file_location("net_mount_helper", HELPER_PATH)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class NetMountHelperSmbTests(unittest.TestCase):
    def setUp(self):
        self.mod = load_helper()

    def test_parse_smb_uri(self):
        self.assertEqual(
            self.mod._parse_smb_uri("smb://100.112.216.88"),
            ("100.112.216.88", "", ""),
        )
        self.assertEqual(
            self.mod._parse_smb_uri("smb://100.112.216.88/sambashare"),
            ("100.112.216.88", "sambashare", ""),
        )
        self.assertEqual(
            self.mod._parse_smb_uri("smb://user@100.112.216.88:445/My%20Share/docs/sub"),
            ("100.112.216.88", "My Share", "docs/sub"),
        )
        self.assertEqual(
            self.mod._parse_smb_uri("smb://[fd00::1]/media"),
            ("fd00::1", "media", ""),
        )

    def test_missing_gvfs_smb_backend_returns_actionable_error(self):
        with mock.patch.object(self.mod, "_has_gvfs_backend", return_value=False):
            res = self.mod.mount_uri("smb://100.112.216.88/sambashare", "user", "", "pass", False)
        self.assertFalse(res["ok"])
        self.assertIn("gvfs-smb", res["error"])
        self.assertIn("gvfs-backends", res["error"])

    def test_bare_smb_host_discovers_shares_and_filters_hidden(self):
        fake_stdout = (
            "Disk|sambashare|Main Share\n"
            "Disk|Media|\n"
            "IPC|IPC$|IPC Service\n"
            "Disk|ADMIN$|Remote Admin\n"
            "Printer|print$|Printer Drivers\n"
        )
        fake_proc = mock.Mock(returncode=0, stdout=fake_stdout, stderr="")
        with mock.patch.object(self.mod, "_has_gvfs_backend", return_value=True), \
             mock.patch.object(self.mod.subprocess, "run", return_value=fake_proc):
            res = self.mod.mount_uri("smb://100.112.216.88", "rseydlitz", "", "secret", False)
        self.assertFalse(res["ok"])
        self.assertTrue(res.get("needsShare"))
        self.assertEqual(res.get("shares"), ["sambashare", "Media"])
        self.assertIn("100.112.216.88", res["error"])

    def test_bare_smb_host_without_discovered_shares_explains_format(self):
        with mock.patch.object(self.mod, "_has_gvfs_backend", return_value=True), \
             mock.patch.object(self.mod, "_list_smb_shares", return_value=[]):
            res = self.mod.mount_uri("smb://100.112.216.88/", "rseydlitz", "", "secret", False)
        self.assertFalse(res["ok"])
        self.assertTrue(res.get("needsShare"))
        self.assertEqual(res.get("shares"), [])
        self.assertIn("smb://100.112.216.88/share", res["error"])

    def test_find_gvfs_mount_matches_exact_smb_share_and_subpath(self):
        with tempfile.TemporaryDirectory() as tmp:
            gvfs_dir = Path(tmp)
            share_a = gvfs_dir / "smb-share:server=100.112.216.88,share=alpha"
            share_b = gvfs_dir / "smb-share:server=100.112.216.88,share=sambashare"
            sub_dir = share_b / "projects"
            share_a.mkdir()
            sub_dir.mkdir(parents=True)

            real_isdir = os.path.isdir
            with mock.patch.object(self.mod.subprocess, "check_output", side_effect=OSError("no gio")), \
                 mock.patch.object(self.mod.os, "getuid", return_value=1000), \
                 mock.patch.object(self.mod.os.path, "isdir", side_effect=lambda p: (
                     True if p == "/run/user/1000/gvfs" else real_isdir(p.replace("/run/user/1000/gvfs", tmp))
                 )), \
                 mock.patch.object(self.mod.os, "listdir", return_value=os.listdir(tmp)):
                mnt = self.mod.find_gvfs_mount("smb://100.112.216.88/sambashare")
                self.assertEqual(mnt, "/run/user/1000/gvfs/smb-share:server=100.112.216.88,share=sambashare")

                mnt_sub = self.mod.find_gvfs_mount("smb://100.112.216.88/sambashare/projects")
                self.assertEqual(
                    mnt_sub,
                    "/run/user/1000/gvfs/smb-share:server=100.112.216.88,share=sambashare/projects",
                )


class ConnectServerSheetContractTests(unittest.TestCase):
    def test_connect_server_sheet_handles_backslashes_and_discovered_shares(self):
        src = (ROOT / "apps/filemanager/chrome/ConnectServerSheet.qml").read_text(encoding="utf-8")
        self.assertIn("property var discoveredShares: []", src)
        self.assertIn('raw.replace(/\\\\/g, "/")', src)
        self.assertIn("Array.isArray(res?.shares)", src)
        self.assertIn("Available shares", src)


if __name__ == "__main__":
    unittest.main()
