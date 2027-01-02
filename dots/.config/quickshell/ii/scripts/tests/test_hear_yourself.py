#!/usr/bin/env python3
"""hear_yourself.py: which loopbacks are ours to remove, and which outputs are worn."""
import importlib.util
import unittest
from pathlib import Path

PATH = Path(__file__).resolve().parents[1] / "phone" / "hear_yourself.py"
spec = importlib.util.spec_from_file_location("hear_yourself", PATH)
hear = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hear)


def sink(port=None, kind=None, form=None):
    return {"active_port": port, "ports": [{"name": port, "type": kind}] if port else [],
            "properties": {"device.form_factor": form} if form else {}}


class HearYourself(unittest.TestCase):
    def test_removes_only_the_phones_loopbacks(self):
        removed = []
        modules = ("1\tmodule-loopback\tsource=ii-tools-mic sink=@DEFAULT_SINK@\t\n"
                   "2\tmodule-loopback\tsource=alsa_input.mine sink=speakers\t\n"
                   "3\tmodule-null-sink\tsink_name=x source=ii-tools-mic\t\n"
                   "4\tmodule-loopback\tsource=DroidCam-Mic.monitor\t\n"
                   "5\tmodule-loopback\t\t\n")
        hear.pactl = lambda *a: removed.append(a[1]) or "" if a[0] == "unload-module" else modules
        hear.clean()
        self.assertEqual(removed, ["1", "4"])

    def test_worn_outputs(self):
        self.assertTrue(hear.is_worn(sink("headset-output", "Headset", "headset")))
        self.assertTrue(hear.is_worn(sink("[Out] Headphones", "Headphones")))
        self.assertTrue(hear.is_worn(sink("analog-output-headphones", "Analog")))
        self.assertTrue(hear.is_worn(sink(form="headphone")))

    def test_anything_else_counts_as_speakers(self):
        self.assertFalse(hear.is_worn(sink("[Out] Speaker", "Speaker")))
        self.assertFalse(hear.is_worn(sink("[Out] HDMI1", "HDMI")))
        self.assertFalse(hear.is_worn(sink("speaker-output", "Speaker", "headset")))
        self.assertFalse(hear.is_worn(sink()))


if __name__ == "__main__":
    unittest.main()
