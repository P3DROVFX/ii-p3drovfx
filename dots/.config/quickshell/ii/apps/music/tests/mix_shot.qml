//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Visual harness for the Mixer redesign: renders `parts` gallery or real app cases
// with fixture data, exact M3 colours, real QtTest input, film contact sheets, and JSON dump.
// Run: run_test.py mix_shot.qml OUT.png with MUSIC_CASE, MUSIC_STEPS (JSON) and MUSIC_FIXTURE_DIR
// (editor_waves.json and covers/NAME.png; without them the covers show their placeholder).
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.common.widgets
import qs.services
import qs.music
import "music/tests/mix_fixture.js" as Fix

ShellRoot {
    id: test

    readonly property string caseName: Quickshell.env("MUSIC_CASE") || "parts"
    readonly property int winW: Number(Quickshell.env("MUSIC_W") || 1280)
    readonly property int winH: Number(Quickshell.env("MUSIC_H") || 800)
    readonly property string shotPath: Quickshell.env("MUSIC_SHOT") || ""
    readonly property string shotDir: Quickshell.env("MUSIC_SHOT_DIR") || ""
    readonly property string dumpPath: Quickshell.env("MUSIC_DUMP") || ""
    readonly property string fixtureDir: Quickshell.env("MUSIC_FIXTURE_DIR") || ""
    readonly property string catalogPath: Quickshell.env("MUSIC_CATALOG") || ""
    readonly property string stepsJson: Quickshell.env("MUSIC_STEPS") || ""
    readonly property int settleMs: Number(Quickshell.env("MUSIC_WAIT") || 700)

    property var window: null
    property var catalogData: null
    property var editorWaveData: null
    property bool armed: false
    property var stepsQueue: []
    property bool failed: false
    property point dragPos: Qt.point(0, 0)
    property int dragMods: Qt.NoModifier
    property bool dragHeld: false
    property var activeFilm: null
    property double filmStartMs: 0
    property int filmIndex: 0

    TestEvent { id: ev }

    FileView {
        id: catFile
        path: test.catalogPath
        printErrors: false
        onLoaded: {
            try { test.catalogData = JSON.parse(text()); } catch (_) {}
            test.boot();
        }
        onLoadFailed: test.boot()
    }

    FileView {
        id: edWaveFile
        path: test.fixtureDir ? test.fixtureDir + "/editor_waves.json" : ""
        printErrors: false
        onLoaded: {
            try { test.editorWaveData = JSON.parse(text()); } catch (_) {}
            test.applyEditorWavesIfOpen();
        }
    }

    FileView {
        id: dumpWriter
        path: test.dumpPath
        printErrors: false
    }

    FileView {
        id: filmMetaWriter
        printErrors: false
    }

    Component.onCompleted: {
        Fix.COVERS_DIR = test.fixtureDir ? "file://" + test.fixtureDir + "/covers/" : "";
        if (!test.catalogPath) test.boot();
    }

    function fail(msg) {
        test.failed = true;
        console.error("FAIL:", msg);
        Qt.exit(1);
    }

    function boot() {
        if (test.armed) return;
        test.armed = true;
        if (test.caseName === "parts") {
            const win = galleryComponent.createObject(test);
            test.window = win;
            win.visible = true;
            test.armCapture();
            return;
        }
        if (test.caseName === "seams") {
            const win = seamsComponent.createObject(test);
            test.window = win;
            win.visible = true;
            test.armCapture();
            return;
        }
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            test.fail(entry.errorString());
            return;
        }
        const inst = entry.createObject(test);
        test.window = inst.window;
        test.window.width = test.winW;
        test.window.height = test.winH;
        appReadyTimer.start();
    }

    function injectFixture() {
        if (test.catalogData) {
            MusicMix.backend.catalog = test.catalogData;
        }
        MusicStore.mixer = true;
        const amap = Fix.analysisMap();
        MusicMix.analysis.analysisMap = amap;
        MusicMix.analysis.analysisVersion++;

        // Signed-in session + sidebar playlists
        MusicStore.account = { signedIn: true, name: "Pedro" };
        MusicStore.playlists = Fix.playlistsSummary();

        const ord = Fix.orderedTracks();
        const cn = test.caseName;
        const mixOn = cn !== "playlist_off";
        const st = Fix.playlistState(test.catalogData, mixOn);
        const states = Object.assign({}, MusicMix.playlistStates);
        states["PL_codar"] = st;
        MusicMix.playlistStates = states;
        MusicMix.stateVersion++;

        // Player state: playing by default (matches prototype frames)
        if (ord.length > 0) {
            MusicPlayer.queue.clear();
            for (let i = 0; i < ord.length; i++) {
                MusicPlayer.queue.append(MusicPlayer.normalizeTrack(ord[i], "Mix"));
            }
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.state = "playing";
            MusicPlayer.durationMs = 176000;
            MusicPlayer.positionMs = 86000;
        }

        // Narrow/dock layout switches
        if (cn.startsWith("dock")) MusicStore.homeStyle = "dock";
        if (cn === "no_deps") {
            MusicMix.backend.available = false;
            MusicMix.backend.missingDependencies = ["scipy"];
        }

        // Mix-armed state for desk, player, narrow, and dock cases (matches prototype frames)
        if (cn === "desk" || cn === "player" || cn === "player_narrow" || cn === "dock") {
            MusicMix.playback.active = true;
            MusicMix.playback.activePlaylistId = "PL_codar";
            MusicMix.playback.nextMixStartMs = 141000;
            MusicMix.playback.nextMixDurationMs = 35000;
            MusicMix.playback.vuA = 0.78;
            MusicMix.playback.vuB = 0.0;
        }

        // Mixing state (*_mixing cases)
        if (cn.endsWith("_mixing")) {
            MusicMix.playback.active = true;
            MusicMix.playback.activePlaylistId = "PL_codar";
            MusicMix.playback.inTransition = true;
            MusicMix.playback.transitionProgress = cn === "desk_mixing" ? 0.42 : 0.43;
            MusicMix.playback.activeFromId = ord[0].videoId;
            MusicMix.playback.activeToId = ord[1].videoId;
            MusicMix.playback.activeTransitionPreset = "blend";
            MusicMix.playback.vuA = 0.72;
            MusicMix.playback.vuB = 0.68;
            if (cn === "desk_mixing") {
                MusicMix.playback.setLiveControl({ filter: -0.46, fxPad: "echo_34" });
            }
        }

        // Route to real screen per case
        if (cn === "liked") {
            const lmStates = Object.assign({}, MusicMix.playlistStates);
            lmStates["LM"] = Object.assign({}, st, { playlistId: "LM" });
            MusicMix.playlistStates = lmStates;
            MusicMix.stateVersion++;
            MusicNav.go("home", {});
            MusicNav.go("liked", {});
        } else if (cn.startsWith("np_")) {
            MusicNav.go("home", {});
            MusicStore.npStyle = Quickshell.env("MUSIC_NP_STYLE") || "relief";
            MusicMix.playback.active = true;
            MusicMix.playback.activePlaylistId = "PL_codar";
            MusicStore.nowPlayingOpen = true;
            if (cn === "np_mix" || cn === "np_mix_desk") {
                MusicMix.playback.inTransition = true;
                MusicMix.playback.transitionProgress = 0.46;
                MusicMix.playback.activeFromId = ord[0].videoId;
                MusicMix.playback.activeToId = ord[1].videoId;
                MusicMix.playback.activeTransitionPreset = "blend";
                MusicStore.nowPlayingTab = "";
                if (cn === "np_mix_desk") {
                    MusicMix.playback.setLiveControl({ filter: -0.46, fxPad: "echo_34" });
                    MusicMix.playback.npDeskOpen = true;
                }
            } else if (cn === "np_queue") {
                MusicMix.playback.inTransition = false;
                MusicStore.nowPlayingTab = "queue";
            } else if (cn === "np_lyrics") {
                MusicMix.playback.inTransition = false;
                MusicMix.setLyricsOffset(ord[0].videoId, 0.3);
                MusicPlayer.positionMs = 18500;
                MusicStore.nowPlayingTab = "lyrics";
            } else {
                MusicStore.nowPlayingTab = "";
                MusicMix.playback.npDeskOpen = cn === "np_solo_desk";
            }
        } else if (cn === "preferences") {
            MusicNav.go("preferences", { tab: "audio" });
        } else if (cn === "desk" || cn === "desk_mixing") {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            MusicMix.playback.djDeckOpen = true;
        } else if (cn === "organize" || cn === "reorder") {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            MusicMix.openReorderPreview("PL_codar", ord, ord[0].videoId);
        } else if (cn === "organize_frame") {
            const orig = Fix.origTracks();
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            MusicMix.openReorderPreview("PL_codar", orig, orig[0].videoId);
            MusicMix.reorderPreviewRequest = Object.assign({}, MusicMix.reorderPreviewRequest, {
                curTracks: orig.slice(),
                rawTracks: orig.slice(),
                anchorVideoId: orig[0].videoId
            });
            orgFrameTimer.ordIds = ord.map(t => t.videoId);
            orgFrameTimer.trs = st.transitions;
            orgFrameTimer.start();
        } else if (cn === "project" || cn === "project_rendering" || cn === "project_done" || cn === "project_error") {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            if (cn === "project_rendering") {
                MusicMix.files.exportActive = true;
                MusicMix.files.exportPercent = 42;
                MusicMix.files.exportStage = "rendering";
                MusicMix.files.exportError = "";
                MusicMix.files.lastExportPath = "";
            } else if (cn === "project_done") {
                MusicMix.files.exportActive = false;
                MusicMix.files.exportPercent = 100;
                MusicMix.files.exportStage = "done";
                MusicMix.files.exportError = "";
                MusicMix.files.lastExportPath = "/tmp/ii-djset-Para-codar.mp3";
            } else if (cn === "project_error") {
                MusicMix.files.exportActive = false;
                MusicMix.files.exportPercent = 0;
                MusicMix.files.exportStage = "error";
                MusicMix.files.exportError = Translation.tr("Could not export the set");
                MusicMix.files.lastExportPath = "";
            }
            MusicStore.openSheet("mixProject", { playlistId: "PL_codar", title: "Para codar", tracks: ord });
        } else if (cn === "analysing") {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            analysingHoldTimer.ord = ord;
            analysingHoldTimer.start();
        } else if (cn === "editor" || cn.startsWith("editor_")) {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
            const td = Fix.transitionData(test.catalogData, 0);
            const patches = test.catalogData?.patches || {};
            const mk = (preset, bars, outC, inC) => {
                const base = patches[preset] ? JSON.parse(JSON.stringify(patches[preset])) : JSON.parse(JSON.stringify(td.transition));
                return Object.assign({}, base, {
                    schema_version: 2,
                    from_track_id: td.transition.from_track_id,
                    to_track_id: td.transition.to_track_id,
                    fromVideoId: td.transition.fromVideoId,
                    toVideoId: td.transition.toVideoId,
                    preset_name: preset,
                    presetName: preset,
                    mode: preset === "no_mix" ? "bypass" : (preset === "no_transition" ? "none" : "custom"),
                    bypass: preset === "no_mix",
                    bars: bars,
                    out_start_sec: outC,
                    in_start_sec: inC,
                    outCueSec: outC,
                    inCueSec: inC
                });
            };
            let tr = mk("blend", 8, 148.0, 7.0);
            let tool = "waves";
            let eqBand = "low";
            let helpOpen = false;
            let expanded = false;
            let bpmDeck = "";
            if (cn === "editor_volume") { tr = mk("melt", 16, 148.0, 7.0); tool = "volume"; }
            else if (cn === "editor_eq") { tr = mk("club_overlap", 16, 148.0, 7.0); tool = "eq"; eqBand = "low"; }
            else if (cn === "editor_filter") { tr = mk("rise", 8, 148.0, 7.0); tool = "filter"; }
            else if (cn === "editor_fx") { tr = mk("drop_build", 8, 148.0, 7.0); tool = "fx"; }
            else if (cn === "editor_help") { tr = mk("rise", 8, 148.0, 7.0); tool = "volume"; helpOpen = true; }
            else if (cn === "editor_wide") { tr = mk("blend", 8, 148.0, 7.0); tool = "waves"; expanded = true; }
            else if (cn === "editor_bpm") { tr = mk("blend", 8, 148.0, 7.0); tool = "waves"; bpmDeck = "B"; }
            else if (cn === "editor_nomix") { tr = mk("no_mix", 0, 176.0, 0.0); tool = "waves"; }
            else if (cn === "editor_cut") { tr = mk("no_transition", 0, 174.8, 0.0); tool = "waves"; }
            MusicMix.openEditor("PL_codar", ord[0], ord[1]);
            MusicMix.editor.analysisA = td.analysisA;
            MusicMix.editor.analysisB = td.analysisB;
            MusicMix.editor.autoInfo = td.autoInfo;
            if (cn === "editor_loading") {
                MusicMix.editor.loading = true;
            } else if (cn === "editor_error") {
                MusicMix.editor.loading = false;
                MusicMix.editor.loadError = "Failed to decode audio stream";
            } else {
                MusicMix.editor.loading = false;
                MusicMix.editor.replaceDraft(tr, true, true);
            }
            test.applyEditorWavesIfOpen();
            Qt.callLater(() => {
                const edHost = test.findByType(test.window?.contentItem, "MusicMixEditor");
                const ed = edHost?.controller;
                if (!ed) return;
                ed.setTool(tool);
                ed.setEqBand(eqBand);
                ed.setHelpOpen(helpOpen);
                ed.setExpanded(expanded);
                if (bpmDeck !== "") ed.openBpmCard(bpmDeck);
            });
        } else if (cn === "playlist" || cn === "playlist_off" || cn === "transition" || cn === "bpm" || cn === "no_deps") {
            MusicNav.go("home", {});
            MusicNav.go("playlist", { id: "PL_codar", title: "Para codar" });
        }
    }

    // editor_waves.json: { a, b } are analyses as the engine gives them, with optional cues.
    function applyEditorWavesIfOpen() {
        const editor = MusicMix.editor, data = test.editorWaveData;
        if (!data?.a || !data.b || !editor.analysisA || !editor.analysisB) return;
        editor.analysisA = Object.assign({}, editor.analysisA, data.a);
        editor.analysisB = Object.assign({}, editor.analysisB, data.b);
        if (data.cues) editor.patch({ out_start_sec: data.cues[0], outCueSec: data.cues[0], in_start_sec: data.cues[1], inCueSec: data.cues[1] }, false, true);
    }

    function findByType(item, typeHint) {
        if (!item) return null;
        if (String(item).indexOf(typeHint) >= 0) return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const res = test.findByType(kids[i], typeHint);
            if (res) return res;
        }
        return null;
    }

    Timer {
        id: orgFrameTimer
        property var ordIds: []
        property var trs: []
        property int tries: 0
        interval: 80
        repeat: true
        onTriggered: {
            tries++;
            const org = test.findByType(test.window.contentItem, "MixOrganizePage");
            if (org) {
                org.goal = "smooth";
                org.fromCurrent = true;
                org.loading = false;
                org.errorText = "";
                org.plan = {
                    videoIds: orgFrameTimer.ordIds,
                    goal: "smooth",
                    analyzedCount: 10,
                    transitions: orgFrameTimer.trs,
                    stats: {
                        beforeCost: 120.0,
                        afterCost: 69.6,
                        costReductionPct: 42,
                        beforeAvgBpmJump: 12,
                        avgBpmJump: 6,
                        beforeHarmonicPairs: 2,
                        harmonicPairs: 5,
                        totalPairs: 9,
                        preservedCustomCount: 2,
                        goal: "rise"
                    }
                };
                if (tries >= 3) stop();
            } else if (tries > 20) {
                stop();
            }
        }
    }

    Timer {
        id: analysingHoldTimer
        property var ord: []
        interval: 280
        onTriggered: {
            const partial = Object.assign({}, MusicMix.analysis.analysisMap);
            for (let i = 6; i < ord.length; i++) delete partial[ord[i].videoId];
            MusicMix.analysis.analysisMap = partial;
            MusicMix.analysis.analysisVersion++;
            const prog = {};
            prog["PL_codar"] = { done: 6, total: 10, active: true };
            MusicMix.analysis.analysisProgress = prog;
            MusicMix.analysis.progressVersion++;
        }
    }

    Timer {
        id: appReadyTimer
        repeat: true
        interval: 120
        onTriggered: {
            if (!test.window || !MusicStore.preferencesReady) return;
            const status = MusicStore.homeStatus;
            if (status === "idle" || status === "loading") return;
            stop();
            test.injectFixture();
            test.armCapture();
        }
    }

    function armCapture() {
        if (test.stepsJson && test.stepsJson.trim().length > 0) {
            let parsed;
            try {
                parsed = JSON.parse(test.stepsJson);
            } catch (e) {
                test.fail("Invalid MUSIC_STEPS JSON: " + e);
                return;
            }
            if (!Array.isArray(parsed)) {
                test.fail("MUSIC_STEPS must be a JSON array");
                return;
            }
            test.stepsQueue = parsed.slice();
            stepTimer.interval = Math.max(120, Math.min(400, test.settleMs));
            stepTimer.pendingFn = () => test.runNextStep();
            stepTimer.start();
            return;
        }
        captureTimer.interval = test.settleMs;
        captureTimer.start();
    }

    Timer {
        id: captureTimer
        onTriggered: test.captureAndDump(test.shotPath, true)
    }

    Timer {
        id: stepTimer
        property var pendingFn: null
        onTriggered: if (pendingFn) { const f = pendingFn; pendingFn = null; f(); }
    }

    Timer {
        id: filmTimer
        repeat: true
        onTriggered: {
            if (!test.activeFilm) { stop(); return; }
            const elapsed = Date.now() - test.filmStartMs;
            if (elapsed > test.activeFilm.ms || test.filmIndex >= 20) {
                test.finishFilm();
                return;
            }
            const idx = test.filmIndex++;
            const path = test.shotDir + "/_film_" + test.activeFilm.name + "_" + String(idx).padStart(3, "0") + ".png";
            test.activeFilm.frames.push({ t: Math.round(elapsed), path: path });
            const rootItem = test.window.contentItem.children[0] || test.window.contentItem;
            rootItem.grabToImage(result => result.saveToFile(path));
        }
    }

    function finishFilm() {
        filmTimer.stop();
        if (!test.activeFilm) return;
        const meta = test.activeFilm;
        test.activeFilm = null;
        filmMetaWriter.path = test.shotDir + "/_film_" + meta.name + ".json";
        filmMetaWriter.setText(JSON.stringify(meta));
    }

    function parseMods(modStr) {
        let m = Qt.NoModifier;
        if (!modStr) return m;
        const s = String(modStr).toLowerCase();
        if (s.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
        if (s.indexOf("ctrl") >= 0 || s.indexOf("control") >= 0) m |= Qt.ControlModifier;
        if (s.indexOf("alt") >= 0) m |= Qt.AltModifier;
        if (s.indexOf("meta") >= 0) m |= Qt.MetaModifier;
        return m;
    }

    function parseKey(k) {
        const map = {
            "Escape": Qt.Key_Escape, "Enter": Qt.Key_Return, "Return": Qt.Key_Return,
            "Space": Qt.Key_Space, "Tab": Qt.Key_Tab, "Backspace": Qt.Key_Backspace,
            "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Up": Qt.Key_Up, "Down": Qt.Key_Down,
            "Home": Qt.Key_Home, "End": Qt.Key_End, "Delete": Qt.Key_Delete
        };
        if (map[k] !== undefined) return map[k];
        if (String(k).length === 1) return String(k).toUpperCase().charCodeAt(0);
        return -1;
    }

    function findTarget(target) {
        if (Array.isArray(target) && target.length >= 2) {
            return Qt.point(Number(target[0]), Number(target[1]));
        }
        const key = String(target || "");
        const rootItem = test.window.contentItem;
        let found = null;
        const walk = it => {
            if (!it || found || !it.visible || it.opacity <= 0.01 || it.width <= 0 || it.height <= 0) return;
            if (it.objectName === key) { found = it; return; }
            if (it.Accessible && it.Accessible.name === key) { found = it; return; }
            if (typeof it.text === "string" && it.text === key) { found = it; return; }
            const kids = it.children || [];
            for (let i = 0; i < kids.length; i++) walk(kids[i]);
        };
        walk(rootItem);
        if (!found) {
            test.fail("MISSING TARGET: " + key);
            return null;
        }
        const p = found.mapToItem(rootItem, found.width / 2, found.height / 2);
        return Qt.point(p.x, p.y);
    }

    function runDragSteps(x1, y1, x2, y2, ms, mods, hold) {
        const steps = Math.max(4, Math.round(ms / 25));
        const dt = Math.max(10, Math.round(ms / steps));
        let i = 0;
        test.dragMods = mods;
        test.dragPos = Qt.point(x1, y1);
        test.dragHeld = true;
        ev.mousePress(test.window.contentItem, x1, y1, Qt.LeftButton, mods, 0);
        const tick = () => {
            i++;
            const u = Math.min(1, i / steps);
            const cx = x1 + (x2 - x1) * u;
            const cy = y1 + (y2 - y1) * u;
            test.dragPos = Qt.point(cx, cy);
            ev.mouseMove(test.window.contentItem, cx, cy, 0, Qt.LeftButton, mods);
            if (i < steps) {
                stepTimer.interval = dt;
                stepTimer.pendingFn = tick;
                stepTimer.start();
            } else {
                if (!hold) {
                    ev.mouseRelease(test.window.contentItem, x2, y2, Qt.LeftButton, mods, 0);
                    test.dragHeld = false;
                }
                stepTimer.interval = 40;
                stepTimer.pendingFn = () => test.runNextStep();
                stepTimer.start();
            }
        };
        stepTimer.interval = dt;
        stepTimer.pendingFn = tick;
        stepTimer.start();
    }

    function runNextStep() {
        if (test.failed) return;
        if (!test.stepsQueue.length) {
            if (test.activeFilm) test.finishFilm();
            test.captureAndDump(test.shotPath, true);
            return;
        }
        const st = test.stepsQueue.shift();
        if (st.wait !== undefined) {
            stepTimer.interval = Number(st.wait);
            stepTimer.pendingFn = () => test.runNextStep();
            stepTimer.start();
            return;
        }
        if (st.film !== undefined) {
            const fps = Math.max(1, Math.min(60, Number(st.fps || 30)));
            const ms = Math.max(50, Number(st.ms || 600));
            test.activeFilm = { name: String(st.film), ms: ms, fps: fps, crop: st.crop || null, frames: [] };
            test.filmStartMs = Date.now();
            test.filmIndex = 0;
            filmTimer.interval = Math.max(16, Math.round(1000 / fps));
            filmTimer.start();
            Qt.callLater(() => test.runNextStep());
            return;
        }
        if (st.js !== undefined) {
            try {
                const fn = new Function("MusicMix", "MusicStore", "MusicPlayer", "MusicNav", "window", "LyricsService", st.js);
                fn(MusicMix, MusicStore, MusicPlayer, MusicNav, test.window, LyricsService);
            } catch (e) {
                test.fail("Step js error: " + e);
                return;
            }
            Qt.callLater(() => test.runNextStep());
            return;
        }
        if (st.shot !== undefined) {
            const p = test.shotDir ? (test.shotDir + "/" + st.shot + ".png") : test.shotPath;
            test.captureAndDump(p, false);
            stepTimer.interval = 80;
            stepTimer.pendingFn = () => test.runNextStep();
            stepTimer.start();
            return;
        }
        if (st.click !== undefined) {
            const pt = test.findTarget(st.click); if (!pt) return;
            const mods = test.parseMods(st.mod);
            ev.mouseClick(test.window.contentItem, pt.x, pt.y, Qt.LeftButton, mods, 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.rclick !== undefined) {
            const pt = test.findTarget(st.rclick); if (!pt) return;
            const mods = test.parseMods(st.mod);
            ev.mouseClick(test.window.contentItem, pt.x, pt.y, Qt.RightButton, mods, 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.dblclick !== undefined) {
            const pt = test.findTarget(st.dblclick); if (!pt) return;
            const mods = test.parseMods(st.mod);
            ev.mouseDoubleClickSequence(test.window.contentItem, pt.x, pt.y, Qt.LeftButton, mods, 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.hover !== undefined) {
            const pt = test.findTarget(st.hover); if (!pt) return;
            ev.mouseMove(test.window.contentItem, pt.x, pt.y, 0, Qt.NoButton, test.parseMods(st.mod));
            stepTimer.interval = 80; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.drag !== undefined) {
            if (!Array.isArray(st.drag) || st.drag.length < 4) { test.fail("drag needs [x1,y1,x2,y2]"); return; }
            test.runDragSteps(Number(st.drag[0]), Number(st.drag[1]), Number(st.drag[2]), Number(st.drag[3]),
                Number(st.ms || 300), test.parseMods(st.mod), Boolean(st.hold));
            return;
        }
        if (st.release !== undefined) {
            if (test.dragHeld) {
                ev.mouseRelease(test.window.contentItem, test.dragPos.x, test.dragPos.y, Qt.LeftButton, test.dragMods, 0);
                test.dragHeld = false;
            }
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.wheel !== undefined) {
            if (!Array.isArray(st.wheel) || st.wheel.length < 4) { test.fail("wheel needs [x,y,dx,dy]"); return; }
            ev.mouseWheel(test.window.contentItem, Number(st.wheel[0]), Number(st.wheel[1]),
                Qt.NoButton, test.parseMods(st.mod), Number(st.wheel[2]), Number(st.wheel[3]), 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.key !== undefined) {
            const code = test.parseKey(st.key);
            if (code < 0) { test.fail("Unknown key: " + st.key); return; }
            ev.keyClick(code, test.parseMods(st.mod), 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        if (st.type !== undefined) {
            const txt = String(st.type);
            for (let i = 0; i < txt.length; i++) ev.keyClick(txt.charAt(i), Qt.NoModifier, 0);
            stepTimer.interval = 60; stepTimer.pendingFn = () => test.runNextStep(); stepTimer.start();
            return;
        }
        test.fail("UNKNOWN STEP: " + JSON.stringify(st));
    }

    function dumpGeometry(rootItem) {
        const out = [];
        const walk = (it, inLayer) => {
            if (!it || it.opacity <= 0.01 || it.width <= 0 || it.height <= 0) return;
            const isLayer = Boolean(it.layer && it.layer.enabled);
            if (!inLayer && !it.visible && !isLayer) return;
            const pos = it.mapToItem(rootItem, 0, 0);
            const r = [Math.round(pos.x), Math.round(pos.y), Math.round(it.width), Math.round(it.height)];
            const rec = { r: r };
            if (it.text !== undefined && typeof it.text === "string" && it.text.length > 0) {
                rec.t = it.text;
                rec.tr = r;
                if (it.font) {
                    rec.fs = Math.round(it.font.pixelSize) + "px";
                    rec.fw = it.font.weight;
                }
                if (it.color !== undefined) rec.c = String(it.color);
                out.push(rec);
            } else if (it.color !== undefined && String(it.color) !== "#00000000" && String(it.color) !== "transparent") {
                rec.bg = String(it.color);
                if (it.radius !== undefined) rec.rad = Math.round(it.radius) + "px";
                out.push(rec);
            }
            const kids = it.children || [];
            const nextLayer = inLayer || isLayer;
            for (let i = 0; i < kids.length; i++) walk(kids[i], nextLayer);
        };
        walk(rootItem, false);
        return out;
    }

    function captureAndDump(path, quitAfter) {
        if (!test.window || !test.window.contentItem) {
            if (quitAfter) Qt.quit();
            return;
        }
        const rootItem = test.window.contentItem.children[0] || test.window.contentItem;
        if (quitAfter && test.dumpPath) {
            const data = test.dumpGeometry(rootItem);
            dumpWriter.setText(JSON.stringify(data, null, 2));
        }
        if (!path) {
            if (quitAfter) Qt.quit();
            return;
        }
        rootItem.grabToImage(result => {
            result.saveToFile(path);
            console.info("shot saved", path);
            if (quitAfter) Qt.quit();
        });
    }

    // ── Shared Parts Gallery (`parts` case) ──────────────────────────────────
    Component {
        id: galleryComponent
        Window {
            id: gWin
            width: test.winW
            height: test.winH
            color: MusicStyle.colBackground
            title: "Mix Parts Gallery"

            Item {
                id: gRoot
                anchors.fill: parent

                Rectangle {
                    anchors.fill: parent
                    color: MusicStyle.colBackground
                }

                Flickable {
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: col.implicitHeight + 48
                    clip: true

                    ColumnLayout {
                        id: col
                        x: 24
                        y: 24
                        width: Math.max(320, gRoot.width - 48)
                        spacing: 20

                        RowLayout {
                            Layout.fillWidth: true
                            MusicText {
                                text: "Luz de Neon"
                                font.pixelSize: 15
                                font.weight: 600
                                color: MusicStyle.colOnSurface
                            }
                            MusicText {
                                text: "Música"
                                font.pixelSize: 30
                                font.weight: 650
                                color: MusicStyle.colOnSurface
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: themeTag.implicitWidth + 20
                                implicitHeight: 28
                                radius: 14
                                color: MusicStyle.colSecondaryContainer
                                MusicText {
                                    id: themeTag
                                    anchors.centerIn: parent
                                    text: Quickshell.env("MUSIC_THEME") || "P0b Gallery"
                                    font.pixelSize: 12
                                    font.weight: 700
                                    color: MusicStyle.colOnSecondaryContainer
                                }
                            }
                        }

                        // 1. MixSeam states & sizes (all rounded corners via SDF shader)
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: seamCol.implicitHeight + 28
                            radius: MusicStyle.radiusLarge
                            color: MusicStyle.colLayer1

                            ColumnLayout {
                                id: seamCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                MusicText { text: "MixSeam (mix, cut, nomix, pending, live progress)"; font.pixelSize: 14; font.weight: 700; color: MusicStyle.colOnSurface }

                                RowLayout {
                                    id: seamRow
                                    objectName: "seamRow"
                                    spacing: 12
                                    MixSeam { objectName: "seam_mix8"; width: MusicStyle.mixSeamRowW; height: MusicStyle.mixSeamRowH; kind: "mix"; bars: 8 }
                                    MixSeam { objectName: "seam_prog"; width: MusicStyle.mixSeamRowW; height: MusicStyle.mixSeamRowH; kind: "mix"; bars: 16; progress: 0.42 }
                                    MixSeam { objectName: "seam_bar"; width: MusicStyle.mixSeamBarW; height: MusicStyle.mixSeamBarH; kind: "mix"; bars: 4 }
                                    MixSeam { objectName: "seam_cut"; width: MusicStyle.mixSeamRowW; height: MusicStyle.mixSeamRowH; kind: "cut"; bars: 0 }
                                    MixSeam { objectName: "seam_nomix"; width: MusicStyle.mixSeamRowW; height: MusicStyle.mixSeamRowH; kind: "nomix"; bars: 0 }
                                    MixSeam { objectName: "seam_pending"; width: MusicStyle.mixSeamRowW; height: MusicStyle.mixSeamRowH; kind: "pending" }
                                    MixSeam { objectName: "seam_chip"; width: MusicStyle.mixSeamChipW; height: MusicStyle.mixSeamChipH; kind: "mix"; bars: 2 }
                                }

                                MixSeam {
                                    Layout.preferredWidth: Math.min(MusicStyle.mixSeamHeroW, parent.width)
                                    Layout.preferredHeight: MusicStyle.mixSeamHeroH
                                    kind: "mix"
                                    bars: 16
                                    progress: 0.55
                                    cornerRadius: MusicStyle.radiusNormal
                                }
                            }
                        }

                        // 2. MixSplit idle (straight) vs mixing (wavy)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16

                            MixSplit {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 140
                                progress: -1
                                idlePosition: 0.56
                                running: false
                                cornerRadius: MusicStyle.radiusLarge
                                deckAContent: Item {
                                    anchors.fill: parent
                                    Column {
                                        x: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        MusicText { text: "Clara Ventura"; font.pixelSize: 13; font.weight: 650; color: MusicStyle.colOnPrimaryContainer }
                                        MusicText { text: "Luz de Neon"; font.pixelSize: 36; axes: MusicStyle.axesMixDeck; color: MusicStyle.colOnPrimaryContainer }
                                    }
                                }
                                deckBContent: Item {
                                    anchors.fill: parent
                                    Column {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        MusicText { anchors.right: parent.right; text: "Ruído Branco"; font.pixelSize: 13; font.weight: 650; color: MusicStyle.colOnTertiaryContainer }
                                        MusicText { anchors.right: parent.right; text: "Estática"; font.pixelSize: 36; axes: MusicStyle.axesMixDeck; color: MusicStyle.colOnTertiaryContainer }
                                    }
                                }
                            }

                            MixSplit {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 140
                                progress: 0.42
                                running: false
                                cornerRadius: MusicStyle.radiusLarge
                                deckAContent: Item {
                                    anchors.fill: parent
                                    Column {
                                        x: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        MusicText { text: "Clara Ventura"; font.pixelSize: 13; font.weight: 650; color: MusicStyle.colOnPrimaryContainer }
                                        MusicText { text: "Luz de Neon"; font.pixelSize: 36; axes: MusicStyle.axesMixDeck; color: MusicStyle.colOnPrimaryContainer }
                                    }
                                }
                                deckBContent: Item {
                                    anchors.fill: parent
                                    Column {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 20
                                        anchors.verticalCenter: parent.verticalCenter
                                        MusicText { anchors.right: parent.right; text: "Ruído Branco"; font.pixelSize: 13; font.weight: 650; color: MusicStyle.colOnTertiaryContainer }
                                        MusicText { anchors.right: parent.right; text: "Estática"; font.pixelSize: 36; axes: MusicStyle.axesMixDeck; color: MusicStyle.colOnTertiaryContainer }
                                    }
                                }
                            }
                        }

                        // 3. Controls row
                        GridLayout {
                            Layout.fillWidth: true
                            columns: gWin.width < 900 ? 1 : 2
                            columnSpacing: 16
                            rowSpacing: 16

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: ctrlCol.implicitHeight + 28
                                radius: MusicStyle.radiusLarge
                                color: MusicStyle.colLayer1
                                clip: true

                                ColumnLayout {
                                    id: ctrlCol
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 14

                                    MixSegment {
                                        id: segDemo
                                        controlHeight: 40
                                        selectedId: "eq"
                                        items: [
                                            { id: "vol", label: "Volume", symbol: "graphic_eq" },
                                            { id: "eq", label: "EQ", symbol: "equalizer" },
                                            { id: "flt", label: "Filter", symbol: "tune" },
                                            { id: "fx", label: "FX", symbol: "auto_awesome" }
                                        ]
                                        onPicked: id => segDemo.selectedId = id
                                    }

                                    RowLayout {
                                        spacing: 16
                                        MixStepper {
                                            id: stepDemo
                                            property int barsVal: 8
                                            valueText: barsVal + " bars"
                                            minValueWidth: 68
                                            onDecremented: barsVal = Math.max(1, barsVal / 2)
                                            onIncremented: barsVal = Math.min(32, barsVal * 2)
                                        }
                                        MixSwitch { id: swOff; checked: false; onToggled: c => checked = c }
                                        MixSwitch { id: swOn; checked: true; onToggled: c => checked = c }
                                        RippleButton {
                                            id: popBtn
                                            implicitWidth: popLbl.implicitWidth + 24
                                            implicitHeight: 36
                                            buttonRadius: 18
                                            colBackground: MusicStyle.colSecondaryContainer
                                            onClicked: popDemo.opened = !popDemo.opened
                                            contentItem: MusicText {
                                                id: popLbl
                                                anchors.centerIn: parent
                                                text: "Open popover"
                                                font.pixelSize: 12
                                                font.weight: 700
                                                color: MusicStyle.colOnSecondaryContainer
                                            }
                                        }
                                    }

                                    MixWave {
                                        Layout.fillWidth: true
                                        value: 0.52
                                        running: false
                                    }

                                    MixScope {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Applies to this song across the whole app")
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: bpmCardDemo.implicitHeight + 28
                                radius: MusicStyle.radiusLarge
                                color: MusicStyle.colLayer1

                                MixBpmCard {
                                    id: bpmCardDemo
                                    anchors.centerIn: parent
                                    width: Math.min(MusicStyle.mixBpmCardWidth, parent.width - 28)
                                    track: Fix.orderedTracks()[0]
                                    bpm: 124
                                    camelot: "8A"
                                    liveCommit: false
                                }
                            }
                        }
                    }
                }

                MixPopover {
                    id: popDemo
                    opened: false
                    anchorItem: popBtn
                    onClosed: opened = false
                    MusicText { text: "MixPopover anchored card"; font.pixelSize: 14; font.weight: 700; color: MusicStyle.colOnSurface }
                    MixScope { text: "Flips upward automatically when near bottom" }
                }
            }
        }
    }

    // ── Real Catalog Presets Gallery (`seams` case) ──────────────────────────
    function presetSeamSpec(name) {
        const cat = test.catalogData || {};
        const patches = cat.patches || {};
        const vols = cat.volume_subpresets || {};
        const p = patches[name] || {};
        if (name === "no_mix") return { name: name, kind: "nomix", bars: 0, interp: "step", volA: [[0,1],[1,1]], volB: [[0,0],[1,0]] };
        if (name === "no_transition") return { name: name, kind: "cut", bars: 0, interp: "step", volA: [[0,1],[1,1]], volB: [[0,0],[1,0]] };
        const vp = p.volume_preset || "smooth_crossfade";
        const sub = vols[vp] || {};
        const curves = p.curves || {};
        const va = curves.vol_a || sub.vol_a || [[0, 1], [0.5, 0.707], [1, 0]];
        const vb = curves.vol_b || sub.vol_b || [[0, 0], [0.5, 0.707], [1, 1]];
        const interp = curves.vol_interp || sub.interp || "smooth";
        return {
            name: name,
            kind: "mix",
            bars: Number(p.bars || 8),
            interp: String(interp),
            volA: va,
            volB: vb
        };
    }

    readonly property var catalogPresetNames: {
        const cat = test.catalogData || {};
        const p = cat.patches || {};
        const keys = Object.keys(p);
        return keys.length ? keys : ["blend", "echo_out", "melt", "club_overlap", "no_transition", "surge", "no_mix", "rise", "wave"];
    }

    Component {
        id: seamsComponent
        Window {
            id: sWin
            width: test.winW
            height: test.winH
            color: MusicStyle.colBackground
            title: "MixSeam Catalog Gallery"

            Rectangle {
                anchors.fill: parent
                color: MusicStyle.colBackground

                Flickable {
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: sCol.implicitHeight + 40
                    clip: true

                    ColumnLayout {
                        id: sCol
                        x: 20
                        y: 20
                        width: Math.max(320, sWin.width - 40)
                        spacing: 10

                        MusicText {
                            text: "MixSeam — real catalog presets (41-sample SDF shader)"
                            font.pixelSize: 20
                            font.weight: 700
                            color: MusicStyle.colOnSurface
                        }

                        Repeater {
                            model: test.catalogPresetNames
                            delegate: RowLayout {
                                required property string modelData
                                readonly property var spec: test.presetSeamSpec(modelData)
                                Layout.fillWidth: true
                                spacing: 14

                                MusicText {
                                    Layout.preferredWidth: 130
                                    text: spec.name + " (" + spec.bars + "b)"
                                    font.pixelSize: 12
                                    font.weight: 600
                                    color: MusicStyle.colOnSurface
                                }

                                MixSeam {
                                    Layout.preferredWidth: 72
                                    Layout.preferredHeight: 28
                                    kind: spec.kind
                                    bars: spec.bars
                                    volA: spec.volA
                                    volB: spec.volB
                                    interp: spec.interp
                                    cornerRadius: 8
                                }

                                MixSeam {
                                    Layout.preferredWidth: 56
                                    Layout.preferredHeight: 32
                                    kind: spec.kind
                                    bars: spec.bars
                                    volA: spec.volA
                                    volB: spec.volB
                                    interp: spec.interp
                                    cornerRadius: 8
                                }

                                MixSeam {
                                    Layout.preferredWidth: 348
                                    Layout.preferredHeight: 76
                                    kind: spec.kind
                                    bars: spec.bars
                                    volA: spec.volA
                                    volB: spec.volB
                                    interp: spec.interp
                                    cornerRadius: 14
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
