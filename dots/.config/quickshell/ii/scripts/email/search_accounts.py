#!/usr/bin/env python3
"""Search every Gmail account at once (Gmail search syntax).

stdin: [{"email": ..., "refreshToken": ...}, ...]
argv:  <query> [max per account, default 8]
stdout: {"messages": [{account, id, subject, from, date, snippet}], "errors": [account, ...]}

Each account runs fetch_emails.py with a SEARCH: label, the same path the
Email app's search uses. An empty query lists the latest inbox messages.
"""
import concurrent.futures
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def search(account, query, limit):
    label = "SEARCH:" + query if query else "INBOX"
    try:
        out = subprocess.run(
            [sys.executable, os.path.join(HERE, "fetch_emails.py"), account["refreshToken"], label, str(limit)],
            capture_output=True, text=True, timeout=25,
        )
        if out.returncode != 0:
            # fetch_emails.py exits 1 when the refresh token is refused.
            return account.get("email", ""), None
        data = json.loads(out.stdout or "{}")
    except (subprocess.TimeoutExpired, json.JSONDecodeError, KeyError):
        return account.get("email", ""), None
    found = []
    for message in data.get("messages", []):
        found.append({
            "account": account.get("email", ""),
            "id": message.get("id", ""),
            "subject": message.get("subject", ""),
            "from": message.get("from", ""),
            "date": message.get("date", ""),
            "snippet": message.get("snippet", ""),
        })
    return account.get("email", ""), found


def main() -> int:
    query = sys.argv[1].strip() if len(sys.argv) > 1 else ""
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 8
    try:
        accounts = [a for a in json.load(sys.stdin) if a.get("refreshToken")]
    except json.JSONDecodeError:
        accounts = []
    messages, errors = [], []
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, len(accounts))) as pool:
        for email, found in pool.map(lambda a: search(a, query, limit), accounts):
            if found is None:
                errors.append(email)
            else:
                messages.extend(found)
    print(json.dumps({"messages": messages, "errors": errors}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
