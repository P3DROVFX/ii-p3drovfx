//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music

// The player with the real mixing engine, silent, over generated songs: turning Mix on in the
// middle of a song, skipping, a queue fed with recommendations, and the switch in Preferences.
ApplicationWindow {
    id: win
    visible: true
    width: 300
    height: 200

    property int step: 0
    property real since: Date.now()
    property var seen: []
    property real startedAt: 0
    property int daemonStarts: 0
    readonly property var playback: MusicMix.playback

    function track(n) { return { videoId: "mix_t" + n, title: "Song " + n, artist: "Artist", duration: 60 }; }
    function check(label, ok, detail) {
        if (ok) { console.info("PASS " + label); return; }
        console.error("FAIL " + label + " " + JSON.stringify(detail ?? null));
        Qt.exit(1);
    }
    function uidAt(i) { return MusicPlayer.queue.get(i)?.uid || ""; }

    Connections {
        target: MusicMix.backend
        function onReceived(msg) {
            if (msg.event === "status" && msg.session === win.playback.playbackSession)
                win.seen.push({ uid: msg.uid, at: msg.position, cur: MusicPlayer.current?.uid });
        }
    }

    property string lined: ""
    property int before: 0

    // Each step waits for its condition, up to 12 s.
    readonly property var steps: [
        { name: "off_by_default", when: () => MusicStore.preferencesReady, run: () => {
            MusicIntegrations.ready = true;
            check("off_by_default", !MusicMix.enabled && !MusicMix.backend.daemon.running);
            MusicMix.ensurePlaylistLoaded("PL_codar", [track(0), track(1)]);
            check("off_starts_nothing", !MusicMix.backend.daemon.running);
            check("mixes_all_by_default", MusicStore.mixAlways && MusicStore.mixOrder && MusicStore.mixTaste === "club");
            MusicStore.mixAlways = false;
            MusicStore.mixer = true;
        } },
        { name: "engine_ready", when: () => MusicMix.backend.daemonReady && !MusicMix.backend.rechecking, run: () => {
            check("engine_ready", MusicMix.available, MusicMix.backend.missingDependencies);
            MusicPlayer.repeatMode = "off";
            MusicPlayer.queue.clear();
            for (const n of [0, 1, 5, 2, 7, 6]) MusicPlayer.queue.append(MusicPlayer.normalizeTrack(track(n), "Radio"));
            MusicPlayer.bumpQueueVersion();
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.state = "playing";
            MusicPlayer.positionMs = 5000;
            MusicPlayer.toggleQueueMix();
            check("keeps_playing_while_preparing", MusicPlayer.state === "playing" && win.playback.preparing && !win.playback.active);
        } },
        { name: "joins_in_place", when: () => win.playback.active && MusicPlayer.positionMs > 5300, run: () => {
            check("joins_in_place", MusicPlayer.positionMs < 9000 && MusicPlayer.currentIndex === 0 && MusicPlayer.isPlaying, MusicPlayer.positionMs);
            MusicPlayer.next();
            MusicPlayer.next();
            MusicPlayer.next();
            check("skips_show_at_once", MusicPlayer.currentIndex === 3, MusicPlayer.currentIndex);
            win.seen = [];
        } },
        { name: "skips_land", when: () => win.seen.length > 10 && MusicPlayer.isPlaying, run: () => {
            check("skips_land", MusicPlayer.currentIndex === 3 && win.seen.slice(-8).every(s => s.uid === win.uidAt(3) && s.cur === s.uid), win.seen.slice(-3));
            // The engine moved on by itself and the queue was edited at the same time.
            win.playback.receive({ event: "trackChanged", session: win.playback.playbackSession, index: 1, uid: win.uidAt(4), videoId: "mix_t7", position: 2, duration: 60 });
            check("follows_the_song_not_the_index", MusicPlayer.currentIndex === 4, MusicPlayer.currentIndex);
            MusicPlayer.selectTrack(4);
            win.seen = [];
        } },
        { name: "recommendations", when: () => win.seen.length > 4, run: () => {
            // Keys and tempos of the generated songs: 7 is 122 BPM 8B, 6 is 116 BPM 7A, 3 is 98 BPM 2A.
            MusicPlayer.queueRecRaw = [3, 8, 4].map(win.track);
            MusicPlayer.queueRecQueueSerial = MusicPlayer.queueSerial;
            MusicPlayer.queueRecLoaded = true;
            MusicPlayer.autoplay = true;
            MusicPlayer.feedQueue();
            check("recommendations_join", MusicPlayer.queue.count === 9 && MusicPlayer.isRecommendation(8), MusicPlayer.queue.count);
            MusicPlayer.feedQueue();
            check("recommendations_join_once", MusicPlayer.queue.count === 9, MusicPlayer.queue.count);
            const meta = (bpm, camelot) => ({ bpm: bpm, camelot: camelot, energyIn: 0.5, energyOut: 0.5 });
            MusicMix.analysis.analysisMap = { mix_t7: meta(127, "8A"), mix_t6: meta(90, "8A"), mix_t3: meta(126, "3B"), mix_t8: meta(125, "9A"), mix_t4: meta(127, "2B") };
            MusicStore.mixOrder = false;
            MusicPlayer.improveNextMix();
            check("order_off_keeps_the_queue", MusicPlayer.queue.get(5).videoId === "mix_t6");
            MusicStore.mixOrder = true;
            MusicPlayer._placed[win.uidAt(5)] = true;
            MusicPlayer.improveNextMix();
            check("placed_by_hand_stays", MusicPlayer.queue.get(5).videoId === "mix_t6");
            MusicPlayer._placed = {};
            MusicPlayer.improveNextMix();
            check("fitting_song_goes_first", MusicPlayer.queue.get(5).videoId === "mix_t8" && MusicPlayer.currentIndex === 4, MusicPlayer.queue.get(5).videoId);
            const lined = MusicPlayer.queueUids().join();
            MusicPlayer.improveNextMix();
            check("order_settles", MusicPlayer.queueUids().join() === lined);
            // What the lists announce comes from the engine.
            MusicMix.analysis.plans = {};
            MusicMix.shownTransition("queue", "mix_t0", "mix_t1");
            MusicMix.analysis._wantedPlans = { "mix_t0->mix_t1": ["mix_t0", "mix_t1"] };
            MusicMix.analysis._askPlans();
        } },
        { name: "plans", when: () => Object.keys(MusicMix.analysis.plans).length > 0, run: () => {
            const plan = MusicMix.analysis.plans["mix_t0->mix_t1"];
            check("plans", plan.preset.length > 0 && plan.bars > 0, plan);
            MusicPlayer.toggleQueueMix();
            check("off_by_hand_stays_off", !win.playback.active && !MusicStore.mixAlways && !MusicPlayer.wantsMix);
            MusicMix.setMixEnabled("PL_set", true, [0, 1, 2, 3, 4, 5, 6, 7].map(win.track));
        } },
        { name: "arranges_a_playlist", when: () => MusicMix.stateOf("PL_set").autoOrder === true, run: () => {
            const order = MusicMix.stateOf("PL_set").customOrder;
            check("arranges_a_playlist", order.length === 8 && new Set(order).size === 8, order);
            MusicMix.restoreOriginalOrder("PL_set");
            MusicMix._arrangeSets();
            check("undo_keeps_the_original", !MusicMix.hasCustomOrder("PL_set") && MusicMix.stateOf("PL_set").orderByHand);
            MusicPlayer.autoplay = false;
            const items = [0, 1, 2, 3].map(win.track);
            MusicMix.setMixEnabled("PL_order", true, items);
            MusicPlayer.playMixedCollection("PL_order", items, 0, "Playlist", "playlist", null);
        } },
        { name: "playlist_order", when: () => win.playback.active && MusicPlayer.positionMs > 500, run: () => {
            const uid = MusicPlayer.current.uid;
            MusicMix.moveTrack("PL_order", [0, 1, 2, 3].map(win.track), 2, 1);
            MusicPlayer.improveNextMix();
            check("playlist_move_updates_queue", MusicPlayer.current.uid === uid && MusicPlayer.queue.get(1).videoId === "mix_t2");
            MusicPlayer.next();
        } },
        { name: "playlist_next", when: () => !win.playback.loadingTrack && MusicPlayer.positionMs > 350, run: () => {
            check("next_follows_page", MusicPlayer.current.videoId === "mix_t2" && MusicPlayer.currentIndex === 1);
            // By hand: the crossfader brings the next song in.
            win.playback.liveTarget = "b";
            win.playback.setLiveControl({ eqLow: 0.5 });
            win.playback.liveTarget = "both";
            win.playback.setFader(0.4);
            check("hand_waits_for_the_bar", win.playback.handWaiting && win.playback.liveDecks[0].eqLow === 1 && win.playback.liveDecks[1].eqLow === 0.5);
        } },
        { name: "hand_mixes", when: () => win.playback.byHand && Math.abs(win.playback.transitionProgress - 0.4) < 0.01, run: () => {
            check("hand_mixes", win.playback.inTransition && !win.playback.handWaiting && MusicPlayer.currentIndex === 1);
            win.playback.setFader(1);
        } },
        { name: "hand_finishes", when: () => MusicPlayer.currentIndex === 2 && !win.playback.byHand && win.playback.liveDecks[0].eqLow === 0.5, run: () => {
            check("hand_finishes", win.playback.liveFader === 0 && win.playback.liveDecks[1].eqLow === 1, win.playback.liveDecks);
            win.playback.setFader(0.3);
        } },
        { name: "hand_gives_up", when: () => win.playback.byHand, run: () => {
            win.playback.handBack();
            check("hand_gives_up", !win.playback.byHand && win.playback.liveFader === 0 && MusicPlayer.currentIndex === 2);
            win.playback.resetLiveControls();
            MusicPlayer.toggleQueueMix();
            // One song from anywhere, with Mix left on: it starts normally and the mixer takes over.
            MusicStore.mixAlways = true;
            MusicPlayer.queue.clear();
            MusicPlayer.queue.append(MusicPlayer.normalizeTrack(track(2), ""));
            MusicPlayer.bumpQueueVersion();
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.durationMs = 60000;
            MusicPlayer.positionMs = 3000;
            MusicPlayer.state = "playing";
        } },
        { name: "one_song_mixes_by_itself", when: () => win.playback.active && MusicPlayer.isPlaying && MusicPlayer.positionMs > 3300, run: () => {
            check("one_song_mixes_by_itself", MusicPlayer.current.videoId === "mix_t2" && MusicPlayer.positionMs < 9000, MusicPlayer.positionMs);
            // Its radio arrives: the songs are analyzed while this one plays, then lined up.
            MusicMix.analysis.analysisMap = {};
            MusicPlayer._askedAnalysis = {};
            MusicStore.mixOrder = false;        // radio picks are the app's own, not the user's order
            MusicPlayer.appendRadio([3, 6, 7, 0, 5].map(win.track));
        } },
        { name: "radio_is_analyzed", when: () => [2, 3, 6, 7, 0, 5].every(n => MusicMix.analysis.analysisOf("mix_t" + n)), run: () => {
            MusicPlayer.improveNextMix();
            win.lined = MusicPlayer.queueUids().join();
            check("radio_is_lined_up", MusicPlayer.queue.count === 6 && (MusicPlayer.improveNextMix(), MusicPlayer.queueUids().join() === win.lined)
                && MusicPlayer.current.videoId === "mix_t2" && Object.keys(MusicPlayer._askedAnalysis).length >= 5, MusicPlayer.queueRowsCopy().map(t => t.videoId));
            // Nothing in the radio fits: a song the user likes, already analyzed, joins it.
            const map = Object.assign({}, MusicMix.analysis.analysisMap);
            for (const n of [3, 6, 7, 0, 5]) map["mix_t" + n] = Object.assign({}, map["mix_t" + n], { bpm: 171, camelot: "2A" });
            MusicMix.analysis.analysisMap = map;
            MusicPlayer.autoplay = true;
            MusicPlayer._companyFor = "";
            win.before = MusicPlayer.queue.count;
            MusicPlayer._findCompany([win.track(4), win.track(1)]);
        } },
        { name: "company_joins", when: () => MusicPlayer.queue.count > win.before, run: () => {
            const last = MusicPlayer.queue.count - 1;
            const joined = MusicPlayer.queueRowsCopy().filter(t => ["mix_t4", "mix_t1"].includes(t.videoId));
            check("liked_songs_join", joined.length > 0 && last >= win.before, MusicPlayer.queueRowsCopy().map(t => t.videoId));
            check("asks_once_per_song", (MusicPlayer._findCompany([win.track(1)]), MusicPlayer.queue.count === last + 1));
            // Off in one playlist leaves everything else mixing.
            MusicPlayer.queue.setProperty(0, "sourceId", "PL_quiet");
            MusicPlayer.applyCurrentFromQueue(0);
            win.playback.activePlaylistId = "PL_quiet";
            MusicMix.setMixEnabled("PL_quiet", false, null);
            check("one_playlist_off", !win.playback.active && MusicStore.mixAlways && MusicMix.isMixOff("PL_quiet") && !MusicPlayer.wantsMix);
            MusicStore.mixer = false;
            check("turning_off_leaves", !win.playback.active);
        } },
        { name: "engine_stops", when: () => !MusicMix.backend.daemon.running, run: () => {
            check("engine_stops", MusicPlayer.currentIndex === 0 && MusicPlayer.state !== "error", MusicPlayer.state);
            console.info("ALL PASS");
            Qt.exit(0);
        } }
    ]

    Timer {
        interval: 40
        repeat: true
        running: true
        onTriggered: {
            const s = win.steps[win.step];
            if (!s) return;
            if (s.when()) {
                win.step++;
                win.since = Date.now();
                s.run();
            } else if (Date.now() - win.since > 12000) {
                win.check("timeout_" + s.name, false, { state: MusicPlayer.state, index: MusicPlayer.currentIndex, active: win.playback.active, loading: win.playback.loadingTrack, pos: MusicPlayer.positionMs, preparing: win.playback.preparing });
            }
        }
    }
}
