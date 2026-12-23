from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]


class BarWidgetVisibilityContractTest(unittest.TestCase):
    """A widget hiding itself is runtime state and must never reach the stored layout.

    It used to be written back by position, so a layout that changed in between hid an
    unrelated widget until it was removed and added again.
    """

    def setUp(self):
        self.source = (ROOT / "modules/ii/bar/BarComponent.qml").read_text(encoding="utf-8")

    def test_stored_flag_is_not_read(self):
        self.assertIn("property bool widgetSelfVisible: true", self.source)
        self.assertNotIn("modelData.visible", self.source)

    def test_toggle_visible_does_not_write_the_config(self):
        body = re.search(r"function toggleVisible\(visibility\) \{(.*?)\n    \}", self.source, re.S)
        self.assertIsNotNone(body)
        self.assertIn("rootItem.widgetSelfVisible = visibility", body.group(1))
        self.assertNotIn("Config", body.group(1))
        self.assertNotRegex(self.source, r"layouts\.(left|center|right)\s*=[^=]")


if __name__ == "__main__":
    unittest.main()
