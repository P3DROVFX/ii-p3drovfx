"""What keeps the gaming mode small, and its two ends under the same names."""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SERVICES = ROOT / "services/games"
MODULES = ROOT / "modules/ii/gamesHub"
ENTRY = ROOT / "gamesHub.qml"


class GamingModeContract(unittest.TestCase):
    def files(self):
        return [ENTRY, *SERVICES.rglob("*.qml"), *MODULES.rglob("*.qml")]

    def test_nothing_of_the_full_shell_is_imported(self):
        allowed = {"qs.services.games", "qs.modules.ii.gamesHub"}
        for file in self.files():
            for name in re.findall(r"^import\s+(\S+)", file.read_text(), re.M):
                with self.subTest(file=file.name, name=name):
                    self.assertNotIn(".." , name)
                    if name == "qs" or name.startswith("qs."):
                        self.assertTrue(name in allowed or name.startswith("qs.modules.ii.gamesHub."), name)

    def test_shortcut_and_command_are_the_same_in_both_shells(self):
        overlay = (ROOT / "modules/ii/overlay/Overlay.qml").read_text()
        entry = ENTRY.read_text()
        for text in (overlay, entry):
            self.assertIn('name: "gamesHubToggle"', text)
            self.assertIn('target: "gamesHub"', text)
            self.assertIn("function toggle()", text)
        self.assertIn('name: "lock"', entry)

    def test_functions_that_qt_javascript_does_not_have(self):
        for file in self.files():
            code = re.sub(r"//.*", "", file.read_text())
            self.assertIsNone(re.search(r"\.(findLast|findLastIndex|toSorted|toReversed|structuredClone|replaceAll|flatMap|flat|at)\(", code), file.name)


if __name__ == "__main__":
    unittest.main()
