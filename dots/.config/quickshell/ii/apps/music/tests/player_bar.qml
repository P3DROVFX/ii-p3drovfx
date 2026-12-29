//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.music

// A song with a long list of artists stays inside its zone of the player bars, also after the
// window was wide. Run with run_test.py.
ApplicationWindow {
    id: win
    visible: true
    width: 1800; height: 240
    property int step: 0
    property bool failed: false
    property bool shortName: false
    readonly property var widths: [1800, 1100, 1000, 1500, 1050]

    MusicPlayerBar { id: bar; width: win.widths[win.step] ?? 1050; height: MusicStyle.playerBarHeight }
    MusicPlayerBarCompact { id: compact; y: 120; width: Math.round(bar.width / 2); height: 64 }

    function find(item: var, test: var): var {
        if (test(item)) return item;
        for (const child of item.children) {
            const hit = find(child, test);
            if (hit) return hit;
        }
        return null;
    }
    function check(name: string, host: var): void {
        const links = find(host, i => i.normalizedArtists !== undefined);
        // Its zone is the item that opens Now playing: the first one with the cover beside the text.
        let zone = links;
        while (zone.parent && !find(zone, i => i.fallbackBackground !== undefined)) zone = zone.parent;
        const over = links.mapToItem(zone, links.width, 0).x - zone.width;
        const cut = links.implicitWidth > links.width + 0.5;
        const ok = links.width > 60 && over <= 0.5 && !(win.shortName && cut && host === bar);
        if (!ok) failed = true;
        console.info((ok ? "PASS " : "FAIL ") + name + " bar=" + host.width + " links=" + Math.round(links.width)
            + "/" + Math.round(links.implicitWidth) + " over=" + Math.round(over) + " cut=" + cut);
    }
    Component.onCompleted: MusicPlayer.playCollection([{ title: "white tee", videoId: "v1", durationMs: 132000, artists:
        ["Lil Peep", "Lil Tracy", "Gustav Ahr", "Jazz Butler", "Braden Morgan", "Benjamin Gibbard", "Jimmy Tamborello"] }],
        0, "Test", "", "", null)
    Timer {
        interval: 400; running: true; repeat: true
        onTriggered: {
            if (!bar.isCompact) win.check("wide", bar);
            win.check("compact", compact);
            if (++win.step < win.widths.length) return;
            if (!win.shortName) {
                // And a short one is shown whole, where there is room for it.
                win.shortName = true;
                MusicPlayer.playCollection([{ title: "Answer", videoId: "v2", artists: ["Tyler, The Creator"], durationMs: 230000 }], 0, "Test", "", "", null);
                win.step = 1;
                return;
            }
            console.info(win.failed ? "FAILED" : "ALL PASS");
            Qt.quit();
        }
    }
}
