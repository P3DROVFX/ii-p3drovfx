#!/usr/bin/env python3
"""Unit tests for Email Tasks / Triage parser, enricher, and actions."""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS_DIR = ROOT / "scripts" / "email"
sys.path.insert(0, str(SCRIPTS_DIR))

import triage_parser  # noqa: E402
import triage_enrich  # noqa: E402


class TestEmailTriageParser(unittest.TestCase):
    def test_cloudflare_security_alert(self):
        msg = {
            "id": "m-cf-1",
            "threadId": "t-cf-1",
            "subject": "New login on Firefox on Linux",
            "from": "Cloudflare <noreply@notify.cloudflare.com>",
            "to": "Demo <demo@example.com>",
            "snippet": "New login to your Cloudflare account",
            "timestamp": 1764360000,
            "unread": True,
            "plainBody": (
                "New login to your Cloudflare account\n"
                "Device: Firefox on Linux\n"
                "When: 01:47\n"
                "Where: Lisbon, Portugal\n"
                "IP Address: 198.51.100.12\n"
                "Account: Demo\n"
            ),
            "htmlBody": '<a href="https://dash.cloudflare.com/profile/security">No, secure my account</a>',
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "security_alert")
        self.assertEqual(card["service"]["id"], "cloudflare")
        self.assertEqual(card["payload"]["device"], "Firefox on Linux")
        self.assertEqual(card["payload"]["where"], "Lisbon, Portugal")
        self.assertEqual(card["payload"]["account"], "Demo")
        self.assertEqual(card["payload"]["ip"], "198.51.100.12")
        self.assertEqual(len(card["actions"]), 2)
        self.assertEqual(card["actions"][1]["url"], "https://dash.cloudflare.com/profile/security")

    def test_github_review_comment(self):
        msg = {
            "id": "m-gh-1",
            "threadId": "t-gh-1",
            "subject": "Re: [org/lumen-app] Checklist loading optimization (PR #268)",
            "from": "Tomas Ruiz <notifications@github.com>",
            "headers": {
                "X-GitHub-Reason": "comment",
                "X-GitHub-Sender": "tomasruiz",
                "Reply-To": "reply+token123@reply.github.com",
                "Message-ID": "<org/lumen-app/pull/268/c1@github.com>",
            },
            "plainBody": (
                "@tomasruiz commented on this pull request.\n\n"
                "Could we load these in one go instead of awaiting each member in turn?\n\n"
                "-- \nReply to this email directly or view it on GitHub:\n"
                "https://github.com/org/lumen-app/pull/268#discussion_r1\n"
            ),
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "github_review_comment")
        self.assertEqual(card["service"]["id"], "github")
        self.assertEqual(card["payload"]["repo"], "org/lumen-app")
        self.assertEqual(card["payload"]["prNumber"], 268)
        self.assertEqual(card["payload"]["authorInitials"], "TR")
        self.assertIn("load these in one go", card["payload"]["commentBody"])
        self.assertNotIn("Reply to this email directly", card["payload"]["commentBody"])
        self.assertEqual(card["payload"]["replyTo"], "reply+token123@reply.github.com")

    def test_github_review_request(self):
        msg = {
            "id": "m-gh-2",
            "threadId": "t-gh-2",
            "subject": "[org/lumen-app] Team invites: one email per teammate (PR #274)",
            "from": "Priya Natarajan <notifications@github.com>",
            "headers": {"X-GitHub-Reason": "review_requested"},
            "plainBody": "Priya Natarajan requested your review on:\nhttps://github.com/org/lumen-app/pull/274\n",
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "github_review_request")
        self.assertEqual(card["title"], "Team invites: one email per teammate")
        self.assertEqual(card["enrichment"]["type"], "github_pr")
        self.assertEqual(card["enrichment"]["repo"], "org/lumen-app")
        self.assertEqual(card["enrichment"]["prNumber"], 274)
        action_ids = [a["id"] for a in card["actions"]]
        self.assertEqual(action_ids, ["approve", "open_pr", "comment"])

    def test_calendar_invite_and_khal_clash_enrichment(self):
        ics = (
            "BEGIN:VCALENDAR\n"
            "BEGIN:VEVENT\n"
            "SUMMARY:Design review: notification dock\n"
            "DTSTART:20261127T150000\n"
            "DTEND:20261127T154500\n"
            "LOCATION:https://meet.google.com/abc-defg-hij\n"
            "END:VEVENT\n"
            "END:VCALENDAR\n"
        )
        msg = {
            "id": "m-cal-1",
            "subject": "Invitation: Design review: notification dock @ Fri Nov 27",
            "from": "Google Calendar <calendar-notification@google.com>",
            "htmlBody": '<a href="https://calendar.google.com/calendar/event?eid=xyz">Open in Google Calendar</a>',
            "icsText": ics,
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "calendar_invite")
        self.assertEqual(card["payload"]["startTime"], "15:00")
        self.assertEqual(card["payload"]["endTime"], "15:45")
        self.assertEqual(card["payload"]["durationMinutes"], 45)
        self.assertEqual(card["payload"]["meetingLabel"], "Google Meet")
        self.assertEqual(card["enrichment"]["type"], "calendar_day")

        # Create temporary khal.db with overlapping 1:1 event
        with tempfile.TemporaryDirectory() as tmp:
            db_path = os.path.join(tmp, "khal.db")
            conn = sqlite3.connect(db_path)
            conn.execute("CREATE TABLE events (href TEXT, calendar TEXT, item TEXT)")
            conn.execute("CREATE TABLE recs_loc (dtstart INTEGER, dtend INTEGER, href TEXT, calendar TEXT)")
            day = datetime(2026, 11, 27, 0, 0, 0).astimezone()
            ts_1530 = int(day.replace(hour=15, minute=30).timestamp())
            ts_1600 = int(day.replace(hour=16, minute=0).timestamp())
            ts_1300 = int(day.replace(hour=13, minute=0).timestamp())
            ts_1400 = int(day.replace(hour=14, minute=0).timestamp())
            conn.execute("INSERT INTO events VALUES ('e1', 'work', 'BEGIN:VEVENT\nSUMMARY:1:1 with Tomas\nEND:VEVENT')")
            conn.execute("INSERT INTO recs_loc VALUES (?, ?, 'e1', 'work')", (ts_1530, ts_1600))
            conn.execute("INSERT INTO events VALUES ('e2', 'work', 'BEGIN:VEVENT\nSUMMARY:Lunch\nEND:VEVENT')")
            conn.execute("INSERT INTO recs_loc VALUES (?, ?, 'e2', 'work')", (ts_1300, ts_1400))
            conn.commit()
            conn.close()

            enr = triage_enrich.enrich_calendar_day("2026-11-27", "15:00", "15:45", "Design review: notification dock", db_path)
            self.assertTrue(enr["enriched"])
            self.assertEqual(len(enr["data"]["timelineEvents"]), 2)
            self.assertEqual(len(enr["data"]["clashes"]), 1)
            self.assertEqual(enr["data"]["clashes"][0]["title"], "1:1 with Tomas")

    def test_bank_bill_extraction(self):
        msg = {
            "id": "m-bill-1",
            "subject": "Example Bank bill due",
            "from": "Example Bank <billing@examplebank.com>",
            "plainBody": (
                "Amount due: ₹18,240\n"
                "Due: 29 Nov\n"
                "Minimum due: ₹910\n"
                "Card ending in 4421\n"
            ),
            "htmlBody": '<a href="https://examplebank.com/pay">Pay now</a>',
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "bill")
        self.assertEqual(card["payload"]["amount"], "₹18,240")
        self.assertEqual(card["payload"]["dueDate"], "29 Nov")
        self.assertEqual(card["payload"]["minimumDue"], "₹910")
        self.assertEqual(card["payload"]["cardLast4"], "4421")
        self.assertEqual(card["actions"][0]["id"], "pay_now")
        self.assertEqual(card["actions"][1]["id"], "mark_paid")

    def test_otp_and_sqlite_cache(self):
        with tempfile.TemporaryDirectory() as tmp:
            os.environ["II_EMAIL_TRIAGE_CACHE"] = os.path.join(tmp, "cards.db")
            msg = {
                "id": "m-otp-1",
                "subject": "Your verification code",
                "from": "Google <no-reply@accounts.google.com>",
                "plainBody": "Your verification code is 482913. Expires in 10 minutes.",
            }
            card = triage_parser.build_card(msg)
            self.assertEqual(card["kind"], "otp")
            self.assertEqual(card["payload"]["code"], "482913")
            triage_parser.put_cached_card("m-otp-1", card)
            loaded = triage_parser.get_cached_card("m-otp-1")
            self.assertIsNotNone(loaded)
            self.assertEqual(loaded["payload"]["code"], "482913")
            os.environ.pop("II_EMAIL_TRIAGE_CACHE", None)

    def test_generic_email_cleans_dividers_and_promotes_raw_urls(self):
        msg = {
            "id": "m-li-1",
            "subject": "Seu perfil foi exibido em pesquisas recentes",
            "from": "LinkedIn <messages-noreply@linkedin.com>",
            "plainBody": (
                "Pedro, veja o que você perdeu no LinkedIn\n"
                "----------------------------------------\n"
                "Seu perfil foi encontrado por funcionários dessas empresas\n"
                "Ver todas as pesquisas:https://www.linkedin.com/comm/me/search-appearances/?lipi=urn%3Ali%3Apage\n"
            ),
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "activity")
        self.assertNotIn("--------", card["payload"]["summary"])
        self.assertNotIn("https://", card["payload"]["summary"])
        self.assertEqual(len(card["actions"]), 1)
        self.assertEqual(card["actions"][0]["label"], "Ver todas as pesquisas")
        self.assertTrue(card["actions"][0]["url"].startswith("https://www.linkedin.com/"))

    def test_adaptive_body_uses_visible_blocks_and_unquoted_links(self):
        card = triage_parser.build_card({
            "subject": "Workshop",
            "from": "Team <news@example.com>",
            "htmlBody": """
                <head><style>.invisible { color: red }</style><title>Header</title></head>
                <div style="display:none"><span>Invisible preview</span></div>
                <h2>Agenda</h2><p>Doors open at <b>nine</b>.</p>
                <ul><li>Q&amp;A</li><li>Wrap-up</li></ul>
                <a href=https://example.com/workshop>See details</a>
                <a href=https://example.com/unsubscribe>Unsubscribe</a>
            """,
        })
        self.assertEqual(card["payload"]["blocks"], [
            {"role": "heading", "text": "Agenda"},
            {"role": "paragraph", "text": "Doors open at nine."},
            {"role": "item", "text": "Q&A"},
            {"role": "item", "text": "Wrap-up"},
        ])
        self.assertEqual([a["label"] for a in card["actions"]], ["See details"])
        literal = triage_parser.build_card({
            "plainBody": "<br>Boa notícia! <b>Seu benefício está disponível.</b>",
        })
        self.assertEqual(literal["payload"]["summary"], "Boa notícia! Seu benefício está disponível.")

    def test_steam_wishlist_and_supabase_pause_have_distinct_highlights(self):
        steam = triage_parser.build_card({
            "subject": "Example Game from your Steam wishlist is now on sale!",
            "from": "Steam <noreply@steampowered.com>",
            "htmlBody": """
                <a href="https://store.steampowered.com/app/123/"><img src="banner.jpg"></a>
                <table><tr><td>-50%</td><td>R$ 100,00 R$ 50,00</td></tr></table>
                <p>Offer ends Friday</p>
                <a href="https://store.steampowered.com/wishlist/">View your Wishlist</a>
            """,
        })
        self.assertEqual(steam["kind"], "offer")
        self.assertEqual(steam["title"], "Example Game")
        self.assertEqual(steam["payload"]["highlight"], "−50%  ·  R$ 50,00")
        self.assertEqual(steam["actions"][0]["label"], "View game")

        for subject, status in [("has been paused", "Project paused"), ("is going to be paused", "Pause scheduled")]:
            with self.subTest(subject=subject):
                supabase = triage_parser.build_card({
                    "subject": f"Your Supabase Project Example {subject}.",
                    "from": "Supabase <team@supabase.com>",
                    "htmlBody": '<p>Project <a href=https://supabase.com/dashboard/project/example>Example</a>.</p>',
                })
                self.assertEqual(supabase["kind"], "service_update")
                self.assertEqual(supabase["title"], "Example")
                self.assertEqual(supabase["payload"]["highlight"], status)
                self.assertEqual(supabase["actions"][0]["label"], "Open project")

    def test_google_activity_link_and_amazon_password_code(self):
        google = triage_parser.build_card({
            "subject": "Alerta de segurança",
            "from": "Google <no-reply@accounts.google.com>",
            "htmlBody": '<a href=https://accounts.google.com/AccountChooser>Verificar atividade</a>',
        })
        self.assertEqual(google["actions"][1]["label"], "Verificar atividade")
        self.assertEqual(google["actions"][1]["handler"], "open_url")

        amazon = triage_parser.build_card({
            "subject": "Assistência de senha da Amazon",
            "from": "Amazon <account-update@amazon.com.br>",
            "plainBody": "Para verificar sua identidade, use o seguinte código:\r\n\r\n:482913\r\n",
        })
        self.assertEqual(amazon["kind"], "otp")
        self.assertEqual(amazon["actions"][0]["copyText"], "482913")

    def test_amazon_payment_confirmation_preserves_delivery_stage(self):
        card = triage_parser.build_card({
            "subject": 'Confirmação de pagamento: “Item...”',
            "from": "Amazon <order-update@amazon.com.br>",
            "plainBody": "Seu pagamento foi recebido\nPedido feito\nEnviado\nSaiu para entrega\nEntregue\nChega 7 dezembro",
            "htmlBody": '<a href=https://www.amazon.com.br/order-details>Visualizar ou editar pedido</a>',
        })
        self.assertEqual(card["kind"], "order")
        self.assertTrue(card["payload"]["paymentConfirmed"])
        self.assertEqual(card["payload"]["stage"], 0)
        self.assertEqual(card["payload"]["etaValue"], "7 dezembro")
        self.assertEqual(card["actions"][0]["id"], "view_order")

    def test_amazon_order_microdata_and_no_raw_html_dump(self):
        msg = {
            "id": "m-amz-1",
            "threadId": "t-amz-1",
            "subject": 'Enviado: "Filtro de Linha com 6..."',
            "from": "Amazon.com.br <shipment-tracking@amazon.com.br>",
            "plainBody": (
                "Seus pedidos\r\n\r\n"
                "https://www.amazon.com.br/gp/css/order-history?ref_=fed_yo_default\r\n\r\n"
                "Sua conta\r\n\r\n"
                "https://www.amazon.com.br/your-account?ref_=fed_ya_default\r\n\r\n"
                "Seu pacote foi enviado! Se o pacote não for entregue até amanhã, entre em contato.\r\n"
            ),
            "htmlBody": (
                '<div itemscope itemtype="http://schema.org/ParcelDelivery">'
                '  <link itemprop="trackingUrl" href="https://www.amazon.com.br/progress-tracker/package?orderId=702-3031402-9851426"/>'
                '  <meta itemprop="expectedArrivalUntil" content="2099-12-10T23:59:59-03:00"/>'
                '  <div itemprop="carrier" itemscope itemtype="http://schema.org/Organization">'
                '    <meta itemprop="name" content="Amazon"/>'
                '  </div>'
                '  <div itemprop="itemShipped" itemscope itemtype="http://schema.org/Product">'
                '    <meta itemprop="name" content="Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras"/>'
                '    <meta itemprop="image" content="https://m.media-amazon.com/images/I/51example.jpg"/>'
                '    <link itemprop="url" href="https://www.amazon.com.br/dp/B07EXAMPLE"/>'
                '  </div>'
                '  <div itemprop="partOfOrder" itemscope itemtype="http://schema.org/Order">'
                '    <meta itemprop="orderNumber" content="702-3031402-9851426"/>'
                '    <link itemprop="url" href="https://www.amazon.com.br/gp/your-account/order-details?orderID=702-3031402-9851426"/>'
                '    <div itemprop="merchant" itemscope itemtype="http://schema.org/Organization">'
                '      <meta itemprop="name" content="Amazon.com.br"/>'
                '    </div>'
                '    <link itemprop="orderStatus" href="http://schema.org/OrderInTransit"/>'
                '  </div>'
                '</div>'
            ),
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "order")
        self.assertEqual(card["service"]["id"], "amazon")
        p = card["payload"]
        self.assertEqual(p["itemName"], "Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras")
        self.assertEqual(p["itemImage"], "https://m.media-amazon.com/images/I/51example.jpg")
        self.assertEqual(p["orderNumber"], "702-3031402-9851426")
        self.assertEqual(p["merchant"], "Amazon")
        self.assertEqual(p["stage"], 1)
        self.assertEqual(p["statusKey"], "shipped")
        self.assertEqual(p["etaKind"], "date")
        self.assertEqual(p["summary"], "")
        action_ids = [a["id"] for a in card["actions"]]
        self.assertEqual(action_ids, ["track_order", "view_order", "view_item"])

    def test_amazon_order_plain_text_fallback_never_parses_history_or_false_delivered(self):
        msg = {
            "id": "m-amz-2",
            "subject": 'Saiu para entrega: "Filtro de Linha com 6..."',
            "from": "Amazon.com.br <shipment-tracking@amazon.com.br>",
            "plainBody": (
                "Seus pedidos\n"
                "https://www.amazon.com.br/gp/css/order-history?ref_=fed_yo_default\n"
                "Entrega prevista para amanhã\n"
                "Caso não seja entregue, fale conosco.\n"
                "https://www.amazon.com.br/gp/r.html?U=https%3A%2F%2Fwww.amazon.com.br%2Fprogress-tracker%2Fpackage%3ForderId%3D702-3031402-9851426\n"
            ),
            "htmlBody": (
                '<img src="https://m.media-amazon.com/images/I/51filtro.jpg" alt="Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras" width="120" height="120"/>'
                '<a href="https://www.amazon.com.br/gp/r.html?U=https%3A%2F%2Fwww.amazon.com.br%2Fprogress-tracker%2Fpackage%3ForderId%3D702-3031402-9851426">Rastrear pacote</a>'
            ),
        }
        card = triage_parser.build_card(msg)
        self.assertEqual(card["kind"], "order")
        p = card["payload"]
        self.assertEqual(p["orderNumber"], "702-3031402-9851426")
        self.assertNotEqual(p["orderNumber"], "history")
        self.assertEqual(p["statusKey"], "out_for_delivery")
        self.assertEqual(p["stage"], 2)
        self.assertEqual(p["etaKind"], "tomorrow")
        self.assertEqual(p["itemName"], "Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras")
        self.assertEqual(p["itemImage"], "https://m.media-amazon.com/images/I/51filtro.jpg")
        self.assertEqual(p["summary"], "")

    def test_snooze_and_mark_paid_actions(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = os.environ.copy()
            env["II_EMAIL_TRIAGE_STATE"] = os.path.join(tmp, "triage-state.json")
            script = str(SCRIPTS_DIR / "triage_action.py")

            p1 = subprocess.run(["python3", script, "snooze", "m-1", "120"], capture_output=True, text=True, env=env, check=True)
            d1 = json.loads(p1.stdout)
            self.assertTrue(d1["ok"])
            self.assertIn("m-1", d1["state"]["snoozed"])

            p2 = subprocess.run(["python3", script, "mark-paid", "m-bill-1"], capture_output=True, text=True, env=env, check=True)
            d2 = json.loads(p2.stdout)
            self.assertTrue(d2["ok"])
            self.assertIn("m-bill-1", d2["state"]["paid"])

            p3 = subprocess.run(["python3", script, "unsnooze", "m-1"], capture_output=True, text=True, env=env, check=True)
            d3 = json.loads(p3.stdout)
            self.assertNotIn("m-1", d3["state"]["snoozed"])


if __name__ == "__main__":
    unittest.main()
