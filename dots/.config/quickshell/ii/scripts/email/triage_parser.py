#!/usr/bin/env python3
"""Deterministic Email -> Task Card parser with SQLite cache.

Usage:
  triage_parser.py fetch <refresh_token> <message_id> [--no-cache]
  triage_parser.py parse-stdin
"""
import base64
import html as html_mod
from html.parser import HTMLParser
import json
import os
import re
import sqlite3
import sys
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from email.utils import parseaddr, parsedate_to_datetime

PARSER_VERSION = 4

# ─── Service & Metadata Classification ───────────────────────────────────────

KNOWN_SERVICES = [
    ("github", "GitHub", "github", [r"github\.com", r"\bgithub\b"]),
    ("gitlab", "GitLab", "gitlab", [r"gitlab\.com", r"\bgitlab\b"]),
    ("cloudflare", "Cloudflare", "cloudflare", [r"cloudflare\.com", r"\bcloudflare\b"]),
    ("calendar", "Calendar", "event", [r"calendar-notification@google\.com", r"calendar\.google\.com"]),
    ("youtube", "YouTube", "youtube", [r"@(?:[\w-]+\.)*youtube\.com\b"]),
    ("google", "Google", "google", [r"accounts\.google\.com", r"@google\.com", r"\bgoogle\b"]),
    ("microsoft", "Microsoft", "microsoft", [r"@microsoft\.com", r"@accountprotection\.microsoft\.com", r"outlook\.com"]),
    ("microsoft_rewards", "Microsoft Rewards", "stars", [r"@(?:[\w-]+\.)*microsoftrewards\.com\b"]),
    ("apple", "Apple", "apple", [r"@apple\.com", r"@icloud\.com", r"\bapple id\b"]),
    ("amazonmusic", "Amazon Music", "music_note", [r"@(?:[\w-]+\.)*amazonmusic\.com\b"]),
    ("amazon", "Amazon", "amazon", [r"@amazon\.", r"\baws\b", r"amazonaws\.com"]),
    ("supabase", "Supabase", "supabase", [r"@(?:[\w-]+\.)*supabase\.(?:com|io)\b"]),
    ("linkedin", "LinkedIn", "linkedin", [r"@(?:[\w-]+\.)*linkedin\.com\b"]),
    ("alibabacloud", "Alibaba Cloud", "cloud", [r"@(?:[\w-]+\.)*alibabacloud\.com\b"]),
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
        r"verification code|c[óo]digo de verifica|one-?time (code|password|passcode)|2fa code|login code|c[óo]digo de acesso|seu c[óo]digo|para verificar sua identidade,? use o seguinte c[óo]digo|steam guard code",
        combined,
    ) or (service["id"] == "steam" and re.search(r"steam guard|sign.in code", subj_l)):
        kind = "otp"
        badge = "Verification"
        short_title = subject

    elif service["id"] == "amazon" and re.search(
        r"^\s*(?:pedido|order)\s*:|^\s*(?:confirma[çc][ãa]o d[eo] (?:pagamento|pedido)|payment confirmation|order confirmation)\b",
        subj_l,
    ):
        kind = "order"
        badge = "Order"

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
        r"order confirmed|pedido confirmado|out for delivery|saiu para entrega|shipped|enviado|rastreio|tracking number|em tr[aâ]nsito|entregue|entrega prevista|chegar[áa]\s+(?:hoje|amanh[ãa])|seu pacote",
        combined,
    ):
        kind = "order"
        badge = "Order"
        short_title = subject

    if kind == "generic":
        kind, badge = _message_category(service["id"], subject)

    return {
        "serviceId": service["id"],
        "serviceName": service["name"],
        "serviceIcon": service["icon"],
        "kind": kind,
        "badge": badge,
        "shortTitle": short_title[:80],
    }


def _message_category(service: str, subject: str) -> tuple[str, str]:
    if service in {"supabase", "vercel", "qoder", "alibabacloud"} or (
        service == "google" and re.search(r"\b(?:legal update|pricing update|google cloud|workspace api)\b", subject, re.I)
    ):
        return "service_update", "Service update"
    if service in {"amazonmusic", "microsoft_rewards"} or re.search(
        r"\bwishlist\b|\bon sale\b|\b\d+\s*%\s*(?:off|de desconto)\b|"
        r"\b(?:cyber week|oferta exclusiva|meses gr[áa]tis|benef[íi]cio prime|eleg[íi]vel)\b",
        subject, re.I,
    ):
        return "offer", "Offer"
    if service in {"linkedin", "youtube"} or (
        service == "google" and re.search(r"family link|foram instalados|foi instalado|compartilhou|shared .* data", subject, re.I)
    ):
        return "activity", "Activity"
    return "generic", "Message"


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


def _plain_links(text: str) -> list[dict]:
    links = {}
    for match in _BODY_URL.finditer(text):
        url = match.group().rstrip(".,;:")
        if _web_url(url):
            links[url] = {"url": url, "label": ""}
    return list(links.values())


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


_VOID_HTML_TAGS = frozenset({
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
})


def _visible_text(text: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[\u00ad\u034f\u200b\u200c\u200e\u200f\u2060\ufeff]", "", text)).strip()


def _web_url(url: str) -> bool:
    try:
        parsed = urllib.parse.urlsplit(url)
        return parsed.scheme in {"https", "http"} and bool(parsed.hostname) and parsed.username is None
    except ValueError:
        return False


class _MessageHtmlParser(HTMLParser):
    """Read visible message structure and anchors without rendering sender HTML."""

    headings = {"h1", "h2", "h3", "h4", "h5", "h6"}
    boundaries = headings | {"p", "div", "li", "ul", "ol", "tr", "td", "th", "section", "article", "br", "hr", "blockquote"}
    hidden_tags = {"head", "style", "script", "title", "template", "svg", "noscript"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.blocks = []
        self.links = []
        self.seen_urls = set()
        self.hidden_stack = []
        self.text = []
        self.role = "paragraph"
        self.anchor_url = ""
        self.anchor_text = []
        self.previous_label = ""

    def flush(self):
        text = _visible_text("".join(self.text))
        if text:
            self.blocks.append({"role": self.role, "text": text})
        self.text.clear()
        self.previous_label = ""

    def finish_link(self):
        if self.anchor_url and self.anchor_url not in self.seen_urls:
            label = _visible_text("".join(self.anchor_text))
            self.previous_label = label
            # An image-only copy can precede the labeled CTA for the same target.
            if label:
                self.seen_urls.add(self.anchor_url)
            self.links.append({"label": label, "url": self.anchor_url})
        self.anchor_url = ""
        self.anchor_text.clear()

    def handle_starttag(self, tag, attributes):
        attrs = dict(attributes)
        if self.hidden_stack or tag in self.hidden_tags or "hidden" in attrs or re.search(
            r"(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden|mso-hide\s*:\s*all)\b",
            attrs.get("style") or "", re.I,
        ):
            if tag not in _VOID_HTML_TAGS:
                self.hidden_stack.append(tag)
            return
        if tag in self.boundaries:
            self.flush()
            if tag in self.headings:
                self.role = "heading"
            elif tag == "li":
                self.role = "item"
            if self.anchor_url:
                self.anchor_text.append(" ")
        if tag == "a":
            self.finish_link()
            if self.previous_label and _visible_text("".join(self.text)) == self.previous_label:
                self.flush()
            url = (attrs.get("href") or "").strip()
            if _web_url(url):
                self.anchor_url = url

    def handle_endtag(self, tag):
        if self.hidden_stack:
            if tag in self.hidden_stack:
                index = len(self.hidden_stack) - 1 - self.hidden_stack[::-1].index(tag)
                del self.hidden_stack[index:]
            return
        if tag == "a":
            self.finish_link()
        if tag in self.boundaries:
            self.flush()
            if tag in self.headings or tag == "li":
                self.role = "paragraph"

    def handle_data(self, data):
        if not self.hidden_stack:
            self.text.append(data)
            if self.anchor_url:
                self.anchor_text.append(data)


def _message_html(source: str) -> _MessageHtmlParser:
    parser = _MessageHtmlParser()
    parser.feed(source)
    parser.close()
    parser.flush()
    parser.finish_link()
    return parser


class _MicrodataParser(HTMLParser):
    """Lightweight Schema.org HTML Microdata extractor (used by Amazon/Gmail)."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.items: list[dict] = []
        self._scope_stack: list[tuple[int, dict]] = []
        self._prop_stack: list[tuple[int, dict, str, list[str]]] = []
        self._depth = 0

    @staticmethod
    def _add_prop(target: dict, key: str, value) -> None:
        if not key or value is None or value == "":
            return
        if key in target:
            existing = target[key]
            if isinstance(existing, list):
                existing.append(value)
            else:
                target[key] = [existing, value]
        else:
            target[key] = value

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]):
        tag_l = tag.lower()
        is_void = tag_l in _VOID_HTML_TAGS
        if not is_void:
            self._depth += 1

        attr_map = {k.lower(): (v if v is not None else "") for k, v in attrs}
        has_scope = "itemscope" in attr_map
        itemprop = (attr_map.get("itemprop") or "").strip()
        itemtype = (attr_map.get("itemtype") or "").strip()

        if has_scope:
            obj: dict = {}
            if itemtype:
                obj["@type"] = itemtype.rsplit("/", 1)[-1]
            if self._scope_stack and itemprop:
                self._add_prop(self._scope_stack[-1][1], itemprop, obj)
            else:
                self.items.append(obj)
            if not is_void:
                self._scope_stack.append((self._depth, obj))
            return

        if itemprop and self._scope_stack:
            parent_obj = self._scope_stack[-1][1]
            val = ""
            if tag_l == "meta":
                val = attr_map.get("content", "").strip()
            elif tag_l in ("link", "a", "area"):
                val = attr_map.get("href", "").strip()
            elif tag_l in ("img", "audio", "embed", "iframe", "source", "track", "video"):
                val = attr_map.get("src", "").strip()
            elif tag_l == "time":
                val = attr_map.get("datetime", "").strip()
            elif tag_l == "data":
                val = attr_map.get("value", "").strip()

            if val:
                self._add_prop(parent_obj, itemprop, val)
            elif not is_void:
                self._prop_stack.append((self._depth, parent_obj, itemprop, []))

    def handle_data(self, data: str):
        if self._prop_stack:
            self._prop_stack[-1][3].append(data)

    def handle_endtag(self, tag: str):
        tag_l = tag.lower()
        if tag_l in _VOID_HTML_TAGS:
            return
        while self._prop_stack and self._prop_stack[-1][0] >= self._depth:
            _, parent_obj, itemprop, chunks = self._prop_stack.pop()
            text_val = re.sub(r"\s+", " ", "".join(chunks)).strip()
            if text_val:
                self._add_prop(parent_obj, itemprop, text_val)
        while self._scope_stack and self._scope_stack[-1][0] >= self._depth:
            self._scope_stack.pop()
        if self._depth > 0:
            self._depth -= 1


def extract_microdata(html_text: str) -> list[dict]:
    if not html_text or "itemscope" not in html_text.lower():
        return []
    try:
        parser = _MicrodataParser()
        parser.feed(html_text)
        return parser.items
    except Exception:
        return []


def extract_product_images(html_text: str) -> list[dict]:
    """Extract candidate product <img> tags (url + alt) from order HTML emails."""
    if not html_text:
        return []
    images = []
    seen = set()
    for m in re.finditer(r"<img\b([^>]+)>", html_text, flags=re.I):
        attrs = m.group(1)
        src_m = re.search(r'\bsrc=["\'](https?://[^"\']+)["\']', attrs, flags=re.I)
        if not src_m:
            continue
        url = html_mod.unescape(src_m.group(1)).strip()
        if url in seen:
            continue
        # Skip tracking pixels, spacers, logos, icons, and 1x1 gifs
        if re.search(r"pixel|spacer|beacon|transparent|logo|icon|badge|social|facebook|twitter|instagram|prime-logo|amazon-logo|amzn_logo|smile\.gif|open\?|\.svg\b", url, re.I):
            continue
        w_m = re.search(r'\bwidth=["\']?(\d+)', attrs, flags=re.I)
        h_m = re.search(r'\bheight=["\']?(\d+)', attrs, flags=re.I)
        if (w_m and int(w_m.group(1)) <= 24) or (h_m and int(h_m.group(1)) <= 24):
            continue
        alt_m = re.search(r'\balt=["\']([^"\']*)["\']', attrs, flags=re.I)
        alt = html_mod.unescape(alt_m.group(1)).strip() if alt_m else ""
        seen.add(url)
        images.append({"url": url, "alt": alt})
    return images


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
    review_label = ""
    for lnk in links:
        lbl = lnk["label"].lower()
        url = lnk["url"]
        if not confirm_url and re.search(r"yes,?\s*(this|it)\s*was\s*me|sim,?\s*fui\s*eu|confirm|approve", lbl):
            confirm_url = url
        if not secure_url and re.search(r"secure|change password|reset password|revoke|check activity|review activity|verificar atividade|protect|proteger|alterar senha|n[ãa]o fui eu", lbl + " " + url):
            secure_url = url
            review_label = lnk["label"] if re.fullmatch(r"check activity|review activity|verificar atividade", lbl) else ""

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
            "label": review_label if secure_url and review_label else "No, secure my account",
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
        m = re.search(r"^[ \t:]*([A-Z0-9]{4,8}(?:-[A-Z0-9]{3,6})?)[ \t\r]*$", blob, re.M)
        if m and re.search(r"\d", m.group(1)):
            code = m.group(1)
    if not code and meta["serviceId"] == "steam":
        m = re.search(r"(?:steam guard|(?:login|sign.in) code|c[óo]digo)[^\n]{0,120}\n\s*([A-Z0-9]{5})\b", text, re.I)
        if m:
            code = m.group(1).upper()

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


def _as_list(val) -> list:
    if val is None:
        return []
    return val if isinstance(val, list) else [val]


def _clean_merchant_name(name: str, fallback: str) -> str:
    raw = (name or "").strip()
    if not raw:
        return fallback
    # Normalize "Amazon.com.br" -> "Amazon"
    raw = re.sub(r"\.com(?:\.[a-z]{2})?$", "", raw, flags=re.I).strip()
    return raw or fallback


def _extract_subject_item_hint(subject: str) -> tuple[str, bool]:
    """Return (cleaned_title, was_truncated) from an order email subject."""
    s = (subject or "").strip()
    s = re.sub(
        r"^(?:re:\s*)?(?:enviado|shipped|dispatched|saiu para entrega|out for delivery|entregue|delivered|pedido confirmado|order confirmed|seu pedido|your order|confirma[çc][ãa]o do pedido)\s*[:\-–]\s*",
        "",
        s,
        flags=re.I,
    ).strip()
    if len(s) >= 2 and ((s[0] == '"' and s[-1] == '"') or (s[0] == "'" and s[-1] == "'")):
        s = s[1:-1].strip()
    truncated = s.endswith("...") or s.endswith("…")
    prefix = re.sub(r"(?:\.{3}|…)+$", "", s).strip()
    return prefix, truncated


def _parse_iso_eta(iso_str: str) -> tuple[str, str]:
    """Convert an ISO-8601 arrival timestamp into (etaKind, etaValue)."""
    if not iso_str:
        return "", ""
    m = re.match(r"(\d{4})-(\d{2})-(\d{2})", iso_str.strip())
    if not m:
        return "", ""
    try:
        target = datetime(int(m.group(1)), int(m.group(2)), int(m.group(3))).date()
        today = datetime.now().date()
        delta = (target - today).days
        if delta == 0:
            return "today", target.isoformat()
        if delta == 1:
            return "tomorrow", target.isoformat()
        return "date", target.strftime("%d %b")
    except Exception:
        return "", ""


def _extract_order(
    meta: dict,
    text: str,
    links: list[dict],
    json_ld: list[dict],
    msg: dict,
    html_body: str = "",
) -> dict:
    order_no = ""
    tracking_no = ""
    track_url = ""
    order_url = ""
    item_url = ""
    item_name = ""
    item_image = ""
    item_count = 0
    merchant = ""
    carrier = ""
    total = ""
    delivery_address = ""
    schema_status = ""
    eta_iso = ""

    schema_blocks = list(json_ld) + extract_microdata(html_body)

    def _consume_product(prod):
        nonlocal item_name, item_image, item_url, item_count
        if not isinstance(prod, dict):
            return
        name = str(prod.get("name") or "").strip()
        img = prod.get("image")
        if isinstance(img, list) and img:
            img = img[0]
        if isinstance(img, dict):
            img = img.get("url") or img.get("contentUrl") or ""
        img = str(img or "").strip()
        url = str(prod.get("url") or "").strip()
        if name or img:
            item_count += 1
        if name and not item_name:
            item_name = name
        if img and not item_image and img.startswith("http"):
            item_image = img
        if url and not item_url and url.startswith("http"):
            item_url = url

    def _consume_order_obj(obj: dict):
        nonlocal order_no, tracking_no, track_url, order_url, item_url
        nonlocal merchant, carrier, total, delivery_address, schema_status, eta_iso
        t = str(obj.get("@type", "")).lower()
        if "parceldelivery" in t:
            tracking_no = str(obj.get("trackingNumber") or tracking_no)
            track_url = str(obj.get("trackingUrl") or track_url)
            eta_iso = str(obj.get("expectedArrivalUntil") or obj.get("expectedArrivalFrom") or eta_iso)
            if obj.get("deliveryStatus"):
                schema_status = str(obj.get("deliveryStatus"))
            car = obj.get("carrier")
            if isinstance(car, dict) and car.get("name"):
                carrier = str(car["name"]).strip()
            elif isinstance(car, str) and car.strip():
                carrier = car.strip()
            addr = obj.get("deliveryAddress")
            if isinstance(addr, dict):
                parts = [str(addr.get(k) or "").strip() for k in ("addressLocality", "addressRegion")]
                parts = [p for p in parts if p]
                if parts:
                    delivery_address = ", ".join(parts)
            for prod in _as_list(obj.get("itemShipped")):
                _consume_product(prod)
            for parent in _as_list(obj.get("partOfOrder")):
                if isinstance(parent, dict):
                    _consume_order_obj(parent)

        if "order" in t:
            order_no = str(obj.get("orderNumber") or order_no)
            if obj.get("url") and not order_url:
                order_url = str(obj["url"])
            if obj.get("orderStatus") and not schema_status:
                schema_status = str(obj["orderStatus"])
            merch = obj.get("merchant") or obj.get("seller")
            if isinstance(merch, dict) and merch.get("name") and not merchant:
                merchant = str(merch["name"]).strip()
            elif isinstance(merch, str) and merch.strip() and not merchant:
                merchant = merch.strip()
            if obj.get("price") and not total:
                total = f"{obj.get('priceCurrency', '')} {obj.get('price')}".strip()
            for offer in _as_list(obj.get("acceptedOffer")):
                if isinstance(offer, dict):
                    _consume_product(offer.get("itemOffered"))
                    if offer.get("price") and not total:
                        total = f"{offer.get('priceCurrency', '')} {offer.get('price')}".strip()
            for prod in _as_list(obj.get("orderedItem")):
                _consume_product(prod)
            for act in _as_list(obj.get("potentialAction")):
                if isinstance(act, dict):
                    at = str(act.get("@type", "")).lower()
                    target = str(act.get("url") or act.get("target") or "").strip()
                    if target.startswith("http"):
                        if "track" in at and not track_url:
                            track_url = target
                        elif "view" in at and not order_url:
                            order_url = target

    for blk in schema_blocks:
        if isinstance(blk, dict):
            _consume_order_obj(blk)

    # Strip raw URLs before running text regexes so URL slugs (like "order-history")
    # are never misparsed as order numbers or statuses.
    clean_text = re.sub(r"https?://\S+", " ", text or "")
    subject = msg.get("subject", "") or ""
    merchant = _clean_merchant_name(merchant, meta["serviceName"])

    # Order number fallbacks: URL query params -> Amazon 3-7-7 format -> strict text regex (must contain a digit)
    if not order_no:
        for lnk in links:
            unquoted = urllib.parse.unquote(lnk.get("url", ""))
            m_q = re.search(r"(?:orderId|orderID|order_id|orderNumber)=([A-Z0-9\-]{5,24})", unquoted, re.I)
            if m_q and re.search(r"\d", m_q.group(1)):
                order_no = m_q.group(1)
                break
    if not order_no:
        m_amz = re.search(r"\b(\d{3}-\d{7}-\d{7})\b", clean_text)
        if m_amz:
            order_no = m_amz.group(1)
    if not order_no:
        m_ord = re.search(
            r"(?:n[úu]mero do pedido|order\s*(?:number|id|#)|pedido\s*(?:n[º°o]\.?|#)?)\s*[:\-]?\s*#?([A-Z0-9][A-Z0-9\-]{4,23})\b",
            clean_text,
            re.I,
        )
        if m_ord and re.search(r"\d", m_ord.group(1)):
            order_no = m_ord.group(1)

    # Link classification (track package, view order, view item)
    for lnk in links:
        url = lnk.get("url", "")
        lbl = lnk.get("label", "")
        unquoted = urllib.parse.unquote(url)
        probe = f"{lbl} {unquoted}"
        if not track_url and re.search(r"progress-tracker|track(?:ing)?|rastrear|acompanhar\s*(?:pacote|envio|entrega)", probe, re.I):
            track_url = url
        elif not order_url and re.search(r"order-details|order-summary|ver\s+pedido|view\s+order|visualizar ou editar pedido|detalhes\s+do\s+pedido|your-orders", probe, re.I):
            order_url = url
        elif not item_url and re.search(r"/dp/[A-Z0-9]{10}|/gp/product/[A-Z0-9]{10}|ver\s+item|view\s+item", probe, re.I):
            item_url = url

    # Product name & thumbnail fallbacks
    subj_hint, was_truncated = _extract_subject_item_hint(subject)
    product_imgs = extract_product_images(html_body)

    if not item_name and subj_hint:
        hint_l = subj_hint.lower()
        # Try to recover full untruncated name from image alt text or link labels
        if was_truncated and len(hint_l) >= 6:
            for img in product_imgs:
                alt = img.get("alt", "").strip()
                if alt.lower().startswith(hint_l) and len(alt) > len(subj_hint):
                    item_name = alt
                    if not item_image:
                        item_image = img["url"]
                    break
            if not item_name:
                for lnk in links:
                    lbl = lnk.get("label", "").strip()
                    if lbl.lower().startswith(hint_l) and len(lbl) > len(subj_hint):
                        item_name = lbl
                        if not item_url:
                            item_url = lnk["url"]
                        break
        if not item_name:
            item_name = subj_hint + ("…" if was_truncated else "")

    if not item_image and product_imgs:
        # Prefer Amazon / retail product CDN images or images with non-empty alt matching item
        hint_l = (item_name or subj_hint).lower()[:16]
        for img in product_imgs:
            if hint_l and img.get("alt", "").lower().startswith(hint_l):
                item_image = img["url"]
                break
        if not item_image:
            for img in product_imgs:
                if re.search(r"media-amazon\.com/images/I/|images-amazon\.com/images/I/|mlstatic\.com|susercontent\.com", img["url"], re.I):
                    item_image = img["url"]
                    break
        if not item_image:
            item_image = product_imgs[0]["url"]

    if item_count <= 0:
        item_count = 1

    # Accurate delivery stage & status (Schema -> Subject -> Body affirmative phrases)
    stage = 0
    status_key = "confirmed"
    status_label = "Order confirmed"

    schema_s = schema_status.lower()
    subj_l = subject.lower()

    if "delivered" in schema_s:
        stage, status_key, status_label = 3, "delivered", "Delivered"
    elif "outfordelivery" in schema_s or "out_for_delivery" in schema_s:
        stage, status_key, status_label = 2, "out_for_delivery", "Out for delivery"
    elif "intransit" in schema_s or "in_transit" in schema_s or "shipped" in schema_s:
        stage, status_key, status_label = 1, "shipped", "Shipped"
    elif re.search(r"saiu para entrega|out for delivery|chega(?:ndo|r[áa])?\s+hoje|arriving today", subj_l):
        stage, status_key, status_label = 2, "out_for_delivery", "Out for delivery"
    elif re.search(r"^\s*(?:entregue|delivered)\b|foi entregue|was delivered", subj_l):
        stage, status_key, status_label = 3, "delivered", "Delivered"
    elif re.search(r"^\s*(?:enviado|shipped|dispatched)\b|pacote foi enviado|has shipped|em tr[aâ]nsito|in transit", subj_l):
        stage, status_key, status_label = 1, "shipped", "Shipped"
    elif re.search(r"(?:pacote|pedido)\s+saiu para entrega|(?:package|order)\s+is out for delivery|arriving today|chega(?:ndo|r[áa])?\s+hoje", clean_text, re.I):
        stage, status_key, status_label = 2, "out_for_delivery", "Out for delivery"
    elif re.search(
        r"(?:seu (?:pedido|pacote) foi entregue|foi entregue em|was delivered|has been delivered|package was delivered)",
        clean_text,
        re.I,
    ) and not re.search(r"n[ãa]o foi entregue|ser[áa] entregue|pode ser entregue|will be delivered", clean_text, re.I):
        stage, status_key, status_label = 3, "delivered", "Delivered"
    elif re.search(r"pacote foi enviado|pedido foi enviado|has shipped|is on the way|em tr[aâ]nsito|in transit", clean_text, re.I):
        stage, status_key, status_label = 1, "shipped", "Shipped"

    # Delivery ETA extraction
    eta_kind, eta_value = _parse_iso_eta(eta_iso)
    if not eta_kind and stage < 3:
        m_eta = re.search(
            r"(?:entrega prevista(?:\s+para)?|previs[ãa]o de entrega|chegar[áa](?:\s+em)?|chega(?=\s+\d)|arriving|expected delivery|estimated delivery|delivery estimate)\s*[:\-]?\s*([^\n\r\.]{3,48})",
            clean_text,
            re.I,
        )
        if m_eta:
            raw_eta = re.sub(r"\s+", " ", m_eta.group(1)).strip(" :-–,")
            if raw_eta:
                low_eta = raw_eta.lower()
                if re.search(r"\b(hoje|today)\b", low_eta):
                    eta_kind, eta_value = "today", raw_eta
                elif re.search(r"\b(amanh[ãa]|tomorrow)\b", low_eta):
                    eta_kind, eta_value = "tomorrow", raw_eta
                else:
                    eta_kind, eta_value = "text", raw_eta

    # Extract total from text if not in schema
    if not total:
        m_tot = re.search(
            r"(?:total do pedido|order total|total)\s*[:\-]?\s*((?:R\$|US\$|€|£|\$)\s?\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{2})?)",
            clean_text,
            re.I,
        )
        if m_tot:
            total = m_tot.group(1).strip()

    # Build deduplicated, clean action buttons
    actions = []
    seen_action_urls = set()

    if track_url:
        seen_action_urls.add(track_url)
        actions.append({
            "id": "track_order",
            "label": "Track package",
            "icon": "local_shipping",
            "style": "primary",
            "handler": "open_url",
            "url": track_url,
        })

    if order_url and order_url not in seen_action_urls:
        seen_action_urls.add(order_url)
        actions.append({
            "id": "view_order",
            "label": "View order",
            "icon": "receipt_long",
            "style": "tonal" if actions else "primary",
            "handler": "open_url",
            "url": order_url,
        })

    if item_url and item_url not in seen_action_urls:
        seen_action_urls.add(item_url)
        actions.append({
            "id": "view_item",
            "label": "View item",
            "icon": "inventory_2",
            "style": "tonal" if actions else "outlined",
            "handler": "open_url",
            "url": item_url,
        })

    return {
        "title": item_name or subject or "Order update",
        "subtitle": merchant,
        "payload": {
            "itemName": item_name or subject or "Order update",
            "itemCount": item_count,
            "itemImage": item_image,
            "merchant": merchant,
            "orderNumber": order_no,
            "trackingNumber": tracking_no if tracking_no != order_no else "",
            "carrier": carrier,
            "statusKey": status_key,
            "status": status_label,
            "stage": stage,
            "etaKind": eta_kind,
            "etaValue": eta_value,
            "total": total,
            "deliveryAddress": delivery_address,
            "paymentConfirmed": meta["serviceId"] == "amazon" and bool(re.search(
                r"confirma[çc][ãa]o d[eo] pagamento|payment confirmation|seu pagamento foi recebido",
                subject + "\n" + clean_text, re.I,
            )),
            "summary": "",
        },
        "actions": actions,
        "enrichment": None,
    }


_BODY_URL = re.compile(r"https?://[^\s<>\"'\)\]]+", re.I)
_BODY_MARKUP = re.compile(r"<!--|</?(?:html|body|div|span|p|br|b|strong|em|a|table|font|img)\b[^>]*>", re.I)
_FOOTER = re.compile(
    r"^(?:unsubscribe\b|cancelar (?:inscri[çc][ãa]o|assinatura)\b|(?:set|manage) (?:your )?(?:email |communication )?preferences\b|"
    r"(?:atualiz[ae]r?|alter[ae]r?) (?:suas )?(?:prefer[êe]ncias|configura[çc][õo]es)(?: de (?:e-mail|notifica)|$)|"
    r"view (?:this email )?in (?:your )?browser\b|©|all rights reserved|todos os direitos reservados|"
    r"you (?:are receiving|received) this email|this (?:email|notification)(?: message)? (?:was auto-generated|has been sent)|"
    r"este e-?mail foi enviado (?:a voc[êe] para informar|para o seguinte endere[çc]o)|"
    r"if you no longer wish|siga-nos nas redes sociais|follow us on|trouble viewing this message|"
    r"como voc[êe] avalia o e-mail|saiba por que inclu[íi]mos isso|P\.?O\.? Box \d)",
    re.I,
)
_NAV_LABEL = re.compile(
    r"^(?:home|p[áa]gina inicial|help(?: center)?|ajuda|privacy(?: policy)?|pol[íi]tica de privacidade|"
    r"terms(?: of (?:use|service))?|terms and conditions|termos de (?:uso|servi[çc]o)|"
    r"unsubscribe|descadastre-se|cancelar inscri[çc][ãa]o|email preferences|"
    r"update my preferences|ver no navegador|view (?:in|on) browser|"
    r"android app|ios app|app store|google play|download the app|baixe o app|"
    r"products|solutions|documentation|console|free trial|"
    r"facebook|instagram|linkedin|twitter|youtube|x|clique aqui\.?|click here\.?|"
    r"sua conta|comprar novamente|sobre n[óo]s|contact us|visit website|"
    r"products solutions documentation console free trial|"
    r"see why we included this|saiba por que inclu[íi]mos isso)[.!]?$",
    re.I,
)
_ACTION_LABEL = re.compile(
    r"^(?:view|open|read|see|check|review|learn|try|get|claim|activate|watch|update|download|connect|accept|"
    r"shop|listen|explore|ver|veja|visualiz[ae]r?|acesse|acessar|abra|abrir|ou[çc]a|saiba|experimente|"
    r"resgate|ative|ganhe|conect[ae]r?|aceit[ae]r?|confira|assist[ae]r?)\b",
    re.I,
)


def _message_blocks(blocks: list[dict], subject: str, actions: list[dict]) -> list[dict]:
    seen = {_visible_text(subject).casefold()}
    seen.update(a["label"].casefold() for a in actions)
    result = []
    remaining = 14000
    for block in blocks:
        text = _visible_text(_BODY_URL.sub("", block["text"])).strip(" <>:–\t")
        key = text.casefold()
        if not text or key in seen or re.fullmatch(r"[\s\-_=*~·•|:>]+", text) or _FOOTER.search(text) or _NAV_LABEL.fullmatch(text):
            continue
        if not result and (text.isdecimal() or re.match(r"^(?:hi there|hello|hi|ol[áa]|oi)[!, ].{0,45}[!,]$", text, re.I)):
            continue
        if re.fullmatch(r"\[(?:image|imagem):[^\]]*\]", text, re.I):
            continue
        role = block["role"]
        if role == "paragraph" and re.match(r"^[-•]\s+", text):
            role = "item"
            text = text[2:].lstrip()
        if len(text) > remaining:
            result.append({"role": role, "text": text[:remaining].rstrip() + "…"})
            break
        result.append({"role": role, "text": text})
        seen.add(key)
        remaining -= len(text)
        if len(result) >= 80 or remaining <= 0:
            break
    return result


def _message_actions(links: list[dict], preferred: list[dict]) -> list[dict]:
    candidates = []
    for link in links:
        url = link["url"]
        label = _visible_text(link["label"])
        host = urllib.parse.urlsplit(url).hostname
        if not (3 <= len(label) <= 72) or label.endswith(":") or _BODY_URL.match(label) or _NAV_LABEL.fullmatch(label) or _FOOTER.match(label):
            continue
        if re.search(r"/(?:unsubscribe|optout|communication-preferences)(?:[/?#]|$)", url, re.I):
            continue
        if host in {"facebook.com", "www.facebook.com", "twitter.com", "x.com", "linkedinmobileapp.com", "www.linkedinmobileapp.com"}:
            continue
        candidates.append((bool(_ACTION_LABEL.search(label)), {"label": label, "url": url}))

    actions = []
    seen_urls, seen_labels = set(), set()
    for link in preferred + [link for _, link in sorted(candidates, key=lambda item: not item[0])]:
        key = link["label"].casefold()
        if key in seen_labels or link["url"] in seen_urls:
            continue
        seen_labels.add(key)
        seen_urls.add(link["url"])
        actions.append({
            "id": f"open_link_{len(actions)}",
            "label": link["label"],
            "icon": "open_in_new",
            "style": "primary" if not actions else "tonal",
            "handler": "open_url",
            "url": link["url"],
        })
        if len(actions) == 3:
            break
    return actions


def _extract_generic(meta: dict, html: _MessageHtmlParser, links: list[dict], msg: dict) -> dict:
    title = msg.get("subject") or "(no subject)"
    plain = msg.get("plainBody") or ""
    if _BODY_MARKUP.search(plain):
        plain_blocks = _message_html(plain).blocks
    else:
        plain_blocks = [{"role": "paragraph", "text": line} for line in plain.splitlines()]
    inline_links = []
    for line in plain.splitlines():
        match = re.fullmatch(r"\s*([^<>:\n]{3,72}?)\s*[:–-]?\s*[<(]?(https?://[^\s)>]+)[>)]?\s*", line)
        if match and _web_url(match[2]):
            inline_links.append({"label": match[1].strip(" :-–"), "url": match[2].rstrip(".,;:")})

    highlight = ""
    facts = []
    preferred = []
    if meta["serviceId"] == "steam" and meta["kind"] == "offer":
        item = re.match(r"^(.+?) from your Steam wishlist\b", title, re.I)
        if item:
            title = item[1]
            visible = "\n".join(b["text"] for b in html.blocks)
            discount = re.search(r"-\d{1,3}%", visible) or re.search(r"(\d{1,3})%\s*(?:off|de desconto)", plain, re.I)
            prices = re.search(r"((?:R\$|US\$|€|£|\$)\s*[\d.,]+)\s+((?:R\$|US\$|€|£|\$)\s*[\d.,]+)", visible)
            if discount:
                highlight = "−" + discount[0].lstrip("-").split("%")[0] + "%"
                if prices:
                    highlight += "  ·  " + prices[2]
            for link in links:
                url = urllib.parse.urlsplit(link["url"])
                if url.hostname == "store.steampowered.com" and url.path.startswith("/app/"):
                    preferred.append({"label": "View game", "url": link["url"]})
                    break
    elif meta["serviceId"] == "supabase":
        for link in links:
            url = urllib.parse.urlsplit(link["url"])
            if url.hostname == "supabase.com" and re.fullmatch(r"/dashboard/project/[^/]+/?", url.path) and link["label"]:
                preferred.append({"label": "Open project", "url": link["url"]})
                if re.search(r"has been paused\.?$", title, re.I):
                    title, highlight = link["label"], "Project paused"
                elif re.search(r"(?:is going to be|will be) paused\.?$", title, re.I):
                    title, highlight = link["label"], "Pause scheduled"
                break

    actions = _message_actions(links + inline_links, preferred)
    blocks = _message_blocks(html.blocks, msg.get("subject", ""), actions)
    if not blocks:
        blocks = _message_blocks(plain_blocks, msg.get("subject", ""), actions)
    if not blocks:
        snippet = [{"role": "paragraph", "text": strip_html(msg.get("snippet") or "")}]
        blocks = _message_blocks(snippet, msg.get("subject", ""), actions)
    if highlight and meta["serviceId"] == "steam":
        blocks = [b for b in blocks if not re.fullmatch(r"-\d+%|(?:R\$|US\$|€|£|\$)\s*[\d.,]+\s+(?:R\$|US\$|€|£|\$)\s*[\d.,]+", b["text"])]
    if meta["serviceId"] == "youtube" and re.search(r"retrospectiva|recap", title, re.I):
        stats = re.compile(
            r"^[\d.,]+\s+(?:novos? inscritos?|visualiza[çc][õo]es|marca[çc][õo]es.+gostei.+|"
            r"horas? (?:de )?tempo de exibi[çc][ãa]o|new subscribers?|views?|likes?|hours? (?:of )?watch time)$", re.I,
        )
        facts = [b["text"] for b in blocks if stats.fullmatch(b["text"])][:4]
        blocks = [b for b in blocks if b["text"] not in facts]

    return {
        "title": title,
        "subtitle": _extract_display_name(msg.get("from", "")),
        "payload": {
            "sender": msg.get("from", ""),
            "summary": "\n\n".join(b["text"] for b in blocks[:5])[:700],
            "blocks": blocks,
            "highlight": highlight,
            "facts": facts,
        },
        "actions": actions,
        "enrichment": None,
    }


def build_card(msg: dict) -> dict:
    """Build a complete structured Task Card from a full email dict."""
    html_body = msg.get("htmlBody", "") or ""
    plain_body = msg.get("plainBody", "") or ""
    ics_text = msg.get("icsText", "") or ""

    rendered = _message_html(html_body)
    text = plain_body.strip() if plain_body.strip() else "\n".join(block["text"] for block in rendered.blocks)
    links = rendered.links + _plain_links(plain_body)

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
        detail = _extract_bill(meta, text, links, extract_json_ld(html_body), msg)
    elif kind == "otp":
        detail = _extract_otp(meta, text, msg)
    elif kind == "order":
        detail = _extract_order(meta, text, links, extract_json_ld(html_body), msg, html_body=html_body)
    else:
        detail = _extract_generic(meta, rendered, links, msg)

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
