//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Offline integration test for ii Music:
// - Real MusicShell with NP cover style and local static colored covers (no downloads)
// - MusicStyle.dynamic becomes non-null in cover style, tracks cover switches,
//   and returns to null (normal shell palette) in classic style
// - Rapid open/close/reopen toggling of MusicNowPlaying (progress & focus)
// - Immediate completion when reduced motion is active (MusicStyle.animate === false)
// Uses MUSIC_FAKE=empty and synthetic data only. No IPC, screenshots, or accounts.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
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

    property bool done: false
    property bool failed: false
    property int phase: 0
    property int pollCount: 0
    property color coverAPrimary: "transparent"
    property color coverABg: "transparent"
    property color classicPrimary: "transparent"
    property int toggleStep: 0
    property var watchedNp: null
    property bool coverBackdropWatch: false
    property string coverBackdropDir: ""
    property bool sawCoverOpenMid: false
    property bool sawCoverCloseMid: false
    property string coverBackdropViolation: ""

    readonly property string coverA: Quickshell.env("MUSIC_COVER_A") || ""
    readonly property string coverB: Quickshell.env("MUSIC_COVER_B") || ""
    readonly property string runMode: Quickshell.env("COVER_MOTION_MODE") || "normal"
    readonly property bool expectMatugen: Quickshell.env("EXPECT_MATUGEN") === "1"
    readonly property string expectScheme: Quickshell.env("EXPECT_SCHEME") || ""
    readonly property string expectSeedA: (Quickshell.env("EXPECT_SEED_A") || "").toLowerCase()
    readonly property string expectSeedB: (Quickshell.env("EXPECT_SEED_B") || "").toLowerCase()
    readonly property string expectPrimaryADark: (Quickshell.env("EXPECT_PRIMARY_A_DARK") || "").toLowerCase()
    readonly property string expectPrimaryALight: (Quickshell.env("EXPECT_PRIMARY_A_LIGHT") || "").toLowerCase()
    readonly property string expectPrimaryBDark: (Quickshell.env("EXPECT_PRIMARY_B_DARK") || "").toLowerCase()
    readonly property string expectPrimaryBLight: (Quickshell.env("EXPECT_PRIMARY_B_LIGHT") || "").toLowerCase()

    readonly property var syntheticSourcesOnline: ({
        folders: [
            { path: "/music/cover-test", count: 2, offline: false }
        ],
        servers: [],
        settings: {
            watch: true,
            lyrics: false,
            covers: false,
            skipShort: true,
            quality: "original",
            report: false
        },
        scanning: false
    })

    readonly property var syntheticLocalCatalog: ({
        tracks: [
            {
                videoId: "local:cm-1",
                title: "Crimson Pulse",
                artist: "Test Artist",
                album: "Palette Suite",
                durationSeconds: 180,
                thumbnail: win.coverA,
                coverUrl: win.coverA,
                folder: "/music/cover-test",
                filename: "01_crimson.flac",
                format: "flac"
            },
            {
                videoId: "local:cm-2",
                title: "Cobalt Wave",
                artist: "Test Artist",
                album: "Palette Suite",
                durationSeconds: 200,
                thumbnail: win.coverB,
                coverUrl: win.coverB,
                folder: "/music/cover-test",
                filename: "02_cobalt.flac",
                format: "flac"
            }
        ]
    })

    MusicShell {
        id: shell
        anchors.fill: parent
    }

    function pass(name) {
        console.log("PASS " + name);
    }

    function fail(msg) {
        if (win.failed) return;
        win.failed = true;
        win.done = true;
        console.log("FAIL " + msg);
        Qt.exit(1);
    }

    function colorDist(a, b) {
        const dr = a.r - b.r;
        const dg = a.g - b.g;
        const db = a.b - b.b;
        return Math.sqrt(dr * dr + dg * dg + db * db);
    }

    function colorsEqual(a, b) {
        return colorDist(a, b) < 0.01;
    }

    function colorToHex(c) {
        const ch = v => Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).padStart(2, "0");
        return "#" + ch(c.r) + ch(c.g) + ch(c.b);
    }

    function findCoverPalette() {
        const kids = shell.children;
        for (let i = 0; i < kids.length; i++) {
            const it = kids[i];
            if (it && "activePaletteKey" in it && "generatedPalette" in it && "paletteScheme" in it)
                return it;
        }
        return null;
    }

    function expectedPrimaryHex(isB, dark) {
        if (isB)
            return dark ? win.expectPrimaryBDark : win.expectPrimaryBLight;
        return dark ? win.expectPrimaryADark : win.expectPrimaryALight;
    }

    // Returns "wait", "ok", or fails the test immediately on mismatch.
    function checkMatugenApplied(label, seedHex, isB) {
        const npPal = findCoverPalette();
        if (!npPal) {
            win.fail(label + " NowPlayingPalette not found in MusicShell.children");
            return "fail";
        }
        if (npPal.paletteScheme !== win.expectScheme) {
            // Config.json may still be loading in the first couple ticks.
            if (win.pollCount > 240)
                win.fail(label + " paletteScheme mismatch expected=" + win.expectScheme + " got=" + npPal.paletteScheme + " raw=" + npPal.rawShellScheme);
            return "wait";
        }
        const expectedKey = seedHex + "|" + win.expectScheme;
        if (npPal.activePaletteKey !== expectedKey || !npPal.generatedPalette) {
            if (win.pollCount > 240)
                win.fail(label + " timed out waiting for Matugen activePaletteKey=" + expectedKey + " got=" + npPal.activePaletteKey + " hasGen=" + !!npPal.generatedPalette + " inflight=" + npPal.inflightKey + " helper=" + npPal.helperScript);
            return "wait";
        }
        const mode = npPal.dark ? "dark" : "light";
        const expectedHex = win.expectedPrimaryHex(isB, npPal.dark);
        if (!expectedHex) {
            win.fail(label + " missing expected primary hex for mode=" + mode);
            return "fail";
        }
        const roles = npPal.generatedPalette[mode];
        if (!roles || typeof roles.primary !== "string") {
            win.fail(label + " generatedPalette missing " + mode + ".primary");
            return "fail";
        }
        const genPrimary = roles.primary.toLowerCase();
        if (genPrimary !== expectedHex) {
            win.fail(label + " generatedPalette." + mode + ".primary mismatch expected=" + expectedHex + " got=" + genPrimary);
            return "fail";
        }
        const dynPrimary = win.colorToHex(MusicStyle.dynamic.m3primary);
        if (dynPrimary !== expectedHex) {
            win.fail(label + " MusicStyle.dynamic.m3primary mismatch expected=" + expectedHex + " got=" + dynPrimary);
            return "fail";
        }
        const stylePrimary = win.colorToHex(MusicStyle.colPrimary);
        if (stylePrimary !== expectedHex) {
            win.fail(label + " MusicStyle.colPrimary mismatch expected=" + expectedHex + " got=" + stylePrimary);
            return "fail";
        }
        return "ok";
    }

    function findNowPlayingItem() {
        const kids = shell.children;
        for (let i = 0; i < kids.length; i++) {
            const it = kids[i];
            if (it && "sourceComponent" in it && "item" in it && it.z === 15) {
                if (it.status === Loader.Error)
                    return { error: "MusicNowPlaying Loader.Error" };
                return it.item ? { item: it.item } : { item: null };
            }
        }
        return { error: "npLoader not found" };
    }

    function requireNowPlaying(label) {
        const res = findNowPlayingItem();
        if (res.error) {
            fail(label + " " + res.error);
            return null;
        }
        if (!res.item) {
            fail(label + " MusicNowPlaying item is null");
            return null;
        }
        return res.item;
    }

    function findItem(rootItem, predicate) {
        if (!rootItem) return null;
        if (predicate(rootItem)) return rootItem;
        const kids = rootItem.children;
        if (!kids) return null;
        for (let i = 0; i < kids.length; i++) {
            const found = findItem(kids[i], predicate);
            if (found) return found;
        }
        return null;
    }

    function findPlayerBar() {
        return findItem(shell, it =>
            "baseTransportWidth" in it && "seekWidth" in it && "showVolume" in it
        );
    }

    function findWavySeekBar(playerBar) {
        return findItem(playerBar, it =>
            "showHandle" in it && "scrubRatio" in it && "wavelength" in it && !it.flat
        );
    }

    function sampleCoverBackdrop() {
        if (!win.coverBackdropWatch || !win.watchedNp || !win.watchedNp.coverStyle)
            return;
        if (win.coverBackdropViolation !== "")
            return;
        const p = win.watchedNp.progress;
        const bp = win.watchedNp.headerBackdropProgress;
        if (p > 0.001 && p < 0.999) {
            if (win.coverBackdropDir === "expand")
                win.sawCoverOpenMid = true;
            else if (win.coverBackdropDir === "close")
                win.sawCoverCloseMid = true;
        }
        if (p < 1 && bp > 0.001) {
            win.coverBackdropViolation = win.coverBackdropDir
                + " progress=" + p.toFixed(4)
                + " headerBackdropProgress=" + bp.toFixed(4);
        }
    }

    function hasFocusInside(item) {
        const active = win.activeFocusItem;
        let cur = active;
        while (cur) {
            if (cur === item) return true;
            cur = cur.parent;
        }
        return false;
    }

    function nextPhase(p) {
        win.phase = p;
        win.pollCount = 0;
    }

    Connections {
        target: win.watchedNp
        function onProgressChanged() { win.sampleCoverBackdrop(); }
        function onHeaderBackdropProgressChanged() { win.sampleCoverBackdrop(); }
    }

    Timer {
        id: driver
        interval: 25
        repeat: true
        running: true
        onTriggered: {
            if (win.done) {
                stop();
                return;
            }
            win.tick();
        }
    }

    function tick() {
        win.pollCount++;
        switch (win.phase) {
        // Phase 0: Seed local tracks (with local static colored covers) in classic mode.
        case 0: {
            if (!win.coverA || !win.coverB) {
                win.fail("setup missing MUSIC_COVER_A/MUSIC_COVER_B");
                return;
            }
            MusicStore.npStyle = "classic";
            MusicStore.homeStyle = "rail";
            MusicStore.nowPlayingOpen = false;
            MusicSources.applySources(win.syntheticSourcesOnline);
            MusicSources.select("local", true);
            MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
            MusicPlayer.playCollection(MusicSources.tracks, 0, "Local", "album", "local:album:Palette Suite");
            MusicPlayer.state = "playing";
            if (!MusicPlayer.hasTrack || MusicPlayer.queue.count !== 2) {
                win.fail("setup invalid queue count=" + MusicPlayer.queue.count);
                return;
            }
            if (MusicPlayer.current?.coverUrl !== win.coverA) {
                win.fail("setup unexpected coverUrl=" + (MusicPlayer.current?.coverUrl || ""));
                return;
            }
            if (win.runMode === "reduced") {
                win.nextPhase(7);
                return;
            }
            if (win.runMode === "scheme") {
                MusicStore.npStyle = "cover";
                win.nextPhase(10);
                return;
            }
            win.classicPrimary = Appearance.colors.colPrimary;
            win.nextPhase(1);
            return;
        }

        // Phase 1: Confirm classic starts with MusicStyle.dynamic === null and normal palette.
        case 1: {
            if (MusicStyle.dynamic !== null) {
                win.fail("classic_initial_null expected dynamic=null");
                return;
            }
            if (!win.colorsEqual(MusicStyle.colPrimary, Appearance.colors.colPrimary)) {
                win.fail("classic_initial_null colPrimary mismatch");
                return;
            }
            win.pass("classic_initial_null");
            const bar = win.findPlayerBar();
            if (!bar) {
                win.fail("player_bar_wavy_seek_show_handle MusicPlayerBar not found");
                return;
            }
            const seek = win.findWavySeekBar(bar);
            if (!seek) {
                win.fail("player_bar_wavy_seek_show_handle wavy MusicSeekBar not found");
                return;
            }
            if (!seek.showHandle) {
                win.fail("player_bar_wavy_seek_show_handle expected showHandle=true got=" + seek.showHandle);
                return;
            }
            win.pass("player_bar_wavy_seek_show_handle");
            MusicStore.npStyle = "cover";
            win.nextPhase(2);
            return;
        }

        // Phase 2: Wait for MusicStyle.dynamic to populate from local cover A.
        case 2: {
            if (MusicStyle.dynamic === null) {
                if (win.pollCount > 240)
                    win.fail("cover_a_dynamic_set timed out waiting for MusicStyle.dynamic");
                return;
            }
            const dp = MusicStyle.dynamic.m3primary;
            const db = MusicStyle.dynamic.m3background;
            if (!dp || !db || dp.a <= 0 || db.a <= 0) {
                win.fail("cover_a_dynamic_set invalid dynamic colors");
                return;
            }
            if (!win.colorsEqual(MusicStyle.colPrimary, dp)) {
                win.fail("cover_a_dynamic_set colPrimary did not follow dynamic.m3primary");
                return;
            }
            if (win.expectMatugen) {
                const st = win.checkMatugenApplied("cover_a_matugen_applied", win.expectSeedA, false);
                if (st !== "ok") return;
                win.pass("cover_a_matugen_applied");
            }
            win.coverAPrimary = dp;
            win.coverABg = db;
            win.pass("cover_a_dynamic_set");
            MusicPlayer.next();
            win.nextPhase(3);
            return;
        }

        // Phase 3: Switch to local cover B and verify MusicStyle.dynamic tracks the change.
        case 3: {
            if (MusicPlayer.current?.videoId !== "local:cm-2") {
                if (win.pollCount > 40)
                    win.fail("cover_b_dynamic_tracks_switch failed to advance to cm-2");
                return;
            }
            if (MusicStyle.dynamic === null) {
                if (win.pollCount > 240)
                    win.fail("cover_b_dynamic_tracks_switch dynamic became null");
                return;
            }
            const pDist = win.colorDist(MusicStyle.dynamic.m3primary, win.coverAPrimary);
            const bDist = win.colorDist(MusicStyle.dynamic.m3background, win.coverABg);
            if (pDist > 0.08 || bDist > 0.08) {
                if (win.expectMatugen) {
                    const st = win.checkMatugenApplied("cover_b_matugen_applied", win.expectSeedB, true);
                    if (st !== "ok") return;
                    win.pass("cover_b_matugen_applied");
                }
                win.pass("cover_b_dynamic_tracks_switch");
                MusicStore.npStyle = "classic";
                win.nextPhase(4);
                return;
            }
            if (win.pollCount > 240)
                win.fail("cover_b_dynamic_tracks_switch palette did not change pDist=" + pDist.toFixed(3) + " bDist=" + bDist.toFixed(3));
            return;
        }

        // Phase 4: Classic mode restores MusicStyle.dynamic === null and shell palette.
        case 4: {
            if (MusicStyle.dynamic !== null) {
                win.fail("classic_restores_normal_palette expected dynamic=null");
                return;
            }
            if (!win.colorsEqual(MusicStyle.colPrimary, Appearance.colors.colPrimary)) {
                win.fail("classic_restores_normal_palette colPrimary not restored");
                return;
            }
            if (!win.colorsEqual(MusicStyle.colBackground, Appearance.colors.colLayer0)) {
                win.fail("classic_restores_normal_palette colBackground not restored");
                return;
            }
            win.pass("classic_restores_normal_palette");
            // Ensure animated mode for rapid toggle checks.
            if (Config.options?.appearance)
                Config.options.appearance.animationMultiplier = 1.0;
            if (!MusicStyle.animate) {
                win.fail("rapid_toggle_animated expected MusicStyle.animate=true");
                return;
            }
            win.toggleStep = 0;
            win.nextPhase(5);
            return;
        }

        // Phase 5: Rapid open/close/reopen sequence while animated.
        case 5: {
            const seq = [true, false, true, false, true];
            if (win.toggleStep < seq.length) {
                MusicStore.nowPlayingOpen = seq[win.toggleStep];
                win.toggleStep++;
                return;
            }
            const np = win.requireNowPlaying("rapid_toggle_animated_reopen");
            if (!np) return;
            if (np.progress >= 0.999 && np.visible && np.focus) {
                win.pass("rapid_toggle_animated_reopen");
                MusicStore.nowPlayingOpen = false;
                win.nextPhase(6);
                return;
            }
            if (win.pollCount > 160)
                win.fail("rapid_toggle_animated_reopen stuck progress=" + np.progress + " vis=" + np.visible + " focus=" + np.focus);
            return;
        }

        // Phase 6: Wait for animated close to finish at progress === 0.
        case 6: {
            const np = win.requireNowPlaying("rapid_toggle_animated_close");
            if (!np) return;
            if (np.progress <= 0.001 && !np.visible && !np.focus) {
                win.pass("rapid_toggle_animated_close");
                MusicStore.npStyle = "cover";
                win.nextPhase(60);
                return;
            }
            if (win.pollCount > 160)
                win.fail("rapid_toggle_animated_close stuck progress=" + np.progress + " vis=" + np.visible + " focus=" + np.focus);
            return;
        }

        // Phase 60: Prepare cover-mode headerBackdropProgress regression (animated).
        case 60: {
            const np = win.requireNowPlaying("cover_header_backdrop_expand");
            if (!np) return;
            if (!np.coverStyle || np.progress > 0.001) {
                if (win.pollCount > 40)
                    win.fail("cover_header_backdrop_expand failed to enter closed cover mode coverStyle=" + np.coverStyle + " progress=" + np.progress);
                return;
            }
            win.watchedNp = np;
            win.coverBackdropViolation = "";
            win.sawCoverOpenMid = false;
            win.sawCoverCloseMid = false;
            win.coverBackdropDir = "expand";
            win.coverBackdropWatch = true;
            win.sampleCoverBackdrop();
            if (win.coverBackdropViolation !== "") {
                win.fail("cover_header_backdrop_expand " + win.coverBackdropViolation);
                return;
            }
            MusicStore.nowPlayingOpen = true;
            win.nextPhase(61);
            return;
        }

        // Phase 61: Verify headerBackdropProgress stays 0 while progress < 1 during expand, then visible when open.
        case 61: {
            const np = win.requireNowPlaying("cover_header_backdrop_expand");
            if (!np) return;
            win.sampleCoverBackdrop();
            if (win.coverBackdropViolation !== "") {
                win.coverBackdropWatch = false;
                win.fail("cover_header_backdrop_expand " + win.coverBackdropViolation);
                return;
            }
            if (np.progress >= 1 && np.contentProgress >= 0.999 && np.headerBackdropProgress >= 0.999 && np.visible && np.focus) {
                win.coverBackdropWatch = false;
                if (!win.sawCoverOpenMid) {
                    win.fail("cover_header_backdrop_expand never observed intermediate progress (0 < progress < 1)");
                    return;
                }
                win.pass("cover_header_backdrop_expand");
                win.coverBackdropViolation = "";
                win.coverBackdropDir = "close";
                win.coverBackdropWatch = true;
                MusicStore.nowPlayingOpen = false;
                win.nextPhase(62);
                return;
            }
            if (win.pollCount > 160) {
                win.coverBackdropWatch = false;
                win.fail("cover_header_backdrop_expand stuck progress=" + np.progress + " contentProgress=" + np.contentProgress + " backdrop=" + np.headerBackdropProgress + " vis=" + np.visible + " focus=" + np.focus);
            }
            return;
        }

        // Phase 62: Verify headerBackdropProgress stays 0 while progress < 1 during close, and 0 when closed.
        case 62: {
            const np = win.requireNowPlaying("cover_header_backdrop_close");
            if (!np) return;
            win.sampleCoverBackdrop();
            if (win.coverBackdropViolation !== "") {
                win.coverBackdropWatch = false;
                win.fail("cover_header_backdrop_close " + win.coverBackdropViolation);
                return;
            }
            if (np.progress <= 0.001 && !np.visible && !np.focus) {
                win.coverBackdropWatch = false;
                if (!win.sawCoverCloseMid) {
                    win.fail("cover_header_backdrop_close never observed intermediate progress (0 < progress < 1)");
                    return;
                }
                if (np.headerBackdropProgress > 0.001) {
                    win.fail("cover_header_backdrop_close backdrop still visible when closed headerBackdropProgress=" + np.headerBackdropProgress);
                    return;
                }
                win.pass("cover_header_backdrop_close");
                win.done = true;
                Qt.quit();
                return;
            }
            if (win.pollCount > 160) {
                win.coverBackdropWatch = false;
                win.fail("cover_header_backdrop_close stuck progress=" + np.progress + " contentProgress=" + np.contentProgress + " backdrop=" + np.headerBackdropProgress + " vis=" + np.visible + " focus=" + np.focus);
            }
            return;
        }

        // Phase 7: Verify reduced motion completes open immediately.
        case 7: {
            if (MusicStyle.animate) {
                win.fail("reduced_motion_instant_open expected MusicStyle.animate=false mult=" + Config.options?.appearance?.animationMultiplier + " appMult=" + Appearance.animMultiplier + " red=" + Appearance.reducedMotion);
                return;
            }
            MusicStore.nowPlayingOpen = true;
            win.nextPhase(75);
            return;
        }

        case 75: {
            const np = win.requireNowPlaying("reduced_motion_instant_open");
            if (!np) return;
            if (np.progress !== 1 || !np.visible || !np.focus) {
                win.fail("reduced_motion_instant_open not immediate progress=" + np.progress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            win.pass("reduced_motion_instant_open");
            // Rapid toggle ending closed under reduced motion.
            MusicStore.nowPlayingOpen = false;
            MusicStore.nowPlayingOpen = true;
            MusicStore.nowPlayingOpen = false;
            win.nextPhase(8);
            return;
        }

        // Phase 8: Verify reduced motion rapid toggle closes immediately.
        case 8: {
            const np = win.requireNowPlaying("reduced_motion_instant_toggle_close");
            if (!np) return;
            if (np.progress !== 0 || np.visible || np.focus) {
                win.fail("reduced_motion_instant_toggle_close not immediate progress=" + np.progress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            win.pass("reduced_motion_instant_toggle_close");
            MusicStore.nowPlayingOpen = true;
            win.nextPhase(9);
            return;
        }

        // Phase 9: Verify reduced motion reopens immediately and exit cleanly.
        case 9: {
            const np = win.requireNowPlaying("reduced_motion_instant_reopen");
            if (!np) return;
            if (np.progress !== 1 || !np.visible || !np.focus) {
                win.fail("reduced_motion_instant_reopen not immediate progress=" + np.progress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            win.pass("reduced_motion_instant_reopen");
            MusicStore.npStyle = "cover";
            win.nextPhase(95);
            return;
        }

        // Phase 95: Reduced motion in cover mode — open end has backdrop visible immediately.
        case 95: {
            const np = win.requireNowPlaying("reduced_motion_cover_header_backdrop");
            if (!np) return;
            if (!np.coverStyle) {
                if (win.pollCount > 40)
                    win.fail("reduced_motion_cover_header_backdrop coverStyle did not activate");
                return;
            }
            if (np.progress !== 1 || np.contentProgress !== 1 || !np.visible || !np.focus || np.headerBackdropProgress < 0.999) {
                win.fail("reduced_motion_cover_header_backdrop open mismatch progress=" + np.progress + " contentProgress=" + np.contentProgress + " backdrop=" + np.headerBackdropProgress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            MusicStore.nowPlayingOpen = false;
            win.nextPhase(96);
            return;
        }

        // Phase 96: Reduced motion in cover mode — close clears backdrop immediately.
        case 96: {
            const np = win.requireNowPlaying("reduced_motion_cover_header_backdrop");
            if (!np) return;
            if (np.progress !== 0 || np.contentProgress !== 0 || np.visible || np.focus || np.headerBackdropProgress > 0.001) {
                win.fail("reduced_motion_cover_header_backdrop close mismatch progress=" + np.progress + " contentProgress=" + np.contentProgress + " backdrop=" + np.headerBackdropProgress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            MusicStore.nowPlayingOpen = true;
            win.nextPhase(97);
            return;
        }

        // Phase 97: Reduced motion in cover mode — reopen restores backdrop immediately.
        case 97: {
            const np = win.requireNowPlaying("reduced_motion_cover_header_backdrop");
            if (!np) return;
            if (np.progress !== 1 || np.contentProgress !== 1 || !np.visible || !np.focus || np.headerBackdropProgress < 0.999) {
                win.fail("reduced_motion_cover_header_backdrop reopen mismatch progress=" + np.progress + " contentProgress=" + np.contentProgress + " backdrop=" + np.headerBackdropProgress + " vis=" + np.visible + " focus=" + np.focus);
                return;
            }
            win.pass("reduced_motion_cover_header_backdrop");
            Config.options.appearance.animationMultiplier = 1.0;
            win.done = true;
            Qt.quit();
            return;
        }

        // Phase 10: Dedicated scheme check — wait for Matugen tokens on cover A.
        case 10: {
            if (MusicStyle.dynamic === null) {
                if (win.pollCount > 240)
                    win.fail("scheme_matugen_cover_a timed out waiting for MusicStyle.dynamic");
                return;
            }
            const st = win.checkMatugenApplied("scheme_matugen_cover_a", win.expectSeedA, false);
            if (st !== "ok") return;
            win.pass("scheme_matugen_cover_a");
            MusicPlayer.next();
            win.nextPhase(11);
            return;
        }

        // Phase 11: Dedicated scheme check — wait for Matugen tokens on cover B and exit.
        case 11: {
            if (MusicPlayer.current?.videoId !== "local:cm-2") {
                if (win.pollCount > 40)
                    win.fail("scheme_matugen_cover_b failed to advance to cm-2");
                return;
            }
            if (MusicStyle.dynamic === null) {
                if (win.pollCount > 240)
                    win.fail("scheme_matugen_cover_b dynamic became null");
                return;
            }
            const st = win.checkMatugenApplied("scheme_matugen_cover_b", win.expectSeedB, true);
            if (st !== "ok") return;
            win.pass("scheme_matugen_cover_b");
            win.done = true;
            Qt.quit();
            return;
        }
        }
    }
}
