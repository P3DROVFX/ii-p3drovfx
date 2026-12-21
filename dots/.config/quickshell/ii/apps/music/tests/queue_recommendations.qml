//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music

// Permanent isolated offscreen regression test for stable per-queue Recommendations
// in NowPlayingQueue. Uses only the public NowPlayingQueue contract (`recommendations`
// and `maybeFetchRecommendations(force)`) and public MusicPlayer/MusicStore APIs,
// without depending on internal recommendation state moved to MusicPlayer.
ApplicationWindow {
    id: win
    visible: true
    width: 440
    height: 560

    property int checks: 0
    property bool failed: false
    property int stepIndex: 0
    property int baselineCalls: 0
    property int baselineQueueRecCalls: 0
    property var staleCallback: null
    property var activeQueue: null

    readonly property var queueATracks: [
        { videoId: "qa-0", title: "Queue A 0", artist: "Artist A", durationSeconds: 120 },
        { videoId: "qa-1", title: "Queue A 1", artist: "Artist A", durationSeconds: 130 },
        { videoId: "qa-2", title: "Queue A 2", artist: "Artist A", durationSeconds: 140 }
    ]
    readonly property var queueBTracks: [
        { videoId: "qb-0", title: "Queue B 0", artist: "Artist B", durationSeconds: 150 },
        { videoId: "qb-1", title: "Queue B 1", artist: "Artist B", durationSeconds: 160 }
    ]
    readonly property var queueCTracks: [
        { videoId: "qc-0", title: "Queue C 0", artist: "Artist C", durationSeconds: 110 }
    ]
    readonly property var queueDTracks: [
        { videoId: "qd-0", title: "Queue D 0", artist: "Artist D", durationSeconds: 125 }
    ]

    function fail(msg) {
        if (win.failed) return;
        win.failed = true;
        console.error("FAIL " + msg);
        Qt.exit(1);
    }
    function assertEq(label, got, exp) {
        if (got !== exp)
            fail(label + ": expected=" + JSON.stringify(exp) + " got=" + JSON.stringify(got));
        win.checks++;
    }
    function assertTrue(label, cond) {
        if (!cond) fail(label + ": expected true");
        win.checks++;
    }
    function recIds(view) {
        const list = (view && Array.isArray(view.recommendations)) ? view.recommendations : [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            out.push(String(list[i]?.videoId || ""));
        }
        return out;
    }
    function assertIds(label, view, expected) {
        const got = win.recIds(view);
        const gotJson = JSON.stringify(got);
        const expJson = JSON.stringify(expected);
        if (gotJson !== expJson)
            fail(label + ": expected=" + expJson + " got=" + gotJson);
        win.checks++;
    }
    function countRelatedCalls() {
        const calls = MusicStore.backend._fakeCalls || [];
        let c = 0;
        for (let i = 0; i < calls.length; i++) {
            const op = calls[i]?.op;
            if (op === "related" || op === "sourceRelated") c++;
        }
        return c;
    }
    function queueRecCalls() {
        const calls = MusicStore.backend._fakeCalls || [];
        const out = [];
        for (let i = 0; i < calls.length; i++) {
            if (calls[i]?.op === "queueRecommendations") out.push(calls[i]);
        }
        return out;
    }
    function trackIds(tracks) {
        const list = Array.isArray(tracks) ? tracks : [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            out.push(String(list[i]?.videoId || ""));
        }
        return out;
    }
    function assertNoLocalTracks(label, tracks) {
        const list = Array.isArray(tracks) ? tracks : [];
        for (let i = 0; i < list.length; i++) {
            const vid = String(list[i]?.videoId || "");
            if (!vid || vid.startsWith("local:") || MusicSources.sourceKindOf(vid) !== "online")
                fail(label + ": unexpected non-online/local track " + JSON.stringify(vid));
        }
        win.checks++;
    }
    function assertLastQueueRecPayload(label, expectedCurrentId, expectedIds) {
        const calls = win.queueRecCalls();
        assertTrue(label + ": at least one queueRecommendations call", calls.length >= 1);
        const last = calls[calls.length - 1];
        assertEq(label + ": currentId", String(last?.currentId || ""), expectedCurrentId);
        const tracks = Array.isArray(last?.tracks) ? last.tracks : [];
        win.assertNoLocalTracks(label, tracks);
        const gotJson = JSON.stringify(win.trackIds(tracks));
        const expJson = JSON.stringify(expectedIds);
        if (gotJson !== expJson)
            fail(label + ": tracks order expected=" + expJson + " got=" + gotJson);
        win.checks++;
    }
    function setFakeTracks(tracks) {
        MusicStore.backend._fakeMode = "tracks";
        MusicStore.backend._fakeTracks = tracks;
    }
    function setFakeHold() {
        MusicStore.backend._fakeMode = "hold";
        MusicStore.backend._pendingCb = null;
    }
    function passMarker(name) {
        console.info("PASS " + name);
    }
    function findChild(rootItem, pred) {
        if (!rootItem) return null;
        if (pred(rootItem)) return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findChild(kids[i], pred);
            if (hit) return hit;
        }
        return null;
    }
    function findAddButtonForTitle(rootItem, title) {
        const targetLabel = "Add " + title + " to queue";
        return findChild(rootItem, it => it && it.label === targetLabel && typeof it.clicked === "function");
    }

    Loader {
        id: panelLoader
        anchors.fill: parent
        active: true
        sourceComponent: NowPlayingQueue {}
        onLoaded: {
            win.activeQueue = item;
        }
        onActiveChanged: {
            if (!active) win.activeQueue = null;
        }
    }

    Timer {
        id: stepTimer
        interval: 35
        repeat: false
        onTriggered: win.runNextStep()
    }

    function scheduleNext() {
        stepTimer.restart();
    }

    Component.onCompleted: {
        win.scheduleNext();
    }

    function runNextStep() {
        if (win.failed) return;
        const step = win.stepIndex++;
        const qv = win.activeQueue;

        if (step === 0) {
            // Setup non-private, visible panel on queue tab, complete queue tail.
            assertTrue("panel loaded", !!qv);
            MusicIntegrations.ready = true;
            MusicIntegrations.prefs = { private: false };
            MusicStore.nowPlayingOpen = true;
            MusicStore.nowPlayingTab = "queue";
            MusicPlayer.windowVisible = true;
            MusicPlayer.queueHasMore = false;
            MusicPlayer.windowHead = [];
            MusicPlayer.windowTail = [];

            win.setFakeTracks([
                { videoId: "qa-1", title: "Already Queued", artist: "Artist A", durationSeconds: 130 },
                { videoId: "r1", title: "Rec 1", artist: "Artist R", durationSeconds: 180 },
                { videoId: "r2", title: "Rec 2", artist: "Artist R", durationSeconds: 190 },
                { videoId: "r1", title: "Dup Rec 1", artist: "Artist R", durationSeconds: 180 },
                { videoId: "r3", title: "Rec 3", artist: "Artist R", durationSeconds: 200 },
                { videoId: "r4", title: "Rec 4", artist: "Artist R", durationSeconds: 210 }
            ]);
            MusicPlayer.playCollection(win.queueATracks, 0, "Queue A", "", "");
            win.scheduleNext();
            return;
        }

        if (step === 1) {
            // 1. Initial fetch & order (also filters queued items and duplicates).
            qv.maybeFetchRecommendations(false);
            assertTrue("at least one related call for queue A", win.countRelatedCalls() >= 1);
            assertIds("initial recommendations order", qv, ["r1", "r2", "r3", "r4"]);
            win.assertLastQueueRecPayload("initial queueRecommendations", "qa-0", ["r1", "r2", "r3", "r4"]);
            win.baselineCalls = win.countRelatedCalls();
            win.baselineQueueRecCalls = win.queueRecCalls().length;
            win.passMarker("initial_fetch_order");

            // 2. Advance within the same queue (index 0 -> 1).
            MusicPlayer.next();
            win.scheduleNext();
            return;
        }

        if (step === 2) {
            assertEq("currentIndex after first next", MusicPlayer.currentIndex, 1);
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after first advance", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after first advance", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("order preserved after first advance", qv, ["r1", "r2", "r3", "r4"]);

            // Advance again (index 1 -> 2).
            MusicPlayer.next();
            win.scheduleNext();
            return;
        }

        if (step === 3) {
            assertEq("currentIndex after second next", MusicPlayer.currentIndex, 2);
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after second advance", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after second advance", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("order preserved after second advance", qv, ["r1", "r2", "r3", "r4"]);
            win.passMarker("advance_keeps_order");

            // 3. Simulate `advanced` event appending r1 (which IS in the fetched batch).
            const nextIdx = MusicPlayer.queue.count;
            MusicStore.backend.playbackEvent({
                event: "advanced",
                index: nextIdx,
                track: { videoId: "r1", title: "Rec 1", artist: "Artist R", durationSeconds: 180 }
            });
            win.scheduleNext();
            return;
        }

        if (step === 4) {
            assertEq("autoplay track appended", MusicPlayer.queue.count, 4);
            assertEq("currentIndex moved to autoplay track", MusicPlayer.currentIndex, 3);
            assertEq("current videoId is autoplay track r1", MusicPlayer.current?.videoId || "", "r1");
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after autoplay advance", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after autoplay advance", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("only consumed r1 removed after autoplay advance", qv, ["r2", "r3", "r4"]);
            win.passMarker("advanced_autoplay_keeps_order");

            // 4. Destroy and recreate NowPlayingQueue panel.
            panelLoader.active = false;
            win.scheduleNext();
            return;
        }

        if (step === 5) {
            assertTrue("panel destroyed", !panelLoader.item && !win.activeQueue);
            panelLoader.active = true;
            win.scheduleNext();
            return;
        }

        if (step === 6) {
            assertTrue("panel recreated", !!qv);
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after panel recreate", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after panel recreate", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("recreated panel preserves remaining order after r1", qv, ["r2", "r3", "r4"]);
            win.passMarker("recreate_panel_keeps_recs");

            // 5. Add recommendation r2 via "+" button (or enqueue fallback if UI control is virtualized).
            const addBtn = win.findAddButtonForTitle(qv, "Rec 2");
            if (addBtn) {
                addBtn.clicked();
            } else {
                const rec2 = qv.recommendations[0];
                assertTrue("rec2 exists", !!rec2 && rec2.videoId === "r2");
                MusicPlayer.enqueue(rec2, false);
            }
            win.scheduleNext();
            return;
        }

        if (step === 7) {
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after adding recommendation", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after adding recommendation", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("only consumed r1 and r2 removed after +", qv, ["r3", "r4"]);
            win.passMarker("add_rec_filters_only");

            // Recreate panel again after consuming r2 to verify order stays intact.
            panelLoader.active = false;
            win.scheduleNext();
            return;
        }

        if (step === 8) {
            assertTrue("panel destroyed after +", !panelLoader.item && !win.activeQueue);
            panelLoader.active = true;
            win.scheduleNext();
            return;
        }

        if (step === 9) {
            assertTrue("panel recreated after +", !!qv);
            qv.maybeFetchRecommendations(false);
            assertEq("no new related call after second panel recreate", win.countRelatedCalls(), win.baselineCalls);
            assertEq("no new queueRecommendations call after second panel recreate", win.queueRecCalls().length, win.baselineQueueRecCalls);
            assertIds("recreated panel preserves remaining order after r1 and r2", qv, ["r3", "r4"]);

            // 6. Manual refresh (force = true) fetches a fresh list.
            win.baselineCalls = win.countRelatedCalls();
            win.setFakeTracks([
                { videoId: "r10", title: "Refreshed 10", artist: "Artist R", durationSeconds: 170 },
                { videoId: "r11", title: "Refreshed 11", artist: "Artist R", durationSeconds: 175 },
                { videoId: "r12", title: "Refreshed 12", artist: "Artist R", durationSeconds: 185 }
            ]);
            qv.maybeFetchRecommendations(true);
            assertEq("manual refresh triggers new related call", win.countRelatedCalls(), win.baselineCalls + 1);
            assertIds("manual refresh updates order", qv, ["r10", "r11", "r12"]);
            win.assertLastQueueRecPayload("manual refresh queueRecommendations", "r1", ["r10", "r11", "r12"]);
            win.passMarker("manual_refresh");

            // 7. New queue fetches recommendations for the new queue.
            win.baselineCalls = win.countRelatedCalls();
            win.setFakeTracks([
                { videoId: "n1", title: "New Q 1", artist: "Artist B", durationSeconds: 140 },
                { videoId: "n2", title: "New Q 2", artist: "Artist B", durationSeconds: 150 },
                { videoId: "n3", title: "New Q 3", artist: "Artist B", durationSeconds: 160 }
            ]);
            MusicPlayer.playCollection(win.queueBTracks, 0, "Queue B", "", "");
            win.scheduleNext();
            return;
        }

        if (step === 10) {
            qv.maybeFetchRecommendations(false);
            assertTrue("new queue triggers related call", win.countRelatedCalls() > win.baselineCalls);
            assertIds("new queue shows new recommendations", qv, ["n1", "n2", "n3"]);
            win.assertLastQueueRecPayload("new queue queueRecommendations", "qb-0", ["n1", "n2", "n3"]);
            win.passMarker("new_queue_fetches_new");

            // 7b. Verify queueRecommendations payload filters out local tracks, queued tracks and duplicates.
            win.setFakeTracks([
                { videoId: "local:abc", title: "Local Track 1", artist: "Local", durationSeconds: 120 },
                { videoId: "l1", title: "Online Rec 1", artist: "Artist B", durationSeconds: 140 },
                { videoId: "qb-0", title: "Already Playing", artist: "Artist B", durationSeconds: 150 },
                { videoId: "local:xyz", title: "Local Track 2", artist: "Local", durationSeconds: 130 },
                { videoId: "l1", title: "Dup Online Rec 1", artist: "Artist B", durationSeconds: 140 },
                { videoId: "l2", title: "Online Rec 2", artist: "Artist B", durationSeconds: 160 }
            ]);
            qv.maybeFetchRecommendations(true);
            win.assertLastQueueRecPayload("filtered queueRecommendations excludes local", "qb-0", ["l1", "l2"]);
            win.passMarker("queue_recommendations_payload");

            // 8. Private mode clears recommendations and suppresses fetches.
            MusicIntegrations.prefs = { private: true };
            win.scheduleNext();
            return;
        }

        if (step === 11) {
            win.baselineCalls = win.countRelatedCalls();
            qv.maybeFetchRecommendations(false);
            qv.maybeFetchRecommendations(true);
            assertEq("no related call in private mode", win.countRelatedCalls(), win.baselineCalls);
            assertIds("recommendations empty in private mode", qv, []);
            win.passMarker("private_mode");

            // Restore non-private mode before testing delayed/stale callback.
            MusicIntegrations.prefs = { private: false };
            win.setFakeHold();
            win.baselineCalls = win.countRelatedCalls();
            win.scheduleNext();
            return;
        }

        if (step === 12) {
            // 9. Delayed callback from previous queue must NOT overwrite new queue.
            qv.maybeFetchRecommendations(true);
            win.staleCallback = MusicStore.backend._pendingCb;
            assertTrue("captured held callback for queue B", typeof win.staleCallback === "function");

            win.setFakeTracks([
                { videoId: "c1", title: "Queue C Rec 1", artist: "Artist C", durationSeconds: 165 },
                { videoId: "c2", title: "Queue C Rec 2", artist: "Artist C", durationSeconds: 175 }
            ]);
            MusicPlayer.playCollection(win.queueCTracks, 0, "Queue C", "", "");
            win.scheduleNext();
            return;
        }

        if (step === 13) {
            qv.maybeFetchRecommendations(false);
            assertIds("queue C recommendations loaded", qv, ["c1", "c2"]);

            // Invoke the delayed callback from queue B now that queue C is active.
            const staleCb = win.staleCallback;
            win.staleCallback = null;
            staleCb({
                ok: true,
                data: {
                    tracks: [
                        { videoId: "stale-1", title: "Stale 1", artist: "Old", durationSeconds: 99 },
                        { videoId: "stale-2", title: "Stale 2", artist: "Old", durationSeconds: 99 }
                    ]
                }
            });
            win.scheduleNext();
            return;
        }

        if (step === 14) {
            assertIds("stale callback did not overwrite queue C recommendations", qv, ["c1", "c2"]);

            // Also ensure a stale callback arriving during private mode is ignored.
            win.setFakeHold();
            qv.maybeFetchRecommendations(true);
            const privStaleCb = MusicStore.backend._pendingCb;
            assertTrue("captured held callback before private mode", typeof privStaleCb === "function");
            MusicIntegrations.prefs = { private: true };
            privStaleCb({
                ok: true,
                data: {
                    tracks: [
                        { videoId: "stale-priv", title: "Stale Private", artist: "Old", durationSeconds: 99 }
                    ]
                }
            });
            win.scheduleNext();
            return;
        }

        if (step === 15) {
            assertIds("stale callback ignored in private mode", qv, []);
            win.passMarker("stale_callback_ignored");

            // 10. Two consecutive exhaustion renewals on the same queue.
            MusicIntegrations.prefs = { private: false };
            win.setFakeTracks([
                { videoId: "e1", title: "Exhaust 1", artist: "Artist D", durationSeconds: 130 }
            ]);
            MusicPlayer.playCollection(win.queueDTracks, 0, "Queue D", "", "");
            win.scheduleNext();
            return;
        }

        if (step === 16) {
            qv.maybeFetchRecommendations(false);
            assertIds("exhaustion batch 1 loaded", qv, ["e1"]);
            assertEq("exhausted flag reset after new batch 1", MusicPlayer.queueRecExhaustedTried, false);

            // Exhaust batch 1 -> should automatically renew batch 2.
            win.baselineCalls = win.countRelatedCalls();
            win.setFakeTracks([
                { videoId: "e2", title: "Exhaust 2", artist: "Artist D", durationSeconds: 140 }
            ]);
            MusicPlayer.enqueue(qv.recommendations[0], false);
            win.scheduleNext();
            return;
        }

        if (step === 17) {
            qv.maybeFetchRecommendations(false);
            assertEq("exhaustion 1 triggers single refetch", win.countRelatedCalls(), win.baselineCalls + 1);
            assertIds("exhaustion batch 2 loaded", qv, ["e2"]);
            assertEq("exhausted flag reset after new batch 2", MusicPlayer.queueRecExhaustedTried, false);

            // Exhaust batch 2 -> should automatically renew batch 3 (second consecutive exhaustion).
            win.baselineCalls = win.countRelatedCalls();
            win.setFakeTracks([
                { videoId: "e3", title: "Exhaust 3", artist: "Artist D", durationSeconds: 150 }
            ]);
            MusicPlayer.enqueue(qv.recommendations[0], false);
            win.scheduleNext();
            return;
        }

        if (step === 18) {
            qv.maybeFetchRecommendations(false);
            assertEq("exhaustion 2 triggers single refetch", win.countRelatedCalls(), win.baselineCalls + 1);
            assertIds("exhaustion batch 3 loaded", qv, ["e3"]);
            assertEq("exhausted flag reset after new batch 3", MusicPlayer.queueRecExhaustedTried, false);
            win.passMarker("consecutive_exhaustion_refetch");

            // 11. Exhaust batch 3 with a duplicate-only response -> must block loop.
            win.baselineCalls = win.countRelatedCalls();
            win.setFakeTracks([
                { videoId: "e3", title: "Dup Exhaust 3", artist: "Artist D", durationSeconds: 150 },
                { videoId: "qd-0", title: "Dup Seed", artist: "Artist D", durationSeconds: 125 }
            ]);
            MusicPlayer.enqueue(qv.recommendations[0], false);
            win.scheduleNext();
            return;
        }

        if (step === 19) {
            assertEq("duplicate-only exhaustion fetched once", win.countRelatedCalls(), win.baselineCalls + 1);
            assertEq("duplicate-only sets exhaustedTried", MusicPlayer.queueRecExhaustedTried, true);
            qv.maybeFetchRecommendations(false);
            assertEq("duplicate-only does not loop on retry", win.countRelatedCalls(), win.baselineCalls + 1);
            assertIds("duplicate-only leaves recommendations empty", qv, []);
            win.passMarker("duplicate_only_no_loop");

            console.info("PASS queue_recommendations checks=" + win.checks);
            Qt.exit(0);
        }
    }
}
