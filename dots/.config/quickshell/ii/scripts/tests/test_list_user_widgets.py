#!/usr/bin/env python3
"""Tests for scripts/list_user_widgets.py, the user_widgets directory scanner.

The script resolves ~/.config/quickshell/ii through os.path.expanduser, so every
case runs it as a subprocess with HOME pointed at a temporary directory: the real
script is exercised end to end and nothing outside the temp dir is touched.
"""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "list_user_widgets.py"


def run_helper(home):
    env = dict(os.environ)
    env["HOME"] = str(home)
    result = subprocess.run(
        ["python3", str(SCRIPT)],
        capture_output=True,
        text=True,
        check=False,
        env=env,
    )
    return result


class ListUserWidgetsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.widgets_dir = self.home / ".config" / "quickshell" / "ii" / "user_widgets"

    def tearDown(self):
        self.tmp.cleanup()

    def make_widget(self, name, metadata=None, qml="main.qml", write_qml=True):
        widget = self.widgets_dir / name
        widget.mkdir(parents=True, exist_ok=True)
        if metadata is not None:
            (widget / "metadata.json").write_text(
                metadata if isinstance(metadata, str) else json.dumps(metadata),
                encoding="utf-8",
            )
        if write_qml and qml:
            (widget / qml).write_text("import QtQuick\nItem {}", encoding="utf-8")
        return widget

    def test_missing_directory_is_created_and_reports_empty_list(self):
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.widgets_dir.is_dir())
        self.assertEqual(json.loads(result.stdout), [])

    def test_empty_directory_reports_empty_list(self):
        self.widgets_dir.mkdir(parents=True)
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), [])

    def test_full_metadata_is_reported_with_expected_defaults(self):
        self.make_widget("clock_widget", {
            "widgetId": "clock",
            "name": "Clock",
            "category": "Time",
            "qmlEntry": "main.qml",
            "icon": "clock",
            "description": "A widget clock.",
        })
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        widgets = json.loads(result.stdout)
        self.assertEqual(len(widgets), 1)
        widget = widgets[0]
        self.assertEqual(widget["widgetId"], "clock")
        self.assertEqual(widget["name"], "Clock")
        self.assertEqual(widget["category"], "Time")
        self.assertEqual(widget["icon"], "clock")
        self.assertEqual(widget["description"], "A widget clock.")
        self.assertTrue(widget["qmlPath"].startswith("file://"))
        self.assertTrue(widget["qmlPath"].endswith("/clock_widget/main.qml"))

    def test_sparse_metadata_falls_back_to_defaults(self):
        self.make_widget("my_cool_widget", {"widgetId": "cool"})
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        widget = json.loads(result.stdout)[0]
        self.assertEqual(widget["name"], "My Cool Widget")
        self.assertEqual(widget["category"], "Custom")
        self.assertEqual(widget["icon"], "extension")
        self.assertEqual(widget["description"], "A custom widget.")

    def test_custom_qml_entry_is_followed(self):
        self.make_widget(
            "custom_entry",
            {"qmlEntry": "widget.qml"},
            qml="widget.qml",
        )
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        widget = json.loads(result.stdout)[0]
        self.assertTrue(widget["qmlPath"].endswith("/custom_entry/widget.qml"))

    def test_widget_without_its_qml_file_is_skipped(self):
        self.make_widget("no_qml", {"name": "No QML"}, write_qml=False)
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), [])

    def test_malformed_metadata_reports_to_stderr_and_continues(self):
        self.make_widget("broken", "{not json")
        self.make_widget("healthy", {"name": "Healthy"})
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("broken", result.stderr)
        widgets = json.loads(result.stdout)
        self.assertEqual([w["name"] for w in widgets], ["Healthy"])

    def test_entries_without_metadata_or_not_directories_are_ignored(self):
        self.widgets_dir.mkdir(parents=True)
        (self.widgets_dir / "stray-file.txt").write_text("ignored", encoding="utf-8")
        (self.widgets_dir / "no_metadata").mkdir()
        self.make_widget("only_one", {"name": "Only One"})
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        widgets = json.loads(result.stdout)
        self.assertEqual([w["name"] for w in widgets], ["Only One"])

    def test_multiple_widgets_are_listed_together(self):
        self.make_widget("alpha", {"name": "Alpha", "category": "A"})
        self.make_widget("beta", {"name": "Beta", "category": "B"})
        result = run_helper(self.home)
        self.assertEqual(result.returncode, 0, result.stderr)
        widgets = json.loads(result.stdout)
        self.assertEqual({w["widgetId"] for w in widgets}, {"alpha", "beta"})


if __name__ == "__main__":
    unittest.main()