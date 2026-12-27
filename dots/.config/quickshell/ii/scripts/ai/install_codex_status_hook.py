#!/usr/bin/env python3
"""Install (or remove) the Dynamic Island's Codex / ChatGPT status hooks.

Merges into `~/.codex/hooks.json` without touching existing user hooks.

    python3 install_codex_status_hook.py           # install
    python3 install_codex_status_hook.py --remove  # remove
    python3 install_codex_status_hook.py --check   # check status
"""
import json
import os
import shutil
import sys
import time

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "codex_status_hook.py")
HOOKS_FILE = os.path.expanduser("~/.codex/hooks.json")

EVENTS = {
    "SessionStart": None,
    "UserPromptSubmit": None,
    "PreToolUse": "*",
    "PostToolUse": "*",
    "Stop": None,
}


def command():
    return "python3 %s" % HOOK


def is_ours(entry):
    for hook in entry.get("hooks", []) or []:
        if "codex_status_hook.py" in str(hook.get("command", "")):
            return True
    return False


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


def install(data):
    hooks = data.setdefault("hooks", {})
    added = []
    for event, matcher in EVENTS.items():
        entries = hooks.setdefault(event, [])
        if any(is_ours(entry) for entry in entries):
            continue
        entry = {
            "hooks": [{
                "type": "command",
                "command": command(),
                "timeout": 5,
            }]
        }
        if matcher:
            entry["matcher"] = matcher
        entries.append(entry)
        added.append(event)
    return added


def remove(data):
    hooks = data.get("hooks", {})
    dropped = []
    for event in list(hooks.keys()):
        kept = [entry for entry in hooks[event] if not is_ours(entry)]
        if len(kept) != len(hooks[event]):
            dropped.append(event)
        if kept:
            hooks[event] = kept
        else:
            del hooks[event]
    return dropped


def check(data):
    hooks = data.get("hooks", {})
    return sorted(event for event, entries in hooks.items()
                  if any(is_ours(entry) for entry in entries))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "--install"
    try:
        data = load()
    except ValueError as error:
        print("~/.codex/hooks.json is not valid JSON (%s); not touching it." % error)
        return 1

    if mode == "--check":
        installed = check(data)
        print("installed for: " + (", ".join(installed) if installed else "(nothing)"))
        return 0

    if mode == "--remove":
        dropped = remove(data)
        if not dropped:
            print("nothing to remove")
            return 0
        save(data)
        print("removed from: " + ", ".join(dropped))
        return 0

    if not os.path.isfile(HOOK):
        print("hook script missing: " + HOOK)
        return 1

    added = install(data)
    if not added:
        print("already installed")
        return 0
    backup = save(data)
    print("installed for: " + ", ".join(added))
    if backup:
        print("backup: " + backup)
    return 0


if __name__ == "__main__":
    sys.exit(main())
