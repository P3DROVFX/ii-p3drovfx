#!/usr/bin/env python3
"""Report a Codex CLI / ChatGPT Desktop Codex session's state to the Dynamic Island.

Configured in `~/.codex/hooks.json` via `install_codex_status_hook.py`.
Always exits 0 with no output so it never blocks or breaks Codex.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ai_status_common as common  # noqa: E402

CODEX_COMMS = ("codex", "ChatGPT")


def state_for(event, payload, previous):
    tool = str(payload.get("tool_name") or "")
    if event == "SessionStart":
        return "idle", ""
    if event == "UserPromptSubmit":
        return "working", ""
    if event == "PreToolUse":
        return "tool", tool
    if event == "PostToolUse":
        return "working", ""
    if event == "Stop":
        return "done", ""
    return previous.get("state", "idle"), previous.get("tool", "")


def _is_under_chatgpt(pid):
    cur = pid
    for _ in range(12):
        if cur <= 1:
            return False
        if common.read_comm(cur) == "ChatGPT":
            return True
        cur = common.read_ppid(cur)
    return False


def write_state(path, payload, event, session_id):
    previous = common.load_json(path)
    pid, comm = common.owning_agent(
        int(previous.get("pid") or 0),
        default_agent="codex",
        preferred_comms=CODEX_COMMS,
    )
    now = time.time()
    state, tool = state_for(event, payload, previous)
    cwd = str(payload.get("cwd") or previous.get("cwd") or "")
    tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}

    if event == "PreToolUse":
        tool_detail = common.extract_tool_detail(tool, tool_input, cwd)
        last_tool = tool
        last_tool_detail = tool_detail
    elif event == "PostToolUse":
        tool_detail = ""
        ev_tool = str(payload.get("tool_name") or previous.get("lastTool") or previous.get("tool") or "")
        ev_detail = common.extract_tool_detail(ev_tool, tool_input, cwd) \
            or str(previous.get("toolDetail") or previous.get("lastToolDetail") or "")
        last_tool = ev_tool
        last_tool_detail = ev_detail
    elif event in ("Stop", "SessionStart"):
        tool_detail = ""
        last_tool = ""
        last_tool_detail = ""
    else:
        tool_detail = str(previous.get("toolDetail") or "") if tool else ""
        last_tool = str(previous.get("lastTool") or "")
        last_tool_detail = str(previous.get("lastToolDetail") or "")

    source = "desktop" if (comm == "ChatGPT" or _is_under_chatgpt(pid)) else "cli"

    record = dict(previous)
    record.update({
        "sessionId": "codex_" + session_id,
        "pid": pid,
        "agent": "codex",
        "source": source,
        "state": state,
        "tool": tool,
        "toolDetail": tool_detail,
        "lastTool": last_tool,
        "lastToolDetail": last_tool_detail,
        "event": event,
        "cwd": cwd,
        "model": str(payload.get("model") or previous.get("model") or ""),
        "updatedAt": now,
    })
    record.setdefault("sessionStartedAt", now)

    busy = state in ("working", "tool")
    resting = previous.get("state", "idle") in ("idle", "done", "interrupted", "waitingInput", "")
    if busy and resting:
        record["turnStartedAt"] = now
        if event == "UserPromptSubmit":
            record["lastTool"] = ""
            record["lastToolDetail"] = ""
    elif busy and not previous.get("turnStartedAt"):
        record["turnStartedAt"] = now

    if state == "done" and event == "Stop":
        record["turnEndedAt"] = now

    try:
        common.store_json(path, record)
    except OSError:
        pass


def main():
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        return 0
    if not isinstance(payload, dict):
        return 0

    event = str(payload.get("hook_event_name") or "")
    session_id = str(payload.get("session_id") or "")
    if not session_id:
        return 0

    os.makedirs(common.state_dir(), exist_ok=True)
    path = os.path.join(common.state_dir(), "codex_%s.json" % session_id)
    with common.SessionLock(path):
        write_state(path, payload, event, session_id)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        sys.exit(0)
