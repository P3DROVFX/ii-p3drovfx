//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Screenshot harness for visual comparison with the prototype frames.
// Env: MUSIC_SHOT (png), MUSIC_W, MUSIC_H, MUSIC_STYLE (rail|dock), MUSIC_DOCK (dock style), MUSIC_PAGE,
// MUSIC_PLAYING=1 (fake current track from the home), MUSIC_WAIT (ms after ready).
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common.widgets
import qs.music

ShellRoot {
    id: test
    property var window
    property bool armed: false

    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.quit();
            return;
        }
        window = entry.createObject(test).window;
        window.width = Number(Quickshell.env("MUSIC_W") || 1280);
        window.height = Number(Quickshell.env("MUSIC_H") || 800);
    }

    Timer {
        running: true
        repeat: true
        interval: 100
        onTriggered: {
            if (!test.window || !MusicStore.preferencesReady || test.armed) return;
            const status = MusicStore.homeStatus;
            if (status === "idle" || status === "loading") return;
            test.armed = true;
            const style = Quickshell.env("MUSIC_STYLE");
            if (style) MusicStore.homeStyle = style;
            const dockStyle = Quickshell.env("MUSIC_DOCK");
            if (dockStyle) MusicStore.dockStyle = dockStyle;
            const npStyle = Quickshell.env("MUSIC_NPSTYLE");
            if (npStyle) MusicStore.npStyle = npStyle;
            const page = Quickshell.env("MUSIC_PAGE");
            // MUSIC_ARGS is JSON; MUSIC_SCROLL scrolls the page after it settles.
            if (page) MusicNav.go(page, JSON.parse(Quickshell.env("MUSIC_ARGS") || "{}"));
            // MUSIC_SELECT=n picks the first n songs of the home (rows of the same songs light up).
            if (Quickshell.env("MUSIC_AMBIENT")) MusicStore.ambientOpen = true;
            const pickCount = Number(Quickshell.env("MUSIC_SELECT") || 0);
            if (pickCount > 0) Qt.callLater(() => MusicSelection.add([].concat(...Array.from(MusicStore.homeData?.sections || []).map(s => Array.from(s.items || []))).filter(i => i.videoId).slice(0, pickCount)));
            if (Quickshell.env("MUSIC_PLAYING") === "1") {
                const songs = [].concat(...Array.from(MusicStore.homeData?.sections || []).map(s => Array.from(s.items || []))).filter(i => i.videoId);
                if (songs.length) {
                    MusicPlayer.current = MusicPlayer.normalizeTrack(songs[0], "Mix");
                    MusicPlayer.state = "paused";
                    MusicPlayer.durationMs = 176000;
                    MusicPlayer.positionMs = 86000;
                }
            }
            if (Quickshell.env("MUSIC_MENU") === "1") {
                const first = (MusicStore.homeData?.sections || [])[1]?.items?.[0];
                Qt.callLater(() => MusicStore.openMenu("track", first, null, 560, 420));
            }
            // MUSIC_SHEET=kind opens a side sheet; MUSIC_DIALOG=1 the delete dialog.
            const sheet = Quickshell.env("MUSIC_SHEET");
            if (sheet) {
                const song = [].concat(...Array.from(MusicStore.homeData?.sections || []).map(s => Array.from(s.items || []))).find(i => i.videoId);
                Qt.callLater(() => MusicStore.openSheet(sheet, { item: song, playlistId: "PLx", title: "Para codar" }));
            }
            // MUSIC_SERVER=1 opens the add-server sheet.
            if (Quickshell.env("MUSIC_SERVER") === "1")
                Qt.callLater(() => MusicSources.addServer(""));
            if (Quickshell.env("MUSIC_DIALOG") === "1")
                Qt.callLater(() => MusicStore.deletePlaylist("PLx", "Para codar", 12));
            // MUSIC_NP=queue|lyrics|related opens Now Playing on that tab (needs MUSIC_PLAYING=1).
            const np = Quickshell.env("MUSIC_NP");
            if (np) {
                // The fixture has no integrations: say that the session is not private (recommendations).
                MusicIntegrations.ready = true;
                MusicIntegrations.prefs = { private: false };
                const songs = [].concat(...Array.from(MusicStore.homeData?.sections || []).map(s => Array.from(s.items || []))).filter(i => i.videoId);
                for (const t of songs.slice(0, 8)) MusicPlayer.queue.append(MusicPlayer.normalizeTrack(t, "Mix"));
                MusicPlayer.applyCurrentFromQueue(Number(Quickshell.env("MUSIC_NP_INDEX") || 0));
                // MUSIC_POS (ms) and MUSIC_STATE=playing|paused place the clock (lyrics mid-song).
                if (Quickshell.env("MUSIC_POS")) MusicPlayer.positionMs = Number(Quickshell.env("MUSIC_POS"));
                if (Quickshell.env("MUSIC_STATE")) MusicPlayer.state = Quickshell.env("MUSIC_STATE");
                // MUSIC_ERROR=code[:detail] shows the playback error banner.
                if (Quickshell.env("MUSIC_ERROR")) {
                    const [kind, detail] = Quickshell.env("MUSIC_ERROR").split(":");
                    MusicPlayer.error = { kind: kind, message: detail || kind };
                    MusicPlayer.state = "error";
                }
                // MUSIC_LYRICS_TR=code translates the lyrics (needs network).
                if (Quickshell.env("MUSIC_LYRICS_TR")) MusicStore.lyricsTranslation = Quickshell.env("MUSIC_LYRICS_TR");
                MusicStore.nowPlayingTab = np === "none" ? "" : np;
                // MUSIC_NP_SHEET=1 opens the overlaid panel (narrow windows) on the queue.
                if (Quickshell.env("MUSIC_NP_SHEET") === "1") MusicStore.queuePanelPending = true;
                // MUSIC_LIKED=yes|no sets the playing track's like state.
                if (Quickshell.env("MUSIC_LIKED")) MusicStore.setMap("likes", MusicPlayer.current?.videoId || "", Quickshell.env("MUSIC_LIKED"));
                MusicStore.nowPlayingOpen = true;
                // Marquee and curtain open on the player: ask for the tab again.
                MusicStore.nowPlayingTab = np === "none" ? "" : np;
            }
            // MUSIC_TOUR=page,page,… visits each page 1.5 s apart (RAM probe; sample PSS after).
            const tour = (Quickshell.env("MUSIC_TOUR") || "").split(",").filter(x => x);
            tour.forEach((pg, i) => tourTimer.createObject(test, { interval: 1500 * (i + 1), page: pg }));
            if (Quickshell.env("MUSIC_TOAST") === "1")
                MusicStore.toast("Added to queue", "queue_music", "info", "Undo", null);
            shotTimer.start();
        }
    }

    // The visible Flickable with the most content: the page's scroller.
    function biggestFlickable(item): var {
        let best = null;
        const walk = it => {
            if (!it || !it.visible) return;
            if (it instanceof Flickable && (!best || it.contentHeight > best.contentHeight)) best = it;
            for (const c of it.children) walk(c);
        };
        walk(item);
        return best;
    }

    Timer {
        id: shotTimer
        interval: Number(Quickshell.env("MUSIC_WAIT") || 6000)
        onTriggered: {
            const scrollY = Number(Quickshell.env("MUSIC_SCROLL") || 0);
            if (scrollY > 0) {
                const f = test.biggestFlickable(test.window.contentItem);
                if (f) f.contentY = Math.min(scrollY, Math.max(0, f.contentHeight - f.height));
            }
            const path = Quickshell.env("MUSIC_SHOT");
            test.window.contentItem.children[0].grabToImage(result => {
                result.saveToFile(path);
                console.info("shot saved", path);
                // Popups live in the window overlay; save it separately to composite.
                const overlay = test.window.Overlay.overlay;
                if (overlay && overlay.children.length) {
                    overlay.grabToImage(o => {
                        o.saveToFile(path.replace(/\.png$/, "-overlay.png"));
                        Qt.quit();
                    });
                } else {
                    Qt.quit();
                }
            });
        }
    }
    Component {
        id: tourTimer
        Timer {
            property string page: ""
            running: true
            onTriggered: {
                const [name, id] = page.split(":");
                MusicNav.go(name, id ? { id: id, title: id } : {});
            }
        }
    }
}
