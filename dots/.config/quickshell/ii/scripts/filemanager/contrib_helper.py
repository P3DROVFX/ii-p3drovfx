#!/usr/bin/env python3
"""One-shot GitHub contributions helper for the ii File Manager Home dashboard.

Backs Phase 8E's 53-week heatmap with **real** data only:

* ``gh api graphql`` contribution calendar (30-minute on-disk cache), and
* a local ``git log`` fallback across the app's tracked repositories when the
  GitHub CLI is unavailable or offline, plus today's real local commits so the
  current square increments live.

Emits one compact JSON line and exits (0 idle child processes).
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

DAYS = 53 * 7
TTL = 1800
QUERY = ("query { viewer { contributionsCollection { contributionCalendar { "
         "totalContributions weeks { contributionDays { date contributionCount } } } } } }")


def emit(obj: dict, rc: int = 0) -> int:
    out = os.fdopen(1, "w", encoding="utf-8", closefd=False)
    out.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    out.flush()
    return rc


def cache_path() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
    return Path(base) / "ii-filemanager" / "gh-contrib-cache.json"


def today_iso() -> str:
    return date.today().isoformat()


def normalize_days(raw: list[int]) -> list[int]:
    out = [max(0, int(v)) for v in raw]
    if len(out) > DAYS:
        out = out[-DAYS:]
    while len(out) < DAYS:
        out.insert(0, 0)
    return out


def github_calendar() -> list[int] | None:
    try:
        proc = subprocess.run(["gh", "api", "graphql", "-f", f"query={QUERY}"],
                              capture_output=True, text=True, timeout=20)
        if proc.returncode != 0:
            return None
        payload = json.loads(proc.stdout)
        cal = payload["data"]["viewer"]["contributionsCollection"]["contributionCalendar"]
        days = [d for week in cal["weeks"] for d in week["contributionDays"]]
        today = today_iso()
        counts = [int(d["contributionCount"]) for d in days if str(d["date"]) <= today]
        return normalize_days(counts)
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return None


def cached_calendar_entry() -> tuple[list[int], str] | None:
    try:
        p = cache_path()
        if not p.is_file() or time.time() - p.stat().st_mtime > TTL:
            return None
        obj = json.loads(p.read_text(encoding="utf-8"))
        days = obj.get("days")
        if isinstance(days, list) and len(days) == DAYS:
            return normalize_days(days), str(obj.get("login") or "")
    except (OSError, ValueError, TypeError):
        pass
    return None


def cached_calendar() -> list[int] | None:
    entry = cached_calendar_entry()
    return entry[0] if entry is not None else None


def save_cache(days: list[int], login: str) -> None:
    try:
        p = cache_path()
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps({"days": days, "login": login, "cachedAt": time.time()},
                                separators=(",", ":")), encoding="utf-8")
    except OSError:
        pass


def git_login() -> str:
    for scope in ("global", None):
        try:
            cmd = ["git", "config"] + (["--global"] if scope else []) + ["user.name"]
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=5)
            name = proc.stdout.strip()
            if name:
                return name
        except (OSError, subprocess.SubprocessError):
            pass
    return ""


def local_calendar(repos: list[str]) -> tuple[list[int], int]:
    """Real per-day commit counts from the app's tracked repositories."""
    counts = [0] * DAYS
    today = date.today()
    start = today - timedelta(days=DAYS - 1)
    since = start.isoformat() + "T00:00:00"
    email = ""
    try:
        proc = subprocess.run(["git", "config", "--global", "user.email"],
                              capture_output=True, text=True, timeout=5)
        email = proc.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    author = ["--author", email] if email else []
    scanned = 0
    for raw in repos[:16]:
        repo = str(raw or "").strip()
        if not repo or not (Path(repo) / ".git").exists():
            continue
        try:
            proc = subprocess.run(
                ["git", "-C", repo, "log", f"--since={since}", "--pretty=format:%cs"]
                + author, capture_output=True, text=True, timeout=15,
            )
            scanned += 1
            for line in proc.stdout.splitlines()[:8000]:
                d = datetime.strptime(line.strip()[:10], "%Y-%m-%d").date()
                idx = (d - start).days
                if 0 <= idx < DAYS:
                    counts[idx] += 1
        except (OSError, ValueError, subprocess.SubprocessError):
            continue
    return counts, scanned


def gh_login() -> str:
    try:
        proc = subprocess.run(["gh", "api", "user", "--jq", ".login"],
                              capture_output=True, text=True, timeout=10)
        return proc.stdout.strip() if proc.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def main() -> int:
    parser = argparse.ArgumentParser(description="Real GitHub contribution calendar for the ii File Manager")
    parser.add_argument("--repos-json", default="[]")
    parser.add_argument("--force", action="store_true", help="Bypass on-disk cache and query GitHub directly")
    args = parser.parse_args()
    try:
        repos = json.loads(args.repos_json)
        if not isinstance(repos, list):
            repos = []
    except ValueError:
        repos = []

    gh_installed = shutil.which("gh") is not None
    local, scanned = local_calendar(repos)
    today_local = local[-1]
    cache_entry = None if args.force else cached_calendar_entry()
    cached = cache_entry is not None
    days = None
    source = "github"
    login = ""
    gh_authenticated = False

    if cache_entry is not None and not args.force:
        days, login = cache_entry
        days = list(days)
        days[-1] += today_local
        source = "cache"
        gh_authenticated = gh_installed and bool(login)
    else:
        days = github_calendar() if gh_installed else None
        if days is not None:
            gh_authenticated = True
            login = gh_login()
            save_cache(days, login)
        else:
            fallback_cache = cached_calendar_entry()
            if fallback_cache is not None:
                days, login = fallback_cache
                days = list(days)
                days[-1] += today_local
                source = "cache"
            else:
                days = local
                login = git_login()
                source = "git-local"

    days = normalize_days(days)
    current = 0
    for i in range(len(days) - 1, -1, -1):
        if days[i] <= 0:
            break
        current += 1
    longest = run = 0
    for value in days:
        run = run + 1 if value > 0 else 0
        longest = max(longest, run)
    return emit({
        "ok": True,
        "backend": "python",
        "source": source,
        "login": login or (gh_login() if gh_authenticated else ""),
        "ghInstalled": gh_installed,
        "ghAuthenticated": gh_authenticated,
        "days": days,
        "total": sum(days[-365:]),
        "maxCount": max(days) if days else 0,
        "currentStreak": current,
        "longestStreak": longest,
        "repositories": scanned,
        "cached": cached,
        "generated": int(time.time()),
    })


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        sys.exit(emit({"ok": False, "error": str(exc)}, 1))
