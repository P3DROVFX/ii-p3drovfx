//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Loaded from a temporary standalone root by test_integrations.py.
// Standalone test harness: no screenshots, no real backend or user data.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 720
    height: 800
    minimumWidth: MusicStyle.windowMinWidth
    minimumHeight: MusicStyle.windowMinHeight
    color: MusicStyle.colBackground

    property int stage: 0
    property int settleTicks: 0
    property bool finished: false

    Component.onCompleted: MusicNav.reset("preferences", { tab: "integrations" })

    PreferencesPage {
        id: page
        anchors.fill: parent
    }

    function fail(reason) {
        if (finished) return;
        finished = true;
        console.error("FAIL integrations", reason);
        MusicStore.backend.shutdown();
        Qt.exit(1);
    }

    function findDiscordToggle(node) {
        if (!node) return null;
        if (node.symbol === "sports_esports" && typeof node.toggled === "function" && node.enabledSwitch !== undefined)
            return node;
        if (node.children) {
            for (let i = 0; i < node.children.length; i++) {
                const found = findDiscordToggle(node.children[i]);
                if (found) return found;
            }
        }
        return null;
    }

    function findLastFmPane(node) {
        if (!node) return null;
        if (node.notice !== undefined && node.showNotice !== undefined
                && node.effectiveCode !== undefined && node.errorCode !== undefined)
            return node;
        if (node.children) {
            for (let i = 0; i < node.children.length; i++) {
                const found = findLastFmPane(node.children[i]);
                if (found) return found;
            }
        }
        return null;
    }

    function findNoticeRect(node) {
        if (!node) return null;
        if (node.visible && node.Accessible && node.Accessible.role === Accessible.AlertMessage)
            return node;
        if (node.children) {
            for (let i = 0; i < node.children.length; i++) {
                const found = findNoticeRect(node.children[i]);
                if (found) return found;
            }
        }
        return null;
    }

    function hasVisibleSymbol(node, expectedSymbol) {
        if (!node || !node.visible) return false;
        if (node.symbol === expectedSymbol && node.width > 0 && node.height > 0)
            return true;
        if (node.children) {
            for (let i = 0; i < node.children.length; i++) {
                if (hasVisibleSymbol(node.children[i], expectedSymbol))
                    return true;
            }
        }
        return false;
    }

    function checkLastFmError(expectedCode, expectedSymbol, expectedTone, requireCommand) {
        if (MusicIntegrations.error !== expectedCode) {
            fail("expected " + expectedCode + ", got: " + MusicIntegrations.error);
            return false;
        }
        if (MusicIntegrations.errorAction !== "login") {
            fail("expected errorAction=login for " + expectedCode + ", got: " + MusicIntegrations.errorAction);
            return false;
        }
        if (MusicIntegrations.awaitingAuthorization) {
            fail("expected awaitingAuthorization=false on " + expectedCode);
            return false;
        }
        if (MusicIntegrations.prefs.lastfm !== false) {
            fail("expected lastfm=false on " + expectedCode);
            return false;
        }
        if (MusicIntegrations.info.lastfmStatus !== "signedOut") {
            fail("expected lastfmStatus=signedOut on " + expectedCode + ", got: " + MusicIntegrations.info.lastfmStatus);
            return false;
        }
        const pane = findLastFmPane(page.headerItem || page);
        if (!pane) {
            fail("could not find LastFmPane at " + expectedCode);
            return false;
        }
        if (!pane.isLastFmError || pane.errorCode !== expectedCode || pane.effectiveCode !== expectedCode) {
            fail("LastFmPane did not reflect " + expectedCode + ": errorCode=" + pane.errorCode + " effectiveCode=" + pane.effectiveCode);
            return false;
        }
        if (!pane.showNotice || pane.awaiting || pane.connected) {
            fail("unexpected LastFmPane state on " + expectedCode + ": showNotice=" + pane.showNotice + " awaiting=" + pane.awaiting + " connected=" + pane.connected);
            return false;
        }
        if (!pane.keysUnavailable) {
            fail("expected LastFmPane.keysUnavailable=true on " + expectedCode);
            return false;
        }
        if (!pane.notice || pane.notice.tone !== expectedTone || pane.notice.symbol !== expectedSymbol) {
            fail("expected LastFmPane.notice.symbol=" + expectedSymbol + " tone=" + expectedTone + " on " + expectedCode + ", got: " + (pane.notice ? (pane.notice.symbol + "/" + pane.notice.tone) : "null"));
            return false;
        }
        if (requireCommand) {
            if (typeof pane.notice.command !== "string" || pane.notice.command.trim().length === 0
                    || pane.notice.command.indexOf("lastfm-keys") === -1) {
                fail("expected setup command in LastFmPane.notice.command on " + expectedCode + ", got: " + pane.notice.command);
                return false;
            }
        }
        const noticeRect = findNoticeRect(pane);
        if (!noticeRect || noticeRect.width <= 0 || noticeRect.height <= 0) {
            fail("LastFmPane notice banner missing or empty on " + expectedCode);
            return false;
        }
        if (!hasVisibleSymbol(noticeRect, expectedSymbol)) {
            fail("LastFmPane notice icon symbol " + expectedSymbol + " not visible on " + expectedCode);
            return false;
        }
        const body = noticeRect.parent;
        if (body && body.children) {
            const visibleItems = [];
            for (let i = 0; i < body.children.length; i++) {
                const child = body.children[i];
                if (child && child.visible && child.width > 0 && child.height > 0)
                    visibleItems.push(child);
            }
            visibleItems.sort((a, b) => a.y - b.y);
            for (let i = 0; i < visibleItems.length; i++) {
                const item = visibleItems[i];
                if (item.x < -0.5 || item.x + item.width > body.width + 0.5) {
                    fail("LastFmPane item overflows horizontally on " + expectedCode);
                    return false;
                }
                if (i > 0) {
                    const prev = visibleItems[i - 1];
                    if (prev.y + prev.height > item.y + 0.5) {
                        fail("LastFmPane items overlap vertically on " + expectedCode);
                        return false;
                    }
                }
            }
        }
        return true;
    }

    function pass(label) {
        console.info("PASS integrations", label);
    }

    function checkFits(label) {
        if (page.width !== win.width || page.height !== win.height) {
            fail("PreferencesPage size mismatch at " + label + ": " + page.width + "x" + page.height + " vs " + win.width + "x" + win.height);
            return false;
        }
        return true;
    }

    Timer {
        id: timeoutTimer
        interval: 12000
        running: true
        repeat: false
        onTriggered: win.fail("timeout at stage " + win.stage)
    }

    Timer {
        id: driver
        interval: 50
        repeat: true
        running: !win.finished
        onTriggered: {
            switch (win.stage) {
            case 0: {
                if (!MusicIntegrations.ready) {
                    if (MusicIntegrations.error)
                        win.fail("initial load error: " + MusicIntegrations.error);
                    return;
                }
                if (!win.checkFits("narrow")) return;
                if (MusicIntegrations.prefs.discord !== false) { win.fail("expected initial discord=false"); return; }
                if (MusicIntegrations.prefs.discordId !== "123456789012345678") { win.fail("expected mock 18-digit discordId"); return; }
                if (MusicIntegrations.prefs.lastfm !== false) { win.fail("expected initial lastfm=false"); return; }
                if (MusicIntegrations.awaitingAuthorization !== false) { win.fail("expected initial awaitingAuthorization=false"); return; }
                if (MusicIntegrations.error !== "") { win.fail("expected initial empty error"); return; }
                if (MusicIntegrations.info.username !== "") { win.fail("expected initial empty username"); return; }
                if (MusicIntegrations.info.discordStatus !== "off") { win.fail("expected initial discordStatus=off"); return; }
                if (MusicIntegrations.info.lastfmStatus !== "signedOut") { win.fail("expected initial lastfmStatus=signedOut"); return; }
                const discordToggleOn = win.findDiscordToggle(page.headerItem || page);
                if (!discordToggleOn) { win.fail("could not find Discord toggle control"); return; }
                if (!discordToggleOn.enabledSwitch) { win.fail("expected Discord toggle to be enabled with mock discordId"); return; }
                win.pass("load narrow 720");
                discordToggleOn.toggled(true);
                win.stage = 1;
                break;
            }

            case 1: {
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "") { win.fail("discord on error: " + MusicIntegrations.error); return; }
                if (MusicIntegrations.prefs.discord !== true) { win.fail("expected discord=true after toggle"); return; }
                const discordToggleOff = win.findDiscordToggle(page.headerItem || page);
                if (!discordToggleOff) { win.fail("could not find Discord toggle control for off"); return; }
                if (!discordToggleOff.enabledSwitch) { win.fail("expected Discord toggle to stay enabled"); return; }
                win.pass("discord on");
                discordToggleOff.toggled(false);
                win.stage = 2;
                break;
            }

            case 2:
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "") { win.fail("discord off error: " + MusicIntegrations.error); return; }
                if (MusicIntegrations.prefs.discord !== false) { win.fail("expected discord=false after save"); return; }
                win.pass("discord off");
                win.settleTicks = 0;
                MusicIntegrations.login();
                win.stage = 3;
                break;

            case 3:
                if (MusicIntegrations.busy) return;
                if (++win.settleTicks < 2) return;
                if (!win.checkLastFmError("lastfm_not_configured", "key", "info", true)) return;
                // Once mpris-scrobbler is found, the missing-keys notice must give way to it.
                const keyPane = win.findLastFmPane(page.headerItem || page);
                MusicMpris.available = true;
                if (!keyPane.external || keyPane.showNotice) { win.fail("missing-keys notice still shown with mpris-scrobbler available"); return; }
                MusicMpris.available = false;
                if (!keyPane.showNotice) { win.fail("missing-keys notice lost without mpris-scrobbler"); return; }
                win.pass("lastfm lastfm_not_configured");
                MusicIntegrations.clearError();
                if (MusicIntegrations.error !== "") { win.fail("clearError did not clear lastfm_not_configured"); return; }
                win.settleTicks = 0;
                MusicIntegrations.login();
                win.stage = 4;
                break;

            case 4:
                if (MusicIntegrations.busy) return;
                if (++win.settleTicks < 2) return;
                if (!win.checkLastFmError("keyring_unavailable", "lock", "error", false)) return;
                win.pass("lastfm keyring_unavailable");
                MusicIntegrations.clearError();
                if (MusicIntegrations.error !== "") { win.fail("clearError did not clear keyring_unavailable"); return; }
                MusicIntegrations.login();
                win.stage = 5;
                break;

            case 5:
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "") { win.fail("lastfm login error: " + MusicIntegrations.error); return; }
                if (!MusicIntegrations.awaitingAuthorization) { win.fail("expected awaitingAuthorization=true after login"); return; }
                if (MusicIntegrations.info.lastfmStatus !== "authorizing") { win.fail("expected lastfmStatus=authorizing after login"); return; }
                win.pass("lastfm login");
                MusicIntegrations.finish();
                win.stage = 6;
                break;

            case 6:
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "authorization_pending") {
                    win.fail("expected authorization_pending, got: " + MusicIntegrations.error);
                    return;
                }
                if (!MusicIntegrations.awaitingAuthorization) {
                    win.fail("expected awaitingAuthorization to stay true on authorization_pending");
                    return;
                }
                if (MusicIntegrations.info.lastfmStatus !== "authorizing") {
                    win.fail("expected lastfmStatus=authorizing on authorization_pending");
                    return;
                }
                if (MusicIntegrations.prefs.lastfm !== false) {
                    win.fail("expected lastfm=false on authorization_pending");
                    return;
                }
                win.pass("lastfm authorization_pending");
                MusicIntegrations.clearError();
                if (MusicIntegrations.error !== "") { win.fail("clearError did not clear error"); return; }
                MusicIntegrations.finish();
                win.stage = 7;
                break;

            case 7:
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "") { win.fail("lastfm finish error: " + MusicIntegrations.error); return; }
                if (MusicIntegrations.awaitingAuthorization) { win.fail("expected awaitingAuthorization=false after finish"); return; }
                if (MusicIntegrations.prefs.lastfm !== true) { win.fail("expected lastfm=true after finish"); return; }
                if (MusicIntegrations.info.username !== "demo-user") { win.fail("expected username=demo-user"); return; }
                if (MusicIntegrations.info.lastfmStatus !== "ready") { win.fail("expected lastfmStatus=ready"); return; }
                win.pass("lastfm finish");
                MusicIntegrations.logout();
                win.stage = 8;
                break;

            case 8:
                if (MusicIntegrations.busy) return;
                if (MusicIntegrations.error !== "") { win.fail("lastfm logout error: " + MusicIntegrations.error); return; }
                if (MusicIntegrations.awaitingAuthorization) { win.fail("expected awaitingAuthorization=false after logout"); return; }
                if (MusicIntegrations.prefs.lastfm !== false) { win.fail("expected lastfm=false after logout"); return; }
                if (MusicIntegrations.info.username !== "") { win.fail("expected empty username after logout"); return; }
                if (MusicIntegrations.info.lastfmStatus !== "signedOut") { win.fail("expected lastfmStatus=signedOut after logout"); return; }
                win.pass("lastfm logout");
                MusicIntegrations.login();
                win.stage = 9;
                break;

            case 9:
                if (MusicIntegrations.busy) return;
                if (!MusicIntegrations.awaitingAuthorization) { win.fail("expected awaitingAuthorization=true before cancelLogin"); return; }
                if (MusicIntegrations.info.lastfmStatus !== "authorizing") { win.fail("expected lastfmStatus=authorizing before cancelLogin"); return; }
                MusicIntegrations.cancelLogin();
                if (MusicIntegrations.awaitingAuthorization || MusicIntegrations.busy) {
                    win.fail("cancelLogin did not clear awaitingAuthorization/busy");
                    return;
                }
                if (MusicIntegrations.info.lastfmStatus !== "authorizing") {
                    win.fail("expected lastfmStatus=authorizing after UI cancel");
                    return;
                }
                win.pass("cancelLogin");
                win.width = 1280;
                win.settleTicks = 0;
                win.stage = 10;
                break;

            case 10:
                if (++win.settleTicks < 2) return;
                if (!win.checkFits("wide")) return;
                win.pass("responsive wide 1280");
                win.width = 720;
                win.settleTicks = 0;
                win.stage = 11;
                break;

            case 11:
                if (++win.settleTicks < 2) return;
                if (!win.checkFits("narrow-recheck")) return;
                win.pass("responsive narrow 720");
                win.finished = true;
                timeoutTimer.stop();
                MusicStore.backend.shutdown();
                win.close();
                Qt.exit(0);
                break;
            }
        }
    }
}
