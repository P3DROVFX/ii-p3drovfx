#!/usr/bin/env python3
"""Asynchronous enrichers for Email Task Cards (GitHub via `gh` CLI, Calendar via `khal.db`).

Usage:
  triage_enrich.py github_pr <owner/repo> <pr_number>
  triage_enrich.py github_comment <owner/repo> <pr_number>
  triage_enrich.py calendar_day <YYYY-MM-DD> <start_HH:MM> <end_HH:MM> [exclude_title] [--khal-db <path>]
"""
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
from datetime import datetime, timezone


def _gh_available() -> bool:
    return shutil.which("gh") is not None


def enrich_github_pr(repo: str, pr_number: str) -> dict:
    if not _gh_available():
        return {"ok": True, "enriched": False, "reason": "gh_not_installed"}
    if not repo or not str(pr_number).isdigit():
        return {"ok": True, "enriched": False, "reason": "invalid_target"}

    fields = "title,additions,deletions,changedFiles,commits,baseRefName,headRefName,statusCheckRollup,url,state,reviewDecision,author"
    try:
        proc = subprocess.run(
            ["gh", "pr", "view", str(pr_number), "--repo", repo, "--json", fields],
            capture_output=True,
            text=True,
            timeout=12,
        )
    except Exception as exc:
        return {"ok": True, "enriched": False, "reason": str(exc)}

    if proc.returncode != 0:
        return {"ok": True, "enriched": False, "reason": (proc.stderr or "gh_failed").strip()[:160]}

    try:
        data = json.loads(proc.stdout)
    except Exception:
        return {"ok": True, "enriched": False, "reason": "invalid_json"}

    # Determine rollup CI state
    checks = data.get("statusCheckRollup") or []
    ci_state = ""
    if checks:
        conclusions = [str(c.get("conclusion") or "").upper() for c in checks]
        states = [str(c.get("state") or c.get("status") or "").upper() for c in checks]
        if any(x in ("FAILURE", "ERROR", "TIMED_OUT", "ACTION_REQUIRED") for x in conclusions + states):
            ci_state = "failing"
        elif any(x in ("PENDING", "IN_PROGRESS", "QUEUED", "EXPECTED") for x in states):
            ci_state = "pending"
        elif any(x in ("SUCCESS", "NEUTRAL", "SKIPPED") for x in conclusions + states):
            ci_state = "passing"

    commits = data.get("commits")
    commits_count = len(commits) if isinstance(commits, list) else int(commits or 0)
    author_obj = data.get("author") or {}
    author_name = author_obj.get("name") or author_obj.get("login") or ""

    return {
        "ok": True,
        "enriched": True,
        "type": "github_pr",
        "data": {
            "title": data.get("title", ""),
            "author": author_name,
            "additions": int(data.get("additions", 0)),
            "deletions": int(data.get("deletions", 0)),
            "changedFiles": int(data.get("changedFiles", 0)),
            "commits": commits_count,
            "baseBranch": data.get("baseRefName", ""),
            "headBranch": data.get("headRefName", ""),
            "ciState": ci_state,
            "prUrl": data.get("url", ""),
            "state": data.get("state", ""),
            "reviewDecision": data.get("reviewDecision", ""),
            "ghAuthenticated": True,
        },
    }


def enrich_github_comment(repo: str, pr_number: str) -> dict:
    if not _gh_available():
        return {"ok": True, "enriched": False, "ghAuthenticated": False}
    try:
        proc = subprocess.run(["gh", "auth", "status"], capture_output=True, text=True, timeout=6)
        authed = proc.returncode == 0
    except Exception:
        authed = False
    return {
        "ok": True,
        "enriched": authed,
        "type": "github_comment",
        "data": {"ghAuthenticated": authed, "repo": repo, "prNumber": int(pr_number) if str(pr_number).isdigit() else 0},
    }


def _hhmm_to_min(hhmm: str) -> int:
    m = re.match(r"^(\d{1,2}):(\d{2})$", (hhmm or "").strip())
    if not m:
        return -1
    return int(m.group(1)) * 60 + int(m.group(2))


def _min_to_hhmm(minutes: int) -> str:
    h = max(0, min(23, minutes // 60))
    m = max(0, min(59, minutes % 60))
    return f"{h:02d}:{m:02d}"


def _extract_vevent_summary(item_ics: str) -> str:
    m = re.search(r"^SUMMARY(?:;[^:]*)?:(.*)$", item_ics or "", re.M | re.I)
    if not m:
        return "Busy"
    return m.group(1).strip().replace(r"\,", ",").replace(r"\;", ";")


def enrich_calendar_day(iso_date: str, start_hhmm: str, end_hhmm: str, exclude_title: str = "", khal_db_path: str = "") -> dict:
    db_path = khal_db_path or os.path.expanduser("~/.cache/khal/khal.db")
    start_min = _hhmm_to_min(start_hhmm)
    end_min = _hhmm_to_min(end_hhmm)
    if not iso_date or not os.path.exists(db_path):
        return {
            "ok": True,
            "enriched": False,
            "type": "calendar_day",
            "data": {"timelineEvents": [], "clashes": []},
        }

    try:
        day_dt = datetime.strptime(iso_date, "%Y-%m-%d").astimezone()
        day_start_ts = int(day_dt.replace(hour=0, minute=0, second=0, microsecond=0).timestamp())
        day_end_ts = day_start_ts + 86400
    except Exception:
        return {"ok": True, "enriched": False, "type": "calendar_day", "data": {"timelineEvents": [], "clashes": []}}

    events = []
    clashes = []
    exclude_norm = (exclude_title or "").strip().lower()

    try:
        uri = f"file:{db_path}?mode=ro"
        conn = sqlite3.connect(uri, uri=True, timeout=3)
        rows = conn.execute(
            """SELECT r.dtstart, r.dtend, e.item
               FROM recs_loc r
               JOIN events e ON r.href = e.href AND r.calendar = e.calendar
               WHERE r.dtend > ? AND r.dtstart < ?
               ORDER BY r.dtstart ASC""",
            (day_start_ts, day_end_ts),
        ).fetchall()
        conn.close()

        for dtstart, dtend, item_ics in rows:
            s_dt = datetime.fromtimestamp(int(dtstart)).astimezone()
            e_dt = datetime.fromtimestamp(int(dtend)).astimezone()
            s_m = max(0, (s_dt.hour * 60 + s_dt.minute) if s_dt.strftime("%Y-%m-%d") == iso_date else 0)
            e_m = min(1440, (e_dt.hour * 60 + e_dt.minute) if e_dt.strftime("%Y-%m-%d") == iso_date else 1440)
            if e_m <= s_m:
                continue
            title = _extract_vevent_summary(item_ics)
            if exclude_norm and title.strip().lower() == exclude_norm and s_m == start_min:
                continue
            ev_obj = {
                "title": title,
                "startMinutes": s_m,
                "endMinutes": e_m,
                "startTime": _min_to_hhmm(s_m),
                "endTime": _min_to_hhmm(e_m),
            }
            events.append(ev_obj)
            if start_min >= 0 and end_min > start_min and s_m < end_min and e_m > start_min:
                clashes.append(ev_obj)
    except Exception as exc:
        return {"ok": True, "enriched": False, "reason": str(exc), "type": "calendar_day", "data": {"timelineEvents": [], "clashes": []}}

    return {
        "ok": True,
        "enriched": True,
        "type": "calendar_day",
        "data": {
            "timelineEvents": events,
            "clashes": clashes,
        },
    }


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "Missing enricher type"}))
        sys.exit(1)

    kind = sys.argv[1]
    if kind == "github_pr" and len(sys.argv) >= 4:
        print(json.dumps(enrich_github_pr(sys.argv[2], sys.argv[3])))
    elif kind == "github_comment" and len(sys.argv) >= 4:
        print(json.dumps(enrich_github_comment(sys.argv[2], sys.argv[3])))
    elif kind == "calendar_day" and len(sys.argv) >= 5:
        exclude = ""
        khal_db = ""
        args = sys.argv[5:]
        i = 0
        while i < len(args):
            if args[i] == "--khal-db" and i + 1 < len(args):
                khal_db = args[i + 1]
                i += 2
            elif not exclude:
                exclude = args[i]
                i += 1
            else:
                i += 1
        print(json.dumps(enrich_calendar_day(sys.argv[2], sys.argv[3], sys.argv[4], exclude, khal_db)))
    else:
        print(json.dumps({"ok": False, "error": f"Invalid arguments for {kind}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
