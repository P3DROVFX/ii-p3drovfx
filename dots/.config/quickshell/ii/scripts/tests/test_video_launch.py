"""Unit tests for scripts/video/launch.sh, open_in_video.sh, and window_mode.sh."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / "video"
LAUNCH = SCRIPTS / "launch.sh"
OPEN_IN = SCRIPTS / "open_in_video.sh"
WIN_MODE = SCRIPTS / "window_mode.sh"


class VideoLaunchTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.runtime = self.home / "run"
        self.cfg = self.home / "config/illogical-impulse"
        self.runtime.mkdir(parents=True)
        self.cfg.mkdir(parents=True)
        self.env = dict(
            PATH=os.environ["PATH"],
            HOME=str(self.home),
            XDG_RUNTIME_DIR=str(self.runtime),
            XDG_CONFIG_HOME=str(self.home / "config"),
            II_VIDEO_DRY_RUN="1",
            QML_IMPORT_PATH="/existing/qml",
        )

    def run_dry(self, script, *args, extra_env=None, cwd=None):
        env = dict(self.env)
        if extra_env:
            env.update(extra_env)
        out = subprocess.check_output(
            ["bash", str(script), *args],
            env=env,
            text=True,
            cwd=cwd or str(self.home),
            timeout=10,
        )
        data = {}
        for line in out.splitlines():
            k, _, v = line.partition("=")
            data[k] = v
        return data

    def read_open_file(self, path):
        raw = Path(path).read_bytes()
        self.assertTrue(raw.endswith(b"\x00"))
        return [p.decode("utf-8") for p in raw[:-1].split(b"\x00")]

    def test_disabled_in_config(self):
        (self.cfg / "config.json").write_text(json.dumps({"videoApp": {"enable": False}}))
        res = self.run_dry(LAUNCH)
        self.assertEqual(res.get("action"), "off")

    def test_qml_import_path_once_and_mode_flags(self):
        (self.cfg / "config.json").write_text(json.dumps({"videoApp": {"openFloating": False}}))
        res = self.run_dry(LAUNCH, extra_env={"HYPRLAND_INSTANCE_SIGNATURE": "test"})
        self.assertEqual(res["mode"], "--tiling")
        self.assertEqual(res["hypr_rule"], "[tile]")
        expected = f"{self.home}/.local/lib/qt6/qml:/existing/qml"
        self.assertEqual(res["qml_import_path"], expected)

        # Running again with it already present must not duplicate it
        res2 = self.run_dry(
            LAUNCH, "--floating", "--enqueue", extra_env={"QML_IMPORT_PATH": expected}
        )
        self.assertEqual(res2["qml_import_path"], expected)
        self.assertEqual(res2["mode"], "--floating")
        self.assertEqual(res2["enqueue"], "1")

    def test_paths_uris_special_chars_and_open_in_wrapper(self):
        weird_name = "café 'q' \"d\" $HOME\nline2.mp4"
        dash_name = "-leading-dash.mkv"
        res = self.run_dry(
            OPEN_IN,
            "file:///tmp/my%20video%20caf%C3%A9%20100%25.mp4",
            "file://localhost/tmp/local%0Aline.mp4",
            "https://example.com/stream.m3u8?a=1&b=2",
            weird_name,
            dash_name,
            cwd=str(self.home),
        )
        self.assertEqual(res["target_count"], "5")
        targets = self.read_open_file(res["open_file"])
        self.assertEqual(
            targets,
            [
                "/tmp/my video café 100%.mp4",
                "/tmp/local\nline.mp4",
                "https://example.com/stream.m3u8?a=1&b=2",
                f"{self.home}/{weird_name}",
                f"{self.home}/{dash_name}",
            ],
        )

    def test_window_mode_outside_hyprland(self):
        out = subprocess.check_output(
            ["bash", str(WIN_MODE), "pip", "1234", "1920", "1080"],
            env=self.env,
            text=True,
            timeout=10,
        ).strip()
        self.assertEqual(out, "{}")

    def test_window_mode_pip_and_normal_with_fake_hyprctl(self):
        log_file = self.home / "hypr.log"
        fake = self.home / "fake-hyprctl"
        fake.write_text(
            f"""#!/usr/bin/env bash
if [[ $1 == -j && $2 == clients ]]; then
    if [[ ${{FAKE_PIP_STATE:-0}} == 1 ]]; then
        cat <<'JSON'
[{{"address":"0xabc","pid":4242,"mapped":true,"floating":true,"fullscreen":0,"pinned":true,"monitor":1,"at":[1349,742],"size":[647,364]}}]
JSON
    else
        cat <<'JSON'
[{{"address":"0xabc","pid":4242,"mapped":true,"floating":false,"fullscreen":2,"pinned":false,"monitor":1,"at":[10,20],"size":[1200,800]}}]
JSON
    fi
    exit 0
fi
if [[ $1 == -j && $2 == monitors ]]; then
    cat <<'JSON'
[{{"id":1,"x":100,"y":50,"width":1620,"height":2880,"scale":1.5,"transform":1,"reserved":[0,40,0,0],"focused":true}}]
JSON
    exit 0
fi
printf '%s\\n' "$*" >> {str(log_file)!r}
if [[ ${{FAKE_FAIL_LUA:-0}} == 1 && $* == *hl.dsp.* ]]; then
    echo "error"
    exit 1
fi
echo "ok"
""",
            encoding="utf-8",
        )
        fake.chmod(0o755)

        env = dict(
            self.env,
            HYPRLAND_INSTANCE_SIGNATURE="fake",
            II_VIDEO_HYPRCTL=str(fake),
        )
        # Monitor logical size: transform=1 swaps 1620x2880 -> 2880x1620; scale=1.5 -> 1920x1080.
        # Reserved top=40 -> usable x=100, y=90, w=1920, h=1040.
        # 35% max: max_w=672, max_h=364. Input 1920x1080 clamps to 647x364 (16:9).
        # Bottom-right margin 24 -> tx = 100 + 1920 - 647 - 24 = 1349, ty = 90 + 1040 - 364 - 24 = 742.
        state_str = subprocess.check_output(
            ["bash", str(WIN_MODE), "pip", "4242", "1920", "1080"],
            env=env,
            text=True,
            timeout=10,
        ).strip()
        state = json.loads(state_str)
        self.assertEqual(state["address"], "0xabc")
        self.assertEqual(state["fullscreen"], 2)
        self.assertFalse(state["floating"])
        self.assertFalse(state["pinned"])

        calls = log_file.read_text(encoding="utf-8").splitlines()
        self.assertTrue(any("fullscreen_state" in c for c in calls), calls)
        self.assertTrue(any("window.float({ action = 'set'" in c for c in calls), calls)
        self.assertTrue(any("window.pin" in c for c in calls), calls)
        self.assertTrue(any("x = 647, y = 364" in c for c in calls), calls)
        self.assertTrue(any("x = 1349, y = 742" in c for c in calls), calls)

        # Normal restore with Lua fallback enabled
        log_file.write_text("", encoding="utf-8")
        env["FAKE_FAIL_LUA"] = "1"
        env["FAKE_PIP_STATE"] = "1"
        subprocess.check_call(
            ["bash", str(WIN_MODE), "normal", state_str],
            env=env,
            timeout=10,
        )
        rcalls = log_file.read_text(encoding="utf-8").splitlines()
        self.assertTrue(any("pin address:0xabc" in c for c in rcalls), rcalls)
        self.assertTrue(any("settiled address:0xabc" in c for c in rcalls), rcalls)
        self.assertTrue(any("fullscreen 0" in c for c in rcalls), rcalls)

    def _make_flaky_qs(self, bin_dir, count_file, captured_file, fail_count=5):
        fake_qs = bin_dir / "qs"
        fake_qs.write_text(
            f"""#!/usr/bin/env bash
count=0
[[ -f {str(count_file)!r} ]] && count=$(< {str(count_file)!r})
count=$((count + 1))
printf '%s' "$count" > {str(count_file)!r}
if ((count <= {fail_count})); then
    exit 1
fi
cp "$7" {str(captured_file)!r}
exit 0
""",
            encoding="utf-8",
        )
        fake_qs.chmod(0o755)

    def test_ipc_retry_when_lock_taken(self):
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        count_file = self.home / "qs-count"
        captured_file = self.home / "captured-open"
        self._make_flaky_qs(bin_dir, count_file, captured_file, fail_count=5)

        lock_path = self.runtime / "ii-video.lock"
        env = dict(self.env, PATH=f"{bin_dir}:{self.env['PATH']}")
        env.pop("II_VIDEO_DRY_RUN", None)
        env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)

        target = str(self.home / "clip.mp4")
        with open(lock_path, "w", encoding="utf-8") as lockf:
            fcntl.flock(lockf.fileno(), fcntl.LOCK_EX)
            subprocess.check_call(
                ["bash", str(LAUNCH), target],
                env=env,
                timeout=10,
            )

        self.assertEqual(int(count_file.read_text(encoding="utf-8")), 6)
        self.assertEqual(self.read_open_file(captured_file), [target])

    def test_ipc_retry_when_window_exists(self):
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        count_file = self.home / "qs-count"
        captured_file = self.home / "captured-open"
        self._make_flaky_qs(bin_dir, count_file, captured_file, fail_count=5)

        fake_hypr = bin_dir / "hyprctl"
        fake_hypr.write_text(
            """#!/usr/bin/env bash
if [[ $1 == -j && $2 == clients ]]; then
    echo '[{"address":"0xdeadbeef","class":"ii-video"}]'
    exit 0
fi
echo "ok"
""",
            encoding="utf-8",
        )
        fake_hypr.chmod(0o755)

        env = dict(
            self.env,
            PATH=f"{bin_dir}:{self.env['PATH']}",
            HYPRLAND_INSTANCE_SIGNATURE="fake",
        )
        env.pop("II_VIDEO_DRY_RUN", None)

        target = str(self.home / "clip2.mkv")
        subprocess.check_call(
            ["bash", str(LAUNCH), target],
            env=env,
            timeout=10,
        )

        self.assertEqual(int(count_file.read_text(encoding="utf-8")), 6)
        self.assertEqual(self.read_open_file(captured_file), [target])

    def _setup_fake_gpu_env(self, nvidia=True, mesa=True, vendor="0x8086", slot="0000:00:02.0"):
        vendors = self.home / "egl_vendor.d"
        vendors.mkdir(exist_ok=True)
        if nvidia:
            (vendors / "10_nvidia.json").write_text(
                json.dumps({"file_format_version": "1.0.0", "ICD": {"library_path": "libEGL_nvidia.so.0"}})
            )
        if mesa:
            (vendors / "50_mesa.json").write_text(
                json.dumps({"file_format_version": "1.0.0", "ICD": {"library_path": "libEGL_mesa.so.0"}})
            )
        sysfs = self.home / "sys"
        dev_dir = sysfs / "class/drm/renderD128/device"
        dev_dir.mkdir(parents=True, exist_ok=True)
        (dev_dir / "vendor").write_text(vendor + "\n")
        (dev_dir / "uevent").write_text(f"DRIVER=i915\nPCI_SLOT_NAME={slot}\n")
        return {
            "XDG_STATE_HOME": str(self.home / "state"),
            "II_VIDEO_EGL_VENDOR_DIRS": str(vendors),
            "II_VIDEO_SYSFS_ROOT": str(sysfs),
            "II_VIDEO_COMPOSITOR_GPU": slot,
        }

    def test_gpu_choice_hybrid_auto_and_system_and_override(self):
        extra = self._setup_fake_gpu_env(nvidia=True, mesa=True, vendor="0x8086", slot="0000:00:02.0")
        res = self.run_dry(LAUNCH, "--dry-run", extra_env=extra)
        self.assertEqual(res["gpu_setting"], "auto")
        self.assertEqual(res["gpu_choice"], "igpu")
        self.assertTrue(res["egl_vendor"].endswith("50_mesa.json"))
        self.assertEqual(res["dri_prime"], "pci-0000_00_02_0")

        # User overrides win
        ov = dict(extra, __EGL_VENDOR_LIBRARY_FILENAMES="/custom/egl.json", DRI_PRIME="pci-0000_03_00_0")
        res_ov = self.run_dry(LAUNCH, "--dry-run", extra_env=ov)
        self.assertEqual(res_ov["gpu_choice"], "igpu")
        self.assertEqual(res_ov["egl_vendor"], "/custom/egl.json")
        self.assertEqual(res_ov["dri_prime"], "pci-0000_03_00_0")

        # The compositor draws on the other GPU, or does not say: a window drawn here would be black
        for compositor in ("0000:01:00.0", ""):
            res_other = self.run_dry(LAUNCH, "--dry-run", extra_env=dict(extra, II_VIDEO_COMPOSITOR_GPU=compositor))
            self.assertEqual(res_other["gpu_choice"], "system")
            self.assertEqual(res_other["egl_vendor"], "")

        # gpu: "system" disables switching
        settings_dir = self.home / "state/quickshell/user/apps"
        settings_dir.mkdir(parents=True)
        (settings_dir / "video.json").write_text(json.dumps({"gpu": "system"}))
        res_sys = self.run_dry(LAUNCH, "--dry-run", extra_env=extra)
        self.assertEqual(res_sys["gpu_setting"], "system")
        self.assertEqual(res_sys["gpu_choice"], "system")
        self.assertEqual(res_sys["egl_vendor"], "")
        self.assertEqual(res_sys["dri_prime"], "")

    def test_gpu_choice_single_gpu_and_amd(self):
        # Single GPU (no nvidia json) -> untouched
        extra_single = self._setup_fake_gpu_env(nvidia=False, mesa=True, vendor="0x1002", slot="0000:06:00.0")
        res_single = self.run_dry(LAUNCH, "--dry-run", extra_env=extra_single)
        self.assertEqual(res_single["gpu_choice"], "system")
        self.assertEqual(res_single["egl_vendor"], "")

        # Hybrid with AMD iGPU (0x1002)
        extra_amd = self._setup_fake_gpu_env(nvidia=True, mesa=True, vendor="0x1002", slot="0000:06:00.0")
        res_amd = self.run_dry(LAUNCH, "--dry-run", extra_env=extra_amd)
        self.assertEqual(res_amd["gpu_choice"], "igpu")
        self.assertEqual(res_amd["dri_prime"], "pci-0000_06_00_0")


if __name__ == "__main__":
    unittest.main()
