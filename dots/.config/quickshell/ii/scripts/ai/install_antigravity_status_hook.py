#!/usr/bin/env python3
"""Install (or remove) the Dynamic Island's Antigravity status hooks.

Merges a `quickshell-ai-status` entry into `~/.gemini/config/hooks.json`, which covers
both Antigravity in VSCode and `agy` CLI globally.

    python3 install_antigravity_status_hook.py           # install
    python3 install_antigravity_status_hook.py --remove  # remove
    python3 install_antigravity_status_hook.py --check   # check status
"""
import json
import os
import shutil
import sys
import time

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "antigravity_status_hook.py")
HOOKS_FILE = os.path.expanduser("~/.gemini/config/hooks.json")
HOOK_KEY = "quickshell-ai-status"


def hook_spec():
    cmd = "python3 %s" % HOOK
    handler = {"type": "command", "command": cmd, "timeout": 5}
    return {
        "enabled": True,
        "SessionStart": [handler],
        "PreInvocation": [handler],
        "PreToolUse": [{"matcher": "*", "hooks": [handler]}],
        "PostToolUse": [{"matcher": "*", "hooks": [handler]}],
        "Stop": [handler],
    }


def load():
    if not os.path.isfile(HOOKS_FILE):
        return {}
    with open(HOOKS_FILE, "r") as handle:
        data = json.load(handle)
        return data if isinstance(data, dict) else {}


def save(data):
    backup = ""
    if os.path.isfile(HOOKS_FILE):
        backup = HOOKS_FILE + ".bak-" + time.strftime("%Y%m%d-%H%M%S")
        shutil.copy2(HOOKS_FILE, backup)
    os.makedirs(os.path.dirname(HOOKS_FILE), exist_ok=True)
    tmp = HOOKS_FILE + ".tmp"
    with open(tmp, "w") as handle:
        json.dump(data, handle, indent=2)
        handle.write("\n")
    os.replace(tmp, HOOKS_FILE)
    return backup


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "--install"
    try:
        data = load()
    except ValueError as error:
        print("~/.gemini/config/hooks.json is not valid JSON (%s); not touching it." % error)
        return 1

    if mode == "--check":
        if HOOK_KEY in data:
            print("installed (%s)" % HOOK_KEY)
        else:
            print("not installed")
        return 0

    if mode == "--remove":
        if HOOK_KEY not in data:
            print("nothing to remove")
            return 0
        del data[HOOK_KEY]
        save(data)
        print("removed %s" % HOOK_KEY)
        return 0

    if not os.path.isfile(HOOK):
        print("hook script missing: " + HOOK)
        return 1

    spec = hook_spec()
    if data.get(HOOK_KEY) == spec:
        print("already installed")
        return 0

    data[HOOK_KEY] = spec
    backup = save(data)
    print("installed %s in %s" % (HOOK_KEY, HOOKS_FILE))
    if backup:
        print("backup: " + backup)
    return 0


if __name__ == "__main__":
    sys.exit(main())
