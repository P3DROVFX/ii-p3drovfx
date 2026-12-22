"""ii-charge against fake sysfs trees, one per laptop family."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "battery" / "ii-charge"


@unittest.skipIf(os.geteuid() == 0, "the fake root is ignored as root")
class ChargeLimit(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def put(self, path, text):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(str(text))

    def get(self, name):
        return (self.root / "sys/class/power_supply/BAT0" / name).read_text().strip()

    def machine(self, vendor, ac=1, **nodes):
        self.put("sys/class/dmi/id/sys_vendor", vendor)
        self.put("sys/class/power_supply/AC/type", "Mains")
        self.put("sys/class/power_supply/AC/online", ac)
        self.put("sys/class/power_supply/BAT0/type", "Battery")
        for name, value in nodes.items():
            self.put(f"sys/class/power_supply/BAT0/{name}", value)

    def run_it(self, *args, ok=True):
        done = subprocess.run([sys.executable, "-I", str(SCRIPT), *args], capture_output=True, text=True,
                              env={**os.environ, "II_CHARGE_ROOT": str(self.root)})
        self.assertEqual(done.returncode == 0, ok, done.stderr)
        return done

    def detect(self):
        return json.loads(self.run_it("detect").stdout)

    def set(self, ok=True, **cfg):
        return self.run_it("set", json.dumps(cfg), ok=ok)

    def dell(self, **kw):
        self.machine("Dell Inc.", **{"charge_control_end_threshold": 100, "charge_control_start_threshold": 50,
                                     "charge_types": "[Trickle] Fast Standard Adaptive Custom", **kw})

    def test_dell_needs_custom_mode(self):
        self.dell(charge_control_end_threshold=80)
        caps = self.detect()
        self.assertEqual((caps["kind"], caps["min"], caps["startMin"], caps["hasStart"]), ("range", 55, 50, True))
        self.assertFalse(caps["limitOn"], "80 outside Custom is not in effect")
        self.set(enabled=True, end=80, start=75)
        self.assertEqual((self.get("charge_control_start_threshold"), self.get("charge_control_end_threshold"),
                          self.get("charge_types")), ("75", "80", "Custom"))

    def test_dell_disable_restores_previous_type(self):
        self.dell()
        self.set(enabled=True, end=70)
        # the kernel prints the active one in brackets
        self.put("sys/class/power_supply/BAT0/charge_types", "Trickle Fast Standard Adaptive [Custom]")
        self.assertTrue(self.detect()["limitOn"])
        self.set(enabled=False, end=70)
        self.assertEqual(self.get("charge_types"), "Trickle")
        self.assertEqual(self.get("charge_control_end_threshold"), "100")
        self.assertEqual(self.detect()["config"]["end"], 70, "the chosen level is remembered")

    def test_dell_bios_mode(self):
        self.dell()
        caps = self.detect()
        self.assertEqual((caps["mode"], caps["modes"]), ("Trickle", ["Trickle", "Fast", "Standard", "Adaptive"]))
        self.set(enabled=False, end=80, mode="Adaptive")
        self.assertEqual(self.get("charge_types"), "Adaptive")
        self.set(ok=False, enabled=False, end=80, mode="Custom")
        self.set(ok=False, enabled=False, end=80, mode="Turbo")

    def test_dell_full_keeps_the_bios_mode(self):
        self.dell()
        self.set(enabled=False, end=80)
        self.assertEqual(self.get("charge_types"), "[Trickle] Fast Standard Adaptive Custom", "left alone")

    def test_dell_clamps(self):
        self.dell()
        self.set(enabled=True, end=10, start=0)
        self.assertEqual((self.get("charge_control_start_threshold"), self.get("charge_control_end_threshold")), ("50", "55"))

    def test_thinkpad(self):
        self.machine("LENOVO", charge_control_end_threshold=100, charge_control_start_threshold=0)
        self.set(enabled=True, end=80)
        self.assertEqual((self.get("charge_control_start_threshold"), self.get("charge_control_end_threshold")), ("75", "80"))
        self.set(enabled=False, end=80)
        self.assertEqual((self.get("charge_control_start_threshold"), self.get("charge_control_end_threshold")), ("0", "100"))

    def test_asus_end_only(self):
        self.machine("ASUSTeK COMPUTER INC.", charge_control_end_threshold=100)
        self.assertFalse(self.detect()["hasStart"])
        self.set(enabled=True, end=60, start=40)
        self.assertEqual(self.get("charge_control_end_threshold"), "60")
        # a reboot resets it to 100: the unit brings it back
        self.put("sys/class/power_supply/BAT0/charge_control_end_threshold", 100)
        self.run_it("apply")
        self.assertEqual(self.get("charge_control_end_threshold"), "60")

    def test_galaxy_book(self):
        self.machine("SAMSUNG ELECTRONICS CO., LTD.", charge_control_end_threshold=100)
        self.set(enabled=True, end=20)
        self.assertEqual(self.get("charge_control_end_threshold"), "50")

    def test_old_samsung(self):
        self.machine("SAMSUNG ELECTRONICS CO., LTD.")
        self.put("sys/devices/platform/samsung/battery_life_extender", 0)
        caps = self.detect()
        self.assertEqual((caps["kind"], caps["toggleLimit"]), ("toggle", 80))
        self.set(enabled=True)
        self.assertEqual((self.root / "sys/devices/platform/samsung/battery_life_extender").read_text(), "1")

    def test_ideapad_charge_types(self):
        self.machine("LENOVO", charge_types="Fast [Standard] Long_Life")
        self.assertEqual(self.detect()["backend"], "charge_type")
        self.set(enabled=True)
        self.assertEqual(self.get("charge_types"), "Long_Life")

    def test_ideapad_conservation_mode(self):
        self.machine("LENOVO")
        node = "sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode"
        self.put(node, 0)
        self.set(enabled=True)
        self.assertEqual((self.root / node).read_text(), "1")
        self.set(enabled=False)
        self.assertEqual((self.root / node).read_text(), "0")

    def test_lg_only_takes_80(self):
        self.machine("LG Electronics", charge_control_end_threshold=100)
        (self.root / "sys/devices/platform/lg-laptop").mkdir(parents=True)
        self.set(enabled=True, end=83)
        self.assertEqual(self.get("charge_control_end_threshold"), "80")

    def test_full_once_ends_with_the_charger(self):
        self.machine("ASUSTeK COMPUTER INC.", charge_control_end_threshold=100)
        self.run_it("full", ok=False)  # nothing to lift
        self.set(enabled=True, end=80)
        self.run_it("full")
        self.assertTrue(self.detect()["fullOnce"])
        self.run_it("apply")  # a resume while still plugged in keeps it
        self.assertEqual(self.get("charge_control_end_threshold"), "100")
        self.put("sys/class/power_supply/AC/online", 0)
        self.run_it("apply")
        self.assertEqual(self.get("charge_control_end_threshold"), "80")
        self.assertFalse(self.detect()["fullOnce"])
        self.run_it("full", ok=False)  # on battery

    def test_peripherals_and_bad_input(self):
        self.machine("HP")
        self.put("sys/class/power_supply/mouse/type", "Battery")
        self.put("sys/class/power_supply/mouse/scope", "Device")
        self.put("sys/class/power_supply/mouse/charge_control_end_threshold", 100)
        self.assertEqual(self.detect()["kind"], "none")
        self.set(ok=False, enabled=True, end=80)
        self.dell()
        self.set(ok=False, enabled="yes", end=80)
        self.set(ok=False, enabled=True, end="80; rm")


if __name__ == "__main__":
    unittest.main()
