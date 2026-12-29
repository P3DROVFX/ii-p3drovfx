#!/usr/bin/env python3
"""Report an Antigravity (VSCode / IDE / agy CLI) session's state to the Dynamic Island.

Configured in `~/.gemini/config/hooks.json` via `install_antigravity_status_hook.py`.
Antigravity hooks run synchronously and parse stdout strictly as protojson, so this
script stays ultra-fast (tmpfs write only) and always emits `{}` and exits 0.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ai_status_common as common  # noqa: E402

ANTIGRAVITY_COMMS = ("agy", "antigravity-cli", "code")


def state_for(event, payload, previous):
    tool_call = payload.get("toolCall") if isinstance(payload.get("toolCall"), dict) else {}
    tool = str(tool_call.get("name") or "")
    if event == "SessionStart":
        return "idle", ""
    if event == "PreInvocation":
        return "thinking", ""
    if event == "PreToolUse":
        if tool == "ask_question":
            return "asking", tool
        return "tool", tool
    if event == "PostToolUse":
        return "working", ""
    if event == "PostInvocation":
        return previous.get("state", "working"), previous.get("tool", "")
    if event == "Stop":
        reason = str(payload.get("terminationReason") or "")
        if reason == "USER_CANCELED":
            return "interrupted", ""
        return "done", ""
    return previous.get("state", "idle"), previous.get("tool", "")


def write_state(path, payload, event, conversation_id):
    previous = common.load_json(path)
    pid, comm = common.owning_agent(
        int(previous.get("pid") or 0),
        default_agent="agy",
        preferred_comms=ANTIGRAVITY_COMMS,
    )
    now = time.time()
    state, tool = state_for(event, payload, previous)

    workspace_paths = payload.get("workspacePaths") or []
    cwd = str(payload.get("cwd") or (workspace_paths[0] if workspace_paths else "") or previous.get("cwd") or "")
    tool_call = payload.get("toolCall") if isinstance(payload.get("toolCall"), dict) else {}
    tool_args = tool_call.get("args") if isinstance(tool_call.get("args"), dict) else {}

    if event == "PreToolUse":
        tool_detail = common.extract_tool_detail(tool, tool_args, cwd)
        last_tool = tool
        last_tool_detail = tool_detail
    elif event == "PostToolUse":
        tool_detail = ""
        ev_tool = str(tool_call.get("name") or previous.get("lastTool") or previous.get("tool") or "")
        ev_detail = common.extract_tool_detail(ev_tool, tool_args, cwd) \
            or str(previous.get("toolDetail") or previous.get("lastToolDetail") or "")
        last_tool = ev_tool
        last_tool_detail = ev_detail
    elif event in ("Stop", "SessionStart"):
        tool_detail = ""
        last_tool = ""
        last_tool_detail = ""
    elif event == "PreInvocation" and int(payload.get("invocationNum") or 0) == 0:
        tool_detail = ""
        last_tool = ""
        last_tool_detail = ""
    else:
        tool_detail = str(previous.get("toolDetail") or "") if tool else ""
        last_tool = str(previous.get("lastTool") or "")
        last_tool_detail = str(previous.get("lastToolDetail") or "")

    record = dict(previous)
    record.update({
        "sessionId": "agy_" + conversation_id,
        "pid": pid,
        "agent": "agy",
        "source": "desktop" if comm == "code" else "cli",
        "state": state,
        "tool": tool,
        "toolDetail": tool_detail,
        "lastTool": last_tool,
        "lastToolDetail": last_tool_detail,
        "event": event,
        "cwd": cwd,
        "model": str(payload.get("modelName") or previous.get("model") or ""),
        "updatedAt": now,
    })
    record.setdefault("sessionStartedAt", now)

    busy = state in ("working", "thinking", "tool", "asking")
    resting = previous.get("state", "idle") in ("idle", "done", "interrupted", "waitingInput", "")
    if busy and (resting or (event == "PreInvocation" and int(payload.get("invocationNum") or 0) == 0)):
        record["turnStartedAt"] = now
    elif busy and not previous.get("turnStartedAt"):
        record["turnStartedAt"] = now

    if state in ("done", "interrupted") and event == "Stop":
        record["turnEndedAt"] = now

    try:
        common.store_json(path, record)
    except OSError:
        pass


def main():
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        payload = {}
    if isinstance(payload, dict):
        event = str(payload.get("hookEventName") or "")
        conversation_id = str(payload.get("conversationId") or "")
        if conversation_id:
            os.makedirs(common.state_dir(), exist_ok=True)
            path = os.path.join(common.state_dir(), "agy_%s.json" % conversation_id)
            with common.SessionLock(path):
                write_state(path, payload, event, conversation_id)
    # Antigravity strictly parses stdout as protojson; `{}` is always valid.
    print("{}", flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        print("{}", flush=True)
        sys.exit(0)
