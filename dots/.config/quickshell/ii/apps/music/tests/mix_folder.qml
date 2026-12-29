//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.music

// Run via run_test.py with MUSIC_ISOLATE_XDG=1 and MUSIC_SEED_MIX=1.
ApplicationWindow {
    id: win
    width: 1280
    height: 900
    visible: true
    color: "#1c1410"
    property int stage: 0
    property int waited: 0
    property int swaps: 0
    property int swapsWithRows: 0
    function check(label, ok) {
        if (!ok) {
            console.error("FAIL " + label);
            Qt.exit(1);
        } else console.info("PASS " + label);
    }
    function findItem(item, name) {
        if (String(item).startsWith(name + "_")) return item;
        for (const child of item.children) {
            const found = findItem(child, name);
            if (found) return found;
        }
        return null;
    }
    function ids(list) { return list.map(t => t.videoId).join(); }
    Loader { id: view; anchors.fill: parent; active: false; sourceComponent: SourceLibraryView {} }
    Timer {
        interval: 150
        repeat: true
        running: true
        onTriggered: {
            if (!MusicStore.preferencesReady) return;
            const page = view.item;
            const pill = page?.headerItem ? win.findItem(page.headerItem, "MixPlaylistPill") : null;
            if (win.stage === 0) {
                MusicStore.mixer = true;
                MusicStore.mixAlways = false;
                MusicStore.mixOrder = false;
                MusicSources.current = "local";
                MusicSources.folders = [{ path: "/music" }];
                const dirs = ["/music", "/music", "/music/日本", "/music/音楽", "/music/音楽"];
                MusicSources.tracks = dirs.map((dir, i) => ({ videoId: "mix_t" + i, title: "Track " + i, artist: "Someone", duration: 60, format: "mp3", folder: dir }));
                MusicNav.go("folder", { id: "local:folder:/music", title: "music" });
                win.check("a folder opens in the library", MusicNav.currentPage === "library" && MusicNav.currentArgs.folder === "/music");
                view.active = true;
                win.stage++;
            } else if (win.stage === 1 && MusicMix.available && page && page.count > 0) {
                win.check("Mix in an open folder", !!pill && pill.visible && pill.width > 0);
                win.check("files of this folder only", page.count === 2 && !page.mixEnabled);
                page.delegateChanged.connect(() => { win.swaps++; if (page.count > 0) win.swapsWithRows++; });
                pill.toggled(true);
                win.stage++;
            } else if (win.stage === 2 && page.mixEnabled && page.count === 5) {
                win.check("the set has the subfolders", win.ids(page.tracks) === "mix_t0,mix_t1,mix_t2,mix_t3,mix_t4");
                win.check("transition rows", !!win.findItem(page.contentItem, "MixTransitionRow"));
                win.check("toolbar", win.findItem(page.headerItem, "MixToolbar")?.visible);
                MusicMix.moveTrack(page.mixPlaylistId, page.raw, 4, 0);
                win.stage++;
            } else if (win.stage === 3 && page.tracks[0].videoId === "mix_t4") {
                if (++win.waited < 6) return;
                win.check("rows follow the order", page.rowData[0].videoId === "mix_t4" && page.count === 5);
                page.playFolder(page.tracks, 1);
                const cur = MusicPlayer.current;
                win.check("plays as this folder", cur?.videoId === "mix_t0" && cur.sourceId === page.mixPlaylistId && cur.sourcePage === "folder");
                const target = MusicNav.sourceTargetOf(Object.assign({}, cur, { videoId: "local:x" }));
                win.check("leads back to the folder", target?.page === "folder" && target.id === "local:folder:/music");
                const shot = Quickshell.env("MUSIC_SHOT");
                if (shot) page.grabToImage(r => r.saveToFile(shot));
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 4 && ++win.waited > 6) {
                page.openFolder("/music/音楽");
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 5 && ++win.waited > 3) {
                win.check("another folder is another set", !page.mixEnabled && page.count === 2 && pill.visible);
                pill.toggled(true);
                MusicMix.moveTrack(page.mixPlaylistId, page.raw, 1, 0);
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 6 && ++win.waited > 6) {
                win.check("its own order", win.ids(page.tracks) === "mix_t4,mix_t3");
                page.openFolder("/music/日本");
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 7 && ++win.waited > 6) {
                win.check("one song has nothing to mix", !page.mixEnabled && page.count === 1 && !pill.visible);
                page.openFolder("");
                win.check("no Mix over all folders", !page.mixEnabled && page.mixPlaylistId === "");
                page.openFolder("/music");
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 8 && ++win.waited > 3) {
                win.check("the first folder kept its set", page.mixEnabled && page.count === 5 && page.tracks[0].videoId === "mix_t4");
                // Another page takes the route away from this one while its mixed rows are on screen.
                MusicNav.go("preferences");
                win.check("leaves with Mix on", !page.mixEnabled);
                MusicNav.back();
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 9 && ++win.waited > 6) {
                win.check("and comes back to it", page.mixEnabled && page.count === 5 && page.tracks[0].videoId === "mix_t4");
                pill.toggled(false);
                win.waited = 0;
                win.stage++;
            } else if (win.stage === 10 && ++win.waited > 3) {
                win.check("back to the files", !page.mixEnabled && page.count === 2);
                page.tab = "albums";
                win.check("rows only change their looks while the list is empty", win.swaps > 4 && win.swapsWithRows === 0);
                win.check("no set in other tabs", page.mixPlaylistId === "" && page.raw.length === 0);
                console.info("ALL PASS");
                Qt.quit();
            }
        }
    }
}
