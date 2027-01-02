#!/usr/bin/env python3
"""The Dynamic Island's Discord, dictation and EasyEffects cards."""

from pathlib import Path
import json
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
ISLAND = "modules/ii/dynamicIsland/"
CARDS = {
    "discordVoice": "activities/discord/DiscordVoiceExpanded.qml",
    "dictation": "activities/dictation/DictationExpanded.qml",
    "easyEffects": "activities/easyEffects/EasyEffectsExpanded.qml",
}


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class Cards(unittest.TestCase):
    def test_each_activity_opens_its_card(self):
        registry = read(ISLAND + "core/IslandRegistry.qml")
        for activity, card in CARDS.items():
            block = registry.split(f'id: "{activity}"')[1].split("\n        },")[0]
            self.assertIn(f'expanded: "{card}"', block)
            self.assertIn("expanded: { width: 400", block)

    def test_a_full_call_fits_in_the_island(self):
        # Opened from the join notice, the island caps the card at the registry's height:
        # margins, header (two lines), two rows of faces, gaps and buttons.
        block = read(ISLAND + "core/IslandRegistry.qml").split('id: "discordVoice"')[1].split("\n        },")[0]
        cap = int(re.search(r"expanded: \{ width: 400, height: (\d+)", block).group(1))
        self.assertGreaterEqual(cap, 2 * 22 + 64 + 2 * 16 + 2 * (58 + 26) + 8 + 52)

    def test_no_colour_is_fixed(self):
        for face in [*CARDS.values(), "widgets/FloatingNotchDiscordVoice.qml", "widgets/FloatingNotchDictation.qml",
                     "bubble/glances/DiscordGlance.qml"]:
            self.assertEqual(re.findall(r'"#[0-9A-Fa-f]{6,8}"', read(ISLAND + face)), [], face)

    def test_their_words_are_translated(self):
        known = {lang: json.loads(read(f"translations/{lang}.json")) for lang in ("en_US", "pt_BR")}
        for face in [*CARDS.values(), "widgets/FloatingNotchDiscordVoice.qml", "widgets/FloatingNotchDictation.qml"]:
            for key in re.findall(r'Translation\.tr\("([^"]+)"\)', read(ISLAND + face)):
                for lang, words in known.items():
                    self.assertIn(key, words, f"{face}: {lang}")


class Dictation(unittest.TestCase):
    def test_busy_does_not_blink_between_listening_and_transcribing(self):
        # Through `recording || transcribing` it was false for an instant, and the card closed.
        busy = read("services/DictationService.qml").split("readonly property bool busy:")[1].split("\n")[0]
        for state in ("recording", "streaming", "transcribing"):
            self.assertIn(f'root.state === "{state}"', busy)


class EasyEffectsCard(unittest.TestCase):
    def setUp(self):
        self.card = read(ISLAND + CARDS["easyEffects"])

    def test_its_height_does_not_follow_the_presets(self):
        height = self.card.split("readonly property real preferredExpandedHeight:")[1].split("\n")[0]
        self.assertNotIn("chips", height)
        self.assertRegex(self.card, r"readonly property real listHeight: \d+\n")

    def test_it_does_not_announce_what_it_already_shows(self):
        # The notice widens the island and pushes the card off the pointer.
        self.assertIn("EasyEffects.cyclePreset(root.wheelDelta > 0 ? -1 : 1, false)", self.card)
        self.assertIn('EasyEffects.loadPreset(chip.modelData, "output", false)', self.card)


if __name__ == "__main__":
    unittest.main()
