#!/usr/bin/env python3
"""
Real local Git + GitHub (`gh` CLI) backend for the standalone File Manager app.
Zero fake data, explicit subprocess timeouts, disk-cached GitHub metadata.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
import sys
import time
from pathlib import Path
from typing import Any

CACHE_DIR = Path.home() / ".cache" / "ii-filemanager"
GH_CACHE_PATH = CACHE_DIR / "gh-cache.json"
GH_CACHE_TTL_SEC = 600  # 10 minutes

LANG_COLORS = {
    "TypeScript": "#5b9bd5",
    "JavaScript": "#e8c25a",
    "CSS": "#a074c4",
    "QML": "#6dbf73",
    "Shell": "#9ecb6b",
    "Kotlin": "#b28bf5",
    "Python": "#e8c25a",
    "Astro": "#ef8a5a",
    "Jupyter Notebook": "#e98d4e",
    "Java": "#c9925b",
    "C++": "#f34b7d",
    "C": "#555555",
    "Rust": "#dea584",
    "Go": "#00add8",
    "Lua": "#000080",
    "HTML": "#e34c26",
    "Markdown": "#083fa1",
}

HUES = ["primary", "tertiary", "blue", "amber", "rose", "violet"]
SHAPES = ["clover4", "sunny", "flower", "cookie6", "pentagon", "pill", "arch", "softburst"]

GITIGNORE_TEMPLATES = {
    "Node": "node_modules/\ndist/\n.env\n.env.local\n*.log\n",
    "Python": "__pycache__/\n*.py[cod]\n.venv/\nvenv/\n.env\ndist/\nbuild/\n",
    "Android": ".gradle/\nbuild/\nlocal.properties\n*.iml\n.idea/\n",
}


def run_cmd(
    args: list[str],
    cwd: str | None = None,
    timeout: int = 15,
) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            args,
            cwd=cwd,
            capture_output=True,
            text=True,
            timeout=timeout,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"},
        )
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired:
        return 124, "", "Command timed out"
    except FileNotFoundError:
        return 127, "", f"Command not found: {args[0]}"
    except Exception as exc:
        return 1, "", str(exc)


def load_gh_cache() -> dict[str, Any]:
    try:
        if GH_CACHE_PATH.exists():
            return json.loads(GH_CACHE_PATH.read_text(encoding="utf-8"))
    except Exception:
        pass
    return {}


def save_gh_cache(cache: dict[str, Any]) -> None:
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        tmp = GH_CACHE_PATH.with_suffix(".tmp")
        tmp.write_text(json.dumps(cache), encoding="utf-8")
        tmp.replace(GH_CACHE_PATH)
    except Exception:
        pass


def get_identity() -> dict[str, Any]:
    _, name, _ = run_cmd(["git", "config", "--global", "user.name"], timeout=5)
    _, email, _ = run_cmd(["git", "config", "--global", "user.email"], timeout=5)
    _, gpg_fmt, _ = run_cmd(["git", "config", "--global", "gpg.format"], timeout=5)
    _, signing_key, _ = run_cmd(["git", "config", "--global", "user.signingkey"], timeout=5)
    _, gpg_sign, _ = run_cmd(["git", "config", "--global", "commit.gpgsign"], timeout=5)

    user_name = name.strip() or os.environ.get("USER", "user")
    user_email = email.strip()

    signing = "Not configured"
    if signing_key.strip():
        fmt = gpg_fmt.strip().upper() or "GPG"
        if fmt == "SSH":
            signing = "SSH key · verified" if gpg_sign.strip() == "true" else "SSH key configured"
        else:
            signing = f"{fmt} key · configured"

    gh_logged_in = False
    gh_user = ""
    gh_protocol = ""
    gh_status = "Not signed in (gh CLI)"

    rc, out, err = run_cmd(["gh", "auth", "status"], timeout=8)
    combined = (out + "\n" + err).strip()
    if rc == 0:
        gh_logged_in = True
        m_user = re.search(r"Logged in to [^\s]+ account ([^\s(]+)", combined)
        if not m_user:
            m_user = re.search(r"Logged in to [^\s]+ as ([^\s(]+)", combined)
        if m_user:
            gh_user = m_user.group(1).strip()
        m_proto = re.search(r"Git operations protocol:\s*(\w+)", combined, re.IGNORECASE)
        if m_proto:
            gh_protocol = m_proto.group(1).upper()
        else:
            gh_protocol = "HTTPS"
        gh_status = f"github.com/{gh_user} · {gh_protocol}" if gh_user else "Signed in"
    elif rc == 127:
        gh_status = "gh CLI not installed"

    return {
        "userName": user_name,
        "userEmail": user_email,
        "signing": signing,
        "ghLoggedIn": gh_logged_in,
        "ghUser": gh_user,
        "ghProtocol": gh_protocol,
        "ghStatus": gh_status,
    }


def parse_github_owner_repo(remote_url: str) -> tuple[str, str]:
    u = remote_url.strip()
    if not u:
        return "", ""
    m = re.search(r"github\.com[:/]([^/]+)/([^/\s]+?)(?:\.git)?$", u)
    if m:
        return m.group(1), m.group(2)
    return "", ""


def stable_pick(seed_str: str, items: list[str]) -> str:
    h = int(hashlib.sha1(seed_str.encode("utf-8")).hexdigest()[:8], 16)
    return items[h % len(items)]


def fetch_gh_metadata(owner: str, name: str, cache: dict[str, Any]) -> dict[str, Any]:
    key = f"{owner}/{name}"
    now = time.time()
    entry = cache.get(key)
    if isinstance(entry, dict) and (now - entry.get("ts", 0)) < GH_CACHE_TTL_SEC:
        return entry.get("data", {})

    data: dict[str, Any] = {}
    rc, out, _ = run_cmd(
        [
            "gh",
            "repo",
            "view",
            key,
            "--json",
            "description,isPrivate,stargazerCount,forkCount,issues,languages,latestRelease",
        ],
        timeout=12,
    )
    if rc == 0 and out.strip():
        try:
            raw = json.loads(out)
            data["desc"] = raw.get("description") or ""
            data["visibility"] = "private" if raw.get("isPrivate") else "public"
            data["stars"] = int(raw.get("stargazerCount") or 0)
            data["forks"] = int(raw.get("forkCount") or 0)
            issues_obj = raw.get("issues") or {}
            data["issues"] = int(issues_obj.get("totalCount") or 0)
            rel = raw.get("latestRelease") or {}
            data["release"] = rel.get("tagName") or ""

            langs_raw = raw.get("languages") or []
            total_bytes = sum(int(x.get("size") or 0) for x in langs_raw)
            langs = []
            if total_bytes > 0:
                for x in sorted(langs_raw, key=lambda i: int(i.get("size") or 0), reverse=True)[:5]:
                    node = x.get("node") or {}
                    lname = node.get("name") or "Other"
                    pct = max(1, round(int(x.get("size") or 0) * 100 / total_bytes))
                    langs.append({
                        "name": lname,
                        "color": LANG_COLORS.get(lname, "#8b949e"),
                        "pct": pct,
                    })
            data["langs"] = langs
        except Exception:
            pass

    # PRs
    rc_pr, out_pr, _ = run_cmd(
        [
            "gh",
            "pr",
            "list",
            "-R",
            key,
            "--state",
            "all",
            "--limit",
            "20",
            "--json",
            "number,title,state,isDraft,headRefName,author,createdAt,comments,additions,deletions,statusCheckRollup,url",
        ],
        timeout=12,
    )
    prs = []
    if rc_pr == 0 and out_pr.strip():
        try:
            now_ts = time.time()
            for p in json.loads(out_pr):
                st = (p.get("state") or "OPEN").lower()
                if p.get("isDraft") and st == "open":
                    st = "draft"
                elif st == "merged":
                    st = "merged"
                elif st == "closed":
                    continue
                created = p.get("createdAt") or ""
                when_min = 0
                if created:
                    try:
                        from datetime import datetime
                        dt = datetime.fromisoformat(created.replace("Z", "+00:00"))
                        when_min = max(1, int((now_ts - dt.timestamp()) / 60))
                    except Exception:
                        when_min = 0
                rollup = p.get("statusCheckRollup") or []
                checks_state = "passing"
                for c in rollup:
                    concl = (c.get("conclusion") or "").upper()
                    cstate = (c.get("status") or c.get("state") or "").upper()
                    if concl in ("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED"):
                        checks_state = "failing"
                        break
                    if cstate in ("IN_PROGRESS", "QUEUED", "PENDING"):
                        checks_state = "pending"
                prs.append({
                    "num": int(p.get("number") or 0),
                    "title": p.get("title") or "",
                    "state": st,
                    "from": p.get("headRefName") or "",
                    "author": (p.get("author") or {}).get("login") or "unknown",
                    "when": when_min,
                    "comments": len(p.get("comments") or []),
                    "checks": checks_state,
                    "add": int(p.get("additions") or 0),
                    "del": int(p.get("deletions") or 0),
                    "url": p.get("url") or "",
                })
        except Exception:
            pass
    data["prs"] = prs

    # Actions runs for CI status
    rc_ci, out_ci, _ = run_cmd(
        [
            "gh",
            "run",
            "list",
            "-R",
            key,
            "--limit",
            "5",
            "--json",
            "name,status,conclusion,createdAt,updatedAt",
        ],
        timeout=12,
    )
    ci_state = "unknown"
    checks_list = []
    if rc_ci == 0 and out_ci.strip():
        try:
            runs = json.loads(out_ci)
            if runs:
                any_fail = False
                any_run = False
                for r in runs[:4]:
                    st = (r.get("status") or "").lower()
                    concl = (r.get("conclusion") or "").lower()
                    ok = concl == "success"
                    if st in ("in_progress", "queued", "waiting"):
                        any_run = True
                    elif concl in ("failure", "timed_out", "cancelled"):
                        any_fail = True
                    checks_list.append({
                        "name": r.get("name") or "workflow",
                        "ok": ok,
                        "state": "running" if st in ("in_progress", "queued") else ("passed" if ok else "failed"),
                        "duration": "",
                    })
                if any_fail:
                    ci_state = "failing"
                elif any_run:
                    ci_state = "running"
                else:
                    ci_state = "passing"
        except Exception:
            pass
    data["ci"] = ci_state
    data["checks"] = checks_list

    if data:
        cache[key] = {"ts": now, "data": data}
        save_gh_cache(cache)
    return data


def inspect_repo(repo_path: str, gh_logged_in: bool, gh_cache: dict[str, Any], fast: bool = False) -> dict[str, Any] | None:
    p = Path(repo_path).expanduser().resolve()
    if not p.is_dir():
        return None
    rc_top, top_out, _ = run_cmd(["git", "rev-parse", "--show-toplevel"], cwd=str(p), timeout=5)
    if rc_top != 0:
        return None

    repo_str = str(p)
    folder_name = p.name

    # Remote URL
    _, remote_out, _ = run_cmd(["git", "remote", "get-url", "origin"], cwd=repo_str, timeout=5)
    remote_url = remote_out.strip()
    gh_owner, gh_name = parse_github_owner_repo(remote_url)

    # Current branch
    _, branch_out, _ = run_cmd(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=repo_str, timeout=5)
    current_branch = branch_out.strip() or "main"

    # Default branch
    _, def_out, _ = run_cmd(["git", "symbolic-ref", "refs/remotes/origin/HEAD"], cwd=repo_str, timeout=5)
    default_branch = def_out.strip().split("/")[-1] if def_out.strip() else ""
    if not default_branch:
        rc_m, _, _ = run_cmd(["git", "show-ref", "--verify", "--quiet", "refs/heads/main"], cwd=repo_str, timeout=5)
        if rc_m == 0:
            default_branch = "main"
        else:
            rc_ms, _, _ = run_cmd(["git", "show-ref", "--verify", "--quiet", "refs/heads/master"], cwd=repo_str, timeout=5)
            default_branch = "master" if rc_ms == 0 else current_branch

    # Ahead / behind upstream
    ahead = 0
    behind = 0
    rc_ab, ab_out, _ = run_cmd(["git", "rev-list", "--left-right", "--count", "@{u}...HEAD"], cwd=repo_str, timeout=5)
    if rc_ab == 0 and ab_out.strip():
        parts = ab_out.strip().split()
        if len(parts) == 2:
            behind = int(parts[0])
            ahead = int(parts[1])

    # Unpushed commit hashes
    unpushed_hashes: set[str] = set()
    rc_up, up_out, _ = run_cmd(["git", "rev-list", "@{u}..HEAD"], cwd=repo_str, timeout=5)
    if rc_up == 0:
        for line in up_out.splitlines():
            h = line.strip()
            if h:
                unpushed_hashes.add(h[:7])

    # Status + diff numstat
    changes: list[dict[str, Any]] = []
    staged_stats: dict[str, tuple[int, int]] = {}
    unstaged_stats: dict[str, tuple[int, int]] = {}

    _, st_num, _ = run_cmd(["git", "diff", "--cached", "--numstat"], cwd=repo_str, timeout=8)
    for line in st_num.splitlines():
        parts = line.split("\t")
        if len(parts) >= 3:
            a = int(parts[0]) if parts[0].isdigit() else 0
            d = int(parts[1]) if parts[1].isdigit() else 0
            staged_stats[parts[2]] = (a, d)

    _, un_num, _ = run_cmd(["git", "diff", "--numstat"], cwd=repo_str, timeout=8)
    for line in un_num.splitlines():
        parts = line.split("\t")
        if len(parts) >= 3:
            a = int(parts[0]) if parts[0].isdigit() else 0
            d = int(parts[1]) if parts[1].isdigit() else 0
            unstaged_stats[parts[2]] = (a, d)

    _, status_out, _ = run_cmd(["git", "status", "--porcelain=v1"], cwd=repo_str, timeout=8)
    for line in status_out.splitlines():
        if len(line) < 4:
            continue
        x = line[0]
        y = line[1]
        fpath = line[3:].strip()
        if " -> " in fpath:
            fpath = fpath.split(" -> ")[-1]
        if x == "?" and y == "?":
            changes.append({"path": fpath, "status": "?", "add": 0, "del": 0, "staged": False})
        else:
            if x not in (" ", "?"):
                a, d = staged_stats.get(fpath, (0, 0))
                st = x if x in ("M", "A", "D") else "M"
                changes.append({"path": fpath, "status": st, "add": a, "del": d, "staged": True})
            if y not in (" ", "?"):
                a, d = unstaged_stats.get(fpath, (0, 0))
                st = y if y in ("M", "A", "D") else "M"
                changes.append({"path": fpath, "status": st, "add": a, "del": d, "staged": False})

    # Branches
    branches: list[dict[str, Any]] = []
    now_ts = time.time()
    _, br_out, _ = run_cmd(
        ["git", "for-each-ref", "--sort=-committerdate", "--format=%(refname:short)\t%(committerdate:unix)", "refs/heads"],
        cwd=repo_str,
        timeout=8,
    )
    for line in br_out.splitlines()[:30]:
        parts = line.split("\t")
        if not parts or not parts[0]:
            continue
        bname = parts[0]
        bts = int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else int(now_ts)
        b_ahead = 0
        b_behind = 0
        if bname != default_branch:
            rc_bab, bab_out, _ = run_cmd(
                ["git", "rev-list", "--left-right", "--count", f"{default_branch}...{bname}"],
                cwd=repo_str,
                timeout=5,
            )
            if rc_bab == 0 and bab_out.strip():
                bp = bab_out.strip().split()
                if len(bp) == 2:
                    b_behind = int(bp[0])
                    b_ahead = int(bp[1])
        branches.append({
            "name": bname,
            "ahead": b_ahead,
            "behind": b_behind,
            "last": max(1, int((now_ts - bts) / 60)),
            "protected": bname == default_branch,
        })

    # Commits (up to 60)
    commits: list[dict[str, Any]] = []
    sep = "\x1f"
    fmt = f"%h{sep}%s{sep}%an{sep}%at{sep}%D{sep}%p"
    _, log_out, _ = run_cmd(
        ["git", "log", "-n", "60", f"--format=COMMIT:{fmt}", "--shortstat"],
        cwd=repo_str,
        timeout=10,
    )
    cur_commit: dict[str, Any] | None = None
    for line in log_out.splitlines():
        if line.startswith("COMMIT:"):
            if cur_commit:
                commits.append(cur_commit)
            parts = line[7:].split(sep)
            chash = parts[0] if len(parts) > 0 else ""
            cmsg = parts[1] if len(parts) > 1 else ""
            cauthor = parts[2] if len(parts) > 2 else "unknown"
            cts = int(parts[3]) if len(parts) > 3 and parts[3].isdigit() else int(now_ts)
            crefs = parts[4] if len(parts) > 4 else ""
            cparents = parts[5].split() if len(parts) > 5 and parts[5].strip() else []

            tag = ""
            m_tag = re.search(r"tag:\s*([^,\s]+)", crefs)
            if m_tag:
                tag = m_tag.group(1)

            cbranch = current_branch
            if default_branch in crefs:
                cbranch = default_branch
            merge_branch = ""
            if len(cparents) > 1:
                m_m = re.search(r"Merge (?:branch|pull request #\d+ from) '?([^\s']+)'?", cmsg)
                if m_m:
                    merge_branch = m_m.group(1)

            cur_commit = {
                "id": f"{repo_str}:{chash}",
                "hash": chash,
                "msg": cmsg,
                "author": cauthor,
                "when": max(1, int((now_ts - cts) / 60)),
                "branch": cbranch,
                "add": 0,
                "del": 0,
                "files": 0,
                "pushed": chash not in unpushed_hashes,
                "merge": merge_branch,
                "tag": tag,
            }
        elif cur_commit and ("changed" in line or "insertion" in line or "deletion" in line):
            m_f = re.search(r"(\d+)\s+file", line)
            m_a = re.search(r"(\d+)\s+insertion", line)
            m_d = re.search(r"(\d+)\s+deletion", line)
            if m_f:
                cur_commit["files"] = int(m_f.group(1))
            if m_a:
                cur_commit["add"] = int(m_a.group(1))
            if m_d:
                cur_commit["del"] = int(m_d.group(1))
    if cur_commit:
        commits.append(cur_commit)

    # 12-week commit sparkline (real counts across full 12-week window, not capped by -n 60)
    weekly = [0] * 12
    rc_wk, wk_out, _ = run_cmd(
        ["git", "log", "--since=84 days ago", "--format=%at"],
        cwd=repo_str,
        timeout=8,
    )
    if rc_wk == 0 and wk_out.strip():
        for line in wk_out.splitlines():
            s = line.strip()
            if s.isdigit():
                age_sec = max(0, now_ts - int(s))
                wk = int(age_sec // (86400 * 7))
                if 0 <= wk < 12:
                    weekly[11 - wk] += 1
    else:
        for c in commits:
            wk = c["when"] // (60 * 24 * 7)
            if 0 <= wk < 12:
                weekly[11 - wk] += 1
    # Last fetch time
    fetch_head = p / ".git" / "FETCH_HEAD"
    fetched_min = 0
    if fetch_head.exists():
        try:
            fetched_min = max(1, int((now_ts - fetch_head.stat().st_mtime) / 60))
        except Exception:
            fetched_min = 0
    gh_data: dict[str, Any] = {}
    gh_stale = False
    if gh_owner and gh_name:
        key = f"{gh_owner}/{gh_name}"
        entry = gh_cache.get(key)
        if fast:
            if isinstance(entry, dict):
                gh_data = entry.get("data", {})
                if (time.time() - entry.get("ts", 0)) >= GH_CACHE_TTL_SEC:
                    gh_stale = True
            else:
                gh_stale = True
        elif gh_logged_in:
            gh_data = fetch_gh_metadata(gh_owner, gh_name, gh_cache)
    return {
        "id": repo_str,
        "folder": repo_str,
        "name": gh_name or folder_name,
        "owner": gh_owner or "local",
        "remoteUrl": remote_url,
        "desc": gh_data.get("desc", ""),
        "visibility": gh_data.get("visibility", "private" if not remote_url else "public"),
        "defaultBranch": default_branch,
        "branch": current_branch,
        "branches": branches,
        "commits": commits,
        "prs": gh_data.get("prs", []),
        "changes": changes,
        "ahead": ahead,
        "behind": behind,
        "stars": gh_data.get("stars", 0),
        "forks": gh_data.get("forks", 0),
        "issues": gh_data.get("issues", 0),
        "ci": gh_data.get("ci", "unknown"),
        "checks": gh_data.get("checks", []),
        "fetched": fetched_min,
        "langs": gh_data.get("langs", []),
        "release": gh_data.get("release", ""),
        "weekly": weekly,
        "hue": stable_pick(repo_str, HUES),
        "shape": stable_pick(repo_str + ":shape", SHAPES),
        "_ghStale": gh_stale,
    }


def cmd_identity(_args: argparse.Namespace) -> None:
    print(json.dumps({"ok": True, "identity": get_identity()}))


def cmd_summary(args: argparse.Namespace) -> None:
    fast = bool(getattr(args, "fast", False))
    gh_cache = load_gh_cache()
    if fast and isinstance(gh_cache.get("_identity"), dict) and (time.time() - gh_cache["_identity"].get("ts", 0)) < GH_CACHE_TTL_SEC:
        identity = gh_cache["_identity"]["data"]
    else:
        identity = get_identity()
        gh_cache["_identity"] = {"ts": time.time(), "data": identity}
        save_gh_cache(gh_cache)

    repo_paths = list(args.repos)
    repos = []
    if len(repo_paths) <= 1:
        for rp in repo_paths:
            info = inspect_repo(rp, identity["ghLoggedIn"], gh_cache, fast=fast)
            if info:
                repos.append(info)
    else:
        with ThreadPoolExecutor(max_workers=min(6, len(repo_paths))) as ex:
            futs = [ex.submit(inspect_repo, rp, identity["ghLoggedIn"], gh_cache, fast) for rp in repo_paths]
            for fut in futs:
                info = fut.result()
                if info:
                    repos.append(info)
    gh_stale = any(r.pop("_ghStale", False) for r in repos)
    print(json.dumps({"ok": True, "identity": identity, "repos": repos, "ghStale": gh_stale}))


def cmd_scan_candidates(args: argparse.Namespace) -> None:
    tracked = {str(Path(p).expanduser().resolve()) for p in args.tracked}
    home = Path.home()
    pools = [home / "Projects", home / "Downloads", home / "Documents", home]
    skip_names = {"Documents", "Desktop", "Downloads", "Pictures", "Music", "Videos", "Projects", "Public", "Templates"}
    out = []
    seen = set()
    for pool in pools:
        if not pool.is_dir():
            continue
        try:
            for entry in sorted(pool.iterdir(), key=lambda x: x.name.lower()):
                if not entry.is_dir() or entry.name.startswith("."):
                    continue
                if pool == home and entry.name in skip_names:
                    continue
                resolved = str(entry.resolve())
                if resolved in tracked or resolved in seen:
                    continue
                seen.add(resolved)
                has_git = (entry / ".git").exists()
                out.append({
                    "path": resolved,
                    "name": entry.name,
                    "hasGit": has_git,
                    "hue": stable_pick(resolved, HUES),
                })
                if len(out) >= 24:
                    break
        except PermissionError:
            continue
        if len(out) >= 24:
            break
    print(json.dumps({"ok": True, "candidates": out}))


def cmd_stage(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    staged = bool(args.staged)
    if args.file:
        cmd = ["git", "add", "--", args.file] if staged else ["git", "reset", "HEAD", "--", args.file]
    else:
        cmd = ["git", "add", "-A"] if staged else ["git", "reset", "HEAD"]
    rc, _, err = run_cmd(cmd, cwd=repo, timeout=15)
    print(json.dumps({"ok": rc == 0, "error": err.strip()}))


def cmd_discard(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    fpath = args.file
    # Check if tracked
    rc_ls, out_ls, _ = run_cmd(["git", "ls-files", "--", fpath], cwd=repo, timeout=5)
    if rc_ls == 0 and out_ls.strip():
        rc, _, err = run_cmd(["git", "checkout", "--", fpath], cwd=repo, timeout=15)
        print(json.dumps({"ok": rc == 0, "error": err.strip()}))
    else:
        target = Path(repo) / fpath
        try:
            if target.is_file() or target.is_symlink():
                target.unlink()
            print(json.dumps({"ok": True, "error": ""}))
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}))


def cmd_commit(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    rc, out, err = run_cmd(["git", "commit", "-m", args.message], cwd=repo, timeout=20)
    print(json.dumps({"ok": rc == 0, "output": out.strip(), "error": err.strip()}))


def cmd_checkout(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    rc, _, err = run_cmd(["git", "checkout", args.branch], cwd=repo, timeout=15)
    print(json.dumps({"ok": rc == 0, "error": err.strip()}))


def cmd_create_branch(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    rc, _, err = run_cmd(["git", "checkout", "-b", args.branch], cwd=repo, timeout=15)
    print(json.dumps({"ok": rc == 0, "error": err.strip()}))


def cmd_git_op(args: argparse.Namespace) -> None:
    repo = str(Path(args.repo).expanduser().resolve())
    op = args.op
    if op == "fetch":
        cmd = ["git", "fetch", "--all", "--prune"]
    elif op == "pull":
        cmd = ["git", "pull"]
    elif op == "push":
        cmd = ["git", "push"]
    else:
        print(json.dumps({"ok": False, "error": f"Unknown op: {op}"}))
        return
    rc, out, err = run_cmd(cmd, cwd=repo, timeout=30)
    print(json.dumps({"ok": rc == 0, "output": out.strip(), "error": err.strip()}))


def cmd_register(args: argparse.Namespace) -> None:
    folder = Path(args.folder).expanduser().resolve()
    if not folder.is_dir():
        print(json.dumps({"ok": False, "error": "Folder does not exist"}))
        return
    repo_str = str(folder)
    has_git = (folder / ".git").exists()
    if not has_git:
        rc, _, err = run_cmd(["git", "init", "-b", args.branch], cwd=repo_str, timeout=10)
        if rc != 0:
            print(json.dumps({"ok": False, "error": err.strip()}))
            return
        if args.ignore in GITIGNORE_TEMPLATES and not (folder / ".gitignore").exists():
            (folder / ".gitignore").write_text(GITIGNORE_TEMPLATES[args.ignore], encoding="utf-8")
        if args.readme and not (folder / "README.md").exists():
            (folder / "README.md").write_text(f"# {args.name}\n", encoding="utf-8")
        run_cmd(["git", "add", "-A"], cwd=repo_str, timeout=15)
        run_cmd(["git", "commit", "-m", "Initial commit"], cwd=repo_str, timeout=15)

    if args.push:
        vis_flag = "--private" if args.visibility == "private" else "--public"
        rc_gh, _, err_gh = run_cmd(
            ["gh", "repo", "create", args.name, vis_flag, "--source=.", "--push"],
            cwd=repo_str,
            timeout=30,
        )
        if rc_gh != 0:
            print(json.dumps({"ok": True, "path": repo_str, "warning": err_gh.strip()}))
            return

    print(json.dumps({"ok": True, "path": repo_str}))


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("identity")

    p_sum = sub.add_parser("summary")
    p_sum.add_argument("--fast", action="store_true")
    p_sum.add_argument("repos", nargs="*")
    p_cand = sub.add_parser("scan-candidates")
    p_cand.add_argument("tracked", nargs="*")

    p_st = sub.add_parser("stage")
    p_st.add_argument("--repo", required=True)
    p_st.add_argument("--file", default="")
    p_st.add_argument("--staged", type=int, required=True)

    p_disc = sub.add_parser("discard")
    p_disc.add_argument("--repo", required=True)
    p_disc.add_argument("--file", required=True)

    p_cm = sub.add_parser("commit")
    p_cm.add_argument("--repo", required=True)
    p_cm.add_argument("--message", required=True)

    p_co = sub.add_parser("checkout")
    p_co.add_argument("--repo", required=True)
    p_co.add_argument("--branch", required=True)

    p_cb = sub.add_parser("create-branch")
    p_cb.add_argument("--repo", required=True)
    p_cb.add_argument("--branch", required=True)

    p_op = sub.add_parser("git-op")
    p_op.add_argument("--repo", required=True)
    p_op.add_argument("--op", required=True)

    p_reg = sub.add_parser("register")
    p_reg.add_argument("--folder", required=True)
    p_reg.add_argument("--name", required=True)
    p_reg.add_argument("--branch", default="main")
    p_reg.add_argument("--visibility", default="public")
    p_reg.add_argument("--readme", type=int, default=1)
    p_reg.add_argument("--push", type=int, default=0)
    p_reg.add_argument("--ignore", default="None")

    args = parser.parse_args()
    dispatch = {
        "identity": cmd_identity,
        "summary": cmd_summary,
        "scan-candidates": cmd_scan_candidates,
        "stage": cmd_stage,
        "discard": cmd_discard,
        "commit": cmd_commit,
        "checkout": cmd_checkout,
        "create-branch": cmd_create_branch,
        "git-op": cmd_git_op,
        "register": cmd_register,
    }
    dispatch[args.cmd](args)


if __name__ == "__main__":
    main()
