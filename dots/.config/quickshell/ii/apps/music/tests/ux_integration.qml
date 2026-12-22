//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Compact offline UX integration test for ii Music:
// - Single-click queue opening via visible queue_music button in narrow 720x560
//   (including reopen after overlay was previously closed) and wide 1280x720,
//   asserting the real NowPlayingQueue item is loaded and visible.
// - MusicStore.openQueuePanel() API behavior (narrow closed & overlay-dismissed).
// - classic & cover styles, rail & dock home styles, responsive resize 720 <-> 1280.
// - Source switch during playback + MusicNav.openPlayingSource() preserving queue.
// - Offline server states: cached, no cache, auth expired, and connected recovery.
// Uses MUSIC_FAKE=empty and synthetic data only. No IPC, screenshots, or accounts.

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
    property bool done: false
    property bool failed: false
    property string playingTrackId: ""
    property var playingQueueIds: []

    readonly property var syntheticSourcesOnline: ({
        folders: [
            { path: "/music/rock", count: 2, offline: false }
        ],
        servers: [
            {
                id: "jf-nas1",
                name: "Studio NAS",
                url: "http://127.0.0.1:8096",
                username: "tester",
                offline: false,
                libraries: [
                    { id: "lib-music", name: "Music", enabled: true }
                ]
            }
        ],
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

    readonly property var syntheticSourcesOffline: ({
        folders: [
            { path: "/music/rock", count: 2, offline: false }
        ],
        servers: [
            {
                id: "jf-nas1",
                name: "Studio NAS",
                url: "http://127.0.0.1:8096",
                username: "tester",
                offline: true,
                libraries: [
                    { id: "lib-music", name: "Music", enabled: true }
                ]
            }
        ],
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
                videoId: "local:trk-1",
                title: "Neon Highway",
                artist: "Clara Ventura",
                album: "Night Drive",
                durationSeconds: 185,
                thumbnail: "",
                folder: "/music/rock",
                filename: "01_neon_highway.flac",
                format: "flac",
                genre: "Rock",
                added: 1730000100,
                playCount: 7,
                liked: true
            },
            {
                videoId: "local:trk-2",
                title: "Iron Sunset",
                artist: "Clara Ventura",
                album: "Night Drive",
                durationSeconds: 210,
                thumbnail: "",
                folder: "/music/rock",
                filename: "02_iron_sunset.flac",
                format: "flac",
                genre: "Rock",
                added: 1730000200,
                playCount: 3,
                liked: false
            }
        ],
        playlists: [
            {
                id: "pl:local-1",
                title: "Local Mix",
                editable: true,
                videoIds: ["local:trk-1", "local:trk-2"]
            }
        ],
        history: ["local:trk-1"]
    })

    function makeServerCatalog(offlineFlag, opts) {
        const o = opts || ({});
        const empty = Boolean(o.empty);
        const out = {
            offline: offlineFlag,
            offlineReason: offlineFlag ? String(o.offlineReason || "server_offline") : "",
            cachedAt: o.cachedAt !== undefined ? Number(o.cachedAt) : (empty ? 0 : 1730000600),
            tracks: empty ? [] : [
                {
                    videoId: "jf-nas1:trk-10",
                    title: "Glass Signal",
                    artist: "Lina Moraes",
                    album: "Deep Echo",
                    albumId: "jf-nas1:album:deep-echo",
                    durationSeconds: 198,
                    thumbnail: "",
                    folder: "/nas/ambient",
                    filename: "01_glass_signal.flac",
                    format: "flac",
                    genre: "Ambient",
                    added: 1730000400,
                    playCount: 5,
                    liked: true
                },
                {
                    videoId: "jf-nas1:trk-11",
                    title: "Drift Field",
                    artist: "Lina Moraes",
                    album: "Deep Echo",
                    albumId: "jf-nas1:album:deep-echo",
                    durationSeconds: 224,
                    thumbnail: "",
                    folder: "/nas/ambient",
                    filename: "02_drift_field.flac",
                    format: "flac",
                    genre: "Ambient",
                    added: 1730000500,
                    playCount: 2,
                    liked: false
                }
            ],
            playlists: empty ? [] : [
                {
                    id: "jf-nas1:pl-1",
                    title: "NAS Favorites",
                    editable: true,
                    videoIds: ["jf-nas1:trk-10", "jf-nas1:trk-11"],
                    entryIds: ["e1", "e2"]
                }
            ],
            history: empty ? [] : ["jf-nas1:trk-10"]
        };
        return out;
    }

    MusicShell {
        id: shell
        anchors.fill: parent
    }

    function fail(msg) {
        if (win.failed) return;
        win.failed = true;
        console.error("FAIL " + msg);
        Qt.exit(1);
    }

    function pass(name) {
        console.info("PASS " + name);
    }

    function queueIds() {
        const out = [];
        const q = MusicPlayer.queue;
        for (let i = 0; i < q.count; i++)
            out.push(String(q.get(i)?.videoId || ""));
        return out;
    }

    function sameIds(a, b) {
        if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false;
        }
        return true;
    }

    function clearFakeError() {
        if (MusicSources.error === "unavailable")
            MusicSources.error = "";
        MusicSources.loading = false;
    }

    function isEffectivelyVisible(item) {
        let cur = item;
        while (cur) {
            if (cur.visible === false) return false;
            if ("opacity" in cur && Number(cur.opacity) <= 0.01) return false;
            if (cur === shell) return true;
            cur = cur.parent;
        }
        return false;
    }

    function findByObjectName(rootItem, name) {
        if (!rootItem) return null;
        if (rootItem.objectName === name) return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findByObjectName(kids[i], name);
            if (hit) return hit;
        }
        return null;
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

    function findNowPlayingItem() {
        const loaders = [];
        findLoaders(shell, loaders);
        for (let i = 0; i < loaders.length; i++) {
            const it = loaders[i].item;
            if (it && "panelOverlay" in it && "shownTab" in it && "coverStyle" in it) {
                if (loaders[i].status === Loader.Error)
                    return { error: "MusicNowPlaying Loader.Error" };
                return { item: it };
            }
        }
        return null;
    }

    function isNowPlayingQueueItem(it) {
        return !!it
            && ("windowHeadCount" in it)
            && ("compactControls" in it)
            && ("autoplayAvailable" in it)
            && ("sleepMenuOpen" in it);
    }

    function findNowPlayingQueue(rootItem) {
        if (!rootItem) return null;
        if (isNowPlayingQueueItem(rootItem)) return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findNowPlayingQueue(kids[i]);
            if (hit) return hit;
        }
        return null;
    }

    function findVisibleQueueButton(rootItem) {
        if (!rootItem) return null;
        if ("panelOverlay" in rootItem && "shownTab" in rootItem && "coverStyle" in rootItem)
            return null;
        if (rootItem.visible === false) return null;
        if (("opacity" in rootItem) && Number(rootItem.opacity) <= 0.01) return null;
        if (("symbol" in rootItem) && rootItem.symbol === "queue_music" && typeof rootItem.clicked === "function") {
            if (isEffectivelyVisible(rootItem) && rootItem.enabled && rootItem.width > 0 && rootItem.height > 0)
                return rootItem;
        }
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findVisibleQueueButton(kids[i]);
            if (hit) return hit;
        }
        return null;
    }

    function findDockHost(rootItem) {
        if (!rootItem) return null;
        if (("fancyShown" in rootItem) && ("style" in rootItem) && ("sampleTrack" in rootItem))
            return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findDockHost(kids[i]);
            if (hit) return hit;
        }
        return null;
    }

    function assertButtonInViewport(label, btn) {
        const tl = btn.mapToItem(shell, 0, 0);
        const br = btn.mapToItem(shell, btn.width, btn.height);
        if (!isFinite(tl.x) || !isFinite(tl.y) || !isFinite(br.x) || !isFinite(br.y)
            || tl.x < -0.5 || tl.y < -0.5
            || br.x > shell.width + 0.5 || br.y > shell.height + 0.5) {
            fail(label + " queue_music button out of bounds"
                + " rect=(" + tl.x.toFixed(1) + "," + tl.y.toFixed(1)
                + ".." + br.x.toFixed(1) + "," + br.y.toFixed(1) + ")"
                + " viewport=" + shell.width + "x" + shell.height);
            return false;
        }
        return true;
    }

    function clickVisibleQueueButton(label) {
        const btn = findVisibleQueueButton(shell);
        if (!btn) {
            fail(label + " no visible queue_music button found");
            return false;
        }
        if (!assertButtonInViewport(label, btn))
            return false;
        btn.clicked();
        return true;
    }

    function clickDockQueueButton(label, expectedDockStyle) {
        const host = findDockHost(shell);
        if (!host) {
            fail(label + " MusicDockHost not found");
            return false;
        }
        if (host.style !== expectedDockStyle) {
            fail(label + " dock style mismatch expected=" + expectedDockStyle + " got=" + host.style);
            return false;
        }
        if (expectedDockStyle === "stacked" && host.fancyShown) {
            fail(label + " expected stacked dock but fancyShown=true");
            return false;
        }
        if (expectedDockStyle !== "stacked" && !host.fancyShown) {
            fail(label + " dock style " + expectedDockStyle + " fell back to stacked at " + win.width + "x" + win.height);
            return false;
        }
        const btn = findVisibleQueueButton(host.current);
        if (!btn) {
            fail(label + " no visible queue_music button in dock style=" + expectedDockStyle);
            return false;
        }
        if (!assertButtonInViewport(label, btn))
            return false;
        btn.clicked();
        return true;
    }

    function findActiveContentItem(label, expectedPage) {
        if (MusicNav.currentPage !== expectedPage) {
            fail(label + " expected page=" + expectedPage + " got=" + MusicNav.currentPage);
            return null;
        }
        const area = findByObjectName(shell, "musicContentArea");
        if (!area) {
            fail(label + " missing musicContentArea");
            return null;
        }
        const loaders = [];
        findLoaders(area, loaders);
        for (let i = 0; i < loaders.length; i++) {
            if (loaders[i].status === Loader.Error) {
                fail(label + " loader error source=" + loaders[i].source);
                return null;
            }
        }
        for (let i = 0; i < loaders.length; i++) {
            if (loaders[i].active && loaders[i].status === Loader.Ready && loaders[i].item)
                return loaders[i].item;
        }
        fail(label + " no ready content loader item");
        return null;
    }

    function findChildProp(rootItem, propName) {
        if (!rootItem) return null;
        if (propName in rootItem) return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findChildProp(kids[i], propName);
            if (hit) return hit;
        }
        return null;
    }

    function findStateBanner(rootItem) {
        if (!rootItem) return null;
        if (("isOffline" in rootItem) && ("offlineUseErrorTone" in rootItem) && ("hasCache" in rootItem))
            return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findStateBanner(kids[i]);
            if (hit) return hit;
        }
        return null;
    }

    function assertQueueVisible(label, expectedNpStyle, expectedHomeStyle, expectW, expectH) {
        if (MusicStore.npStyle !== expectedNpStyle || MusicStore.homeStyle !== expectedHomeStyle) {
            fail(label + " style mismatch np=" + MusicStore.npStyle + " home=" + MusicStore.homeStyle);
            return false;
        }
        if (win.width !== expectW || win.height !== expectH) {
            fail(label + " size mismatch " + win.width + "x" + win.height);
            return false;
        }
        if (!MusicStore.nowPlayingOpen) {
            fail(label + " expected nowPlayingOpen=true");
            return false;
        }
        if (MusicStore.nowPlayingTab !== "queue") {
            fail(label + " expected nowPlayingTab=queue got=" + MusicStore.nowPlayingTab);
            return false;
        }
        const npRes = findNowPlayingItem();
        if (!npRes || npRes.error || !npRes.item) {
            fail(label + " " + (npRes?.error || "MusicNowPlaying not loaded"));
            return false;
        }
        const np = npRes.item;
        if (np.panelOverlay && !np.overlayOpen) {
            fail(label + " overlay queue did not open at " + expectW + "x" + expectH);
            return false;
        }
        if (!np.panelOverlay && !np.inlinePanel) {
            fail(label + " inline panel did not open at " + expectW + "x" + expectH);
            return false;
        }
        if (np.shownTab !== "queue") {
            fail(label + " shownTab expected=queue got=" + np.shownTab);
            return false;
        }
        const loaders = [];
        findLoaders(np, loaders);
        for (let i = 0; i < loaders.length; i++) {
            if (loaders[i].status === Loader.Error) {
                fail(label + " inner Loader.Error source=" + loaders[i].source);
                return false;
            }
        }
        const qItem = findNowPlayingQueue(np);
        if (!qItem) {
            fail(label + " NowPlayingQueue item not present");
            return false;
        }
        if (!qItem.visible || qItem.width <= 0 || qItem.height <= 0) {
            fail(label + " NowPlayingQueue not visible size=" + qItem.width + "x" + qItem.height + " vis=" + qItem.visible);
            return false;
        }
        return true;
    }

    function prepareForQueueClick(npStyle, homeStyle, w, h, preTab, dockStyle) {
        const npRes = findNowPlayingItem();
        if (npRes && npRes.item && "overlayOpen" in npRes.item && npRes.item.overlayOpen)
            npRes.item.overlayOpen = false;
        MusicStore.nowPlayingOpen = false;
        MusicStore.npStyle = npStyle;
        MusicStore.homeStyle = homeStyle;
        if (dockStyle !== undefined)
            MusicStore.dockStyle = dockStyle;
        MusicStore.nowPlayingTab = preTab !== undefined ? preTab : "";
        win.width = w;
        win.height = h;
    }

    readonly property var steps: [
        // Seed local source and start playback queue.
        {
            name: "setup_playback",
            run: function() {
                MusicSources.applySources(win.syntheticSourcesOnline);
                MusicSources.select("local", true);
                win.clearFakeError();
                MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
                MusicNav.go("album", { id: "local:album:Night Drive", title: "Night Drive" });
                MusicPlayer.playCollection(MusicSources.tracks, 0, "Local", "album", "local:album:Night Drive");
                MusicPlayer.state = "playing";
                if (!MusicPlayer.hasTrack || MusicPlayer.queue.count !== 2) {
                    win.fail("setup_playback invalid queue count=" + MusicPlayer.queue.count);
                    return;
                }
                if (typeof MusicStore.openQueuePanel !== "function") {
                    win.fail("setup_playback missing MusicStore.openQueuePanel()");
                    return;
                }
                win.playingTrackId = MusicPlayer.current.videoId;
                win.playingQueueIds = win.queueIds();
                win.pass("setup_playback");
            }
        },

        // Direct API check: MusicStore.openQueuePanel() on narrow 720x560
        // with overlay previously closed and nowPlayingTab already "queue".
        {
            name: "prep_api_open_queue_narrow",
            run: function() {
                win.prepareForQueueClick("classic", "rail", 720, 560, "queue");
            }
        },
        {
            name: "invoke_api_open_queue_narrow",
            run: function() {
                MusicStore.openQueuePanel();
            }
        },
        {
            name: "check_api_open_queue_narrow",
            run: function() {
                if (MusicStore.queuePanelPending) {
                    win.fail("open_queue_panel_api_narrow queuePanelPending was not consumed");
                    return;
                }
                if (win.assertQueueVisible("open_queue_panel_api_narrow", "classic", "rail", 720, 560))
                    win.pass("open_queue_panel_api_narrow");
            }
        },

        // Single-click matrix: classic/cover x rail/dock x 720x560/1280x720.
        // Wide 1280x720 rail (classic)
        {
            name: "prep_classic_rail_1280",
            run: function() { win.prepareForQueueClick("classic", "rail", 1280, 720, ""); }
        },
        {
            name: "click_classic_rail_1280",
            run: function() { win.clickVisibleQueueButton("queue_classic_rail_1280x720"); }
        },
        {
            name: "check_classic_rail_1280",
            run: function() {
                if (win.assertQueueVisible("queue_classic_rail_1280x720", "classic", "rail", 1280, 720))
                    win.pass("queue_classic_rail_1280x720");
            }
        },

        // Narrow 720x560 rail (classic): first click from closed tab=""
        {
            name: "prep_classic_rail_720",
            run: function() { win.prepareForQueueClick("classic", "rail", 720, 560, ""); }
        },
        {
            name: "click_classic_rail_720",
            run: function() { win.clickVisibleQueueButton("queue_classic_rail_720x560"); }
        },
        {
            name: "check_classic_rail_720",
            run: function() {
                if (win.assertQueueVisible("queue_classic_rail_720x560", "classic", "rail", 720, 560))
                    win.pass("queue_classic_rail_720x560");
            }
        },

        // Narrow 720x560 rail (classic): REOPEN with overlay previously closed & tab="queue"
        {
            name: "close_overlay_for_reopen_720",
            run: function() {
                const npRes = win.findNowPlayingItem();
                if (!npRes || !npRes.item || !npRes.item.panelOverlay) {
                    win.fail("queue_reopen_narrow_720x560 expected panelOverlay=true");
                    return;
                }
                npRes.item.overlayOpen = false;
                MusicStore.nowPlayingOpen = false;
                MusicStore.nowPlayingTab = "queue";
            }
        },
        {
            name: "click_reopen_narrow_720",
            run: function() { win.clickVisibleQueueButton("queue_reopen_narrow_720x560"); }
        },
        {
            name: "check_reopen_narrow_720",
            run: function() {
                if (win.assertQueueVisible("queue_reopen_narrow_720x560", "classic", "rail", 720, 560))
                    win.pass("queue_reopen_narrow_720x560");
            }
        },

        // Narrow 720x560 dock (classic)
        {
            name: "prep_classic_dock_720",
            run: function() { win.prepareForQueueClick("classic", "dock", 720, 560, "queue"); }
        },
        {
            name: "click_classic_dock_720",
            run: function() { win.clickVisibleQueueButton("queue_classic_dock_720x560"); }
        },
        {
            name: "check_classic_dock_720",
            run: function() {
                if (win.assertQueueVisible("queue_classic_dock_720x560", "classic", "dock", 720, 560))
                    win.pass("queue_classic_dock_720x560");
            }
        },

        // Wide 1280x720 dock (classic, default dockStyle="cover")
        {
            name: "prep_classic_dock_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "cover"); }
        },
        {
            name: "click_classic_dock_1280",
            run: function() { win.clickVisibleQueueButton("queue_classic_dock_1280x720"); }
        },
        {
            name: "check_classic_dock_1280",
            run: function() {
                if (win.assertQueueVisible("queue_classic_dock_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_classic_dock_1280x720");
            }
        },

        // Wide 1280x720 rail (cover)
        {
            name: "prep_cover_rail_1280",
            run: function() { win.prepareForQueueClick("cover", "rail", 1280, 720, ""); }
        },
        {
            name: "click_cover_rail_1280",
            run: function() { win.clickVisibleQueueButton("queue_cover_rail_1280x720"); }
        },
        {
            name: "check_cover_rail_1280",
            run: function() {
                if (win.assertQueueVisible("queue_cover_rail_1280x720", "cover", "rail", 1280, 720))
                    win.pass("queue_cover_rail_1280x720");
            }
        },

        // Narrow 720x560 rail (cover)
        {
            name: "prep_cover_rail_720",
            run: function() { win.prepareForQueueClick("cover", "rail", 720, 560, "queue"); }
        },
        {
            name: "click_cover_rail_720",
            run: function() { win.clickVisibleQueueButton("queue_cover_rail_720x560"); }
        },
        {
            name: "check_cover_rail_720",
            run: function() {
                if (win.assertQueueVisible("queue_cover_rail_720x560", "cover", "rail", 720, 560))
                    win.pass("queue_cover_rail_720x560");
            }
        },

        // Narrow 720x560 dock (cover)
        {
            name: "prep_cover_dock_720",
            run: function() { win.prepareForQueueClick("cover", "dock", 720, 560, "queue"); }
        },
        {
            name: "click_cover_dock_720",
            run: function() { win.clickVisibleQueueButton("queue_cover_dock_720x560"); }
        },
        {
            name: "check_cover_dock_720",
            run: function() {
                if (win.assertQueueVisible("queue_cover_dock_720x560", "cover", "dock", 720, 560))
                    win.pass("queue_cover_dock_720x560");
            }
        },

        // Wide 1280x720 dock (cover, default dockStyle="cover")
        {
            name: "prep_cover_dock_1280",
            run: function() { win.prepareForQueueClick("cover", "dock", 1280, 720, "", "cover"); }
        },
        {
            name: "click_cover_dock_1280",
            run: function() { win.clickVisibleQueueButton("queue_cover_dock_1280x720"); }
        },
        {
            name: "check_cover_dock_1280",
            run: function() {
                if (win.assertQueueVisible("queue_cover_dock_1280x720", "cover", "dock", 1280, 720))
                    win.pass("queue_cover_dock_1280x720");
            }
        },

        // All remaining dock styles at 1280x720: split, ring, tabs, widget, stacked.
        {
            name: "prep_dock_split_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "split"); }
        },
        {
            name: "click_dock_split_1280",
            run: function() { win.clickDockQueueButton("queue_dock_split_1280x720", "split"); }
        },
        {
            name: "check_dock_split_1280",
            run: function() {
                if (win.assertQueueVisible("queue_dock_split_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_dock_split_1280x720");
            }
        },

        {
            name: "prep_dock_ring_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "ring"); }
        },
        {
            name: "click_dock_ring_1280",
            run: function() { win.clickDockQueueButton("queue_dock_ring_1280x720", "ring"); }
        },
        {
            name: "check_dock_ring_1280",
            run: function() {
                if (win.assertQueueVisible("queue_dock_ring_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_dock_ring_1280x720");
            }
        },

        {
            name: "prep_dock_tabs_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "tabs"); }
        },
        {
            name: "click_dock_tabs_1280",
            run: function() { win.clickDockQueueButton("queue_dock_tabs_1280x720", "tabs"); }
        },
        {
            name: "check_dock_tabs_1280",
            run: function() {
                if (win.assertQueueVisible("queue_dock_tabs_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_dock_tabs_1280x720");
            }
        },

        {
            name: "prep_dock_widget_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "widget"); }
        },
        {
            name: "click_dock_widget_1280",
            run: function() { win.clickDockQueueButton("queue_dock_widget_1280x720", "widget"); }
        },
        {
            name: "check_dock_widget_1280",
            run: function() {
                if (win.assertQueueVisible("queue_dock_widget_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_dock_widget_1280x720");
            }
        },

        {
            name: "prep_dock_stacked_1280",
            run: function() { win.prepareForQueueClick("classic", "dock", 1280, 720, "", "stacked"); }
        },
        {
            name: "click_dock_stacked_1280",
            run: function() { win.clickDockQueueButton("queue_dock_stacked_1280x720", "stacked"); }
        },
        {
            name: "check_dock_stacked_1280",
            run: function() {
                if (win.assertQueueVisible("queue_dock_stacked_1280x720", "classic", "dock", 1280, 720))
                    win.pass("queue_dock_stacked_1280x720");
            }
        },

        // Return to classic/rail first (separate tick from source switch to avoid
        // synchronous cover->classic teardown inside the same frame as page swap).
        {
            name: "reset_after_queue_matrix",
            run: function() {
                win.prepareForQueueClick("classic", "rail", 1280, 720, "queue", "cover");
            }
        },
        // Switch source while playback continues, then jump back via
        // MusicNav.openPlayingSource() and confirm queue intact.
        {
            name: "switch_source_during_playback",
            run: function() {
                MusicSources.select("jf-nas1", true);
                win.clearFakeError();
                MusicSources.applyCatalog("jf-nas1", win.makeServerCatalog(false));
                if (MusicSources.current !== "jf-nas1") {
                    win.fail("switch_source_during_playback current=" + MusicSources.current);
                    return;
                }
                if (MusicPlayer.current?.videoId !== win.playingTrackId || !win.sameIds(win.queueIds(), win.playingQueueIds)) {
                    win.fail("switch_source_during_playback queue altered");
                    return;
                }
                MusicNav.go("liked", {});
                win.pass("switch_source_during_playback");
            }
        },
        {
            name: "open_playing_source",
            run: function() {
                if (typeof MusicNav.openPlayingSource !== "function") {
                    win.fail("open_playing_source missing MusicNav.openPlayingSource()");
                    return;
                }
                MusicNav.openPlayingSource();
            }
        },
        {
            name: "check_open_playing_source",
            run: function() {
                win.clearFakeError();
                MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
                if (MusicSources.current !== "local") {
                    win.fail("open_playing_source expected source=local got=" + MusicSources.current);
                    return;
                }
                if (MusicPlayer.current?.videoId !== win.playingTrackId || !win.sameIds(win.queueIds(), win.playingQueueIds)) {
                    win.fail("open_playing_source queue not intact current=" + (MusicPlayer.current?.videoId || ""));
                    return;
                }
                if (MusicStore.nowPlayingOpen) {
                    win.fail("open_playing_source expected nowPlayingOpen=false");
                    return;
                }
                win.pass("open_playing_source_preserves_queue");
            }
        },

        // Offline WITH cache.
        {
            name: "offline_cached_enter",
            run: function() {
                MusicSources.applySources(win.syntheticSourcesOffline);
                MusicSources.select("jf-nas1", true);
                win.clearFakeError();
                MusicSources.applyCatalog("jf-nas1", win.makeServerCatalog(true, {
                    offlineReason: "network_error",
                    cachedAt: 1730000600
                }));
                MusicNav.go("playlist", { id: "jf-nas1:pl-1", title: "NAS Favorites" });
            }
        },
        {
            name: "check_offline_cached",
            run: function() {
                win.clearFakeError();
                if (!MusicSources.currentOffline || !MusicSources.hasCatalogCache || MusicSources.tracks.length !== 2) {
                    win.fail("offline_cached expected offline=true hasCache=true tracks=2 got offline="
                        + MusicSources.currentOffline + " hasCache=" + MusicSources.hasCatalogCache
                        + " tracks=" + MusicSources.tracks.length);
                    return;
                }
                if (MusicSources.currentAuthError) {
                    win.fail("offline_cached unexpected currentAuthError=true");
                    return;
                }
                const page = win.findActiveContentItem("offline_cached", "playlist");
                if (!page) return;
                if (page.canRemoteMutate || page.anyPlayable || page.canEditPlaylist || page.canDeletePlaylist) {
                    win.fail("offline_cached collection flags canRemoteMutate=" + page.canRemoteMutate
                        + " anyPlayable=" + page.anyPlayable
                        + " canEditPlaylist=" + page.canEditPlaylist
                        + " canDeletePlaylist=" + page.canDeletePlaylist);
                    return;
                }
                const banner = win.findStateBanner(page);
                if (!banner || !banner.visible || !banner.isOffline || !banner.hasCache || banner.isAuthError || banner.offlineUseErrorTone) {
                    win.fail("offline_cached unexpected banner state"
                        + " found=" + !!banner
                        + " vis=" + (banner ? banner.visible : "n/a")
                        + " off=" + (banner ? banner.isOffline : "n/a")
                        + " cache=" + (banner ? banner.hasCache : "n/a")
                        + " auth=" + (banner ? banner.isAuthError : "n/a")
                        + " errTone=" + (banner ? banner.offlineUseErrorTone : "n/a"));
                    return;
                }
                win.pass("offline_cached_collection");
            }
        },

        // Offline WITHOUT cache.
        {
            name: "offline_no_cache_enter",
            run: function() {
                win.clearFakeError();
                MusicSources.applyCatalog("jf-nas1", win.makeServerCatalog(true, {
                    empty: true,
                    offlineReason: "server_offline",
                    cachedAt: 0
                }));
                MusicNav.go("home", {});
            }
        },
        {
            name: "check_offline_no_cache",
            run: function() {
                win.clearFakeError();
                if (!MusicSources.currentOffline || MusicSources.hasCatalogCache || MusicSources.tracks.length !== 0) {
                    win.fail("offline_no_cache expected offline=true hasCache=false tracks=0 got offline="
                        + MusicSources.currentOffline + " hasCache=" + MusicSources.hasCatalogCache
                        + " tracks=" + MusicSources.tracks.length);
                    return;
                }
                const page = win.findActiveContentItem("offline_no_cache", "home");
                if (!page) return;
                const banner = win.findStateBanner(page);
                if (!banner || !banner.visible || !banner.isOffline || banner.hasCache || banner.isAuthError || !banner.offlineUseErrorTone) {
                    win.fail("offline_no_cache unexpected banner state"
                        + " found=" + !!banner
                        + " vis=" + (banner ? banner.visible : "n/a")
                        + " off=" + (banner ? banner.isOffline : "n/a")
                        + " cache=" + (banner ? banner.hasCache : "n/a")
                        + " auth=" + (banner ? banner.isAuthError : "n/a")
                        + " errTone=" + (banner ? banner.offlineUseErrorTone : "n/a"));
                    return;
                }
                win.pass("offline_no_cache_state");
            }
        },

        // Offline AUTH expired (with cached metadata).
        {
            name: "offline_auth_enter",
            run: function() {
                win.clearFakeError();
                MusicSources.applyCatalog("jf-nas1", win.makeServerCatalog(true, {
                    offlineReason: "auth_expired",
                    cachedAt: 1730000600
                }));
                MusicNav.go("playlist", { id: "jf-nas1:pl-1", title: "NAS Favorites" });
            }
        },
        {
            name: "check_offline_auth",
            run: function() {
                win.clearFakeError();
                if (!MusicSources.currentOffline || !MusicSources.currentAuthError || !MusicSources.hasCatalogCache) {
                    win.fail("offline_auth expected offline=true authError=true hasCache=true got offline="
                        + MusicSources.currentOffline + " auth=" + MusicSources.currentAuthError
                        + " hasCache=" + MusicSources.hasCatalogCache);
                    return;
                }
                const page = win.findActiveContentItem("offline_auth", "playlist");
                if (!page) return;
                const banner = win.findStateBanner(page);
                if (!banner || !banner.visible || !banner.isOffline || !banner.isAuthError || !banner.offlineUseErrorTone) {
                    win.fail("offline_auth unexpected banner state"
                        + " found=" + !!banner
                        + " vis=" + (banner ? banner.visible : "n/a")
                        + " off=" + (banner ? banner.isOffline : "n/a")
                        + " auth=" + (banner ? banner.isAuthError : "n/a")
                        + " errTone=" + (banner ? banner.offlineUseErrorTone : "n/a"));
                    return;
                }
                win.pass("offline_auth_expired_state");
            }
        },

        // Recovery after applying connected catalog.
        {
            name: "offline_recover",
            run: function() {
                win.clearFakeError();
                MusicSources.applyCatalog("jf-nas1", win.makeServerCatalog(false));
            }
        },
        {
            name: "check_offline_recover",
            run: function() {
                if (MusicSources.currentOffline || MusicSources.currentAuthError || MusicSources.tracks.length !== 2) {
                    win.fail("offline_recover expected offline=false auth=false tracks=2 got offline="
                        + MusicSources.currentOffline + " auth=" + MusicSources.currentAuthError
                        + " tracks=" + MusicSources.tracks.length);
                    return;
                }
                const page = win.findActiveContentItem("offline_recover", "playlist");
                if (!page) return;
                if (!page.canRemoteMutate || !page.anyPlayable) {
                    win.fail("offline_recover collection flags canRemoteMutate="
                        + page.canRemoteMutate + " anyPlayable=" + page.anyPlayable);
                    return;
                }
                const banner = win.findStateBanner(page);
                if (banner && banner.isOffline) {
                    win.fail("offline_recover banner still offline");
                    return;
                }
                if (MusicPlayer.current?.videoId !== win.playingTrackId || !win.sameIds(win.queueIds(), win.playingQueueIds)) {
                    win.fail("offline_recover queue altered");
                    return;
                }
                win.pass("offline_recover_connected_catalog");
                win.done = true;
                Qt.exit(0);
            }
        }
    ]

    Timer {
        id: driver
        property int waited: 0
        interval: 140
        repeat: true
        running: !win.done && !win.failed
        onTriggered: {
            if (win.stepIndex >= win.steps.length) {
                win.done = true;
                Qt.exit(0);
                return;
            }
            // A closing Now Playing gives the page back at the end of its morph: click then,
            // as a person would. Bounded, so a page that never comes back still fails.
            if (!MusicStore.nowPlayingOpen && shell.pageOpacity < 1 && driver.waited < 10) {
                driver.waited++;
                return;
            }
            driver.waited = 0;
            const step = win.steps[win.stepIndex++];
            try {
                step.run();
            } catch (e) {
                win.fail(step.name + " exception: " + e);
            }
        }
    }
}
