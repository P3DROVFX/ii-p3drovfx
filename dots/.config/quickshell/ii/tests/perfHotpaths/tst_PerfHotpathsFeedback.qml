import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.utils
import qs.modules.tablet.appDrawer
import qs.modules.ii.overview

Item {
    id: harness
    width: 400
    height: 300

    // ── 1. GeniusLyrics subject ───────────────────────────────────────────────
    GeniusLyrics {
        id: genius
        notFoundCooldownMs: 180
        onLyricsUpdated: text => harness.geniusUpdates.push(text)
    }
    property var geniusUpdates: []

    // ── 2. TabletAppDrawerWindow subjects (DP-1 & DP-2) ───────────────────────
    QtObject { id: screenDp1; property string name: "DP-1"; property int width: 2560; property int height: 1440 }
    QtObject { id: screenDp2; property string name: "DP-2"; property int width: 1366; property int height: 768 }

    Component {
        id: drawerContentStub
        Item {
            property real revealProgress: 0
            signal dismissRequested()
            signal deferredRequested(var action)
            signal appHeld(string appId)
            signal appDragStarted(string appId, real x, real y)
            signal appDragMoved(real x, real y)
            signal appDragEnded()
            function reset() {}
            function openToolById(id) {}
            function setSearchQuery(q) {}
            function focusSearch() {}
            function verticalDragOwnerAt(item, x, y) { return "content"; }
        }
    }

    TabletAppDrawerWindow {
        id: drawerDp1
        screen: screenDp1
        contentComponent: drawerContentStub
        unfocusedUnloadCooldownMs: 120
    }

    TabletAppDrawerWindow {
        id: drawerDp2
        screen: screenDp2
        contentComponent: drawerContentStub
        unfocusedUnloadCooldownMs: 120
    }

    // ── 3. Overview subject ───────────────────────────────────────────────────
    Overview {
        id: overview
    }

    function findLoader(win) {
        const list = win.data;
        for (let i = 0; i < list.length; i++) {
            const obj = list[i];
            if (!obj || !obj.children)
                continue;
            for (let j = 0; j < obj.children.length; j++) {
                const c = obj.children[j];
                if (c && c.sourceComponent !== undefined && c.retained !== undefined)
                    return c;
            }
        }
        return null;
    }

    function findOverviewWindow(screenName) {
        const instances = OverviewTestHook.windows;
        for (let i = 0; i < instances.length; i++) {
            if (instances[i] && instances[i].screen && instances[i].screen.name === screenName)
                return instances[i];
        }
        return null;
    }

    TestCase {
        name: "PerfHotpathsFeedback"

        function resetGenius() {
            genius.resetState();
            genius.notFoundCooldownMs = 180;
            harness.geniusUpdates = [];
            ProcessTestHook.spawnCount = 0;
            ProcessTestHook.lastProcess = null;
        }

        function test_genius_not_found_cooldown_prevents_repeated_node_spawns() {
            resetGenius();

            // First fetch returns "Song not found." with exit code 0.
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 1);
            ProcessTestHook.finishLast("Song not found.\n", 0);

            // Repeated initiliazeLyrics() calls during cooldown MUST NOT respawn node.
            genius.fetchLyrics("Artist A", "Missing Song", false);
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 1, "not-found cooldown suppresses duplicate spawns");
            compare(harness.geniusUpdates.length, 0);

            // Force retry bypasses cooldown immediately.
            genius.fetchLyrics("Artist A", "Missing Song", true);
            compare(ProcessTestHook.spawnCount, 2, "force=true bypasses not-found cooldown");
            ProcessTestHook.finishLast("Song not found.\n", 0);

            // Switching to a different track fetches immediately and clears prior cooldown.
            genius.fetchLyrics("Artist B", "Other Song", false);
            compare(ProcessTestHook.spawnCount, 3, "track change fetches immediately");
            ProcessTestHook.finishLast("[Verse 1]\nHello world\n", 0);
            compare(harness.geniusUpdates.length, 1);

            // Returning to Artist A fetches again because track changed.
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 4, "returning to earlier track after song change fetches again");
            ProcessTestHook.finishLast("Song not found.\n", 0);

            // Waiting past notFoundCooldownMs allows automatic retry without force.
            wait(220);
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 5, "cooldown expiry allows retrying without force");
            ProcessTestHook.finishLast("", 1);

            // Non-zero exit error must NOT arm cooldown so transient failures retry immediately.
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 6, "non-zero exit does not arm not-found cooldown");
            ProcessTestHook.finishLast("[Verse]\nRecovered\n", 0);
            compare(harness.geniusUpdates.length, 2);

            // Completed valid lyrics stay deduplicated without force.
            genius.fetchLyrics("Artist A", "Missing Song", false);
            compare(ProcessTestHook.spawnCount, 6, "completed lyrics stay deduplicated");
        }

        function test_tablet_drawer_stays_resident_on_focused_monitor_and_cools_only_unfocused() {
            Quickshell.screens = [screenDp1, screenDp2];
            Hyprland.focusedMonitor = ({ name: "DP-1" });
            GlobalStates.screenLocked = false;
            GlobalStates.appDrawerOpen = false;
            GlobalStates.activeAppDrawerMonitor = "";
            TabletAppDrawerGestureController.tracking = false;
            TabletAppDrawerGestureController.activeScreenName = "";
            TabletAppDrawerGestureController.progress = 0;

            const loaderDp1 = harness.findLoader(drawerDp1);
            const loaderDp2 = harness.findLoader(drawerDp2);
            verify(loaderDp1 !== null && loaderDp2 !== null);

            // Initially neither monitor preloads on startup.
            compare(loaderDp1.active, false);
            compare(loaderDp2.active, false);

            // Open and close on focused monitor DP-1.
            GlobalStates.activeAppDrawerMonitor = "DP-1";
            GlobalStates.appDrawerOpen = true;
            compare(loaderDp1.active, true, "DP-1 loads on demand");
            compare(loaderDp2.active, false, "unfocused DP-2 stays unloaded");

            GlobalStates.appDrawerOpen = false;
            // Wait well past unfocusedUnloadCooldownMs (120 ms): focused DP-1 MUST stay resident!
            wait(220);
            compare(loaderDp1.active, true, "focused monitor stays resident across long idle");
            compare(loaderDp1.retained, true);

            // Screen lock/unlock while DP-1 remains focused keeps DP-1 resident.
            GlobalStates.screenLocked = true;
            wait(180);
            compare(loaderDp1.active, true, "focused monitor stays resident across lock");
            GlobalStates.screenLocked = false;

            // Open and close on unfocused DP-2 while DP-1 stays focused -> DP-2 unloads after cooldown.
            GlobalStates.activeAppDrawerMonitor = "DP-2";
            GlobalStates.appDrawerOpen = true;
            compare(loaderDp2.active, true);
            GlobalStates.appDrawerOpen = false;
            compare(loaderDp2.active, true, "DP-2 briefly retained right after close");
            tryCompare(loaderDp2, "active", false, 400, "unfocused DP-2 unloads after cooldown");
            compare(loaderDp1.active, true, "focused DP-1 remains resident while DP-2 unloads");

            // Switching focus away from DP-1 to DP-2 starts cooldown on DP-1 and unloads DP-1.
            Hyprland.focusedMonitor = ({ name: "DP-2" });
            tryCompare(loaderDp1, "active", false, 400, "DP-1 unloads after losing focus past cooldown");
        }

        function test_overview_unfocused_retained_window_resets_exit_progress_on_open_change() {
            Quickshell.screens = [screenDp1, screenDp2];
            PanelSchedule.bootSettled = true;
            GlobalStates.screenLocked = false;
            GlobalStates.overviewOpen = false;
            GlobalStates.overviewMonitor = "DP-1";
            LauncherSearch.query = "";

            // Let warmTimer (350 ms) arm DP-1 so its PanelWindow is resident and will be retained on focus loss.
            tryVerify(() => harness.findOverviewWindow("DP-1") !== null, 800, "DP-1 warm overview window created");
            const winDp1 = harness.findOverviewWindow("DP-1");
            compare(winDp1.monitorIsFocused, true);

            // Simulate a previous search session on DP-1 that pushed the grid away (overviewExitProgress = 1.0).
            GlobalStates.overviewOpen = true;
            winDp1.overviewExitProgress = 1.0;
            winDp1.overviewFadeProgress = 0.0;
            winDp1.overviewRevealProgress = 1.0;

            // Close on DP-1, then move focus to DP-2 so DP-1 stays alive as a retained unfocused window.
            GlobalStates.overviewOpen = false;
            GlobalStates.overviewMonitor = "DP-2";
            verify(harness.findOverviewWindow("DP-1") === winDp1, "DP-1 window remains retained on focus loss");
            compare(winDp1.monitorIsFocused, false, "DP-1 is now unfocused and retained");
            compare(winDp1.overviewExitProgress, 0.0, "losing focus resets overviewExitProgress");

            // Even if exit/reveal state was left dirty while unfocused, onOverviewOpenChanged MUST reset it
            // before returning early so switching monitors with overview open does not trigger a wrong return slide.
            winDp1.overviewExitProgress = 0.85;
            winDp1.overviewFadeProgress = 0.9;
            winDp1.overviewRevealProgress = 0.7;
            winDp1.isClosing = true;
            GlobalStates.overviewOpen = true;

            compare(winDp1.overviewExitProgress, 0.0, "unfocused onOverviewOpenChanged resets overviewExitProgress");
            compare(winDp1.overviewFadeProgress, 0.0, "unfocused onOverviewOpenChanged resets overviewFadeProgress");
            compare(winDp1.overviewRevealProgress, 0.0, "unfocused onOverviewOpenChanged resets overviewRevealProgress");
            compare(winDp1.isClosing, false);

            // Switch focus back to DP-1 while overview is still open: must enter cleanly without return-anim slide.
            GlobalStates.overviewMonitor = "DP-1";
            wait(40);
            compare(winDp1.overviewExitProgress, 0.0, "returning to DP-1 with overview open keeps overviewExitProgress at 0");
            GlobalStates.overviewOpen = false;
        }
    }
}
