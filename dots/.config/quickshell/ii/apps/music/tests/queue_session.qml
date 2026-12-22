//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Offline regression test for queue controls, undo toast, restoreSession,
// sleep timer, saveQueue sheet, and per-source navigation restoration.
// Uses MUSIC_FAKE=empty and synthetic data only. No IPC, no screenshots, no D-Bus.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 1280
    height: 720
    minimumWidth: MusicStyle.windowMinWidth
    minimumHeight: MusicStyle.windowMinHeight
    color: MusicStyle.colBackground

    property int stepIndex: 0
    property int passCount: 0
    property int failCount: 0
    property bool done: false
    property var capturedToasts: []
    property var capturedSheets: []
    property var savedUndoTarget: null
    property var repeatSeen: []
    property var shuffleBeforeIds: []
    property var preShuffleUids: []
    property bool shuffleWasShuffled: false
    property string shuffleCurrentBefore: ""
    property var preRemoveRow: null
    property var preRemoveIds: []
    property int preRemoveCount: 0
    property int preRemoveCurrentIdx: -1
    property int waitTicks: 0

    readonly property var syntheticSources: ({
        folders: [
            { path: "/music/rock", count: 2, offline: false }
        ],
        servers: [
            {
                id: "jf-lab1",
                name: "Lab NAS",
                url: "http://127.0.0.1:8096",
                username: "tester",
                offline: false,
                libraries: [
                    { id: "lib-music", name: "Music", enabled: true }
                ]
            }
        ],
        settings: {
            watch: false,
            lyrics: false,
            covers: false,
            skipShort: false,
            quality: "original",
            report: false
        },
        scanning: false
    })

    readonly property var syntheticLocalCatalog: ({
        tracks: [
            {
                videoId: "local:trk-a",
                title: "Echo One",
                artist: "Artist Alpha",
                album: "Album One",
                durationSeconds: 180,
                thumbnail: "",
                folder: "/music/rock",
                filename: "01_echo_one.flac",
                format: "flac",
                genre: "Rock",
                added: 1730000100,
                playCount: 4,
                liked: true
            },
            {
                videoId: "local:trk-b",
                title: "Echo Two",
                artist: "Artist Beta",
                album: "Album Two",
                durationSeconds: 200,
                thumbnail: "",
                folder: "/music/rock",
                filename: "02_echo_two.flac",
                format: "flac",
                genre: "Rock",
                added: 1730000200,
                playCount: 2,
                liked: false
            }
        ],
        playlists: [
            { title: "Local Mix", id: "local:pl-1", videoIds: ["local:trk-a", "local:trk-b"] }
        ],
        history: ["local:trk-a"]
    })

    readonly property var syntheticServerCatalog: ({
        tracks: [
            {
                videoId: "jf-lab1:trk-1",
                title: "NAS Signal",
                artist: "Lina Synth",
                album: "Deep Lab",
                durationSeconds: 210,
                thumbnail: "",
                folder: "/nas/ambient",
                filename: "01_nas_signal.flac",
                format: "flac",
                genre: "Ambient",
                added: 1730000300,
                playCount: 6,
                liked: true
            }
        ],
        playlists: [
            { title: "NAS Mix", id: "jf-lab1:pl-1", videoIds: ["jf-lab1:trk-1"] }
        ],
        history: ["jf-lab1:trk-1"]
    })

    // Includes duplicate videoIds to verify occurrence-based handling.
    function makeQueueTracksWithDuplicates() {
        return [
            { videoId: "local:dup-1", title: "Alpha", artistsText: "Band A", durationMs: 180000, sourceKind: "local" },
            { videoId: "local:dup-2", title: "Beta", artistsText: "Band B", durationMs: 190000, sourceKind: "local" },
            { videoId: "local:dup-1", title: "Alpha", artistsText: "Band A", durationMs: 180000, sourceKind: "local" },
            { videoId: "local:dup-3", title: "Gamma", artistsText: "Band C", durationMs: 200000, sourceKind: "local" },
            { videoId: "local:dup-4", title: "Delta", artistsText: "Band D", durationMs: 210000, sourceKind: "local" },
            { videoId: "local:dup-2", title: "Beta", artistsText: "Band B", durationMs: 190000, sourceKind: "local" }
        ];
    }

    function snapshotUids() {
        const out = [];
        for (let i = 0; i < MusicPlayer.queue.count; i++) {
            const r = MusicPlayer.queue.get(i);
            out.push(String(r.uid || r.videoId || "") + ":" + String(r.videoId || ""));
        }
        return out;
    }

    function snapshotVideoIds() {
        const out = [];
        for (let i = 0; i < MusicPlayer.queue.count; i++)
            out.push(String(MusicPlayer.queue.get(i).videoId || ""));
        return out;
    }

    function sameArray(a, b) {
        if (!a || !b || a.length !== b.length) return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false;
        }
        return true;
    }

    function sortedCopy(arr) {
        return arr.slice().sort();
    }

    MusicShell {
        id: shell
        anchors.fill: parent
    }

    Connections {
        target: MusicStore
        function onToastRequested(toast) {
            win.capturedToasts.push(toast);
        }
        function onSheetRequested(kind, args) {
            win.capturedSheets.push({ kind: String(kind || ""), args: args || ({}) });
        }
    }

    function pass(name) {
        win.passCount++;
        console.info("PASS " + name);
    }

    function fail(name, detail) {
        win.failCount++;
        console.error("FAIL " + name + (detail ? ": " + detail : ""));
    }

    function findUndoToast(sinceIndex) {
        for (let i = win.capturedToasts.length - 1; i >= (sinceIndex || 0); i--) {
            const t = win.capturedToasts[i];
            if (!t) continue;
            const lbl = String(t.actionLabel || "").toLowerCase();
            if (typeof t.actionFn === "function" && (lbl.indexOf("undo") >= 0 || lbl.indexOf("desfazer") >= 0))
                return t;
        }
        return null;
    }

    function hasErrorToast(sinceIndex) {
        for (let i = (sinceIndex || 0); i < win.capturedToasts.length; i++) {
            const t = win.capturedToasts[i];
            if (t && String(t.kind || "") === "error") return String(t.text || "error");
        }
        return "";
    }

    function queueOpsIdle() {
        return !MusicPlayer.queueOpInFlight
            && (!MusicPlayer.pendingQueueOps || MusicPlayer.pendingQueueOps.length === 0);
    }

    function findLoaders(rootItem, out) {
        if (!rootItem) return;
        const cname = String(rootItem);
        if (cname.startsWith("QQuickLoader") && "status" in rootItem && "item" in rootItem)
            out.push(rootItem);
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++)
            findLoaders(kids[i], out);
    }

    function findSaveQueueSheet(loaders) {
        for (let i = 0; i < loaders.length; i++) {
            const l = loaders[i];
            if (l.status !== Loader.Ready || !l.item) continue;
            const it = l.item;
            if (String(it).indexOf("SaveQueueSheet") >= 0
                && "snapshot" in it
                && "selectedSource" in it
                && "destinations" in it
                && typeof it.startSave === "function") {
                return it;
            }
        }
        return null;
    }

    function step() {
        if (win.done) return;
        switch (win.stepIndex) {
        case 0:
            // Seed synthetic sources and switch to local so tests never touch real accounts.
            MusicSources.applySources(win.syntheticSources);
            MusicSources.select("local", true);
            MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
            MusicPlayer.playCollection(win.makeQueueTracksWithDuplicates(), 0, "Synthetic", "album", "local:alb-dup", null);
            win.stepIndex++;
            break;

        case 1:
            // 1. Repeat mode cycle: off -> all -> one -> off (verify after async callbacks).
            if (!("repeatMode" in MusicPlayer) || typeof MusicPlayer.cycleRepeat !== "function") {
                fail("repeat_mode_cycle", "API missing (MusicPlayer.repeatMode / cycleRepeat)");
                win.stepIndex = 3;
            } else {
                win.capturedToasts = [];
                const start = String(MusicPlayer.repeatMode);
                const seen = [start];
                MusicPlayer.cycleRepeat();
                seen.push(String(MusicPlayer.repeatMode));
                MusicPlayer.cycleRepeat();
                seen.push(String(MusicPlayer.repeatMode));
                MusicPlayer.cycleRepeat();
                seen.push(String(MusicPlayer.repeatMode));
                win.repeatSeen = seen;
                win.stepIndex++;
            }
            break;

        case 2:
            {
                const seen = win.repeatSeen;
                const validModes = seen.every(m => m === "off" || m === "one" || m === "all");
                const distinct = new Set([seen[0], seen[1], seen[2]]).size === 3;
                const settled = String(MusicPlayer.repeatMode) === seen[3];
                const errToast = hasErrorToast(0);
                if (validModes && distinct && seen[3] === seen[0] && settled && !errToast)
                    pass("repeat_mode_cycle");
                else
                    fail("repeat_mode_cycle",
                        "sequence=" + seen.join("->") + " settled=" + String(MusicPlayer.repeatMode)
                        + (errToast ? " toast=" + errToast : ""));
            }
            win.stepIndex++;
            break;

        case 3:
            // 2. Shuffle toggle with duplicate videoIds keeps current track at index 0
            //    and unshuffle restores the exact occurrence order after async queueReorder callbacks.
            if (!("shuffled" in MusicPlayer) || typeof MusicPlayer.toggleShuffle !== "function") {
                fail("shuffle_toggle_duplicates", "API missing (MusicPlayer.shuffled / toggleShuffle)");
                win.stepIndex = 6;
            } else {
                win.capturedToasts = [];
                win.shuffleBeforeIds = snapshotVideoIds();
                win.preShuffleUids = snapshotUids();
                win.shuffleWasShuffled = Boolean(MusicPlayer.shuffled);
                win.shuffleCurrentBefore = MusicPlayer.queue.get(MusicPlayer.currentIndex)?.videoId || "";
                win.waitTicks = 0;
                MusicPlayer.toggleShuffle();
                win.stepIndex++;
            }
            break;

        case 4:
            if (!queueOpsIdle() && win.waitTicks < 10) {
                win.waitTicks++;
                break;
            }
            {
                const afterToggleIds = snapshotVideoIds();
                const currentAfter = MusicPlayer.queue.get(MusicPlayer.currentIndex)?.videoId || "";
                const multisetPreserved = sameArray(sortedCopy(win.shuffleBeforeIds), sortedCopy(afterToggleIds));
                const stateFlipped = Boolean(MusicPlayer.shuffled) === !win.shuffleWasShuffled;
                const errToast = hasErrorToast(0);
                if (!stateFlipped || !multisetPreserved || currentAfter !== win.shuffleCurrentBefore || errToast) {
                    fail("shuffle_toggle_duplicates",
                        "toggleOn flipped=" + stateFlipped + " multiset=" + multisetPreserved
                        + " currentOk=" + (currentAfter === win.shuffleCurrentBefore)
                        + (errToast ? " toast=" + errToast : ""));
                    win.stepIndex = 6;
                    break;
                }
                win.waitTicks = 0;
                MusicPlayer.toggleShuffle();
                win.stepIndex++;
            }
            break;

        case 5:
            if (!queueOpsIdle() && win.waitTicks < 10) {
                win.waitTicks++;
                break;
            }
            {
                const restoredUids = snapshotUids();
                const restoredIds = snapshotVideoIds();
                const stateRestored = Boolean(MusicPlayer.shuffled) === win.shuffleWasShuffled;
                const orderRestored = sameArray(win.preShuffleUids, restoredUids) || sameArray(win.shuffleBeforeIds, restoredIds);
                const errToast = hasErrorToast(0);
                if (stateRestored && orderRestored && !errToast)
                    pass("shuffle_toggle_duplicates");
                else
                    fail("shuffle_toggle_duplicates",
                        "restored=" + stateRestored + " orderOk=" + orderRestored
                        + (errToast ? " toast=" + errToast : ""));
            }
            win.stepIndex++;
            break;

        case 6:
            // 3. queueRemove emits an Undo/Desfazer toast asynchronously after backend confirmation
            //    and Undo restores the exact duplicate occurrence after backend callbacks complete.
            win.capturedToasts = [];
            win.preRemoveCount = MusicPlayer.queue.count;
            win.preRemoveCurrentIdx = MusicPlayer.currentIndex;
            win.preRemoveRow = snapshotUids()[2]; // second occurrence of "local:dup-1"
            win.preRemoveIds = snapshotVideoIds();
            win.waitTicks = 0;
            MusicPlayer.queueRemove(2);
            win.stepIndex++;
            break;

        case 7:
            {
                const toast = findUndoToast(0);
                if ((!queueOpsIdle() || !toast) && win.waitTicks < 10) {
                    win.waitTicks++;
                    break;
                }
                const errToast = hasErrorToast(0);
                if (MusicPlayer.queue.count !== win.preRemoveCount - 1) {
                    fail("queue_remove_undo", "count did not decrement: " + MusicPlayer.queue.count);
                    win.stepIndex = 9;
                } else if (errToast) {
                    fail("queue_remove_undo", "error toast after queueRemove: " + errToast);
                    win.stepIndex = 9;
                } else if (!toast) {
                    fail("queue_remove_undo", "no Undo/Desfazer toast emitted after queueRemove callback");
                    win.stepIndex = 9;
                } else {
                    win.capturedToasts = [];
                    win.waitTicks = 0;
                    toast.actionFn();
                    win.stepIndex++;
                }
            }
            break;

        case 8:
            if (!queueOpsIdle() && win.waitTicks < 10) {
                win.waitTicks++;
                break;
            }
            {
                const afterUndoCount = MusicPlayer.queue.count;
                const afterUndoIds = snapshotVideoIds();
                const afterUndoUids = snapshotUids();
                const errToast = hasErrorToast(0);
                if (afterUndoCount === win.preRemoveCount
                    && sameArray(win.preRemoveIds, afterUndoIds)
                    && afterUndoUids[2] === win.preRemoveRow
                    && !errToast) {
                    pass("queue_remove_undo");
                } else {
                    fail("queue_remove_undo",
                        "undo count=" + afterUndoCount + " expected=" + win.preRemoveCount
                        + " idsOk=" + sameArray(win.preRemoveIds, afterUndoIds)
                        + " rowAtIdx=" + afterUndoUids[2] + " expected=" + win.preRemoveRow
                        + (errToast ? " toast=" + errToast : ""));
                }
            }
            win.stepIndex++;
            break;

        case 9:
            // 4. restoreSession(rows, index, positionMs) restores queue stopped (paused)
            //    and stays paused after the async queueRestore callback.
            if (typeof MusicPlayer.restoreSession !== "function") {
                fail("restore_session_stopped", "API missing (MusicPlayer.restoreSession)");
                win.stepIndex = 11;
            } else {
                const rows = win.makeQueueTracksWithDuplicates().slice(0, 4);
                MusicPlayer.restoreSession(rows, 2, 42500);
                win.stepIndex++;
            }
            break;

        case 10:
            {
                const stopped = !MusicPlayer.isPlaying && MusicPlayer.state === "paused";
                const restorePending = Boolean(MusicPlayer.pendingRestoreSelect);
                const idxOk = MusicPlayer.currentIndex === 2;
                const countOk = MusicPlayer.queue.count === 4;
                const posOk = Math.abs(MusicPlayer.positionMs - 42500) < 100;
                const trackOk = String(MusicPlayer.current?.videoId || "") === "local:dup-1";
                if (stopped && restorePending && idxOk && countOk && posOk && trackOk)
                    pass("restore_session_stopped");
                else
                    fail("restore_session_stopped",
                        "state=" + MusicPlayer.state + " pendingRestore=" + restorePending
                        + " idx=" + MusicPlayer.currentIndex + " count=" + MusicPlayer.queue.count
                        + " pos=" + MusicPlayer.positionMs
                        + " videoId=" + String(MusicPlayer.current?.videoId || ""));
            }
            win.stepIndex++;
            break;

        case 11:
            // 5. MusicStore.setSleepTimer(minutes) and sleepMinutesLeft (0 cancels).
            if (typeof MusicStore.setSleepTimer !== "function" || !("sleepMinutesLeft" in MusicStore)) {
                fail("sleep_timer", "API missing (MusicStore.setSleepTimer / sleepMinutesLeft)");
            } else {
                MusicStore.setSleepTimer(15);
                const afterSet = Number(MusicStore.sleepMinutesLeft);
                MusicStore.setSleepTimer(0);
                const afterCancel = Number(MusicStore.sleepMinutesLeft);
                if (afterSet >= 14 && afterSet <= 15 && afterCancel === 0)
                    pass("sleep_timer");
                else
                    fail("sleep_timer", "afterSet=" + afterSet + " afterCancel=" + afterCancel);
            }
            win.stepIndex++;
            break;

        case 12:
            // 6. MusicStore.openSheet("saveQueue", {}) instantiates real SaveQueueSheet without loader errors.
            win.capturedSheets = [];
            MusicStore.openSheet("saveQueue", ({}));
            win.stepIndex++;
            break;

        case 13:
            {
                const requested = win.capturedSheets.some(s => s.kind === "saveQueue");
                const loaders = [];
                findLoaders(shell, loaders);
                let loaderError = "";
                for (let i = 0; i < loaders.length; i++) {
                    if (loaders[i].status === Loader.Error) {
                        loaderError = String(loaders[i].source || loaders[i].sourceComponent || "unknown");
                        break;
                    }
                }
                const sheetItem = findSaveQueueSheet(loaders);
                if (!requested) {
                    fail("sheet_save_queue", "openSheet('saveQueue', {}) did not emit sheetRequested");
                } else if (loaderError) {
                    fail("sheet_save_queue", "loader error: " + loaderError);
                } else if (!sheetItem) {
                    fail("sheet_save_queue", "SaveQueueSheet component instance was not loaded");
                } else if (!sheetItem.snapshot || sheetItem.snapshot.length === 0) {
                    fail("sheet_save_queue", "SaveQueueSheet loaded with empty snapshot");
                } else {
                    pass("sheet_save_queue");
                }
            }
            win.stepIndex++;
            break;

        case 14:
            {
                const loaders = [];
                findLoaders(shell, loaders);
                const sheetItem = findSaveQueueSheet(loaders);
                if (!sheetItem || typeof sheetItem.closeSheet !== "function") {
                    fail("sheet_save_queue_close", "SaveQueueSheet instance or closeSheet missing");
                } else {
                    const host = sheetItem.parent ? sheetItem.parent.parent : null;
                    // Verify scrim/escape/pop do not destroy the sheet while busy.
                    sheetItem.phase = "adding";
                    sheetItem.createdPlaylistId = "pl-test";
                    sheetItem.createdSource = "online";
                    sheetItem.tracksToSave = [
                        { videoId: "local:dup-1", title: "Alpha" },
                        { videoId: "local:dup-2", title: "Beta" }
                    ];
                    sheetItem.savedCount = 1;
                    sheetItem.nextIndex = 1;
                    if (host && typeof host.requestClose === "function") host.requestClose();
                    if (host && typeof host.pop === "function") host.pop();
                    sheetItem.closeRequested();
                    const keptOpenWhileBusy = findSaveQueueSheet(loaders) === sheetItem;

                    // Verify requestStop() transitions sequential save to partial between tracks.
                    sheetItem.requestStop();
                    const stopFlagSet = sheetItem.cancelRequested === true;
                    sheetItem.addNext();
                    const stoppedPartial = sheetItem.phase === "partial"
                        && sheetItem.cancelRequested === false
                        && sheetItem.error.length > 0;

                    if (keptOpenWhileBusy && stopFlagSet && stoppedPartial) {
                        pass("sheet_save_queue_guards");
                    } else {
                        fail("sheet_save_queue_guards",
                            "keptOpen=" + keptOpenWhileBusy
                            + " stopFlag=" + stopFlagSet
                            + " stoppedPartial=" + stoppedPartial
                            + " phase=" + sheetItem.phase);
                    }

                    // Restore real closing via the instance returned by findSaveQueueSheet.
                    sheetItem.closeSheet();
                }
                win.stepIndex++;
            }
            break;

        case 15:
            {
                const loaders = [];
                findLoaders(shell, loaders);
                const sheetItem = findSaveQueueSheet(loaders);
                if (sheetItem !== null) {
                    fail("sheet_save_queue_close", "SaveQueueSheet still open after closeSheet()");
                } else {
                    pass("sheet_save_queue_close");
                }
            }
            // 7. MusicSources.select restores navigation per source while preserving the queue.
            //    Local: home -> album("local:alb-1")
            //    Switch to jf-lab1: navigate to playlist("jf-lab1:pl-1")
            //    Switch back to local: must restore album("local:alb-1")
            //    Switch back to jf-lab1: must restore playlist("jf-lab1:pl-1")
            MusicSources.select("local", true);
            MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
            MusicNav.go("album", { browseId: "local:alb-1", title: "Album One" });
            win.stepIndex++;
            break;

        case 16:
            win.savedUndoTarget = snapshotVideoIds();
            MusicSources.select("jf-lab1", true);
            MusicSources.applyCatalog("jf-lab1", win.syntheticServerCatalog);
            MusicNav.go("playlist", { playlistId: "jf-lab1:pl-1", title: "NAS Mix" });
            win.stepIndex++;
            break;

        case 17:
            MusicSources.select("local", true);
            win.stepIndex++;
            break;

        case 18:
            {
                const localPage = MusicNav.currentPage;
                const localId = String(MusicNav.currentArgs?.browseId || "");
                const queuePreservedLocal = sameArray(win.savedUndoTarget, snapshotVideoIds());
                if (localPage === "album" && localId === "local:alb-1" && queuePreservedLocal) {
                    pass("source_nav_restore_local");
                } else {
                    fail("source_nav_restore_local",
                        "expected album/local:alb-1 got " + localPage + "/" + localId
                        + " queuePreserved=" + queuePreservedLocal);
                }
            }
            MusicSources.select("jf-lab1", true);
            win.stepIndex++;
            break;

        case 19:
            {
                const srvPage = MusicNav.currentPage;
                const srvId = String(MusicNav.currentArgs?.playlistId || "");
                const queuePreservedSrv = sameArray(win.savedUndoTarget, snapshotVideoIds());
                if (srvPage === "playlist" && srvId === "jf-lab1:pl-1" && queuePreservedSrv) {
                    pass("source_nav_restore_server");
                } else {
                    fail("source_nav_restore_server",
                        "expected playlist/jf-lab1:pl-1 got " + srvPage + "/" + srvId
                        + " queuePreserved=" + queuePreservedSrv);
                }
            }
            win.stepIndex++;
            break;

        default:
            win.done = true;
            console.info("SUMMARY pass=" + win.passCount + " fail=" + win.failCount);
            Qt.exit(win.failCount === 0 ? 0 : 1);
            break;
        }
    }

    Timer {
        id: stepper
        interval: 220
        repeat: true
        running: true
        onTriggered: win.step()
    }

    Timer {
        id: watchdog
        interval: 25000
        running: true
        onTriggered: {
            if (!win.done) {
                console.error("FAIL watchdog_timeout step=" + win.stepIndex);
                Qt.exit(2);
            }
        }
    }
}
