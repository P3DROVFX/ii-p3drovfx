#!/usr/bin/env python3
"""Contract tests for enriched AI status hooks (Claude interactive, Antigravity, Codex)."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
AI_DIR = os.path.abspath(os.path.join(HERE, ".."))
SERVICES_DIR = os.path.abspath(os.path.join(HERE, "..", "..", "..", "services"))
sys.path.insert(0, AI_DIR)
sys.path.insert(0, SERVICES_DIR)

import ai_status_common as common  # noqa: E402
import ai_status_monitor as monitor  # noqa: E402


class ToolDetailExtractionTests(unittest.TestCase):
    def test_claude_tools(self):
        self.assertEqual(
            common.extract_tool_detail("Read", {"file_path": "/repo/modules/AgentExpanded.qml"}, "/repo"),
            "modules/AgentExpanded.qml",
        )
        self.assertEqual(
            common.extract_tool_detail("Bash", {"command": "pytest -q\necho done"}),
            "pytest -q",
        )
        self.assertEqual(
            common.extract_tool_detail("Grep", {"pattern": "AiStatusService"}),
            '"AiStatusService"',
        )

    def test_antigravity_tools(self):
        self.assertEqual(
            common.extract_tool_detail("edit_file", {"Path": "/repo/services/AiStatusService.qml"}, "/repo"),
            "services/AiStatusService.qml",
        )
        self.assertEqual(
            common.extract_tool_detail("run_command", {"CommandLine": "git status"}),
            "git status",
        )
        self.assertEqual(
            common.extract_tool_detail("search_web", {"query": "claude hooks"}),
            "claude hooks",
        )

    def test_codex_apply_patch(self):
        patch = "*** Begin Patch\n*** Update File: services/ai_status_monitor.py\n@@\n"
        self.assertEqual(
            common.extract_tool_detail("apply_patch", {"patch": patch}),
            "services/ai_status_monitor.py",
        )


class ClaudeInteractiveHookTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.env = dict(os.environ, XDG_RUNTIME_DIR=self.tmp)
        self.state_dir = os.path.join(self.tmp, "quickshell", "ai-status")
        os.makedirs(self.state_dir, exist_ok=True)
        self.perm_script = os.path.join(AI_DIR, "claude_permission_hook.py")
        self.resp_script = os.path.join(AI_DIR, "ai_status_respond.py")
        self.status_script = os.path.join(AI_DIR, "claude_status_hook.py")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _mark_monitor_alive(self):
        with open(os.path.join(self.state_dir, ".monitor.pid"), "w") as handle:
            handle.write("%d\n" % os.getpid())

    def test_fail_open_when_monitor_not_running(self):
        payload = {
            "hook_event_name": "PermissionRequest",
            "session_id": "s_dead",
            "tool_name": "Bash",
            "tool_input": {"command": "ls"},
        }
        proc = subprocess.run(
            [sys.executable, self.perm_script],
            input=json.dumps(payload), text=True, capture_output=True, env=self.env, check=True,
        )
        self.assertEqual(proc.stdout.strip(), "")

    def test_permission_request_allow_and_deny(self):
        self._mark_monitor_alive()
        for decision in ("allow", "deny", "terminal"):
            sid = "s_" + decision
            session_path = os.path.join(self.state_dir, sid + ".json")
            payload = {
                "hook_event_name": "PermissionRequest",
                "session_id": sid,
                "tool_name": "Bash",
                "tool_input": {"command": "rm -rf /tmp/demo"},
                "cwd": "/repo",
            }

            def responder():
                deadline = time.time() + 5.0
                while time.time() < deadline:
                    if os.path.isfile(session_path):
                        rec = common.load_json(session_path)
                        pending = rec.get("pendingRequest") or {}
                        if pending.get("id"):
                            subprocess.run(
                                [sys.executable, self.resp_script, pending["id"], decision],
                                env=self.env, check=True,
                            )
                            return
                    time.sleep(0.05)

            t = threading.Thread(target=responder, daemon=True)
            t.start()
            proc = subprocess.run(
                [sys.executable, self.perm_script],
                input=json.dumps(payload), text=True, capture_output=True, env=self.env, check=True,
            )
            t.join(timeout=5.0)

            if decision == "terminal":
                self.assertEqual(proc.stdout.strip(), "")
            else:
                out = json.loads(proc.stdout)
                self.assertEqual(out["hookSpecificOutput"]["hookEventName"], "PermissionRequest")
                self.assertEqual(out["hookSpecificOutput"]["decision"]["behavior"], decision)
            self.assertNotIn("pendingRequest", common.load_json(session_path))

    def test_ask_user_question_answer_roundtrip(self):
        self._mark_monitor_alive()
        sid = "s_ask"
        session_path = os.path.join(self.state_dir, sid + ".json")
        questions = [{
            "question": "Which DB?",
            "header": "Database",
            "multiSelect": False,
            "options": [
                {"label": "PostgreSQL", "description": "Full SQL"},
                {"label": "SQLite", "description": "Embedded"},
            ],
        }]
        payload = {
            "hook_event_name": "PreToolUse",
            "session_id": sid,
            "tool_name": "AskUserQuestion",
            "tool_input": {"questions": questions},
        }

        def responder():
            deadline = time.time() + 5.0
            while time.time() < deadline:
                if os.path.isfile(session_path):
                    rec = common.load_json(session_path)
                    pending = rec.get("pendingRequest") or {}
                    if pending.get("id"):
                        subprocess.run(
                            [sys.executable, self.resp_script, pending["id"], "answer",
                             json.dumps({"Which DB?": "SQLite"})],
                            env=self.env, check=True,
                        )
                        return
                time.sleep(0.05)

        t = threading.Thread(target=responder, daemon=True)
        t.start()
        proc = subprocess.run(
            [sys.executable, self.perm_script],
            input=json.dumps(payload), text=True, capture_output=True, env=self.env, check=True,
        )
        t.join(timeout=5.0)
        out = json.loads(proc.stdout)
        hso = out["hookSpecificOutput"]
        self.assertEqual(hso["hookEventName"], "PreToolUse")
        self.assertEqual(hso["permissionDecision"], "allow")
        self.assertEqual(hso["updatedInput"]["questions"], questions)
        self.assertEqual(hso["updatedInput"]["answers"], {"Which DB?": "SQLite"})

    def test_claude_status_hook_records_tool_detail_and_last_tool(self):
        sid = "s_detail"
        session_path = os.path.join(self.state_dir, sid + ".json")
        subprocess.run(
            [sys.executable, self.status_script],
            input=json.dumps({
                "hook_event_name": "PreToolUse",
                "session_id": sid,
                "tool_name": "Edit",
                "tool_input": {"file_path": "/repo/AgentExpanded.qml"},
                "cwd": "/repo",
            }),
            text=True, env=self.env, check=True,
        )
        rec = common.load_json(session_path)
        self.assertEqual(rec["toolDetail"], "AgentExpanded.qml")
        self.assertEqual(rec["lastToolDetail"], "AgentExpanded.qml")

        subprocess.run(
            [sys.executable, self.status_script],
            input=json.dumps({
                "hook_event_name": "PostToolUse",
                "session_id": sid,
                "tool_name": "Edit",
                "cwd": "/repo",
            }),
            text=True, env=self.env, check=True,
        )
        rec = common.load_json(session_path)
        self.assertEqual(rec["state"], "working")
        self.assertEqual(rec["toolDetail"], "")
        self.assertEqual(rec["lastToolDetail"], "AgentExpanded.qml")


class AntigravityAndCodexHookTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.env = dict(os.environ, XDG_RUNTIME_DIR=self.tmp)
        self.state_dir = os.path.join(self.tmp, "quickshell", "ai-status")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_antigravity_lifecycle_and_protojson_stdout(self):
        script = os.path.join(AI_DIR, "antigravity_status_hook.py")
        cid = "conv-123"
        path = os.path.join(self.state_dir, "agy_%s.json" % cid)

        for payload, expected_state, expected_detail in (
            ({"hookEventName": "PreInvocation", "conversationId": cid, "invocationNum": 0, "cwd": "/repo"},
             "thinking", ""),
            ({"hookEventName": "PreToolUse", "conversationId": cid, "cwd": "/repo",
              "toolCall": {"name": "read_file", "args": {"Path": "/repo/DOC.md"}}},
             "tool", "DOC.md"),
            ({"hookEventName": "PostToolUse", "conversationId": cid, "cwd": "/repo",
              "toolCall": {"name": "read_file", "args": {"Path": "/repo/DOC.md"}}},
             "working", ""),
            ({"hookEventName": "Stop", "conversationId": cid, "terminationReason": "NO_TOOL_CALL"},
             "done", ""),
        ):
            proc = subprocess.run(
                [sys.executable, script],
                input=json.dumps(payload), text=True, capture_output=True, env=self.env, check=True,
            )
            self.assertEqual(json.loads(proc.stdout), {})
            rec = common.load_json(path)
            self.assertEqual(rec["state"], expected_state)
            self.assertEqual(rec["toolDetail"], expected_detail)
            self.assertEqual(rec["agent"], "agy")

    def test_codex_lifecycle(self):
        script = os.path.join(AI_DIR, "codex_status_hook.py")
        sid = "codex-abc"
        path = os.path.join(self.state_dir, "codex_%s.json" % sid)

        subprocess.run(
            [sys.executable, script],
            input=json.dumps({
                "hook_event_name": "PreToolUse",
                "session_id": sid,
                "tool_name": "Bash",
                "tool_input": {"command": "npm test"},
                "cwd": "/repo",
                "model": "gpt-5.4",
            }),
            text=True, env=self.env, check=True,
        )
        rec = common.load_json(path)
        self.assertEqual(rec["agent"], "codex")
        self.assertEqual(rec["state"], "tool")
        self.assertEqual(rec["toolDetail"], "npm test")

    def test_monitor_passes_agy_and_pending_request(self):
        self.assertIn("agy", monitor.KNOWN_AGENTS)
        now = time.time()
        sessions = [{
            "sessionId": "agy_1",
            "pid": 0,
            "agent": "agy",
            "state": "tool",
            "tool": "edit_file",
            "toolDetail": "AgentExpanded.qml",
            "turnStartedAt": now - 5,
            "pendingRequest": {"id": "req1", "kind": "permission", "expiresAt": now + 60},
        }]
        agents = monitor.hook_agents(sessions, now)
        self.assertEqual(len(agents), 1)
        self.assertEqual(agents[0]["name"], "Antigravity")
        self.assertEqual(agents[0]["toolDetail"], "AgentExpanded.qml")
        self.assertTrue(agents[0]["requiresAttention"])
        self.assertEqual(agents[0]["pendingRequest"]["id"], "req1")
        self.assertIn("req1", monitor.reported_shape(agents)[0])


if __name__ == "__main__":
    unittest.main()
