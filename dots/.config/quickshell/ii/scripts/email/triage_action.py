#!/usr/bin/env python3
"""Action executor and local state store (snooze / paid) for Email Task Cards.

Usage:
  triage_action.py list-state
  triage_action.py snooze <message_id> <minutes>
  triage_action.py unsnooze <message_id>
  triage_action.py mark-paid <message_id>
  triage_action.py gh-approve <owner/repo> <pr_number>
  triage_action.py gh-comment <owner/repo> <pr_number> <text>
  triage_action.py gh-react <owner/repo> <pr_number> <reaction>
  triage_action.py copy <text>
  triage_action.py open-url <url>
"""
import json
import os
import shutil
import subprocess
import sys
import time


def _state_path() -> str:
    override = os.environ.get("II_EMAIL_TRIAGE_STATE")
    if override:
        os.makedirs(os.path.dirname(override), exist_ok=True)
        return override
    state_dir = os.path.join(os.path.expanduser("~"), ".local", "state", "quickshell", "user")
    os.makedirs(state_dir, exist_ok=True)
    return os.path.join(state_dir, "email-triage.json")


def _load_state() -> dict:
    path = _state_path()
    if os.path.exists(path):
        try:
            with open(path, "r", encoding="utf-8") as f:
                data = json.load(f)
                if isinstance(data, dict):
                    data.setdefault("snoozed", {})
                    data.setdefault("paid", {})
                    return data
        except Exception:
            pass
    return {"snoozed": {}, "paid": {}}


def _save_state(state: dict) -> None:
    path = _state_path()
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
    os.replace(tmp, path)


def _prune_expired_snoozes(state: dict) -> dict:
    now = int(time.time())
    snoozed = state.get("snoozed") or {}
    active = {k: v for k, v in snoozed.items() if int(v or 0) > now}
    if len(active) != len(snoozed):
        state["snoozed"] = active
        _save_state(state)
    return state


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "Missing action"}))
        sys.exit(1)

    action = sys.argv[1]

    if action == "list-state":
        state = _prune_expired_snoozes(_load_state())
        print(json.dumps({"ok": True, "state": state}))
        return

    if action == "snooze" and len(sys.argv) >= 4:
        msg_id = sys.argv[2]
        minutes = max(1, int(sys.argv[3]))
        until = int(time.time()) + minutes * 60
        state = _load_state()
        state["snoozed"][msg_id] = until
        _save_state(state)
        print(json.dumps({"ok": True, "messageId": msg_id, "until": until, "state": state}))
        return

    if action == "unsnooze" and len(sys.argv) >= 3:
        msg_id = sys.argv[2]
        state = _load_state()
        state["snoozed"].pop(msg_id, None)
        _save_state(state)
        print(json.dumps({"ok": True, "messageId": msg_id, "state": state}))
        return

    if action == "mark-paid" and len(sys.argv) >= 3:
        msg_id = sys.argv[2]
        state = _load_state()
        state["paid"][msg_id] = int(time.time())
        _save_state(state)
        print(json.dumps({"ok": True, "messageId": msg_id, "state": state}))
        return

    if action == "gh-approve" and len(sys.argv) >= 4:
        repo, pr_num = sys.argv[2], sys.argv[3]
        if not shutil.which("gh"):
            print(json.dumps({"ok": False, "error": "GitHub CLI (gh) not installed"}))
            sys.exit(1)
        proc = subprocess.run(
            ["gh", "pr", "review", str(pr_num), "--repo", repo, "--approve"],
            capture_output=True, text=True, timeout=15,
        )
        if proc.returncode == 0:
            print(json.dumps({"ok": True, "message": f"Approved {repo} #{pr_num}"}))
        else:
            print(json.dumps({"ok": False, "error": (proc.stderr or proc.stdout or "gh approve failed").strip()}))
            sys.exit(1)
        return

    if action == "gh-comment" and len(sys.argv) >= 5:
        repo, pr_num, body = sys.argv[2], sys.argv[3], sys.argv[4]
        if not shutil.which("gh"):
            print(json.dumps({"ok": False, "error": "GitHub CLI (gh) not installed"}))
            sys.exit(1)
        proc = subprocess.run(
            ["gh", "pr", "comment", str(pr_num), "--repo", repo, "--body", body],
            capture_output=True, text=True, timeout=15,
        )
        if proc.returncode == 0:
            print(json.dumps({"ok": True, "message": f"Commented on {repo} #{pr_num}"}))
        else:
            print(json.dumps({"ok": False, "error": (proc.stderr or proc.stdout or "gh comment failed").strip()}))
            sys.exit(1)
        return

    if action == "gh-react" and len(sys.argv) >= 5:
        repo, pr_num, reaction = sys.argv[2], sys.argv[3], sys.argv[4]
        if not shutil.which("gh"):
            print(json.dumps({"ok": False, "error": "GitHub CLI (gh) not installed"}))
            sys.exit(1)
        proc = subprocess.run(
            ["gh", "api", f"repos/{repo}/issues/{pr_num}/reactions", "-f", f"content={reaction}"],
            capture_output=True, text=True, timeout=15,
        )
        if proc.returncode == 0:
            print(json.dumps({"ok": True, "message": f"Reacted {reaction} on {repo} #{pr_num}"}))
        else:
            print(json.dumps({"ok": False, "error": (proc.stderr or proc.stdout or "gh react failed").strip()}))
            sys.exit(1)
        return

    if action == "copy" and len(sys.argv) >= 3:
        text = sys.argv[2]
        if shutil.which("wl-copy"):
            subprocess.Popen(["wl-copy", "--", text], start_new_session=True)
            print(json.dumps({"ok": True, "message": "Copied to clipboard"}))
        else:
            print(json.dumps({"ok": False, "error": "wl-copy not available"}))
            sys.exit(1)
        return

    if action == "open-url" and len(sys.argv) >= 3:
        url = sys.argv[2].strip()
        if not (url.startswith("https://") or url.startswith("http://")):
            print(json.dumps({"ok": False, "error": "Unsupported URL scheme"}))
            sys.exit(1)
        subprocess.Popen(["xdg-open", url], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "url": url}))
        return

    print(json.dumps({"ok": False, "error": f"Unknown action or missing args: {action}"}))
    sys.exit(1)


if __name__ == "__main__":
    main()
