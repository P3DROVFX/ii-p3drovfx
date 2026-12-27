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
    width: 1120
    height: 740
    visible: true
    property int stage: 0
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
    Component { id: onlinePage; PlaylistPage {} }
    Loader { id: view; anchors.fill: parent; active: false; sourceComponent: SourceCollectionView {} }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (!MusicStore.preferencesReady) return;
            if (win.stage === 0) {
                MusicStore.mixer = true;
                MusicStore.mixAlways = false;
                MusicStore.mixOrder = false;
                MusicSources.current = "local";
                MusicSources.tracks = [0, 1, 2].map(i => ({videoId: "mix_t" + i, title: "Track " + i, duration: 60}));
                MusicSources.playlists = [{id: "pl:sample", title: "Sample", videoIds: ["mix_t0", "mix_t1", "mix_t2", "missing"]}];
                MusicNav.openPlaylist("Sample", "pl:sample");
                view.active = true;
                win.stage++;
                return;
            }
            const page = view.item;
            if (win.stage === 1 && MusicMix.available && page) {
                win.check("only playable entries enter the set", page.raw.length === 3 && page.count === 4);
                const toggle = win.findItem(page.headerItem, "MixPlaylistPill");
                win.check("local Mix button", !!toggle && toggle.visible && toggle.width > 0);
                const chips = win.findItem(page.headerItem, "MusicChipRow");
                win.check("space after sort controls", !!chips && page.headerItem.height - chips.y - chips.height >= MusicStyle.gap);
                page.sort = "title";
                toggle.toggled(true);
                MusicMix.moveTrack(page.collectionId, page.raw, 2, 1);
                win.stage++;
            } else if (win.stage === 2 && page.mixEnabled) {
                win.check("display follows mix", page.tracks.map(t => t.videoId).join() === "mix_t0,mix_t2,mix_t1,missing");
                win.check("transition row", !!win.findItem(page.contentItem, "MixTransitionRow"));
                win.check("toolbar", win.findItem(page.headerItem, "MixToolbar")?.visible);
                win.width = 520;
                win.stage++;
            } else if (win.stage === 3) {
                const toggle = win.findItem(page.headerItem, "MixPlaylistPill");
                win.check("compact layout", toggle.compact && toggle.mapToItem(page, 0, 0).x + toggle.width <= page.width);
                toggle.toggled(false);
                win.check("regular list restored", !page.mixEnabled && page.count === 4);
                view.sourceComponent = onlinePage;
                win.stage++;
            } else if (win.stage === 4) {
                win.check("shared online page loads", view.status === Loader.Ready && !!page);
                console.info("ALL PASS");
                Qt.quit();
            }
        }
    }
}
