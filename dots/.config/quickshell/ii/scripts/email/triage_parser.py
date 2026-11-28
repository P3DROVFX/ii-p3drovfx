#!/usr/bin/env python3
"""Deterministic Email -> Task Card parser with SQLite cache.

Usage:
  triage_parser.py fetch <refresh_token> <message_id> [--no-cache]
  triage_parser.py parse-stdin
"""
import base64
import html as html_mod
import json
import os
import re
import sqlite3
import sys
import time
import urllib.request
from datetime import datetime, timezone
from email.utils import parseaddr, parsedate_to_datetime

PARSER_VERSION = 2

# ─── Service & Metadata Classification ───────────────────────────────────────

KNOWN_SERVICES = [
    ("github", "GitHub", "github", [r"github\.com", r"\bgithub\b"]),
    ("gitlab", "GitLab", "gitlab", [r"gitlab\.com", r"\bgitlab\b"]),
    ("cloudflare", "Cloudflare", "cloudflare", [r"cloudflare\.com", r"\bcloudflare\b"]),
    ("calendar", "Calendar", "event", [r"calendar-notification@google\.com", r"calendar\.google\.com"]),
    ("google", "Google", "google", [r"accounts\.google\.com", r"@google\.com", r"\bgoogle\b"]),
    ("microsoft", "Microsoft", "microsoft", [r"@microsoft\.com", r"@accountprotection\.microsoft\.com", r"outlook\.com"]),
    ("apple", "Apple", "apple", [r"@apple\.com", r"@icloud\.com", r"\bapple id\b"]),
    ("amazon", "Amazon", "amazon", [r"@amazon\.", r"\baws\b", r"amazonaws\.com"]),
    ("vercel", "Vercel", "vercel", [r"@vercel\.com", r"\bvercel\b"]),
    ("discord", "Discord", "discord", [r"@discord\.com", r"\bdiscord\b"]),
    ("steam", "Steam", "steam", [r"@steampowered\.com", r"\bsteam\b"]),
    ("paypal", "PayPal", "paypal", [r"@paypal\.com", r"\bpaypal\b"]),
    ("stripe", "Stripe", "stripe", [r"@stripe\.com", r"\bstripe\b"]),
    ("nubank", "Nubank", "nubank", [r"@nubank\.com", r"\bnubank\b"]),
    ("inter", "Inter", "inter", [r"@bancointer\.com", r"\bbanco inter\b"]),
    ("mercadolivre", "Mercado Livre", "mercadolivre", [r"mercadolivre\.com", r"mercadopago\.com"]),
]


def _extract_domain(addr: str) -> str:
    _, email_addr = parseaddr(addr or "")
    if "@" in email_addr:
        return email_addr.split("@", 1)[1].lower().strip()
    return ""


def _extract_display_name(addr: str) -> str:
    name, email_addr = parseaddr(addr or "")
    name = name.strip().strip('"').strip("'")
    if name:
        return name
    if "@" in email_addr:
        domain = email_addr.split("@", 1)[1]
        base = domain.split(".")[0]
        return base.capitalize() if base else email_addr
    return addr or "Unknown"


def detect_service(sender: str, subject: str = "", headers: dict | None = None, has_ics: bool = False) -> dict:
    headers = headers or {}
    sender_l = (sender or "").lower()
    subject_l = (subject or "").lower()
    list_id = (headers.get("List-ID") or headers.get("List-Id") or "").lower()
    gh_reason = (headers.get("X-GitHub-Reason") or "").lower()

    if gh_reason or "github.com" in sender_l or "github.com" in list_id:
        return {"id": "github", "name": "GitHub", "icon": "github"}

    if has_ics or "calendar-notification@google.com" in sender_l or re.search(
        r"^(invitation|convite|updated invitation|canceled event|cancelado):", subject_l
    ):
        return {"id": "calendar", "name": "Calendar", "icon": "event"}

    probe = f"{sender_l} {list_id}"
    for sid, sname, sicon, patterns in KNOWN_SERVICES:
        for pat in patterns:
            if re.search(pat, probe, re.IGNORECASE):
                return {"id": sid, "name": sname, "icon": sicon}

    display = _extract_display_name(sender)
    # Clean up common automated suffixes like "Example Bank Billing"
    clean_name = re.sub(r"\s+(no-?reply|notifications?|alerts?|support|team)$", "", display, flags=re.I).strip()
    if not clean_name:
        clean_name = display
    sid = re.sub(r"[^a-z0-9]+", "_", clean_name.lower()).strip("_") or "other"
    icon = "person"
    if re.search(r"bank|banco|card|cart[aã]o|fatura|billing|invoice|finance", f"{sender_l} {subject_l}"):
        icon = "account_balance"
    elif re.search(r"store|shop|loja|order|pedido|delivery|entrega|shipping", f"{sender_l} {subject_l}"):
        icon = "local_shipping"
    return {"id": sid, "name": clean_name[:28], "icon": icon}


def classify_metadata(msg: dict) -> dict:
    """Fast metadata-only classification used during inbox list fetch."""
    subject = msg.get("subject", "") or ""
    sender = msg.get("from", "") or ""
    snippet = msg.get("snippet", "") or ""
    headers = msg.get("headers") or {}
    has_ics = bool(msg.get("hasIcs", False))

    service = detect_service(sender, subject, headers, has_ics=has_ics)
    subj_l = subject.lower()
    snip_l = snippet.lower()
    combined = f"{subj_l} {snip_l}"
    gh_reason = (headers.get("X-GitHub-Reason") or "").lower()

    kind = "generic"
    badge = "Message"
    short_title = subject or "(no subject)"

    # 1. GitHub
    if service["id"] == "github":
        if gh_reason == "ci_activity" or re.search(r"\brun failed\b|\bci failed\b|\bworkflow\b.*\bfailed\b|\bchecks? failed\b", combined):
            kind = "github_ci"
            badge = "CI"
            short_title = "CI failed" if "fail" in combined else subject
        elif gh_reason == "review_requested" or re.search(r"requested your review|review requested", combined):
            kind = "github_review_request"
            badge = "Review request"
            short_title = re.sub(r"^\[[^\]]+\]\s*", "", subject).strip()
        elif gh_reason in ("comment", "mention", "author", "review") or re.search(r"commented on|left a comment|review comment|replied to", combined):
            kind = "github_review_comment"
            badge = "Review comment"
            gh_sender = headers.get("X-GitHub-Sender") or _extract_display_name(sender)
            short_title = f"{gh_sender} commented" if gh_sender and gh_sender.lower() != "github" else re.sub(r"^\[[^\]]+\]\s*", "", subject)
        else:
            kind = "github_review_comment"
            badge = "GitHub"
            short_title = re.sub(r"^\[[^\]]+\]\s*", "", subject).strip()

    # 2. Calendar
    elif service["id"] == "calendar" or has_ics or re.search(
        r"^(invitation|convite|updated invitation|meeting invite):", subj_l
    ):
        kind = "calendar_invite"
        badge = "Invitation"
        short_title = re.sub(r"^(invitation|convite|updated invitation|canceled event)\s*:\s*", "", subject, flags=re.I).strip()
        short_title = re.sub(r"\s*@\s*(mon|tue|wed|thu|fri|sat|sun|seg|ter|qua|qui|sex|s[aá]b|dom)\b.*$", "", short_title, flags=re.I).strip() or short_title

    # 3. Security alert
    elif re.search(
        r"security alert|alerta de seguran[çc]a|new sign-?in|new login|novo login|novo acesso|unrecognized device|suspicious sign-?in|sign-?in from|login to your",
        combined,
    ):
        kind = "security_alert"
        badge = "Security alert"
        short_title = subject

    # 4. OTP / Verification code
    elif re.search(
        r"verification code|c[óo]digo de verifica|one-?time (code|password|passcode)|2fa code|login code|c[óo]digo de acesso|seu c[óo]digo",
        combined,
    ):
        kind = "otp"
        badge = "Verification"
        short_title = subject

    # 5. Bill / Invoice
    elif re.search(
        r"\bbill\b|\bfatura\b|\binvoice\b|amount due|minimum due|statement ready|boleto|vencimento|payment due|conta a pagar",
        combined,
    ):
        kind = "bill"
        badge = "Bill"
        short_title = subject

    # 6. Order / Shipping
    elif re.search(
        r"order confirmed|pedido confirmado|out for delivery|shipped|enviado|rastreio|tracking number|em tr[aâ]nsito|entregue",
        combined,
    ):
        kind = "order"
        badge = "Order"
        short_title = subject

    return {
        "serviceId": service["id"],
        "serviceName": service["name"],
        "serviceIcon": service["icon"],
        "kind": kind,
        "badge": badge,
        "shortTitle": short_title[:80],
    }


# ─── HTML & Text Helpers ─────────────────────────────────────────────────────

def strip_html(html_text: str) -> str:
    if not html_text:
        return ""
    s = re.sub(r"<style[\s\S]*?</style>", "", html_text, flags=re.I)
    s = re.sub(r"<script[\s\S]*?</script>", "", s, flags=re.I)
    s = re.sub(r"<br\s*/?>", "\n", s, flags=re.I)
    s = re.sub(r"</(?:p|div|tr|li|h[1-6]|table|section|article)>", "\n", s, flags=re.I)
    s = re.sub(r"</td>\s*<td[^>]*>", " : ", s, flags=re.I)
    s = re.sub(r"<[^>]+>", " ", s)
    s = html_mod.unescape(s).replace("\u00a0", " ")
    lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in s.splitlines()]
    return "\n".join(ln for ln in lines if ln)


def extract_links(html_text: str, plain_text: str = "") -> list[dict]:
    links = []
    seen = set()
    if html_text:
        for m in re.finditer(r'<a\b[^>]*href=["\'](https?://[^"\']+)["\'][^>]*>([\s\S]*?)</a>', html_text, flags=re.I):
            url = html_mod.unescape(m.group(1)).strip()
            label = re.sub(r"<[^>]+>", " ", m.group(2))
            label = re.sub(r"\s+", " ", html_mod.unescape(label)).strip()
            if url not in seen and not re.search(r"unsubscribe|optout|privacy|terms", url, re.I):
                seen.add(url)
                links.append({"url": url, "label": label})
    if plain_text:
        for m in re.finditer(r"(https?://[^\s<>\"'\)\]]+)", plain_text):
            url = m.group(1).rstrip(".,;:")
            if url not in seen:
                seen.add(url)
                links.append({"url": url, "label": ""})
    return links


def extract_json_ld(html_text: str) -> list[dict]:
    if not html_text:
        return []
    blocks = []
    for m in re.finditer(r'<script[^>]*type=["\']application/ld\+json["\'][^>]*>([\s\S]*?)</script>', html_text, flags=re.I):
        try:
            parsed = json.loads(m.group(1).strip())
            if isinstance(parsed, list):
                blocks.extend(p for p in parsed if isinstance(p, dict))
            elif isinstance(parsed, dict):
                blocks.append(parsed)
        except Exception:
            pass
    return blocks


def _initials(name: str) -> str:
    parts = [p for p in re.split(r"[\s._-]+", (name or "").strip()) if p]
    if not parts:
        return "?"
    if len(parts) == 1:
        return parts[0][:2].upper()
    return (parts[0][0] + parts[-1][0]).upper()


def _format_time_hhmm(timestamp: int) -> str:
    if not timestamp:
        return ""
    try:
        dt = datetime.fromtimestamp(timestamp).astimezone()
        return dt.strftime("%H:%M")
    except Exception:
        return ""


# ─── Kind-Specific Extractors ────────────────────────────────────────────────

def _extract_security_alert(meta: dict, text: str, links: list[dict], msg: dict) -> dict:
    subject = msg.get("subject", "")
    timestamp = int(msg.get("timestamp", 0) or 0)

    def find_field(patterns):
        for pat in patterns:
            m = re.search(pat, text, flags=re.I | re.M)
            if m:
                val = m.group(1).strip().strip(":- ")
                if val and len(val) < 120:
                    return val
        return ""

    device = find_field([
        r"(?:device|dispositivo|browser|navegador|client)\s*[:\-]\s*(.+)",
        r"(?:new (?:login|sign-?in) (?:on|from))\s+([^\n,\.]+)",
    ])
    if not device:
        m = re.search(r"(?:on|from)\s+((?:Firefox|Chrome|Safari|Edge|Linux|Windows|macOS|Android|iPhone|iPad)[^\n,\.]*)", subject, re.I)
        if m:
            device = m.group(1).strip()

    where = find_field([
        r"(?:location|where|local|localiza[çc][ãa]o|near)\s*[:\-]\s*(.+)",
    ])
    ip_addr = find_field([r"(?:ip address|ip|endere[çc]o ip)\s*[:\-]\s*([0-9a-f:\.]+)"])
    if not where and ip_addr:
        where = f"IP {ip_addr}"

    when_str = find_field([r"(?:when|time|date|quando|hor[áa]rio|data)\s*[:\-]\s*(.+)"])
    if not when_str:
        when_str = _format_time_hhmm(timestamp) or msg.get("date", "")

    account = find_field([r"(?:account|conta|user|usu[áa]rio|email)\s*[:\-]\s*(.+)"])
    if not account:
        account = msg.get("account", "") or _extract_display_name(msg.get("to", ""))

    confirm_url = ""
    secure_url = ""
    for lnk in links:
        lbl = lnk["label"].lower()
        url = lnk["url"]
        if not confirm_url and re.search(r"yes,?\s*(this|it)\s*was\s*me|sim,?\s*fui\s*eu|confirm|approve", lbl):
            confirm_url = url
        if not secure_url and re.search(r"secure|change password|reset password|revoke|check activity|protect|proteger|alterar senha|n[ãa]o fui eu", lbl + " " + url):
            secure_url = url

    # First meaningful sentence from email
    excerpt = subject
    for ln in text.splitlines():
        if len(ln) > 20 and not re.search(r"^(device|where|when|location|ip|account)\s*:", ln, re.I):
            excerpt = ln[:160]
            break

    actions = [
        {
            "id": "confirm_me",
            "label": "Yes, this was me",
            "icon": "check",
            "style": "primary",
            "handler": "open_url_and_read" if confirm_url else "mark_read",
            "url": confirm_url,
        },
        {
            "id": "secure_account",
            "label": "No, secure my account",
            "icon": "lock",
            "style": "outlined",
            "handler": "open_url" if secure_url else "view_original",
            "url": secure_url,
        },
    ]

    return {
        "title": subject,
        "subtitle": meta["serviceName"],
        "payload": {
            "device": device or "Unknown device",
            "when": when_str or "Just now",
            "where": where or "Unknown location",
            "whereNote": "Approximate" if where else "",
            "account": account or "Primary",
            "ip": ip_addr,
            "excerpt": excerpt,
            "question": "Was this you?",
            "questionDetail": f"A new login to your {meta['serviceName']} account.",
        },
        "actions": actions,
        "enrichment": None,
    }


def _extract_github(meta: dict, text: str, links: list[dict], msg: dict) -> dict:
    subject = msg.get("subject", "")
    headers = msg.get("headers") or {}
    sender = msg.get("from", "")

    # Extract owner/repo and PR/issue number from links or subject/List-ID
    repo = ""
    pr_number = 0
    pr_url = ""
    run_id = ""

    for lnk in links:
        m = re.search(r"https?://github\.com/([^/]+/[^/]+)/(pull|issues)/(\d+)", lnk["url"])
        if m:
            repo = m.group(1)
            pr_number = int(m.group(3))
            pr_url = f"https://github.com/{repo}/{m.group(2)}/{pr_number}"
            break
        m_run = re.search(r"https?://github\.com/([^/]+/[^/]+)/actions/runs/(\d+)", lnk["url"])
        if m_run and not repo:
            repo = m_run.group(1)
            run_id = m_run.group(2)
            pr_url = m_run.group(0)

    if not repo:
        m = re.search(r"^\[([^\]]+)\]", subject)
        if m:
            repo = m.group(1).strip()
    if not pr_number:
        m = re.search(r"\(#(\d+)\)|#(\d+)", subject)
        if m:
            pr_number = int(m.group(1) or m.group(2))

    repo_short = repo.split("/")[-1] if "/" in repo else repo
    clean_title = re.sub(r"^(?:Re:\s*)?\[[^\]]+\]\s*", "", subject, flags=re.I)
    clean_title = re.sub(r"\s*\((?:PR\s*)?#\d+\)\s*$", "", clean_title).strip() or subject

    author = _extract_display_name(sender)
    if author.lower() in ("github", "notifications", ""):
        author = headers.get("X-GitHub-Sender") or "GitHub"

    # Strip GitHub email footer
    body_clean = re.split(r"\n--\s*\n|\nReply to this email directly|\nYou are receiving this because", text, maxsplit=1)[0].strip()
    # Remove leading "@user commented on this pull request." boilerplate
    body_clean = re.sub(r"^@?\S+\s+(commented on|requested your review on|left a comment on)[^\n]*\n+", "", body_clean, flags=re.I).strip()

    reply_to = headers.get("Reply-To") or ""
    in_reply_to = headers.get("Message-ID") or headers.get("Message-Id") or ""

    kind = meta["kind"]

    if kind == "github_review_request":
        actions = [
            {
                "id": "approve",
                "label": "Approve",
                "icon": "check",
                "style": "primary",
                "handler": "gh_approve",
                "repo": repo,
                "prNumber": pr_number,
            },
            {
                "id": "open_pr",
                "label": "Open PR",
                "icon": "open_in_new",
                "style": "outlined",
                "handler": "open_url",
                "url": pr_url or (f"https://github.com/{repo}/pull/{pr_number}" if repo and pr_number else ""),
            },
            {
                "id": "comment",
                "label": "Comment",
                "icon": "chat_bubble_outline",
                "style": "ghost",
                "handler": "toggle_reply",
            },
        ]
        return {
            "title": clean_title,
            "subtitle": f"{repo_short} #{pr_number}" if pr_number else repo_short,
            "payload": {
                "author": author,
                "authorInitials": _initials(author),
                "repo": repo,
                "repoShort": repo_short,
                "prNumber": pr_number,
                "prUrl": pr_url,
                "replyTo": reply_to,
                "inReplyTo": in_reply_to,
                "summary": body_clean[:400],
                "additions": None,
                "deletions": None,
                "changedFiles": None,
                "commits": None,
                "baseBranch": "",
                "headBranch": "",
                "ciState": "",
            },
            "actions": actions,
            "enrichment": {"type": "github_pr", "repo": repo, "prNumber": pr_number} if repo and pr_number else None,
        }

    if kind == "github_ci":
        branch_m = re.search(r"\b(?:branch|on)\s+([A-Za-z0-9_./-]+)", text, re.I)
        branch = branch_m.group(1) if branch_m else ""
        failed = bool(re.search(r"fail|error|cancel", subject + " " + text[:200], re.I))
        actions = [
            {
                "id": "open_run",
                "label": "View logs",
                "icon": "open_in_new",
                "style": "primary",
                "handler": "open_url",
                "url": pr_url,
            }
        ]
        return {
            "title": clean_title,
            "subtitle": repo_short,
            "payload": {
                "repo": repo,
                "repoShort": repo_short,
                "runId": run_id,
                "branch": branch,
                "status": "failing" if failed else "passing",
                "summary": body_clean[:500],
                "url": pr_url,
            },
            "actions": actions,
            "enrichment": None,
        }

    # Default: github_review_comment
    first_name = author.split()[0] if author else "author"
    actions = [
        {
            "id": "react_thumbs_up",
            "label": "Thumbs up",
            "icon": "thumb_up",
            "style": "icon",
            "handler": "gh_react",
            "reaction": "+1",
            "repo": repo,
            "prNumber": pr_number,
        },
        {
            "id": "mark_done",
            "label": "Done",
            "icon": "check",
            "style": "icon",
            "handler": "mark_read",
        },
    ]
    return {
        "title": author,
        "subtitle": f"{repo_short} #{pr_number}" if pr_number else repo_short,
        "payload": {
            "author": author,
            "authorFirstName": first_name,
            "authorInitials": _initials(author),
            "repo": repo,
            "repoShort": repo_short,
            "prNumber": pr_number,
            "prUrl": pr_url,
            "commentBody": body_clean[:1600] or msg.get("snippet", ""),
            "replyTo": reply_to,
            "inReplyTo": in_reply_to,
            "replyPlaceholder": f"Reply to {first_name}...",
        },
        "actions": actions,
        "enrichment": {"type": "github_comment", "repo": repo, "prNumber": pr_number} if repo and pr_number else None,
    }


def _parse_ics_detailed(ics_text: str) -> dict | None:
    if not ics_text:
        return None
    unfolded_lines = []
    for line in ics_text.splitlines():
        if line.startswith((" ", "\t")) and unfolded_lines:
            unfolded_lines[-1] += line[1:]
        else:
            unfolded_lines.append(line)
    unfolded = "\n".join(unfolded_lines)
    m = re.search(r"BEGIN:VEVENT([\s\S]*?)END:VEVENT", unfolded, re.I)
    if not m:
        return None
    block = m.group(1)

    def prop(name: str) -> str:
        pm = re.search(rf"^{name}(?:;[^:]*)?:(.*)$", block, re.M | re.I)
        return pm.group(1).strip() if pm else ""

    def parse_dt(raw: str):
        if not raw:
            return None
        is_utc = raw.endswith("Z")
        digits = re.sub(r"[^0-9T]", "", raw)
        try:
            if "T" in digits:
                d_s, t_s = digits.split("T", 1)
                dt = datetime(
                    int(d_s[:4]), int(d_s[4:6]), int(d_s[6:8]),
                    int(t_s[:2]), int(t_s[2:4]), int(t_s[4:6]) if len(t_s) >= 6 else 0,
                    tzinfo=timezone.utc if is_utc else None,
                )
                if is_utc:
                    dt = dt.astimezone()
                return dt
            else:
                return datetime(int(digits[:4]), int(digits[4:6]), int(digits[6:8]))
        except Exception:
            return None

    dt_start = parse_dt(prop("DTSTART"))
    dt_end = parse_dt(prop("DTEND"))
    title = prop("SUMMARY").replace(r"\,", ",").replace(r"\;", ";").replace(r"\n", " ")
    location = prop("LOCATION").replace(r"\,", ",")
    description = prop("DESCRIPTION").replace(r"\n", "\n").replace(r"\,", ",")
    url = prop("URL")
    organizer = prop("ORGANIZER")
    uid = prop("UID")

    duration_min = 0
    if dt_start and dt_end:
        duration_min = max(0, int((dt_end - dt_start).total_seconds() // 60))

    return {
        "title": title,
        "isoDate": dt_start.strftime("%Y-%m-%d") if dt_start else "",
        "dayOfWeek": dt_start.strftime("%a").upper() if dt_start else "",
        "dayOfMonth": str(dt_start.day) if dt_start else "",
        "startTime": dt_start.strftime("%H:%M") if dt_start else "",
        "endTime": dt_end.strftime("%H:%M") if dt_end else "",
        "startMinutes": (dt_start.hour * 60 + dt_start.minute) if dt_start else -1,
        "endMinutes": (dt_end.hour * 60 + dt_end.minute) if dt_end else -1,
        "durationMinutes": duration_min,
        "location": location,
        "description": description,
        "url": url,
        "organizer": organizer,
        "uid": uid,
    }


def _extract_calendar_invite(meta: dict, text: str, links: list[dict], msg: dict, ics_text: str = "") -> dict:
    ev = _parse_ics_detailed(ics_text) if ics_text else None
    title = (ev and ev.get("title")) or meta["shortTitle"]

    # Detect conference link
    meeting_label = ""
    meeting_url = ""
    search_blob = f"{ics_text}\n{text}\n" + "\n".join(l["url"] for l in links)
    m_meet = re.search(r"https?://meet\.google\.com/[a-z0-9-]+", search_blob, re.I)
    m_zoom = re.search(r"https?://[a-z0-9.-]*zoom\.us/j/[0-9]+(?:\?pwd=[A-Za-z0-9]+)?", search_blob, re.I)
    m_teams = re.search(r"https?://teams\.microsoft\.com/l/meetup-join/[^\s\"<>']+", search_blob, re.I)
    if m_meet:
        meeting_label, meeting_url = "Google Meet", m_meet.group(0)
    elif m_zoom:
        meeting_label, meeting_url = "Zoom", m_zoom.group(0)
    elif m_teams:
        meeting_label, meeting_url = "Microsoft Teams", m_teams.group(0)

    cal_url = ""
    for lnk in links:
        if "calendar.google.com/calendar/event" in lnk["url"] or "calendar.google.com" in lnk["url"]:
            cal_url = lnk["url"]
            break
    if not cal_url and ev and ev.get("url"):
        cal_url = ev["url"]

    iso_date = (ev and ev.get("isoDate")) or ""
    start_time = (ev and ev.get("startTime")) or ""
    end_time = (ev and ev.get("endTime")) or ""
    duration_min = (ev and ev.get("durationMinutes")) or 0

    # Fallback time extraction from text if no ICS
    if not start_time:
        tm = re.search(r"(\d{1,2}:\d{2})\s*[–\-]\s*(\d{1,2}:\d{2})", text)
        if tm:
            start_time, end_time = tm.group(1), tm.group(2)

    actions = [
        {
            "id": "answer_calendar",
            "label": "Answer in Google Calendar" if "google" in cal_url or not cal_url else "Open Event",
            "icon": "event",
            "style": "primary",
            "handler": "open_url" if cal_url else "view_original",
            "url": cal_url,
        }
    ]
    if meeting_url:
        actions.append({
            "id": "join_meeting",
            "label": f"Join {meeting_label}",
            "icon": "videocam",
            "style": "outlined",
            "handler": "open_url",
            "url": meeting_url,
        })

    enrichment = None
    if iso_date and start_time and end_time:
        enrichment = {
            "type": "calendar_day",
            "isoDate": iso_date,
            "startTime": start_time,
            "endTime": end_time,
            "title": title,
        }

    return {
        "title": title,
        "subtitle": f"{start_time} – {end_time}" if start_time and end_time else meta["serviceName"],
        "payload": {
            "isoDate": iso_date,
            "dayOfWeek": (ev and ev.get("dayOfWeek")) or "",
            "dayOfMonth": (ev and ev.get("dayOfMonth")) or "",
            "startTime": start_time,
            "endTime": end_time,
            "startMinutes": (ev and ev.get("startMinutes")) if ev else -1,
            "endMinutes": (ev and ev.get("endMinutes")) if ev else -1,
            "durationMinutes": duration_min,
            "meetingLabel": meeting_label,
            "meetingUrl": meeting_url,
            "location": (ev and ev.get("location")) or "",
            "timelineEvents": [],
            "clashes": [],
        },
        "actions": actions,
        "enrichment": enrichment,
    }


def _extract_bill(meta: dict, text: str, links: list[dict], json_ld: list[dict], msg: dict) -> dict:
    amount = ""
    due_date = ""
    min_due = ""
    card_last4 = ""
    pay_url = ""

    # 1. Schema.org Invoice
    for obj in json_ld:
        t = str(obj.get("@type", "")).lower()
        if "invoice" in t or "order" in t:
            total = obj.get("totalPaymentDue") or obj.get("price")
            if isinstance(total, dict):
                cur = total.get("priceCurrency", "")
                val = total.get("price", "")
                if val:
                    amount = f"{cur} {val}".strip()
            min_obj = obj.get("minimumPaymentDue")
            if isinstance(min_obj, dict) and min_obj.get("price"):
                min_due = f"{min_obj.get('priceCurrency', '')} {min_obj.get('price')}".strip()
            if obj.get("paymentDueDate"):
                due_date = str(obj["paymentDueDate"])[:10]
            if obj.get("url"):
                pay_url = str(obj["url"])

    # 2. Deterministic regex extraction
    money_pat = r"(?:R\$|US\$|₹|€|£|\$)\s?\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{2})?"
    if not amount:
        m = re.search(rf"(?:amount due|total due|valor total|total a pagar|valor da fatura|total)\s*[:\-]?\s*({money_pat})", text, re.I)
        if not m:
            m = re.search(rf"({money_pat})\s*(?:\n|\s)*(?:amount due|total due|a pagar)", text, re.I)
        if not m:
            m = re.search(money_pat, text)
        if m:
            amount = m.group(1) if m.lastindex else m.group(0)

    if not min_due:
        m = re.search(rf"(?:minimum due|pagamento m[ií]nimo|m[ií]nimo)\s*[:\-]?\s*({money_pat})", text, re.I)
        if m:
            min_due = m.group(1)

    if not due_date:
        m = re.search(
            r"(?:due date|vencimento|due by|due|vence em|pagar at[ée])\s*[:\-]?\s*(\d{1,2}\s+[A-Za-zçÇ]{3,9}(?:\s+\d{4})?|\d{1,2}/\d{1,2}(?:/\d{2,4})?|[A-Za-z]{3,9}\s+\d{1,2}(?:,\s*\d{4})?)",
            text,
            re.I,
        )
        if m:
            due_date = m.group(1).strip()

    m_card = re.search(r"(?:card|cart[aã]o|ending in|final)\s*(?:ending in|number|n[úu]mero)?\s*[:\-]?\s*(?:[•*xX·\-\s]{0,8})(\d{4})\b", text, re.I)
    if m_card:
        card_last4 = m_card.group(1)

    if not pay_url:
        for lnk in links:
            if re.search(r"pay now|pay bill|pagar|fatura|invoice|boleto|view statement", lnk["label"] + " " + lnk["url"], re.I):
                pay_url = lnk["url"]
                break

    # Detect Brazilian boleto linha digitavel
    m_boleto = re.search(r"\b\d{5}\.\d{5}\s+\d{5}\.\d{6}\s+\d{5}\.\d{6}\s+\d\s+\d{14}\b", text)
    barcode = m_boleto.group(0) if m_boleto else ""

    rows = []
    if due_date:
        rows.append({"label": "Due", "value": due_date})
    if min_due:
        rows.append({"label": "Minimum due", "value": min_due})
    if card_last4:
        rows.append({"label": "Card", "value": f"•• {card_last4}"})

    actions = []
    if pay_url:
        actions.append({
            "id": "pay_now",
            "label": "Pay now",
            "icon": "open_in_new",
            "style": "primary",
            "handler": "open_url",
            "url": pay_url,
        })
    elif barcode:
        actions.append({
            "id": "copy_barcode",
            "label": "Copy barcode",
            "icon": "content_copy",
            "style": "primary",
            "handler": "copy_text",
            "copyText": barcode,
        })

    actions.append({
        "id": "mark_paid",
        "label": "Mark paid",
        "icon": "check",
        "style": "outlined" if actions else "primary",
        "handler": "mark_paid",
    })

    return {
        "title": amount or msg.get("subject", "Bill due"),
        "subtitle": "Amount due" if amount else meta["serviceName"],
        "payload": {
            "amount": amount,
            "amountLabel": "Amount due",
            "dueDate": due_date,
            "minimumDue": min_due,
            "cardLast4": card_last4,
            "barcode": barcode,
            "rows": rows,
        },
        "actions": actions,
        "enrichment": None,
    }


def _extract_otp(meta: dict, text: str, msg: dict) -> dict:
    blob = f"{msg.get('subject', '')}\n{text}"
    code = ""
    # Prefer 4-8 digit standalone codes near verification keywords
    for m in re.finditer(r"(?:code|c[óo]digo|otp|pin|passcode|token)[^\n\d]{0,40}\b(\d{4,8})\b", blob, re.I):
        cand = m.group(1)
        if not re.match(r"^(19|20)\d{2}$", cand):
            code = cand
            break
    if not code:
        m = re.search(r"^\s*(\d{4,8}|[A-Z0-9]{4,8}(?:-[A-Z0-9]{3,6})?)\s*$", blob, re.M)
        if m and re.search(r"\d", m.group(1)):
            code = m.group(1)

    exp_m = re.search(r"(?:expires? in|valid for|expira em|v[áa]lido por)\s+([^\n\.]{3,35})", text, re.I)
    expires = exp_m.group(1).strip() if exp_m else ""

    actions = []
    if code:
        actions.append({
            "id": "copy_code",
            "label": f"Copy {code}",
            "icon": "content_copy",
            "style": "primary",
            "handler": "copy_text",
            "copyText": code,
        })

    return {
        "title": code or msg.get("subject", "Verification code"),
        "subtitle": f"{meta['serviceName']} verification code",
        "payload": {
            "code": code,
            "expires": expires,
            "summary": text[:240],
        },
        "actions": actions,
        "enrichment": None,
    }


def _extract_order(meta: dict, text: str, links: list[dict], json_ld: list[dict], msg: dict) -> dict:
    order_no = ""
    status = ""
    track_url = ""
    total = ""

    for obj in json_ld:
        t = str(obj.get("@type", "")).lower()
        if "order" in t or "parceldelivery" in t:
            order_no = str(obj.get("orderNumber") or obj.get("trackingNumber") or order_no)
            track_url = str(obj.get("trackingUrl") or obj.get("url") or track_url)
            if obj.get("price"):
                total = f"{obj.get('priceCurrency', '')} {obj.get('price')}".strip()

    if not order_no:
        m = re.search(r"(?:order|pedido|tracking|rastreio)\s*(?:#|n[º°o]\.?|number)?\s*[:\-]?\s*([A-Z0-9\-]{5,24})", text, re.I)
        if m:
            order_no = m.group(1)

    if not track_url:
        for lnk in links:
            if re.search(r"track|rastrear|acompanhar|view order|ver pedido", lnk["label"] + " " + lnk["url"], re.I):
                track_url = lnk["url"]
                break

    if re.search(r"delivered|entregue", text, re.I):
        status = "Delivered"
    elif re.search(r"out for delivery|saiu para entrega", text, re.I):
        status = "Out for delivery"
    elif re.search(r"shipped|enviado|in transit|em tr[aâ]nsito", text, re.I):
        status = "In transit"
    else:
        status = "Order confirmed"

    rows = []
    if status:
        rows.append({"label": "Status", "value": status})
    if order_no:
        rows.append({"label": "Order", "value": f"#{order_no}"})
    if total:
        rows.append({"label": "Total", "value": total})

    actions = []
    if track_url:
        actions.append({
            "id": "track_order",
            "label": "Track package",
            "icon": "local_shipping",
            "style": "primary",
            "handler": "open_url",
            "url": track_url,
        })

    return {
        "title": msg.get("subject", "Order update"),
        "subtitle": meta["serviceName"],
        "payload": {
            "orderNumber": order_no,
            "status": status,
            "total": total,
            "rows": rows,
            "summary": text[:300],
        },
        "actions": actions,
        "enrichment": None,
    }


def _clean_generic_lines(text: str) -> tuple[list[str], list[dict]]:
    """Strip ASCII dividers, boilerplate footers, and raw URLs from plain text,
    promoting labeled inline URLs to structured action links."""
    cleaned_lines = []
    inline_links = []
    seen_urls = set()

    for raw_ln in (text or "").splitlines():
        ln = raw_ln.strip()
        if not ln:
            continue
        # Skip ASCII divider lines (-----, =====, _____, *****)
        if re.match(r"^[\s\-_=*~·•|]{4,}$", ln):
            continue
        # Skip boilerplate footer noise
        if re.search(r"^(unsubscribe|cancelar inscri[çc][ãa]o|manage (your )?preferences|view (this email )?in (your )?browser|©\s*\d{4})", ln, re.I):
            continue
        # Detect "Label: https://..." or "Label (https://...)"
        m_labeled = re.match(r"^([^:\n]{3,60}?)\s*[:\-–]?\s*\(?((?:https?://)[^\s\)\"<>]+)\)?\s*$", ln)
        if m_labeled:
            lbl = m_labeled.group(1).strip(" :-–()[]")
            url = m_labeled.group(2).rstrip(".,;:")
            if url not in seen_urls and not re.search(r"unsubscribe|optout|privacy|terms", url, re.I):
                seen_urls.add(url)
                inline_links.append({"label": lbl[:40], "url": url})
            continue
        # Strip any remaining raw URLs inside prose
        no_url = re.sub(r"\(?\s*https?://[^\s\)\"<>]+\s*\)?", "", ln).strip()
        no_url = re.sub(r"\s{2,}", " ", no_url).strip(" :-–")
        if len(no_url) > 12:
            cleaned_lines.append(no_url)

    return cleaned_lines, inline_links


def _extract_generic(meta: dict, text: str, links: list[dict], msg: dict) -> dict:
    cleaned_lines, inline_links = _clean_generic_lines(text)
    paragraphs = cleaned_lines[:5]
    summary = "\n\n".join(paragraphs)[:700] or msg.get("snippet", "")

    actions = []
    seen_urls = set()
    # Prefer labeled inline links found in the email body first, then HTML CTA links
    for lnk in inline_links + links:
        lbl = (lnk.get("label") or "").strip()
        url = (lnk.get("url") or "").strip()
        if not url or url in seen_urls:
            continue
        if 2 <= len(lbl) <= 42 and not re.search(r"unsubscribe|privacy|terms|help center|ajuda", lbl, re.I):
            seen_urls.add(url)
            actions.append({
                "id": f"open_link_{len(actions)}",
                "label": lbl,
                "icon": "open_in_new",
                "style": "outlined",
                "handler": "open_url",
                "url": url,
            })
            if len(actions) >= 2:
                break

    return {
        "title": msg.get("subject", "(no subject)"),
        "subtitle": _extract_display_name(msg.get("from", "")),
        "payload": {
            "sender": msg.get("from", ""),
            "senderName": _extract_display_name(msg.get("from", "")),
            "senderInitials": _initials(_extract_display_name(msg.get("from", ""))),
            "summary": summary,
        },
        "actions": actions,
        "enrichment": None,
    }


def build_card(msg: dict) -> dict:
    """Build a complete structured Task Card from a full email dict."""
    html_body = msg.get("htmlBody", "") or ""
    plain_body = msg.get("plainBody", "") or ""
    ics_text = msg.get("icsText", "") or ""

    text = plain_body.strip() if plain_body.strip() else strip_html(html_body)
    links = extract_links(html_body, plain_body)
    json_ld = extract_json_ld(html_body)

    meta = classify_metadata({
        "subject": msg.get("subject", ""),
        "from": msg.get("from", ""),
        "snippet": msg.get("snippet", "") or text[:180],
        "headers": msg.get("headers") or {},
        "hasIcs": bool(ics_text),
    })

    kind = meta["kind"]
    if kind == "security_alert":
        detail = _extract_security_alert(meta, text, links, msg)
    elif kind in ("github_review_request", "github_review_comment", "github_ci"):
        detail = _extract_github(meta, text, links, msg)
    elif kind == "calendar_invite":
        detail = _extract_calendar_invite(meta, text, links, msg, ics_text=ics_text)
    elif kind == "bill":
        detail = _extract_bill(meta, text, links, json_ld, msg)
    elif kind == "otp":
        detail = _extract_otp(meta, text, msg)
    elif kind == "order":
        detail = _extract_order(meta, text, links, json_ld, msg)
    else:
        detail = _extract_generic(meta, text, links, msg)

    return {
        "parserVersion": PARSER_VERSION,
        "messageId": msg.get("id", ""),
        "threadId": msg.get("threadId", ""),
        "timestamp": int(msg.get("timestamp", 0) or 0),
        "unread": bool(msg.get("unread", False)),
        "service": {
            "id": meta["serviceId"],
            "name": meta["serviceName"],
            "icon": meta["serviceIcon"],
        },
        "kind": kind,
        "badge": meta["badge"],
        "shortTitle": meta["shortTitle"],
        "title": detail["title"],
        "subtitle": detail["subtitle"],
        "payload": detail["payload"],
        "actions": detail["actions"],
        "enrichment": detail["enrichment"],
    }


# ─── SQLite Cache ────────────────────────────────────────────────────────────

def _cache_db_path() -> str:
    override = os.environ.get("II_EMAIL_TRIAGE_CACHE")
    if override:
        return override
    cache_dir = os.path.join(os.path.expanduser("~"), ".cache", "ii-email")
    os.makedirs(cache_dir, exist_ok=True)
    return os.path.join(cache_dir, "triage_cards.db")


def _open_cache() -> sqlite3.Connection:
    conn = sqlite3.connect(_cache_db_path(), timeout=5)
    conn.execute(
        """CREATE TABLE IF NOT EXISTS cards (
            message_id TEXT PRIMARY KEY,
            parser_version INTEGER NOT NULL,
            card_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL
        )"""
    )
    return conn


def get_cached_card(message_id: str) -> dict | None:
    try:
        with _open_cache() as conn:
            row = conn.execute(
                "SELECT card_json FROM cards WHERE message_id = ? AND parser_version = ?",
                (message_id, PARSER_VERSION),
            ).fetchone()
            if row:
                return json.loads(row[0])
    except Exception:
        pass
    return None


def put_cached_card(message_id: str, card: dict) -> None:
    try:
        with _open_cache() as conn:
            conn.execute(
                "INSERT OR REPLACE INTO cards (message_id, parser_version, card_json, updated_at) VALUES (?, ?, ?, ?)",
                (message_id, PARSER_VERSION, json.dumps(card), int(time.time())),
            )
            conn.commit()
    except Exception:
        pass


# ─── Gmail Full Fetch ────────────────────────────────────────────────────────

def _b64url(data: str) -> str:
    padded = data.replace("-", "+").replace("_", "/")
    padded += "=" * ((4 - len(padded) % 4) % 4)
    return base64.b64decode(padded).decode("utf-8", errors="replace")


def _walk_mime(payload: dict):
    html_body, plain_body, ics_text = "", "", ""
    mime = (payload.get("mimeType") or "").lower()
    filename = (payload.get("filename") or "").lower()
    data = payload.get("body", {}).get("data", "")

    if mime == "text/html" and data and not html_body:
        html_body = _b64url(data)
    elif mime == "text/plain" and data and not plain_body:
        plain_body = _b64url(data)
    elif (mime in ("text/calendar", "application/ics") or filename.endswith(".ics")) and data and not ics_text:
        ics_text = _b64url(data)

    for part in payload.get("parts", []):
        h, p, i = _walk_mime(part)
        if h and not html_body:
            html_body = h
        if p and not plain_body:
            plain_body = p
        if i and not ics_text:
            ics_text = i
    return html_body, plain_body, ics_text


def fetch_and_parse(refresh_token: str, message_id: str, use_cache: bool = True) -> dict:
    if use_cache:
        cached = get_cached_card(message_id)
        if cached:
            return {"ok": True, "cached": True, "card": cached}

    import gmail_config
    token = gmail_config.resolve_token(refresh_token)
    url = f"https://gmail.googleapis.com/gmail/v1/users/me/messages/{message_id}?format=full"
    req = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = json.loads(resp.read().decode("utf-8", errors="replace"))

    headers = {h["name"]: h["value"] for h in raw.get("payload", {}).get("headers", [])}
    html_body, plain_body, ics_text = _walk_mime(raw.get("payload", {}))

    msg = {
        "id": raw.get("id", message_id),
        "threadId": raw.get("threadId", ""),
        "subject": headers.get("Subject", ""),
        "from": headers.get("From", ""),
        "to": headers.get("To", ""),
        "date": headers.get("Date", ""),
        "snippet": raw.get("snippet", ""),
        "unread": "UNREAD" in raw.get("labelIds", []),
        "timestamp": int(raw.get("internalDate", 0)) // 1000,
        "headers": headers,
        "htmlBody": html_body,
        "plainBody": plain_body,
        "icsText": ics_text,
    }
    card = build_card(msg)
    if use_cache:
        put_cached_card(message_id, card)
    return {"ok": True, "cached": False, "card": card}


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "Missing subcommand"}))
        sys.exit(1)

    cmd = sys.argv[1]
    if cmd == "parse-stdin":
        data = json.loads(sys.stdin.read())
        card = build_card(data)
        print(json.dumps({"ok": True, "card": card}))
        return

    if cmd == "fetch" and len(sys.argv) >= 4:
        refresh_token = sys.argv[2]
        message_id = sys.argv[3]
        use_cache = "--no-cache" not in sys.argv[4:]
        try:
            res = fetch_and_parse(refresh_token, message_id, use_cache=use_cache)
            print(json.dumps(res))
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}))
            sys.exit(1)
        return

    print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
    sys.exit(1)


if __name__ == "__main__":
    main()
