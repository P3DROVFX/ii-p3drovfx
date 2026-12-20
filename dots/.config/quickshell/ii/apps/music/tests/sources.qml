//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Offline smoke test for MusicShell + MusicNav routes across Local, Jellyfin server, and Online.
// Uses MUSIC_FAKE=empty and synthetic MusicSources.applySources / applyCatalog.
// No screenshots, no IPC, no network.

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
    property var queuedLocalTrackId: ""
    property int queuedCount: 0

    readonly property var syntheticSources: ({
        folders: [
            { path: "/music/rock", count: 2, offline: false },
            { path: "/music/jazz", count: 1, offline: false }
        ],
        servers: [
            {
                id: "jf-nas1",
                name: "Studio NAS",
                url: "http://127.0.0.1:8096",
                username: "pedro",
                offline: false,
                libraries: [
                    { id: "lib-music", name: "Music", enabled: true },
                    { id: "lib-live", name: "Live", enabled: false }
                ]
            }
        ],
        settings: {
            watch: true,
            lyrics: true,
            covers: true,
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
            },
            {
                videoId: "local:trk-3",
                title: "Blue Corner",
                artist: "Trio Oeste",
                album: "Rainy Room",
                durationSeconds: 242,
                thumbnail: "",
                folder: "/music/jazz",
                filename: "01_blue_corner.mp3",
                format: "mp3",
                genre: "Jazz",
                added: 1730000300,
                playCount: 12,
                liked: true
            }
        ],
        playlists: [
            {
                title: "Road Mix",
                id: "local:pl-1",
                videoIds: ["local:trk-1", "local:trk-3"]
            }
        ],
        history: ["local:trk-3", "local:trk-1"]
    })

    readonly property var syntheticServerCatalog: ({
        tracks: [
            {
                videoId: "jf-nas1:trk-10",
                title: "Glass Signal",
                artist: "Lina Moraes",
                album: "Deep Echo",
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
                durationSeconds: 224,
                thumbnail: "",
                folder: "/nas/ambient",
                filename: "02_drift_field.flac",
                format: "flac",
                genre: "Ambient",
                added: 1730000500,
                playCount: 2,
                liked: false
            },
            {
                videoId: "jf-nas1:trk-12",
                title: "Copper Dawn",
                artist: "Os Faróis",
                album: "Harbor Lights",
                durationSeconds: 176,
                thumbnail: "",
                folder: "/nas/indie",
                filename: "01_copper_dawn.ogg",
                format: "ogg",
                genre: "Indie",
                added: 1730000600,
                playCount: 9,
                liked: true
            }
        ],
        playlists: [
            {
                title: "NAS Favorites",
                id: "jf-nas1:pl-1",
                videoIds: ["jf-nas1:trk-10", "jf-nas1:trk-12"]
            }
        ],
        history: ["jf-nas1:trk-12", "jf-nas1:trk-10"]
    })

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

    function findChildByObjectName(rootItem, targetName) {
        if (!rootItem) return null;
        if (rootItem.objectName === targetName) return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = findChildByObjectName(kids[i], targetName);
            if (found) return found;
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

    function assertActiveRouteLoaded(label, expectedPage) {
        if (MusicNav.currentPage !== expectedPage) {
            fail(label + " expected page=" + expectedPage + " got=" + MusicNav.currentPage);
            return false;
        }
        const contentArea = findChildByObjectName(shell, "musicContentArea");
        if (!contentArea) {
            fail(label + " missing musicContentArea");
            return false;
        }
        const loaders = [];
        findLoaders(contentArea, loaders);
        for (let i = 0; i < loaders.length; i++) {
            if (loaders[i].status === Loader.Error) {
                fail(label + " loader error for source=" + loaders[i].source);
                return false;
            }
        }
        let hasActiveItem = false;
        for (let i = 0; i < loaders.length; i++) {
            if (loaders[i].active && loaders[i].item !== null && loaders[i].status === Loader.Ready) {
                hasActiveItem = true;
                break;
            }
        }
        if (!hasActiveItem) {
            fail(label + " no active ready loader item");
            return false;
        }
        return true;
    }

    function assertServerSheetLoader(label, expectOpen) {
        if (shell.serverSheetOpen !== expectOpen) {
            fail(label + " serverSheetOpen expected=" + expectOpen + " got=" + shell.serverSheetOpen);
            return false;
        }
        const loaders = [];
        findLoaders(shell, loaders);
        for (let i = 0; i < loaders.length; i++) {
            const src = String(loaders[i].source || "");
            if (src.includes("SourceServerSheet.qml")) {
                if (loaders[i].status === Loader.Error) {
                    fail(label + " SourceServerSheet Loader.Error");
                    return false;
                }
                if (expectOpen && !loaders[i].item) {
                    fail(label + " SourceServerSheet item is null");
                    return false;
                }
                return loaders[i].item;
            }
        }
        if (expectOpen) {
            fail(label + " SourceServerSheet loader not found");
            return false;
        }
        return true;
    }

    function applySyntheticSource(sourceId) {
        MusicSources.applySources(win.syntheticSources);
        MusicSources.select(sourceId, true);
        // Fake empty backend returns "unavailable" for sourceCatalog on next tick,
        // so clear error and apply the synthetic catalog explicitly.
        MusicSources.loading = false;
        MusicSources.error = "";
        if (sourceId === "local")
            MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
        else if (sourceId === "jf-nas1")
            MusicSources.applyCatalog("jf-nas1", win.syntheticServerCatalog);
    }

    function clearFakeErrorIfNeeded() {
        if (MusicSources.error === "unavailable")
            MusicSources.error = "";
        MusicSources.loading = false;
    }

    readonly property var steps: [
        // 0: verify shell geometry
        {
            name: "shell_1280x720",
            run: function() {
                if (win.width !== 1280 || win.height !== 720 || !shell.isWide) {
                    win.fail("shell geometry " + win.width + "x" + win.height + " isWide=" + shell.isWide);
                    return;
                }
                win.pass("shell_1280x720");
            }
        },
        // 1: enter local source & apply synthetic catalog
        {
            name: "local_enter",
            run: function() {
                win.applySyntheticSource("local");
                if (!MusicSources.local || MusicSources.tracks.length !== 3) {
                    win.fail("local_enter local=" + MusicSources.local + " tracks=" + MusicSources.tracks.length);
                    return;
                }
                if (MusicSources.playlists.length !== 1 || MusicSources.history.length !== 2) {
                    win.fail("local_enter playlists/history mismatch");
                    return;
                }
                const hits = MusicSources.searchLocal("neon", 10);
                if (!hits || hits.length !== 1 || hits[0].videoId !== "local:trk-1") {
                    win.fail("local_enter searchLocal failed");
                    return;
                }
                win.pass("local_enter");
            }
        },
        // 2: local home (re-apply catalog after fake backend callback settles)
        {
            name: "local_home",
            run: function() {
                win.clearFakeErrorIfNeeded();
                MusicSources.applyCatalog("local", win.syntheticLocalCatalog);
                if (win.assertActiveRouteLoaded("local_home", "home"))
                    win.pass("local_home");
            }
        },
        // 3: start queue with local track
        {
            name: "queue_start_local",
            run: function() {
                MusicPlayer.playCollection(MusicSources.tracks, 0, "Local");
                MusicPlayer.state = "playing";
                if (!MusicPlayer.hasTrack || MusicPlayer.current?.videoId !== "local:trk-1" || MusicPlayer.queue.count !== 3) {
                    win.fail("queue_start_local invalid queue state hasTrack=" + MusicPlayer.hasTrack + " id=" + (MusicPlayer.current?.videoId || "") + " count=" + MusicPlayer.queue.count);
                    return;
                }
                win.queuedLocalTrackId = MusicPlayer.current.videoId;
                win.queuedCount = MusicPlayer.queue.count;
                win.pass("queue_start_local");
            }
        },
        // 4..12: local routes
        { name: "local_search", run: function() { MusicNav.go("search", { q: "Clara" }); } },
        { name: "check_local_search", run: function() { if (win.assertActiveRouteLoaded("local_search", "search")) win.pass("local_search"); } },
        { name: "local_album", run: function() { MusicNav.go("album", { id: "local:album:Night Drive", title: "Night Drive" }); } },
        { name: "check_local_album", run: function() { if (win.assertActiveRouteLoaded("local_album", "album")) win.pass("local_album"); } },
        { name: "local_playlist", run: function() { MusicNav.go("playlist", { id: "local:pl-1", title: "Road Mix" }); } },
        { name: "check_local_playlist", run: function() { if (win.assertActiveRouteLoaded("local_playlist", "playlist")) win.pass("local_playlist"); } },
        { name: "local_explore", run: function() { MusicNav.go("explore", {}); } },
        { name: "check_local_explore", run: function() { if (win.assertActiveRouteLoaded("local_explore", "explore")) win.pass("local_explore"); } },
        { name: "local_artist", run: function() { MusicNav.go("artist", { id: "local:artist:Clara Ventura", title: "Clara Ventura" }); } },
        { name: "check_local_artist", run: function() { if (win.assertActiveRouteLoaded("local_artist", "artist")) win.pass("local_artist"); } },
        { name: "local_history", run: function() { MusicNav.go("history", {}); } },
        { name: "check_local_history", run: function() { if (win.assertActiveRouteLoaded("local_history", "history")) win.pass("local_history"); } },
        { name: "local_liked", run: function() { MusicNav.go("liked", {}); } },
        { name: "check_local_liked", run: function() { if (win.assertActiveRouteLoaded("local_liked", "liked")) win.pass("local_liked"); } },
        { name: "local_library_folder", run: function() { MusicNav.go("library", { tab: "folders", folder: "/music/rock" }); } },
        { name: "check_local_library_folder", run: function() { if (win.assertActiveRouteLoaded("local_library_folder", "library")) win.pass("local_library_folder"); } },
        { name: "local_moods", run: function() { MusicNav.go("moods", {}); } },
        { name: "check_local_moods", run: function() { if (win.assertActiveRouteLoaded("local_moods", "moods")) win.pass("local_moods"); } },
        // back/forward check
        {
            name: "nav_back_forward",
            run: function() {
                if (!MusicNav.canGoBack) {
                    win.fail("nav_back_forward cannot go back");
                    return;
                }
                MusicNav.back();
                if (MusicNav.currentPage !== "library" || !MusicNav.canGoForward) {
                    win.fail("nav_back_forward back failed page=" + MusicNav.currentPage);
                    return;
                }
                MusicNav.forward();
                if (MusicNav.currentPage !== "moods") {
                    win.fail("nav_back_forward forward failed page=" + MusicNav.currentPage);
                    return;
                }
                win.pass("nav_back_forward");
            }
        },
        // 13: switch to Jellyfin server & verify queue preserved
        {
            name: "server_enter",
            run: function() {
                win.applySyntheticSource("jf-nas1");
                if (!MusicSources.isServer || MusicSources.current !== "jf-nas1" || MusicSources.tracks.length !== 3) {
                    win.fail("server_enter current=" + MusicSources.current + " tracks=" + MusicSources.tracks.length);
                    return;
                }
                if (MusicPlayer.current?.videoId !== win.queuedLocalTrackId || MusicPlayer.queue.count !== win.queuedCount) {
                    win.fail("server_enter did not preserve queue");
                    return;
                }
                win.pass("server_enter_preserves_queue");
            }
        },
        {
            name: "server_home",
            run: function() {
                win.clearFakeErrorIfNeeded();
                MusicSources.applyCatalog("jf-nas1", win.syntheticServerCatalog);
                if (win.assertActiveRouteLoaded("server_home", "home"))
                    win.pass("server_home");
            }
        },
        { name: "server_search", run: function() { MusicNav.go("search", { q: "Glass" }); } },
        { name: "check_server_search", run: function() { if (win.assertActiveRouteLoaded("server_search", "search")) win.pass("server_search"); } },
        { name: "server_album", run: function() { MusicNav.go("album", { id: "jf-nas1:album:Deep Echo", title: "Deep Echo" }); } },
        { name: "check_server_album", run: function() { if (win.assertActiveRouteLoaded("server_album", "album")) win.pass("server_album"); } },
        { name: "server_playlist", run: function() { MusicNav.go("playlist", { id: "jf-nas1:pl-1", title: "NAS Favorites" }); } },
        { name: "check_server_playlist", run: function() { if (win.assertActiveRouteLoaded("server_playlist", "playlist")) win.pass("server_playlist"); } },
        { name: "server_explore", run: function() { MusicNav.go("explore", {}); } },
        { name: "check_server_explore", run: function() { if (win.assertActiveRouteLoaded("server_explore", "explore")) win.pass("server_explore"); } },
        { name: "server_artist", run: function() { MusicNav.go("artist", { id: "jf-nas1:artist:Lina Moraes", title: "Lina Moraes" }); } },
        { name: "check_server_artist", run: function() { if (win.assertActiveRouteLoaded("server_artist", "artist")) win.pass("server_artist"); } },
        { name: "server_history", run: function() { MusicNav.go("history", {}); } },
        { name: "check_server_history", run: function() { if (win.assertActiveRouteLoaded("server_history", "history")) win.pass("server_history"); } },
        { name: "server_liked", run: function() { MusicNav.go("liked", {}); } },
        { name: "check_server_liked", run: function() { if (win.assertActiveRouteLoaded("server_liked", "liked")) win.pass("server_liked"); } },
        { name: "server_library_folder", run: function() { MusicNav.go("library", { tab: "folders", folder: "/nas/ambient" }); } },
        { name: "check_server_library_folder", run: function() { if (win.assertActiveRouteLoaded("server_library_folder", "library")) win.pass("server_library_folder"); } },
        { name: "server_moods", run: function() { MusicNav.go("moods", {}); } },
        { name: "check_server_moods", run: function() { if (win.assertActiveRouteLoaded("server_moods", "moods")) win.pass("server_moods"); } },
        // preferences & sources
        { name: "preferences", run: function() { MusicNav.go("preferences", {}); } },
        { name: "check_preferences", run: function() { if (win.assertActiveRouteLoaded("preferences", "preferences")) win.pass("preferences"); } },
        { name: "sources", run: function() { MusicSources.openSettings(); } },
        { name: "check_sources", run: function() { if (win.assertActiveRouteLoaded("sources", "sources")) win.pass("sources"); } },
        // server sheet (new server)
        {
            name: "server_sheet_open",
            run: function() {
                MusicSources.addServer("");
            }
        },
        {
            name: "server_sheet_check_and_close",
            run: function() {
                const item = win.assertServerSheetLoader("server_sheet_open", true);
                if (!item || item === true) return;
                if (typeof item.closed !== "function") {
                    win.fail("server_sheet_open missing closed() signal");
                    return;
                }
                item.closed();
                if (shell.serverSheetOpen) {
                    win.fail("server_sheet_open did not close on closed()");
                    return;
                }
                win.pass("server_sheet_new");
            }
        },
        // server sheet (edit existing server)
        {
            name: "server_sheet_edit_open",
            run: function() {
                MusicSources.addServer("jf-nas1");
            }
        },
        {
            name: "server_sheet_edit_check_and_close",
            run: function() {
                const item = win.assertServerSheetLoader("server_sheet_edit", true);
                if (!item || item === true) return;
                if ("serverId" in item && item.serverId !== "jf-nas1") {
                    win.fail("server_sheet_edit expected serverId=jf-nas1 got=" + item.serverId);
                    return;
                }
                item.closed();
                if (shell.serverSheetOpen) {
                    win.fail("server_sheet_edit did not close");
                    return;
                }
                win.pass("server_sheet_edit");
            }
        },
        // switch back to online and confirm queue preserved
        {
            name: "back_to_online",
            run: function() {
                MusicSources.select("online", true);
            }
        },
        {
            name: "check_back_to_online",
            run: function() {
                if (!MusicSources.online) {
                    win.fail("back_to_online MusicSources.online is false");
                    return;
                }
                if (MusicPlayer.current?.videoId !== win.queuedLocalTrackId || MusicPlayer.queue.count !== win.queuedCount) {
                    win.fail("back_to_online queue lost current=" + (MusicPlayer.current?.videoId || "") + " count=" + MusicPlayer.queue.count);
                    return;
                }
                if (win.assertActiveRouteLoaded("back_to_online", "home"))
                    win.pass("back_to_online_preserves_queue");
                win.done = true;
                Qt.exit(0);
            }
        }
    ]

    Timer {
        id: driver
        interval: 120
        repeat: true
        running: !win.done && !win.failed
        onTriggered: {
            if (win.stepIndex >= win.steps.length) {
                win.done = true;
                Qt.exit(0);
                return;
            }
            const step = win.steps[win.stepIndex++];
            try {
                step.run();
            } catch (e) {
                win.fail(step.name + " exception: " + e);
            }
        }
    }
}
