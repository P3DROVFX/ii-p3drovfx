#!/usr/bin/env python3
"""Shared helpers for Quickshell ii AI status hooks (Claude, Antigravity, Codex).

Keeps tool-detail extraction, atomic state writes, file locking, process ancestry
lookup, and interactive permission/question IPC in one tiny zero-dependency module.
"""
import fcntl
import json
import os
import time

STATE_DIR = os.path.join(
    os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "quickshell", "ai-status")
REQUESTS_DIR = os.path.join(STATE_DIR, "requests")
MONITOR_PID_FILE = os.path.join(STATE_DIR, ".monitor.pid")

# Process names (`comm` is truncated to 15 chars by Linux).
AGENT_COMMS = ("claude", "gemini", "aider", "goose", "codex", "agy",
               "antigravity-cli", "ChatGPT", "code")

MAX_DETAIL_LEN = 56


def state_dir():
    return os.path.join(
        os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "quickshell", "ai-status")


def requests_dir():
    return os.path.join(state_dir(), "requests")


def monitor_pid_file():
    return os.path.join(state_dir(), ".monitor.pid")


def read_comm(pid):
    try:
        with open("/proc/%d/comm" % pid, "r") as handle:
            return handle.read().strip()
    except OSError:
        return ""


def read_ppid(pid):
    try:
        with open("/proc/%d/stat" % pid, "r") as handle:
            content = handle.read()
    except OSError:
        return 0
    close = content.rfind(")")
    if close == -1:
        return 0
    try:
        return int(content[close + 1:].split()[1])
    except (IndexError, ValueError):
        return 0


def pid_alive(pid):
    return pid > 0 and os.path.isdir("/proc/%d" % pid)


def is_monitor_alive():
    """True when ai_status_monitor.py is running and listening for interactive requests."""
    try:
        with open(monitor_pid_file(), "r") as handle:
            pid = int(handle.read().strip())
    except (OSError, ValueError):
        return False
    return pid_alive(pid)


def owning_agent(remembered=0, default_agent="claude", preferred_comms=AGENT_COMMS):
    """Walk process ancestors to find the owning agent (pid, comm)."""
    pid = os.getppid()
    for _ in range(16):
        if pid <= 1:
            break
        comm = read_comm(pid)
        if comm in preferred_comms:
            return pid, comm
        pid = read_ppid(pid)
    comm = read_comm(remembered) if remembered > 0 else ""
    if comm in preferred_comms:
        return remembered, comm
    return 0, default_agent


def load_json(path):
    try:
        with open(path, "r") as handle:
            data = json.load(handle)
            return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def store_json(path, data):
    """Atomic per-PID write so concurrent hooks never publish partial JSON."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "%s.%d.tmp" % (path, os.getpid())
    try:
        with open(tmp, "w") as handle:
            json.dump(data, handle)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            try:
                os.remove(tmp)
            except OSError:
                pass


class SessionLock:
    """Serializes read-modify-write across concurrent hooks for one session."""

    def __init__(self, path):
        self.path = path + ".lock"
        self.handle = None

    def __enter__(self):
        try:
            os.makedirs(os.path.dirname(self.path), exist_ok=True)
            self.handle = open(self.path, "w")
            fcntl.flock(self.handle, fcntl.LOCK_EX)
        except OSError:
            self.handle = None
        return self

    def __exit__(self, *exc):
        if self.handle is None:
            return False
        try:
            fcntl.flock(self.handle, fcntl.LOCK_UN)
            self.handle.close()
        except OSError:
            pass
        return False


def _truncate(text, limit=MAX_DETAIL_LEN):
    text = " ".join(str(text or "").strip().split())
    if len(text) <= limit:
        return text
    return text[:limit - 1].rstrip() + "…"


def _short_path(path, cwd=""):
    raw = str(path or "").strip()
    if not raw:
        return ""
    if cwd:
        try:
            rel = os.path.relpath(raw, cwd)
            if not rel.startswith("..") and len(rel) <= MAX_DETAIL_LEN:
                return rel
        except ValueError:
            pass
    parts = [p for p in raw.replace("\\", "/").split("/") if p]
    if not parts:
        return _truncate(raw)
    if len(parts) >= 2:
        pair = parts[-2] + "/" + parts[-1]
        if len(pair) <= MAX_DETAIL_LEN:
            return pair
    return _truncate(parts[-1])


def _first_present(mapping, *keys):
    if not isinstance(mapping, dict):
        return ""
    for key in keys:
        val = mapping.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip()
    return ""


def extract_tool_detail(tool_name, tool_input, cwd=""):
    """Extract a concise, human-friendly target string from a tool call's arguments.

    Works across Claude Code, Antigravity, and Codex tool schemas.
    """
    if not isinstance(tool_input, dict):
        return ""
    name = str(tool_name or "")
    low = name.lower()

    # File read / write / edit tools
    path = _first_present(
        tool_input,
        "file_path", "path", "Path", "TargetFile", "AbsolutePath",
        "notebook_path", "DirectoryPath", "SearchPath", "dir_path",
    )
    if path and low in (
        "read", "notebookread", "read_file", "view_file", "view_file_outline",
        "view_code_item", "edit", "multiedit", "write", "notebookedit",
        "edit_file", "write_file", "write_to_file", "replace_file_content",
        "multi_replace_file_content", "ls", "list_dir", "apply_patch",
    ):
        return _short_path(path, cwd)

    # Shell / command tools
    cmd = _first_present(tool_input, "command", "CommandLine", "cmd")
    if cmd:
        first_line = cmd.splitlines()[0].strip()
        return _truncate(first_line)

    # Patch text (Codex apply_patch when file_path isn't a separate key)
    patch = _first_present(tool_input, "patch", "input")
    if low == "apply_patch" and patch:
        for line in patch.splitlines():
            for prefix in ("*** Update File: ", "*** Add File: ", "*** Delete File: "):
                if line.startswith(prefix):
                    return _short_path(line[len(prefix):].strip(), cwd)

    # Search / grep / glob tools
    pattern = _first_present(tool_input, "pattern", "Pattern", "Query", "query")
    if pattern:
        if low in ("websearch", "search_web"):
            return _truncate(pattern)
        return _truncate('"%s"' % pattern)

    # Web fetch / URL tools
    url = _first_present(tool_input, "url", "Url")
    if url:
        clean = url.replace("https://", "").replace("http://", "")
        return _truncate(clean)

    # Questions
    questions = tool_input.get("questions")
    if isinstance(questions, list) and questions:
        first_q = questions[0]
        if isinstance(first_q, dict):
            q_text = str(first_q.get("question") or "").strip()
            if q_text:
                return _truncate(q_text)

    # Subagents / tasks
    desc = _first_present(tool_input, "description", "Role", "toolSummary", "prompt", "Prompt")
    if desc:
        return _truncate(desc)

    if path:
        return _short_path(path, cwd)
    return ""


def normalize_questions(raw_questions):
    """Sanitize AskUserQuestion payloads into a compact UI-ready list."""
    result = []
    if not isinstance(raw_questions, list):
        return result
    for item in raw_questions[:4]:
        if not isinstance(item, dict):
            continue
        question = str(item.get("question") or "").strip()
        if not question:
            continue
        options = []
        for opt in (item.get("options") or [])[:6]:
            if isinstance(opt, dict):
                label = str(opt.get("label") or "").strip()
                if label:
                    options.append({
                        "label": label,
                        "description": str(opt.get("description") or "").strip(),
                    })
            elif isinstance(opt, str) and opt.strip():
                options.append({"label": opt.strip(), "description": ""})
        result.append({
            "question": question,
            "header": str(item.get("header") or "").strip(),
            "multiSelect": bool(item.get("multiSelect") or item.get("is_multi_select")),
            "options": options,
        })
    return result


def wait_for_response(req_id, session_path, timeout=110.0, poll=0.15):
    """Wait for the Dynamic Island to write a response file for `req_id`.

    Returns the parsed response dict, or None on timeout or if the session moved on.
    """
    resp_path = os.path.join(requests_dir(), "%s.response.json" % req_id)
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if os.path.isfile(resp_path):
            data = load_json(resp_path)
            try:
                os.remove(resp_path)
            except OSError:
                pass
            return data if data else None
        # If the session was removed or another request superseded this one, bail out.
        if session_path and os.path.isfile(session_path):
            current = load_json(session_path)
            pending = current.get("pendingRequest")
            if isinstance(pending, dict) and pending.get("id") not in (None, "", req_id):
                return None
        time.sleep(poll)
    return None
