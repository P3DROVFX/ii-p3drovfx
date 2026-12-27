#!/usr/bin/env python3
"""Synchronous interactive hook for Claude Code PermissionRequest & AskUserQuestion.

Bridges Claude Code's interactive prompts to the Quickshell ii Dynamic Island so the
user can Allow/Deny tool permissions or pick AskUserQuestion options directly from the
bubble.

Fail-open by design:
  * If ai_status_monitor.py is not running, exits 0 immediately with no output so
    Claude Code shows its normal terminal prompt with zero delay.
  * If the user clicks "Open in terminal", or does not respond before timeout, exits 0
    with no output so Claude Code falls back cleanly to its terminal prompt.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ai_status_common as common  # noqa: E402

WAIT_TIMEOUT_SECONDS = 110.0


def _clear_pending(session_path, req_id, next_state=None):
    if not session_path or not os.path.isfile(session_path):
        return
    with common.SessionLock(session_path):
        record = common.load_json(session_path)
        pending = record.get("pendingRequest")
        if isinstance(pending, dict) and pending.get("id") == req_id:
            record.pop("pendingRequest", None)
            if next_state:
                record["state"] = next_state
            record["updatedAt"] = time.time()
            try:
                common.store_json(session_path, record)
            except OSError:
                pass


def _handle_permission_request(payload, session_id, session_path):
    tool_name = str(payload.get("tool_name") or "")
    tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
    cwd = str(payload.get("cwd") or "")
    detail = common.extract_tool_detail(tool_name, tool_input, cwd)
    now = time.time()
    req_id = "%s_%d_%d" % (session_id, int(now * 1000), os.getpid())

    pending = {
        "id": req_id,
        "kind": "permission",
        "tool": tool_name,
        "detail": detail,
        "createdAt": now,
        "expiresAt": now + WAIT_TIMEOUT_SECONDS,
    }

    with common.SessionLock(session_path):
        record = common.load_json(session_path)
        pid, comm = common.owning_agent(int(record.get("pid") or 0), default_agent="claude")
        record.update({
            "sessionId": session_id,
            "pid": pid,
            "agent": comm or record.get("agent") or "claude",
            "state": "needsAction",
            "tool": tool_name,
            "toolDetail": detail,
            "event": "PermissionRequest",
            "cwd": cwd or str(record.get("cwd") or ""),
            "updatedAt": now,
            "pendingRequest": pending,
        })
        record.setdefault("sessionStartedAt", now)
        record.setdefault("turnStartedAt", now)
        common.store_json(session_path, record)

    response = common.wait_for_response(req_id, session_path, timeout=WAIT_TIMEOUT_SECONDS)
    if not response:
        _clear_pending(session_path, req_id)
        return None

    action = str(response.get("action") or "")
    if action == "allow":
        _clear_pending(session_path, req_id, next_state="tool")
        return {
            "hookSpecificOutput": {
                "hookEventName": "PermissionRequest",
                "decision": {"behavior": "allow"},
            }
        }
    if action == "deny":
        _clear_pending(session_path, req_id, next_state="working")
        return {
            "hookSpecificOutput": {
                "hookEventName": "PermissionRequest",
                "decision": {
                    "behavior": "deny",
                    "message": "Denied by user from Dynamic Island.",
                },
            }
        }
    # "terminal" or unknown -> fall through to Claude Code's own terminal prompt
    _clear_pending(session_path, req_id)
    return None


def _handle_ask_user_question(payload, session_id, session_path):
    tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
    raw_questions = tool_input.get("questions")
    questions = common.normalize_questions(raw_questions)
    if not questions:
        return None

    cwd = str(payload.get("cwd") or "")
    detail = common.extract_tool_detail("AskUserQuestion", tool_input, cwd)
    now = time.time()
    req_id = "%s_%d_%d" % (session_id, int(now * 1000), os.getpid())

    pending = {
        "id": req_id,
        "kind": "question",
        "tool": "AskUserQuestion",
        "detail": detail,
        "questions": questions,
        "createdAt": now,
        "expiresAt": now + WAIT_TIMEOUT_SECONDS,
    }

    with common.SessionLock(session_path):
        record = common.load_json(session_path)
        pid, comm = common.owning_agent(int(record.get("pid") or 0), default_agent="claude")
        record.update({
            "sessionId": session_id,
            "pid": pid,
            "agent": comm or record.get("agent") or "claude",
            "state": "asking",
            "tool": "AskUserQuestion",
            "toolDetail": detail,
            "event": "PreToolUse",
            "cwd": cwd or str(record.get("cwd") or ""),
            "updatedAt": now,
            "pendingRequest": pending,
        })
        record.setdefault("sessionStartedAt", now)
        record.setdefault("turnStartedAt", now)
        common.store_json(session_path, record)

    response = common.wait_for_response(req_id, session_path, timeout=WAIT_TIMEOUT_SECONDS)
    if not response:
        _clear_pending(session_path, req_id)
        return None

    action = str(response.get("action") or "")
    answers = response.get("answers")
    if action == "answer" and isinstance(answers, dict) and answers:
        _clear_pending(session_path, req_id, next_state="working")
        updated_input = dict(tool_input)
        updated_input["answers"] = answers
        return {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "allow",
                "permissionDecisionReason": "Answered by user from Dynamic Island.",
                "updatedInput": updated_input,
            }
        }

    _clear_pending(session_path, req_id)
    return None


def main():
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        return 0
    if not isinstance(payload, dict):
        return 0
    if not common.is_monitor_alive():
        return 0

    event = str(payload.get("hook_event_name") or "")
    session_id = str(payload.get("session_id") or "")
    if not session_id:
        return 0

    os.makedirs(common.state_dir(), exist_ok=True)
    session_path = os.path.join(common.state_dir(), session_id + ".json")

    result = None
    if event == "PermissionRequest":
        result = _handle_permission_request(payload, session_id, session_path)
    elif event == "PreToolUse" and str(payload.get("tool_name") or "") == "AskUserQuestion":
        result = _handle_ask_user_question(payload, session_id, session_path)

    if result:
        print(json.dumps(result), flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
