//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Offline two-process persistence test for ii Music.
// Validates MusicStore session save/restore across two real Qt offscreen processes
// using temporary XDG directories and MUSIC_FAKE=fixture (no IPC, no screenshots,
// no real accounts or D-Bus).

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 800
    height: 600
    color: MusicStyle.colBackground

    readonly property string phase: Quickshell.env("MUSIC_PERSIST_PHASE") || ""
    property int stepIndex: 0
    property int ticksWaited: 0
    property int passCount: 0
    property int failCount: 0
    property bool done: false

    function pass(name) {
        win.passCount++;
        console.info("PASS " + name);
    }

    function fail(name, detail) {
        win.failCount++;
        console.error("FAIL " + name + (detail ? ": " + detail : ""));
    }

    function makeDupQueue() {
        return [
            { videoId: "local:dup-a", title: "Alpha", artistsText: "Band A", durationMs: 180000, sourceKind: "local" },
            { videoId: "local:dup-b", title: "Beta", artistsText: "Band B", durationMs: 190000, sourceKind: "local" },
            { videoId: "local:dup-a", title: "Alpha", artistsText: "Band A", durationMs: 180000, sourceKind: "local" },
            { videoId: "local:dup-c", title: "Gamma", artistsText: "Band C", durationMs: 200000, sourceKind: "local" },
            { videoId: "local:dup-d", title: "Delta", artistsText: "Band D", durationMs: 210000, sourceKind: "local" },
            { videoId: "local:dup-b", title: "Beta", artistsText: "Band B", durationMs: 190000, sourceKind: "local" }
        ];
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

    function finish() {
        if (win.done) return;
        win.done = true;
        console.info("SUMMARY phase=" + win.phase + " pass=" + win.passCount + " fail=" + win.failCount);
        Qt.exit(win.failCount === 0 ? 0 : 1);
    }

    function makeLargeQueue(count) {
        const out = [];
        for (let i = 0; i < count; i++) {
            out.push({
                videoId: "local:trk-" + i,
                title: "Track " + i,
                artistsText: "Artist " + (i % 7),
                durationMs: 240000,
                sourceKind: "local"
            });
        }
        return out;
    }

    function waitForReadyAndRestore() {
        if (MusicStore.preferencesReady && MusicStore._sessionLoaded && MusicStore._sessionPosLoaded && MusicIntegrations.ready && MusicStore._sessionRestoreDone) {
            win.ticksWaited = 0;
            return true;
        }
        win.ticksWaited++;
        if (win.ticksWaited > 40) {
            fail("wait_ready",
                "prefs=" + MusicStore.preferencesReady
                + " sessionLoaded=" + MusicStore._sessionLoaded
                + " sessionPosLoaded=" + MusicStore._sessionPosLoaded
                + " integrationsReady=" + MusicIntegrations.ready
                + " restoreDone=" + MusicStore._sessionRestoreDone);
            finish();
        }
        return false;
    }

    Component.onCompleted: {
        MusicStore.start();
    }

    function step() {
        if (win.done) return;

        switch (win.phase) {
        case "save_local":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                if (MusicIntegrations.ready) pass("integrations_ready");
                else fail("integrations_ready", "expected MusicIntegrations.ready=true");
                if (MusicSources.current === "local") pass("startup_local");
                else fail("startup_local", "got source=" + MusicSources.current);
                if (Math.abs(MusicStore.volume - 0.42) < 0.001 && MusicStore.muted && MusicStore.homeStyle === "dock")
                    pass("prefs_loaded");
                else
                    fail("prefs_loaded", "vol=" + MusicStore.volume + " muted=" + MusicStore.muted + " home=" + MusicStore.homeStyle);

                MusicPlayer.playCollection(win.makeDupQueue(), 2, "Local Lab", "album", "local:alb-1", null);
                MusicPlayer.seek(42500);
                MusicPlayer.pause();
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                MusicStore.shutdown();
                pass("save_local_shutdown");
                finish();
                return;
            }
            break;

        case "restore_local":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                const expected = ["local:dup-a", "local:dup-b", "local:dup-a", "local:dup-c", "local:dup-d", "local:dup-b"];
                const got = snapshotVideoIds();
                if (MusicSources.current === "local") pass("restore_startup_local");
                else fail("restore_startup_local", "got source=" + MusicSources.current);

                if (sameArray(got, expected) && MusicPlayer.currentIndex === 2
                        && String(MusicPlayer.current?.videoId || "") === "local:dup-a")
                    pass("restore_order_duplicates");
                else
                    fail("restore_order_duplicates", "idx=" + MusicPlayer.currentIndex + " got=" + got.join(","));

                if (Math.abs(MusicPlayer.positionMs - 42500) < 100)
                    pass("restore_position");
                else
                    fail("restore_position", "pos=" + MusicPlayer.positionMs);

                if (MusicPlayer.state === "paused" && !MusicPlayer.isPlaying)
                    pass("restore_paused_no_audio");
                else
                    fail("restore_paused_no_audio", "state=" + MusicPlayer.state);

                if (Math.abs(MusicStore.volume - 0.42) < 0.001 && MusicStore.muted && MusicStore.homeStyle === "dock")
                    pass("restore_prefs_preserved");
                else
                    fail("restore_prefs_preserved", "vol=" + MusicStore.volume + " muted=" + MusicStore.muted + " home=" + MusicStore.homeStyle);

                // Clear queue and verify empty session is persisted on shutdown.
                MusicPlayer.clear();
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                MusicStore.shutdown();
                pass("empty_queue_shutdown");
                finish();
                return;
            }
            break;

        case "private_guard":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                if (MusicPlayer.queue.count === 2 && MusicPlayer.currentIndex === 1)
                    pass("private_seed_restored");
                else
                    fail("private_seed_restored", "count=" + MusicPlayer.queue.count + " idx=" + MusicPlayer.currentIndex);

                // Enter private mode and replace queue with a private one.
                MusicIntegrations._applyState({ preferences: { private: true } });
                MusicPlayer.playCollection([
                    { videoId: "local:priv-1", title: "Secret 1", artistsText: "Anon", durationMs: 120000, sourceKind: "local" },
                    { videoId: "local:priv-2", title: "Secret 2", artistsText: "Anon", durationMs: 130000, sourceKind: "local" }
                ], 0, "Private", "", "", null);
                MusicPlayer.pause();
                MusicStore.saveSession(true);
                if (!MusicStore.canPersistSession && MusicStore._queueTouchedInPrivate)
                    pass("private_blocks_save");
                else
                    fail("private_blocks_save", "canPersist=" + MusicStore.canPersistSession + " touched=" + MusicStore._queueTouchedInPrivate);

                // Exit private mode WITHOUT replacing the queue -> must still NOT save the private queue.
                MusicIntegrations._applyState({ preferences: { private: false } });
                MusicStore.saveSession(true);
                if (!MusicStore.canPersistSession && MusicStore._queueTouchedInPrivate)
                    pass("private_exit_still_blocked");
                else
                    fail("private_exit_still_blocked", "canPersist=" + MusicStore.canPersistSession + " touched=" + MusicStore._queueTouchedInPrivate);

                MusicStore.shutdown();
                finish();
                return;
            }
            break;

        case "private_replace":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                // Enter private, play secret queue, exit private, THEN replace queue -> new queue IS saved.
                MusicIntegrations._applyState({ preferences: { private: true } });
                MusicPlayer.playCollection([
                    { videoId: "local:priv-x", title: "Secret X", artistsText: "Anon", durationMs: 120000, sourceKind: "local" }
                ], 0, "Private", "", "", null);
                MusicIntegrations._applyState({ preferences: { private: false } });
                // Replace queue with a new public queue.
                MusicPlayer.playCollection([
                    { videoId: "local:new-1", title: "New 1", artistsText: "Band N", durationMs: 150000, sourceKind: "local" },
                    { videoId: "local:new-2", title: "New 2", artistsText: "Band N", durationMs: 160000, sourceKind: "local" }
                ], 1, "Public", "", "", null);
                MusicPlayer.seek(15000);
                MusicPlayer.pause();
                if (MusicStore.canPersistSession && !MusicStore._queueTouchedInPrivate)
                    pass("private_replace_re_enables_save");
                else
                    fail("private_replace_re_enables_save", "canPersist=" + MusicStore.canPersistSession + " touched=" + MusicStore._queueTouchedInPrivate);

                MusicStore.shutdown();
                finish();
                return;
            }
            break;

        case "sleep_loading":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                MusicPlayer.playCollection([
                    { videoId: "local:sleep-1", title: "Lullaby", artistsText: "Calm", durationMs: 180000, sourceKind: "local" }
                ], 0, "Sleep", "", "", null);
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                // After play()'s initial fake callback settles, hold track in "loading"
                // and expire the sleep timer.
                MusicPlayer.state = "loading";
                MusicStore.setSleepTimer(1);
                MusicStore._sleepDeadlineMs = Date.now() - 1000;
                win.stepIndex = 2;
                win.ticksWaited = 0;
                return;
            }
            if (win.stepIndex === 2) {
                // Wait for 1000ms sleepTimer to fire.
                win.ticksWaited++;
                if (MusicStore.sleepMinutesLeft === 0 && !MusicStore._sleepDeadlineMs) {
                    if (MusicPlayer.state === "paused" && MusicStore._sleepPausePending)
                        pass("sleep_expired_while_loading_paused");
                    else
                        fail("sleep_expired_while_loading_paused", "state=" + MusicPlayer.state + " pending=" + MusicStore._sleepPausePending);
                    // Now simulate late backend "loaded" event arriving after sleep timer already expired!
                    MusicStore.backend.playbackEvent({ event: "loaded", duration: 180 });
                    win.stepIndex = 3;
                    win.ticksWaited = 0;
                    return;
                }
                if (win.ticksWaited > 25) {
                    fail("sleep_expired_while_loading_paused", "timer did not expire in time");
                    finish();
                }
                return;
            }
            if (win.stepIndex === 3) {
                // After Qt.callLater tick, state must be "paused" (audio prevented on loaded).
                if (MusicPlayer.state === "paused" && !MusicPlayer.isPlaying)
                    pass("sleep_prevents_audio_on_loaded");
                else
                    fail("sleep_prevents_audio_on_loaded", "state=" + MusicPlayer.state);

                // Also test expiring while already playing.
                MusicPlayer.state = "playing";
                MusicStore.setSleepTimer(1);
                MusicStore._sleepDeadlineMs = Date.now() - 1000;
                win.stepIndex = 4;
                win.ticksWaited = 0;
                return;
            }
            if (win.stepIndex === 4) {
                win.ticksWaited++;
                if (MusicStore.sleepMinutesLeft === 0 && !MusicStore._sleepDeadlineMs) {
                    if (MusicPlayer.state === "paused")
                        pass("sleep_expired_while_playing_paused");
                    else
                        fail("sleep_expired_while_playing_paused", "state=" + MusicPlayer.state);
                    MusicStore.shutdown();
                    finish();
                    return;
                }
                if (win.ticksWaited > 25) {
                    fail("sleep_expired_while_playing_paused", "timer did not expire in time");
                    finish();
                }
                return;
            }
            break;

        case "large_queue_save":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                const big = win.makeLargeQueue(3205);
                MusicPlayer.playCollection(big, 2100, "Large Synthetic", "", "", null);
                MusicPlayer.seek(33000);
                MusicPlayer.pause();
                const logical = (MusicPlayer.windowHead?.length || 0) + MusicPlayer.queue.count + (MusicPlayer.windowTail?.length || 0);
                if (logical === 3205 && MusicPlayer.windowHead.length > 0 && MusicPlayer.windowTail.length > 0)
                    pass("large_queue_windowed");
                else
                    fail("large_queue_windowed", "logical=" + logical + " head=" + MusicPlayer.windowHead.length + " q=" + MusicPlayer.queue.count + " tail=" + MusicPlayer.windowTail.length);
                // Persist full session once.
                MusicStore.saveSession(true);
                // Now advance position without changing queue: only checkpoint should update.
                MusicPlayer.seek(77000);
                MusicStore.savePositionCheckpoint();
                if (!MusicStore._queueDirty)
                    pass("large_queue_checkpoint_clean");
                else
                    fail("large_queue_checkpoint_clean", "expected _queueDirty=false");
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                // Intentionally skip shutdown full sync to verify checkpoint recovery on restart
                // in the test below via music-session-pos.json.
                MusicStore.backend.shutdown();
                pass("large_queue_saved");
                finish();
                return;
            }
            break;

        case "large_queue_restore":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                const headLen = MusicPlayer.windowHead?.length || 0;
                const tailLen = MusicPlayer.windowTail?.length || 0;
                const logical = headLen + MusicPlayer.queue.count + tailLen;
                const globalIdx = headLen + MusicPlayer.currentIndex;
                if (logical === 3205 && headLen > 0 && tailLen > 0)
                    pass("large_restore_full_logical");
                else
                    fail("large_restore_full_logical", "logical=" + logical + " head=" + headLen + " q=" + MusicPlayer.queue.count + " tail=" + tailLen);

                if (globalIdx === 2100 && String(MusicPlayer.current?.videoId || "") === "local:trk-2100")
                    pass("large_restore_global_index");
                else
                    fail("large_restore_global_index", "globalIdx=" + globalIdx + " cur=" + (MusicPlayer.current?.videoId || ""));

                if (Math.abs(MusicPlayer.positionMs - 77000) < 100)
                    pass("large_restore_checkpoint_pos");
                else
                    fail("large_restore_checkpoint_pos", "pos=" + MusicPlayer.positionMs);

                if (MusicPlayer.state === "paused" && !MusicPlayer.isPlaying)
                    pass("large_restore_paused");
                else
                    fail("large_restore_paused", "state=" + MusicPlayer.state);

                if (MusicPlayer.windowHead[0]?.videoId === "local:trk-0"
                        && MusicPlayer.windowTail[tailLen - 1]?.videoId === "local:trk-3204")
                    pass("large_restore_boundaries");
                else
                    fail("large_restore_boundaries",
                        "first=" + (MusicPlayer.windowHead[0]?.videoId || "")
                        + " last=" + (MusicPlayer.windowTail[tailLen - 1]?.videoId || ""));

                MusicStore.shutdown();
                finish();
                return;
            }
            break;

        case "session_loss_guard":
            if (win.stepIndex === 0) {
                // Wait for prefs + session file load, WITHOUT MusicIntegrations becoming ready.
                if (MusicStore.preferencesReady && MusicStore._sessionLoaded) {
                    if (!MusicIntegrations.ready && !MusicStore._sessionRestoreDone && !MusicStore.canPersistSession)
                        pass("session_waits_for_integrations");
                    else
                        fail("session_waits_for_integrations",
                            "intReady=" + MusicIntegrations.ready
                            + " restoreDone=" + MusicStore._sessionRestoreDone
                            + " canPersist=" + MusicStore.canPersistSession);
                    MusicStore.saveSession(true);
                    MusicStore.shutdown();
                    finish();
                    return;
                }
                win.ticksWaited++;
                if (win.ticksWaited > 30) {
                    fail("session_waits_for_integrations", "prefs/session did not load");
                    finish();
                }
                return;
            }
            break;

        case "autoplay_expect_true":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                if (MusicStore.autoplay === true)
                    pass("autoplay_default_true_store");
                else
                    fail("autoplay_default_true_store", "MusicStore.autoplay=" + MusicStore.autoplay);
                if (MusicPlayer.autoplay === true)
                    pass("autoplay_default_true_player");
                else
                    fail("autoplay_default_true_player", "MusicPlayer.autoplay=" + MusicPlayer.autoplay);
                MusicStore.shutdown();
                finish();
                return;
            }
            break;

        case "autoplay_disable":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                if (MusicStore.autoplay === true)
                    pass("autoplay_default_true_store");
                else
                    fail("autoplay_default_true_store", "MusicStore.autoplay=" + MusicStore.autoplay);
                if (MusicPlayer.autoplay === true)
                    pass("autoplay_default_true_player");
                else
                    fail("autoplay_default_true_player", "MusicPlayer.autoplay=" + MusicPlayer.autoplay);
                MusicPlayer.setAutoplay(false);
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                if (MusicStore.autoplay === false && MusicPlayer.autoplay === false)
                    pass("autoplay_disabled_state");
                else
                    fail("autoplay_disabled_state", "store=" + MusicStore.autoplay + " player=" + MusicPlayer.autoplay);
                MusicStore.shutdown();
                pass("autoplay_disable_shutdown");
                finish();
                return;
            }
            break;

        case "autoplay_reopen_false_and_enable":
            if (win.stepIndex === 0) {
                if (!waitForReadyAndRestore()) return;
                if (MusicStore.autoplay === false)
                    pass("autoplay_reopened_false_store");
                else
                    fail("autoplay_reopened_false_store", "MusicStore.autoplay=" + MusicStore.autoplay);
                if (MusicPlayer.autoplay === false)
                    pass("autoplay_reopened_false_player");
                else
                    fail("autoplay_reopened_false_player", "MusicPlayer.autoplay=" + MusicPlayer.autoplay);
                MusicPlayer.setAutoplay(true);
                win.stepIndex = 1;
                return;
            }
            if (win.stepIndex === 1) {
                if (MusicStore.autoplay === true && MusicPlayer.autoplay === true)
                    pass("autoplay_enabled_state");
                else
                    fail("autoplay_enabled_state", "store=" + MusicStore.autoplay + " player=" + MusicPlayer.autoplay);
                MusicStore.shutdown();
                pass("autoplay_enable_shutdown");
                finish();
                return;
            }
            break;

        default:
            fail("unknown_phase", win.phase);
            finish();
            break;
        }
    }

    Timer {
        interval: 150
        repeat: true
        running: true
        onTriggered: win.step()
    }

    Timer {
        interval: 20000
        running: true
        onTriggered: {
            if (!win.done) {
                fail("watchdog_timeout", "phase=" + win.phase + " step=" + win.stepIndex);
                finish();
            }
        }
    }
}
