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
        """One import from outside, or a link to more than one piece, would bring most of the shell."""
        for link in (p for p in HUB.rglob("*") if p.is_symlink() and p.name != "scripts"):
            with self.subTest(link=link.name):
                self.assertTrue(link.is_file())
                self.assertEqual(link.resolve(), ROOT / link.relative_to(HUB))
        for file in self.files():
            for name in re.findall(r"^import\s+(\S+)", file.read_text(), re.M):
                with self.subTest(file=file.name, name=name):
                    if name.startswith(('"', "'")):
                        self.assertTrue((file.parent / name.strip("\"'")).is_file() and "/" not in name, name)
                    if name.startswith("qs"):
                        self.assertTrue((HUB / name.removeprefix("qs.").replace(".", "/")).is_dir(), name)
        self.assertIn('"gamesHub"', (ROOT / "scripts/startup/build-local-qml.py").read_text())

    def test_what_the_pieces_of_the_shell_ask_for_is_there(self):
        """A name that only the shell's Appearance has would be undefined here, with no error."""
        light = HUB / "modules/common/Appearance.qml"
        text = light.read_text()
        for file in self.files():
            for path in re.findall(r"\bAppearance\??\.([\w.?]+)", re.sub(r"//.*|(?s:/\*.*?\*/)", "", file.read_text())):
                names = [n for n in path.replace("?", "").split(".") if n]
                for name in names[:3] if names[0] == "font" else names[:2]:
                    with self.subTest(file=file.name, name=path):
                        self.assertRegex(text, rf"\b{name}\b")

    def test_the_motion_is_the_same_as_in_the_shell(self):
        def values(path):
            return dict(re.findall(r"readonly property (?:int|real|list<real>) (expressive\w+|emphasized\w*|standard\w*):\s*(\[[^\]]*\]|\d+)", path.read_text()))
        shell, hub = (values(r / "modules/common/Appearance.qml") for r in (ROOT, HUB))
        self.assertGreater(len(hub), 4)
        for name, value in hub.items():
            self.assertEqual(eval(value), eval(shell[name]), name)

    def test_every_sound_has_its_file(self):
        code = (HUB / "services/HubSound.qml").read_text() + (HUB / "services/GamingMode.qml").read_text() + ENTRY.read_text()
        used = set(re.findall(r'(?:root|HubSound)\.(?:play|start|greet)\((?:[^")]*\? )?"(\w+)"', code)) | {"close", "move"}
        for file in self.files():
            used.update(re.findall(r'HubSound\.\w+\("(\w+)"', file.read_text()))
        self.assertGreater(len(used), 8)
        self.assertEqual({p.stem for p in (HUB / "sounds").glob("*.wav")}, used)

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
        name = re.search(r'hl\.bind\("SUPER \+ G", hl\.dsp\.global\("quickshell:(\w+)"\)', keys).group(1)
        # The same key is the overlay in the full shell.
        for file in (ENTRY, ROOT / "modules/ii/overlay/Overlay.qml"):
            self.assertIn(f'name: "{name}"', file.read_text())

    def test_hyprland_options_of_the_gaming_mode_are_taken_back(self):
        """One that is only turned on would stay after the mode, in the person's own desktop."""
        full = (ROOT / "services/FullGameMode.qml").read_text()
        self.assertIn('name === "gamesHub" ? ModeSchema.GAMING_MODE_OPTIONS', full)
        self.assertIn("resetMany(Object.keys(ModeSchema.GAMING_MODE_OPTIONS)", full)

    def test_what_plays_videos_is_not_in_memory_until_there_is_one(self):
        """A type that is named is loaded with who names it, used or not. A text is not."""
        mine = [f for f in self.files() if "QtMultimedia" in f.read_text()]
        self.assertEqual([f.name for f in mine if "import QtMultimedia" in f.read_text()], ["BackdropVideo.qml"])
        for file in self.files():
            self.assertNotIn("BackdropVideo {", file.read_text(), file.name)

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
