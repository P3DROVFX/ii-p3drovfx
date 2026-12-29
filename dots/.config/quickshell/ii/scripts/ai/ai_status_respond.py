#!/usr/bin/env python3
"""Write a user decision from the Dynamic Island back to a waiting AI status hook.

Usage:
    ai_status_respond.py <request_id> <action> [answers_json]

Actions:
    allow      Approve a pending tool permission request.
    deny       Deny a pending tool permission request.
    answer     Submit answers for a pending AskUserQuestion request.
    terminal   Hand the request back to the agent's own terminal UI.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ai_status_common as common  # noqa: E402


def main(argv):
    if len(argv) < 3:
        return 2
    req_id = os.path.basename(str(argv[1]).strip())
    action = str(argv[2]).strip()
    if not req_id or action not in ("allow", "deny", "answer", "terminal"):
        return 2

    payload = {"id": req_id, "action": action, "at": time.time()}
    if len(argv) >= 4 and argv[3]:
        try:
            parsed = json.loads(argv[3])
            if isinstance(parsed, dict):
                payload["answers"] = parsed
        except ValueError:
            pass

    resp_path = os.path.join(common.requests_dir(), "%s.response.json" % req_id)
    common.store_json(resp_path, payload)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
