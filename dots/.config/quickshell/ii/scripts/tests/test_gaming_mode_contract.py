"""What keeps the gaming mode small, and its two ends under the same names."""

import json
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
HUB = ROOT / "apps/gamesHub"
ENTRY = HUB / "shell.qml"


class GamingModeContract(unittest.TestCase):
    def files(self):
        return sorted(HUB.rglob("*.qml"))

    def test_it_is_a_root_of_its_own(self):
        """One import from outside, or a link to it, would bring the code of most of the shell."""
        self.assertEqual([p.name for p in HUB.rglob("*") if p.is_symlink()], ["scripts"])
        for file in self.files():
            for name in re.findall(r"^import\s+(\S+)", file.read_text(), re.M):
                with self.subTest(file=file.name, name=name):
                    self.assertFalse(name.startswith(('"', "'")), name)
                    if name.startswith("qs"):
                        self.assertIn(name, ("qs.services", "qs.ui"))
        self.assertIn('"gamesHub"', (ROOT / "scripts/startup/build-local-qml.py").read_text())

    def test_shortcut_and_command_are_the_same_in_both_shells(self):
        overlay = (ROOT / "modules/ii/overlay/Overlay.qml").read_text()
        entry = ENTRY.read_text()
        for text in (overlay, entry):
            self.assertIn('name: "gamesHubToggle"', text)
            self.assertIn('target: "gamesHub"', text)
            self.assertIn("function toggle()", text)
        self.assertIn('name: "lock"', entry)

    def test_the_key_of_the_menu_over_the_game(self):
        keys = (ROOT.parents[1] / "hypr/hyprland/keybinds.lua").read_text()
        name = re.search(r'hl\.bind\("SUPER \+ ALT \+ G", hl\.dsp\.global\("quickshell:(\w+)"\)', keys).group(1)
        self.assertIn(f'name: "{name}"', ENTRY.read_text())

    def test_hyprland_options_of_the_gaming_mode_are_taken_back(self):
        """One that is only turned on would stay after the mode, in the person's own desktop."""
        full = (ROOT / "services/FullGameMode.qml").read_text()
        self.assertIn('name === "gamesHub" ? ModeSchema.GAMING_MODE_OPTIONS', full)
        self.assertIn("resetMany(Object.keys(ModeSchema.GAMING_MODE_OPTIONS)", full)

    def test_functions_that_qt_javascript_does_not_have(self):
        for file in self.files():
            code = re.sub(r"//.*", "", file.read_text())
            self.assertIsNone(re.search(r"\.(findLast|findLastIndex|toSorted|toReversed|structuredClone|replaceAll|flatMap|flat|at)\(", code), file.name)

    def test_a_controller_and_the_keyboard_ask_for_the_same_things(self):
        """A name that one of them sends and nobody answers would be a dead button."""
        hub = (HUB / "services/HubKeys.qml").read_text()
        sys.path.insert(0, str(ROOT / "scripts/games"))
        import gamepad
        pads = {name for vendor in (0, gamepad.SONY, gamepad.NINTENDO) for name in gamepad.Pad(vendor, {}).buttons.values()}
        keys = set(re.findall(r'\[Qt\.Key_\w+\]: "(\w+)"', hub))
        self.assertEqual(pads - {"home"}, keys)
        for name in ("w", "a", "s", "d"):
            self.assertIn(f"[Qt.Key_{name.upper()}]", hub)

    def test_every_text_is_in_every_language(self):
        used = set()
        for file in self.files():
            code = file.read_text()
            # tr("…"), fill("…", and the texts of a table or a choice given to them.
            for call in re.finditer(r"HubText\.(?:tr|fill)\(|root\.(?:tr|fill)\(", code):
                depth, end = 1, call.end()
                while depth and end < len(code):
                    depth += {"(": 1, ")": -1}.get(code[end], 0)
                    end += 1
                used.update(t for t in re.findall(r'"((?:[^"\\]|\\.)*)"', code[call.end():end]) if re.match(r"[A-Z%]|[a-z]+ .* ", t) or t in ("today", "yesterday"))
            # And the hints, which are only a list of names and texts.
            used.update(re.findall(r'\bt\("\w+", "([^"]+)"\)', code))
        used -= {"GameMode", "MangoHud"}
        for file in (HUB / "ui/translations").glob("*.json"):
            words = json.loads(file.read_text())
            self.assertEqual(sorted(used - set(words)), [], file.name)
            self.assertEqual([k for k, v in words.items() if k.count("%1") != v.count("%1")], [], file.name)


if __name__ == "__main__":
    unittest.main()
