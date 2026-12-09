"""Contracts for NVIDIA-scoped QSG_RENDER_LOOP configuration and QML override safety."""

import json
from pathlib import Path
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[2]
ENV_LUA = ROOT.parents[1] / "hypr/hyprland/env.lua"
SHELL_QML = ROOT / "shell.qml"
GAME_MODE_QML = ROOT / "gameMode.qml"


class QsgRenderLoopTests(unittest.TestCase):
    def _run_env_lua(self, env_vars, sysfs_files, symlinks=None):
        lua = shutil.which("lua")
        if not lua:
            self.skipTest("lua interpreter is required")

        payload = {
            "envLuaPath": str(ENV_LUA),
            "env": {"HOME": "/tmp/test-home", **env_vars},
            "files": sysfs_files,
            "symlinks": symlinks or {},
        }
        harness = r"""
local config = __CONFIG_LUA__
local captured = {}
hl = {
    env = function(name, value)
        captured[name] = value
    end
}

os.getenv = function(name)
    if config.env[name] ~= nil then
        return config.env[name]
    end
    return nil
end

local function make_file(content)
    local pos = 1
    return {
        read = function(_, fmt)
            if fmt == "*line" or fmt == "l" then
                if pos > #content then return nil end
                local nl = content:find("\n", pos, true)
                local line
                if nl then
                    line = content:sub(pos, nl - 1)
                    pos = nl + 1
                else
                    line = content:sub(pos)
                    pos = #content + 1
                end
                return line
            end
            return content
        end,
        close = function() end,
    }
end

io.open = function(path, mode)
    local content = config.files[path]
    if content == nil then return nil end
    return make_file(content)
end

io.popen = function(cmd)
    if cmd:match("^readlink %-f %-%- ") then
        local target = cmd:match("^readlink %-f %-%- '(.-)'")
        if target then
            target = target:gsub("'\\''", "'")
            local resolved = config.symlinks[target]
            local lines = resolved and { resolved } or {}
            local i = 0
            return {
                read = function()
                    i = i + 1
                    return lines[i]
                end,
                close = function() end,
            }
        end
    elseif cmd:match("^grep %-H '%^connected%$' /sys/class/drm/card%*%-") then
        local matches = {}
        local paths = {}
        for path, val in pairs(config.files) do
            if path:match("^/sys/class/drm/card%d+%-[^/]+/status$") and val == "connected" then
                paths[#paths + 1] = path
            end
        end
        table.sort(paths)
        for _, path in ipairs(paths) do
            matches[#matches + 1] = path .. ":connected"
        end
        local i = 0
        return {
            lines = function()
                return function()
                    i = i + 1
                    return matches[i]
                end
            end,
            close = function() end,
        }
    end
    error("Unexpected io.popen command in test: " .. tostring(cmd))
end

assert(loadfile(config.envLuaPath))()
print(captured["QSG_RENDER_LOOP"] or "<unset>")
""".replace("__CONFIG_LUA__", self._to_lua_table(payload))

        proc = subprocess.run(
            [lua, "-e", harness],
            capture_output=True,
            text=True,
            check=True,
        )
        return proc.stdout.strip()

    def _to_lua_table(self, value):
        if isinstance(value, dict):
            items = [
                f"[{json.dumps(k)}] = {self._to_lua_table(v)}"
                for k, v in value.items()
            ]
            return "{ " + ", ".join(items) + " }"
        return json.dumps(value)

    def test_qml_entry_points_do_not_force_render_loop_pragma(self):
        for qml_path in (SHELL_QML, GAME_MODE_QML):
            text = qml_path.read_text(encoding="utf-8")
            self.assertNotIn("//@ pragma Env QSG_RENDER_LOOP=", text)

    def test_single_nvidia_sets_threaded_when_unset(self):
        result = self._run_env_lua(
            {},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de\n",
                "/sys/class/drm/card0/device/boot_vga": "1\n",
            },
        )
        self.assertEqual(result, "threaded")

    def test_single_intel_or_amd_leaves_render_loop_unset(self):
        for vendor in ("0x8086", "0x1002"):
            result = self._run_env_lua(
                {},
                {
                    "/sys/class/drm/card0/device/vendor": f"{vendor}\n",
                    "/sys/class/drm/card0/device/boot_vga": "1\n",
                },
            )
            self.assertEqual(result, "<unset>")

    def test_hybrid_intel_primary_with_disconnected_nvidia_leaves_unset(self):
        result = self._run_env_lua(
            {},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de",
                "/sys/class/drm/card0/device/boot_vga": "0",
                "/sys/class/drm/card0-DP-3/status": "disconnected",
                "/sys/class/drm/card1/device/vendor": "0x8086",
                "/sys/class/drm/card1/device/boot_vga": "1",
                "/sys/class/drm/card1-eDP-1/status": "connected",
            },
        )
        self.assertEqual(result, "<unset>")

    def test_hybrid_nvidia_only_connected_sets_threaded(self):
        result = self._run_env_lua(
            {},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de",
                "/sys/class/drm/card0/device/boot_vga": "0",
                "/sys/class/drm/card0-DP-1/status": "connected",
                "/sys/class/drm/card1/device/vendor": "0x8086",
                "/sys/class/drm/card1/device/boot_vga": "1",
                "/sys/class/drm/card1-eDP-1/status": "disconnected",
            },
        )
        self.assertEqual(result, "threaded")

    def test_hybrid_both_connected_follows_boot_vga_when_aq_unset(self):
        intel_boot = self._run_env_lua(
            {},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de",
                "/sys/class/drm/card0/device/boot_vga": "0",
                "/sys/class/drm/card0-DP-1/status": "connected",
                "/sys/class/drm/card1/device/vendor": "0x8086",
                "/sys/class/drm/card1/device/boot_vga": "1",
                "/sys/class/drm/card1-eDP-1/status": "connected",
            },
        )
        self.assertEqual(intel_boot, "<unset>")

        nvidia_boot = self._run_env_lua(
            {},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de",
                "/sys/class/drm/card0/device/boot_vga": "1",
                "/sys/class/drm/card0-DP-1/status": "connected",
                "/sys/class/drm/card1/device/vendor": "0x8086",
                "/sys/class/drm/card1/device/boot_vga": "0",
                "/sys/class/drm/card1-eDP-1/status": "connected",
            },
        )
        self.assertEqual(nvidia_boot, "threaded")

    def test_aq_drm_devices_primary_overrides_connector_and_boot_vga(self):
        sysfs = {
            "/sys/class/drm/card0/device/vendor": "0x10de",
            "/sys/class/drm/card0/device/boot_vga": "0",
            "/sys/class/drm/card1/device/vendor": "0x8086",
            "/sys/class/drm/card1/device/boot_vga": "1",
            "/sys/class/drm/card1-eDP-1/status": "connected",
        }
        self.assertEqual(
            self._run_env_lua({"AQ_DRM_DEVICES": "/dev/dri/card0:/dev/dri/card1"}, sysfs),
            "threaded",
        )
        self.assertEqual(
            self._run_env_lua(
                {"AQ_DRM_DEVICES": "/dev/dri/by-path/pci-0000:01:00.0-card"},
                sysfs,
                {"/dev/dri/by-path/pci-0000:01:00.0-card": "/dev/dri/card0"},
            ),
            "threaded",
        )
        self.assertEqual(
            self._run_env_lua({"AQ_DRM_DEVICES": "/dev/dri/card1:/dev/dri/card0"}, sysfs),
            "<unset>",
        )

    def test_explicit_user_override_is_preserved(self):
        result = self._run_env_lua(
            {"QSG_RENDER_LOOP": "basic"},
            {
                "/sys/class/drm/card0/device/vendor": "0x10de",
                "/sys/class/drm/card0/device/boot_vga": "1",
            },
        )
        self.assertEqual(result, "<unset>")


if __name__ == "__main__":
    unittest.main()
