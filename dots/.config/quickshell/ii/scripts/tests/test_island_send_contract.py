#!/usr/bin/env python3
"""Sending files from the Dynamic Island: only what works right now is offered."""

from pathlib import Path
import json
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
ISLAND = "modules/ii/dynamicIsland/"


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class SendModes(unittest.TestCase):
    def test_the_phone_is_the_service_picked_in_settings(self):
        src = read("services/SendModes.qml")
        self.assertIn("KdeConnectService.activePhoneService ? device : null", src)
        for needed in ("serviceEnabled", "device.reachable", "device.paired"):
            self.assertIn(needed, src)

    def test_localsend_is_offered_only_while_its_receiver_runs(self):
        src = read("services/SendModes.qml")
        ready = src.split("readonly property bool localSendReady:")[1]
        self.assertIn("LocalSend.available", ready)
        self.assertIn("LocalSend.serverRunning || LocalSend.sending", ready)

    def test_the_targets_come_from_there(self):
        src = read(ISLAND + "core/sources/LocalSendSource.qml")
        targets = src.split("readonly property var targets: {")[1].split("\n    }")[0]
        self.assertIn("SendModes.localSendReady", targets)
        self.assertIn("SendModes.phoneReady", targets)

    def test_a_target_that_went_away_takes_nothing(self):
        take = read(ISLAND + "core/sources/LocalSendSource.qml").split("function take(")[1]
        self.assertLess(take.index("!source.targets.includes(target)"), take.index("FileShelf.add"))
        # No second guess in the drop handler: LocalSend used to stand in for an offline phone.
        dropped = read(ISLAND + "styles/notch/NotchIsland.qml").split("onDropped: drop => {")[1].split("\n                }\n")[0]
        self.assertNotIn("LocalSend.", dropped)

    def test_a_failure_does_not_outlive_a_send_from_another_surface(self):
        src = read(ISLAND + "core/sources/LocalSendSource.qml")
        cleared = src.split("function onDroppedFilesChanged() {")[1].split("\n        }\n")[0]
        self.assertIn('source.choice !== "phone"', cleared)
        started = src.split("function onSendingChanged() {")[1].split("\n        }\n")[0]
        self.assertIn('source.outcome = "";', started)
        # A phone send on the card is not LocalSend's to reset.
        self.assertLess(started.index('source.choice === "phone"'), started.index('source.outcome = "";'))


class Faces(unittest.TestCase):
    def test_every_type_of_the_folder_is_declared(self):
        folder = ROOT / ISLAND / "activities/send"
        declared = set(re.findall(r"(\w+\.qml)", (folder / "qmldir").read_text(encoding="utf-8")))
        self.assertEqual(declared, {path.name for path in folder.glob("*.qml")})

    def test_their_words_are_translated(self):
        known = {lang: json.loads(read(f"translations/{lang}.json")) for lang in ("en_US", "pt_BR")}
        faces = [*(ROOT / ISLAND / "activities/send").glob("*.qml"),
                 ROOT / ISLAND / "widgets/FloatingNotchLocalSend.qml",
                 ROOT / ISLAND / "core/sources/LocalSendSource.qml"]
        for face in faces:
            for key in re.findall(r'Translation\.tr\("([^"]+)"\)', face.read_text(encoding="utf-8")):
                for lang, words in known.items():
                    self.assertIn(key, words, f"{face.name}: {lang}")


if __name__ == "__main__":
    unittest.main()
