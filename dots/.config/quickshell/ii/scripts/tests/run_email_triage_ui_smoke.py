#!/usr/bin/env python3
"""Offscreen Qt Quick Test smoke harness for apps/email/triage/*.qml.

Verifies that TriageView and all 5+ card templates compile cleanly, switch
between cards, filter by service/search, and dispatch actions without QML errors.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TRIAGE_DIR = ROOT / "apps" / "email" / "triage"
EMAIL_DIR = ROOT / "apps" / "email"


def find_qmltestrunner() -> str:
    for cand in ("/usr/lib64/qt6/bin/qmltestrunner", "/usr/lib/qt6/bin/qmltestrunner", "qmltestrunner-qt6", "qmltestrunner"):
        found = shutil.which(cand) if not cand.startswith("/") else (cand if os.path.exists(cand) else None)
        if found:
            return found
    raise RuntimeError("qmltestrunner not found")


def main():
    runner = find_qmltestrunner()
    with tempfile.TemporaryDirectory(prefix="ii-email-triage-smoke-") as tmp:
        out = Path(tmp)

        def put(rel: str, text: str):
            p = out / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding="utf-8")

        # Copy real triage QML files + EmailIconRules + stub EmailIcon
        all_sources = ""
        for f in sorted(TRIAGE_DIR.glob("*.qml")):
            src = f.read_text(encoding="utf-8")
            src = re.sub(r"MaterialShape\.Shape\.\w+", "0", src)
            put(f"apps/email/triage/{f.name}", src)
            all_sources += "\n" + src

        pager = (EMAIL_DIR / "EmailPagination.qml").read_text(encoding="utf-8")
        put("apps/email/EmailPagination.qml", pager)
        all_sources += "\n" + pager
        put("apps/email/EmailIconRules.js", (EMAIL_DIR / "EmailIconRules.js").read_text(encoding="utf-8"))
        put(
            "apps/email/EmailIcon.qml",
            "import QtQuick\nText { property string icon: ''; property real iconSize: 16; property string subject: ''; property string sender: ''; property string snippet: ''; property bool unread: false; property bool isPressed: false; text: icon || '•' }\n",
        )

        # Minimal stubs for qs.modules.common, qs.modules.common.widgets, qs.services
        put("Quickshell/Widgets/qmldir", "module Quickshell.Widgets\nClippingRectangle 1.0 ClippingRectangle.qml\n")
        put("Quickshell/Widgets/ClippingRectangle.qml", "import QtQuick\nRectangle { clip: true }\n")
        put("qs/modules/common/widgets/StyledText.qml", "import QtQuick\nText { font.pixelSize: 14; color: 'white' }\n")
        put("qs/modules/common/widgets/StyledFlickable.qml", "import QtQuick\nFlickable {}\n")
        put("qs/modules/common/widgets/MaterialSymbol.qml", "import QtQuick\nText { property real iconSize: 16; property real fill: 0; font.pixelSize: iconSize }\n")
        put("qs/modules/common/widgets/MaterialShape.qml", "import QtQuick\nRectangle { property int shape: 0; radius: width / 2 }\n")
        put("qs/modules/common/widgets/MaterialLoadingIndicator.qml", "import QtQuick\nItem { property real implicitSize: 48; property bool loading: false; implicitWidth: implicitSize; implicitHeight: implicitSize }\n")
        put("qs/modules/common/widgets/DashedBorder.qml", (ROOT / "modules" / "common" / "widgets" / "DashedBorder.qml").read_text(encoding="utf-8"))
        put(
            "qs/modules/common/widgets/RippleButton.qml",
            """import QtQuick
import QtQuick.Controls
Button {
    id: btn
    property real buttonRadius: 12
    property real topLeftRadius: buttonRadius
    property real topRightRadius: buttonRadius
    property real bottomLeftRadius: buttonRadius
    property real bottomRightRadius: buttonRadius
    property bool rippleEnabled: true
    property color colBackground: "transparent"
    property color colBackgroundHover: "transparent"
    property color colRipple: "transparent"
    background: Rectangle {
        radius: btn.buttonRadius
        color: btn.down ? btn.colRipple : (btn.hovered ? btn.colBackgroundHover : btn.colBackground)
    }
}
""",
        )
        put("qs/modules/common/widgets/qmldir", "\n".join([
            "StyledText 1.0 StyledText.qml",
            "StyledFlickable 1.0 StyledFlickable.qml",
            "MaterialSymbol 1.0 MaterialSymbol.qml",
            "MaterialShape 1.0 MaterialShape.qml",
            "MaterialLoadingIndicator 1.0 MaterialLoadingIndicator.qml",
            "DashedBorder 1.0 DashedBorder.qml",
            "RippleButton 1.0 RippleButton.qml",
        ]) + "\n")

        colors = set(re.findall(r"Appearance\.colors\.(\w+)", all_sources))
        m3 = set(re.findall(r"Appearance\.m3colors\.(\w+)", all_sources))
        rounding = set(re.findall(r"Appearance\.rounding\.(\w+)", all_sources))
        sizes = set(re.findall(r"Appearance\.font\.pixelSize\.(\w+)", all_sources))

        # Realistic M3 dark palette for visual inspection screenshots
        palette = {
            "colLayer0": "#141614",
            "colLayer1": "#1c1f1c",
            "colLayer2": "#242824",
            "colLayer2Hover": "#2d322d",
            "colLayer2Active": "#353b35",
            "colSurfaceContainer": "#1c1f1c",
            "colSurfaceContainerHigh": "#242824",
            "colSurfaceContainerHighest": "#2e332e",
            "colSurfaceContainerHighestHover": "#353b35",
            "colSurfaceContainerHighestActive": "#3d443d",
            "colPrimary": "#9bc6a1",
            "colPrimaryHover": "#aad3b0",
            "colPrimaryActive": "#8ab890",
            "colOnPrimary": "#112416",
            "colPrimaryContainer": "#27442d",
            "colOnPrimaryContainer": "#c7f0cd",
            "colSecondaryContainer": "#344438",
            "colSecondaryContainerHover": "#3d4f41",
            "colSecondaryContainerActive": "#2c3a30",
            "colOnSecondaryContainer": "#d6ead9",
            "colTertiary": "#a9c7d8",
            "colOnTertiary": "#122b38",
            "colTertiaryContainer": "#29414f",
            "colOnTertiaryContainer": "#cde8f8",
            "colOnSurface": "#e3e7e3",
            "colOnSurfaceVariant": "#a8b2a9",
            "colOutline": "#6b756c",
            "colOutlineVariant": "#454e46",
        }
        m3_palette = {
            "m3surfaceContainerLow": "#171a17",
            "m3surfaceContainerHigh": "#242824",
            "m3surfaceContainerHighest": "#2e332e",
            "m3success": "#8fd694",
            "m3successContainer": "#234227",
            "m3onSuccessContainer": "#c7f5cb",
            "m3error": "#f28b82",
            "m3errorContainer": "#5c201c",
            "m3onErrorContainer": "#ffd9d6",
        }
        appearance_qml = f"""pragma Singleton
import QtQuick
QtObject {{
    property bool reducedMotion: false
    property var colors: {json.dumps({k: palette.get(k, '#eeeeee' if 'On' in k else '#252629') for k in colors})}
    property var m3colors: {json.dumps({k: m3_palette.get(k, '#222428') for k in m3})}
    property var rounding: {json.dumps({k: (28 if 'very' in k or 'window' in k else (20 if 'large' in k else (14 if 'normal' in k else 6))) for k in rounding})}
    property var font: ({{
        pixelSize: {json.dumps({k: (22 if 'huge' in k else (18 if 'large' in k else (11 if 'smallest' in k else (12 if 'small' in k else 14)))) for k in sizes})},
        family: {{ main: "sans-serif", title: "sans-serif", monospace: "monospace" }}
    }})
    property Component numAnim: NumberAnimation {{ duration: 1 }}
    property Component colAnim: ColorAnimation {{ duration: 1 }}
    property var animEntry: ({{ duration: 1, numberAnimation: numAnim, colorAnimation: colAnim }})
    property var animation: ({{ elementMoveFast: animEntry, clickBounce: animEntry }})
}}
"""
        put("qs/modules/common/Appearance.qml", appearance_qml)
        put("qs/modules/common/Config.qml", "pragma Singleton\nimport QtQuick\nQtObject { property var options: ({ appearance: { transparency: { enable: false } } }) }\n")
        put("qs/modules/common/qmldir", "singleton Appearance 1.0 Appearance.qml\nsingleton Config 1.0 Config.qml\n")

        put("qs/services/Translation.qml", "pragma Singleton\nimport QtQuick\nQtObject { function tr(s) { return s; } }\n")
        put(
            "qs/services/EmailService.qml",
            """pragma Singleton
import QtQuick
QtObject {
    signal triageActionResult(string actionId, bool ok, string message)
    property bool hasMoreMessages: false
    property int activePage: 0
    function pageIndex(tab) { return tab === "inbox" ? activePage : 0; }
    function hasNextPage(tab, page) { return tab === "inbox" && page === 0 && hasMoreMessages; }
    function syncLabel(tab, page) { if (tab === "inbox") activePage = page; }
    property bool tasksModeEnabled: true
    property var currentTriageCard: null
    property bool loadingTriageCard: false
    property bool enrichingTriageCard: false
    property int triageStateVersion: 0
    function isSnoozed(id) { return false; }
    function isPaid(id) { return false; }
    function loadTriageState() {}
    function fetchTriageCard(id) {}
    function runTriageAction(a, txt) {}
    function markAsRead(id) {}
    function decrementUnreadForModel(m) {}
    function formatRelativeDate(ts) { return "just now"; }
}
""",
        )
        put("qs/services/qmldir", "singleton Translation 1.0 Translation.qml\nsingleton EmailService 1.0 EmailService.qml\n")

        # Qt Quick Test case exercising all 5 demo card types + filters + actions
        test_qml = """import QtQuick
import QtTest
import qs.services
import "./apps/email/triage"

Item {
    width: 1200
    height: 760

    ListModel {
        id: mockModel
    }

    Component.onCompleted: {
        const rows = [
            { id: "cf-1", threadId: "t1", subject: "New login on Firefox on Linux", from: "Cloudflare", snippet: "New login", unread: true, timestamp: 1795903000, triageServiceId: "cloudflare", triageServiceName: "Cloudflare", triageServiceIcon: "cloudflare", triageKind: "security_alert", triageBadge: "Security alert", triageShortTitle: "New login on Firefox..." },
            { id: "gh-1", threadId: "t2", subject: "Review comment", from: "Tomas Ruiz", snippet: "Could we load these", unread: true, timestamp: 1795903000, triageServiceId: "github", triageServiceName: "GitHub", triageServiceIcon: "github", triageKind: "github_review_comment", triageBadge: "Review comment", triageShortTitle: "Tomas Ruiz commented" },
            { id: "gh-2", threadId: "t3", subject: "Team invites: one email per teammate", from: "Priya Natarajan", snippet: "PR #274", unread: true, timestamp: 1795903000, triageServiceId: "github", triageServiceName: "GitHub", triageServiceIcon: "github", triageKind: "github_review_request", triageBadge: "Review request", triageShortTitle: "Team invites: one e..." },
            { id: "cal-1", threadId: "t4", subject: "Design review: notification dock", from: "Calendar", snippet: "15:00 - 15:45", unread: true, timestamp: 1795902400, triageServiceId: "calendar", triageServiceName: "Calendar", triageServiceIcon: "event", triageKind: "calendar_invite", triageBadge: "Invitation", triageShortTitle: "Design review: notifi..." },
            { id: "bill-1", threadId: "t5", subject: "Example Bank bill due", from: "Example Bank", snippet: "18,240", unread: true, timestamp: 1795901200, triageServiceId: "example_bank", triageServiceName: "Example Bank", triageServiceIcon: "account_balance", triageKind: "bill", triageBadge: "Bill", triageShortTitle: "Example Bank bill due" },
            { id: "ord-1", threadId: "t6", subject: 'Enviado: "Filtro de Linha com 6..."', from: "Amazon", snippet: "Entrega prevista para amanhã", unread: true, timestamp: 1795900000, triageServiceId: "amazon", triageServiceName: "Amazon", triageServiceIcon: "amazon", triageKind: "order", triageBadge: "Order", triageShortTitle: 'Enviado: "Filtro de Linha com 6..."' },
            { id: "offer-1", threadId: "t7", subject: "Example Game is on sale", from: "Steam", snippet: "50% off", unread: true, timestamp: 1795899960, triageServiceId: "steam", triageServiceName: "Steam", triageServiceIcon: "steam", triageKind: "offer", triageBadge: "Offer", triageShortTitle: "Example Game is on sale" }
        ];
        for (let i = 0; i < rows.length; i++) mockModel.append(rows[i]);
    }

    property var mockCards: ({
        "cf-1": {
            messageId: "cf-1", kind: "security_alert", badge: "Security alert",
            service: { id: "cloudflare", name: "Cloudflare", icon: "cloudflare" },
            title: "New login on Firefox on Linux", subtitle: "Cloudflare",
            payload: { device: "Firefox on Linux", when: "01:47", where: "Lisbon, Portugal", whereNote: "Approximate", account: "Demo", excerpt: "New login to your Cloudflare account", question: "Was this you?", questionDetail: "A new login to your Cloudflare account." },
            actions: [{ id: "confirm_me", label: "Yes, this was me", icon: "check", style: "primary", handler: "mark_read" }]
        },
        "gh-1": {
            messageId: "gh-1", kind: "github_review_comment", badge: "Review comment",
            service: { id: "github", name: "GitHub", icon: "github" },
            title: "Tomas Ruiz", subtitle: "lumen-app #268",
            payload: { author: "Tomas Ruiz", authorInitials: "TR", repo: "org/lumen-app", prNumber: 268, commentBody: "Could we load these in one go?", replyPlaceholder: "Reply to Tomas..." },
            actions: [{ id: "react_thumbs_up", label: "Thumbs up", icon: "thumb_up", style: "icon", handler: "gh_react" }]
        },
        "gh-2": {
            messageId: "gh-2", kind: "github_review_request", badge: "Review request",
            service: { id: "github", name: "GitHub", icon: "github" },
            title: "Team invites: one email per teammate", subtitle: "lumen-app #274",
            payload: { author: "Priya Natarajan", authorInitials: "PN", repo: "org/lumen-app", prNumber: 274, additions: 214, deletions: 38, changedFiles: 7, commits: 5, baseBranch: "main", headBranch: "feature/team-invites", ciState: "passing" },
            actions: [{ id: "approve", label: "Approve", icon: "check", style: "primary", handler: "gh_approve" }]
        },
        "cal-1": {
            messageId: "cal-1", kind: "calendar_invite", badge: "Invitation",
            service: { id: "calendar", name: "Calendar", icon: "event" },
            title: "Design review: notification dock", subtitle: "15:00 – 15:45",
            payload: { dayOfWeek: "FRI", dayOfMonth: "27", startTime: "15:00", endTime: "15:45", startMinutes: 900, endMinutes: 945, durationMinutes: 45, meetingLabel: "Google Meet", timelineEvents: [{ title: "Lunch", startMinutes: 780, endMinutes: 840 }, { title: "1:1 with Tomas", startMinutes: 930, endMinutes: 960 }], clashes: [{ title: "1:1 with Tomas" }] },
            actions: [{ id: "answer_calendar", label: "Answer in Google Calendar", icon: "event", style: "primary", handler: "open_url", url: "https://calendar.google.com" }]
        },
        "bill-1": {
            messageId: "bill-1", kind: "bill", badge: "Bill",
            service: { id: "example_bank", name: "Example Bank", icon: "account_balance" },
            title: "₹18,240", subtitle: "Amount due",
            payload: { amount: "₹18,240", amountLabel: "Amount due", rows: [{ label: "Due", value: "29 Nov" }, { label: "Minimum due", value: "₹910" }, { label: "Card", value: "•• 4421" }] },
            actions: [{ id: "pay_now", label: "Pay now", icon: "open_in_new", style: "primary", handler: "open_url", url: "https://examplebank.com/pay" }]
        },
        "ord-1": {
            messageId: "ord-1", kind: "order", badge: "Order",
            service: { id: "amazon", name: "Amazon", icon: "amazon" },
            title: "Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras", subtitle: "Amazon",
            payload: {
                itemName: "Filtro de Linha com 6 Tomadas EPE 1006 Branco Intelbras",
                itemCount: 1,
                itemImage: "",
                merchant: "Amazon",
                orderNumber: "702-3031402-9851426",
                carrier: "Amazon",
                statusKey: "out_for_delivery",
                status: "Out for delivery",
                stage: 2,
                etaKind: "tomorrow",
                etaValue: "2026-12-07",
                summary: ""
            },
            actions: [
                { id: "track_order", label: "Track package", icon: "local_shipping", style: "primary", handler: "open_url", url: "https://www.amazon.com.br/progress-tracker" },
                { id: "view_order", label: "View order", icon: "receipt_long", style: "tonal", handler: "open_url", url: "https://www.amazon.com.br/order-details" },
                { id: "view_item", label: "View item", icon: "inventory_2", style: "tonal", handler: "open_url", url: "https://www.amazon.com.br/dp/B07EXAMPLE" }
            ]
        },
        "offer-1": {
            messageId: "offer-1", kind: "offer", badge: "Offer",
            service: { id: "steam", name: "Steam", icon: "steam" },
            title: "Example Game", subtitle: "Steam",
            payload: {
                highlight: "−50% · R$ 50,00",
                facts: ["Offer ends Friday"],
                blocks: [{ role: "heading", text: "About the game" }, { role: "paragraph", text: "Use <literal> here." }]
            },
            actions: [{ id: "open_link_0", label: "View game", icon: "open_in_new", style: "primary", handler: "open_url", url: "https://store.steampowered.com/app/123/" }]
        }
    })

    TriageView {
        id: view
        anchors.fill: parent
        model: mockModel
        externalCardsById: mockCards
    }

    TestCase {
        name: "EmailTriageViewSmoke"
        when: windowShown

        function test_01_cards_render_and_switch() {
            compare(view.filteredItems.length, 7);
            compare(view.selectedMessageId, "cf-1");
            compare(view.currentCard.kind, "security_alert");

            const shotDir = "__SHOT_DIR__";
            const ids = ["cf-1", "gh-1", "gh-2", "cal-1", "bill-1", "ord-1", "offer-1"];
            const kinds = ["security_alert", "github_review_comment", "github_review_request", "calendar_invite", "bill", "order", "offer"];
            for (let i = 0; i < ids.length; i++) {
                view.selectItem({ id: ids[i] });
                wait(40);
                compare(view.currentCard.kind, kinds[i]);
                if (shotDir !== "") {
                    const img = grabImage(view);
                    img.save(shotDir + "/triage_" + kinds[i] + ".png");
                }
            }
        }

        function test_02_service_and_search_filtering() {
            view.selectedServiceFilter = "github";
            wait(10);
            compare(view.filteredItems.length, 2);
            compare(view.selectedMessageId, "gh-1");

            view.searchQuery = "Priya";
            wait(10);
            compare(view.filteredItems.length, 1);
            compare(view.selectedMessageId, "gh-2");

            view.searchQuery = "";
            view.selectedServiceFilter = "all";
            wait(10);
            compare(view.filteredItems.length, 7);
        }

        function findVisibleItem(parent, property, value) {
            if (parent.visible && parent[property] === value)
                return parent;
            for (let child of parent.children || []) {
                let found = findVisibleItem(child, property, value);
                if (found) return found;
            }
            return null;
        }

        function test_03_adaptive_message_uses_plain_text_and_dispatches_action() {
            view.selectItem({ id: "offer-1" });
            wait(40);
            tryVerify(() => findVisibleItem(view, "text", "Use <literal> here.") !== null);
            const body = findVisibleItem(view, "text", "Use <literal> here.");
            compare(body.textFormat, Text.PlainText);
            verify(findVisibleItem(view, "text", "−50% · R$ 50,00") !== null);
            verify(findVisibleItem(view, "text", "Offer ends Friday") !== null);

            const action = findVisibleItem(view, "label", "View game");
            verify(action !== null);
            let dispatched = "";
            view.actionDispatched.connect((id) => { dispatched = id; });
            mouseClick(action);
            compare(dispatched, "open_link_0");
        }

        function test_04_view_original_signal() {
            let capturedId = "";
            view.viewOriginalRequested.connect(function(mid, tid) { capturedId = mid; });
            view.selectItem({ id: "bill-1" });
            wait(10);
            view._handleCardAction({ id: "orig", handler: "view_original" }, "");
            compare(capturedId, "bill-1");
        }

        function test_05_paging_uses_inbox_and_disables_during_fetch() {
            EmailService.hasMoreMessages = true;
            tryVerify(() => findVisibleItem(view, "tab", "inbox") !== null);
            const pager = findVisibleItem(view, "tab", "inbox");
            const previous = findVisibleItem(pager, "enabled", false);
            verify(previous !== null);
            const next = Array.from(pager.children).find(child => child.contentItem?.text === "chevron_right");
            verify(next !== undefined);
            verify(next.enabled);

            view.loading = true;
            verify(!next.enabled);
            view.loading = false;
            wait(40);
            mouseClick(next);
            compare(pager.currentPage, 1);
            verify(previous.enabled);
            verify(!next.enabled);
            wait(40);
            mouseClick(previous);
            compare(pager.currentPage, 0);

            view.activeTab = "all_inboxes";
            verify(!pager.visible);
            view.activeTab = "inbox";
            EmailService.hasMoreMessages = false;
        }
    }
}
"""
        shot_dir = os.environ.get("II_TRIAGE_SHOT_DIR", "")
        if shot_dir:
            os.makedirs(shot_dir, exist_ok=True)
        put("tst_email_triage.qml", test_qml.replace("__SHOT_DIR__", shot_dir))

        env = os.environ.copy()
        env["QT_QPA_PLATFORM"] = "offscreen"
        # Keep Qt's offscreen shape rendering on the GUI thread while cards swap.
        env.setdefault("QSG_RENDER_LOOP", "basic")
        env["QML2_IMPORT_PATH"] = str(out)
        env["QML_IMPORT_PATH"] = str(out)

        proc = subprocess.run(
            [runner, "-input", str(out / "tst_email_triage.qml"), "-import", str(out)],
            capture_output=True,
            text=True,
            env=env,
            timeout=30,
        )
        print(proc.stdout)
        if proc.stderr:
            print(proc.stderr, file=sys.stderr)
        if proc.returncode != 0:
            sys.exit(proc.returncode)


if __name__ == "__main__":
    main()
