import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

HELPER = Path(__file__).resolve().parents[2] / "scripts/calendar/link_task.py"


class DashboardAssignmentTest(unittest.TestCase):
    def test_assign_move_clear(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "study.json"
            note = {"a": {"type": "task", "id": "t"}, "b": {"type": "note", "id": "n"}}
            path.write_text(json.dumps({
                "spaces": [{"id": "a"}, {"id": "b"}],
                "boards": [{"id": "one"}, {"id": "two"}],
                "links": [note], "taskMeta": {"t": {"status": "doing"}},
            }))

            def assign(**patch):
                subprocess.run([sys.executable, HELPER, path, "t", json.dumps(patch)], check=True)
                return json.loads(path.read_text())

            assign(spaceId="a", boardId="one")
            data = assign(spaceId="b", boardId="two")
            self.assertEqual(data["taskMeta"]["t"]["spaceId"], "b")
            self.assertEqual(data["boards"][0]["order"]["doing"], [])
            self.assertEqual(data["boards"][1]["order"]["doing"], ["t"])
            self.assertEqual(len(data["links"]), 2)
            data = assign(spaceId="", boardId="")
            self.assertEqual(data["links"], [note])
            self.assertIsNone(data["taskMeta"]["t"]["boardId"])
