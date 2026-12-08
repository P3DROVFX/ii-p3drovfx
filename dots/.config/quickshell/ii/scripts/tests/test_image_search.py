"""Contract tests for Region Selector / ScreenshotAction Google Lens search."""

from pathlib import Path
import base64
import os
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/images/lens-search.sh"
SNIP_FALLBACK = ROOT.parents[2] / ".config/hypr/hyprland/scripts/snip_to_search.sh"
SCREENSHOT_ACTION = (ROOT / "modules/common/utils/ScreenshotAction.qml").read_text()
REGION_SELECTION = (ROOT / "modules/ii/regionSelector/RegionSelection.qml").read_text()


class ImageSearchContractTests(unittest.TestCase):
    def test_lens_script_exists_is_executable_and_valid_bash(self):
        self.assertTrue(SCRIPT.is_file(), "scripts/images/lens-search.sh must exist")
        self.assertTrue(os.access(SCRIPT, os.X_OK), "lens-search.sh must be executable")
        res = subprocess.run(["bash", "-n", str(SCRIPT)], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_snip_to_search_fallback_uses_lens_script(self):
        self.assertTrue(SNIP_FALLBACK.is_file())
        content = SNIP_FALLBACK.read_text()
        self.assertIn("scripts/images/lens-search.sh", content)
        self.assertNotIn("https://uguu.se", content)
        res = subprocess.run(["bash", "-n", str(SNIP_FALLBACK)], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_no_dead_uguu_host_in_region_selector_or_screenshot_action(self):
        self.assertNotIn("https://uguu.se", SCREENSHOT_ACTION)
        self.assertNotIn("https://uguu.se", REGION_SELECTION)

    def test_both_entry_points_delegate_lens_to_browser_upload_helper(self):
        self.assertIn("lensSearchScriptPath", SCREENSHOT_ACTION)
        self.assertIn("images/lens-search.sh", SCREENSHOT_ACTION)
        self.assertIn('imageSearchEngineBaseUrl.includes("lens.google.com")', SCREENSHOT_ACTION)
        self.assertIn("ScreenshotAction.lensSearchScriptPath", REGION_SELECTION)
        self.assertIn('base.includes("lens.google.com")', REGION_SELECTION)

    def test_lens_script_generates_browser_post_page_with_embedded_image(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            img = tmp / "sample.png"
            payload = b"\x89PNG\r\n\x1a\nfake-png-bytes"
            img.write_bytes(payload)

            opened_log = tmp / "opened.txt"
            fake_bin = tmp / "bin"
            fake_bin.mkdir()
            fake_xdg = fake_bin / "xdg-open"
            fake_xdg.write_text(f"#!/usr/bin/env bash\nprintf '%s' \"$1\" > '{opened_log}'\n")
            fake_xdg.chmod(0o755)
            # Avoid spawning a 60s background sleeper in the unit test.
            fake_setsid = fake_bin / "setsid"
            fake_setsid.write_text("#!/usr/bin/env bash\nexit 0\n")
            fake_setsid.chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
            env["XDG_RUNTIME_DIR"] = str(tmp / "runtime")

            res = subprocess.run(["bash", str(SCRIPT), str(img)], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)

            page_path = Path(opened_log.read_text().strip())
            self.assertTrue(page_path.is_file(), f"Expected HTML page at {page_path}")
            html = page_path.read_text()
            self.assertIn(base64.b64encode(payload).decode("ascii"), html)
            self.assertIn('name="encoded_image"', html)
            self.assertIn("https://lens.google.com/v3/upload?ep=ccm&s=&st=", html)
            self.assertIn("form.submit();", html)

    def test_missing_file_fails_cleanly(self):
        res = subprocess.run(
            ["bash", str(SCRIPT), "/tmp/nonexistent-ii-lens-test.png"],
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("no image", res.stderr)


if __name__ == "__main__":
    unittest.main()
