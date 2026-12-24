import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hyprland"))
import idle_timeouts as idle


CONFIG = """$suspend_cmd = systemctl suspend || loginctl suspend
general {
    before_sleep_cmd = loginctl lock-session
}

listener {
    timeout = 600 # 10mins
    on-timeout = loginctl lock-session
}

listener {
    timeout = 9000 # 150mins
    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })'
    on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'
}

listener {
    timeout = 9000 # keep this
    on-timeout = $suspend_cmd
}
"""


def update(config, **values):
    return idle.edit(config, {**idle.state(config), **values})


class IdleTimeoutsTest(unittest.TestCase):
    def test_only_targets_change(self):
        source = CONFIG.replace("\n", "\r\n")
        self.assertEqual(update(source, lock=300, suspend=1800),
                         source.replace("600 # 10mins", "300 # 5mins")
                         .replace("9000 # keep", "1800 # keep"))

    def test_independent_and_reversible(self):
        off = update(CONFIG, lock=-600, suspend=-9000)
        self.assertEqual(off.count("\nlistener {"), 1)
        self.assertEqual(idle.state(off)["lock"], -600)
        lock_only = update(off, lock=600)
        self.assertEqual(idle.state(lock_only)["suspend"], -9000)
        self.assertEqual(update(lock_only, suspend=9000), CONFIG)

    def test_ambiguous_missing_and_stale(self):
        for source in (CONFIG + CONFIG, CONFIG.replace("$suspend_cmd", "$custom"),
                       CONFIG.replace("600", "$time"), CONFIG.replace("600", "0")):
            with self.assertRaises(ValueError):
                idle.state(source)
        with self.assertRaisesRegex(ValueError, "changed"):
            idle.edit(CONFIG + "# edit", idle.state(CONFIG))
        for invalid in [0, True, 4294968, "30", 2.5]:
            with self.assertRaises(ValueError):
                update(CONFIG, lock=invalid)

    def test_apply_to_symlink(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, XDG_CONFIG_HOME=folder):
            path = Path(folder) / "hypr/hypridle.conf"
            path.parent.mkdir()
            target = Path(folder) / "config"
            target.write_text(CONFIG)
            target.chmod(0o640)
            path.symlink_to(target)
            request = {**idle.state(CONFIG), "suspend": -9000}
            with patch.object(sys, "argv", ["helper", json.dumps(request)]), patch.object(idle, "restart", return_value=False) as restart:
                result = idle.main()
                restart.assert_called_once()
                self.assertFalse(result["applied"])
            self.assertTrue(path.is_symlink())
            self.assertEqual(target.stat().st_mode & 0o777, 0o640)
            self.assertEqual(target.read_text(), update(CONFIG, suspend=-9000))
            with self.assertRaisesRegex(ValueError, "changed"):
                idle.save(path, CONFIG, "stale")

    def test_service_restart(self):
        with patch.object(idle.subprocess, "run") as run:
            run.return_value.returncode = 0
            self.assertTrue(idle.restart())
            self.assertEqual(run.call_args.args[0], ["systemctl", "--user", "restart", "hypridle.service"])


if __name__ == "__main__":
    unittest.main()
