//@ pragma UseQApplication
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
// Relief Now Playing: screenshots of its states, and the measures the design asks for.
// Needs a GPU scene graph: MUSIC_KWIN=<socket of kwin_wayland --virtual>.
// Env: RELIEF_STILL (reduced motion), RELIEF_OUT (folder for the pictures), RELIEF_CASES (names, comma separated; all when
// empty), RELIEF_COVERS (folder with neon.png, c0.png … c7.png), RELIEF_COLORS (JSON of m3 colours).
import QtQuick
import Quickshell
import qs.modules.common
import qs.services
import qs.music

ShellRoot {
    id: test
    property var window
    property int step: -1
    property int failures: 0
    readonly property string out: Quickshell.env("RELIEF_OUT") || ""
    readonly property string covers: Quickshell.env("RELIEF_COVERS") || ""
    function check(name: string, ok: bool, got): void {
        if (!ok) test.failures++;
        console.info((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " got " + JSON.stringify(got)));
    }
    function each(item, match, run): void {
        if (!item || item.visible === false) return;
        if (match(item)) run(item);
        for (const c of item.children || []) test.each(c, match, run);
    }
    function find(match): var {
        let hit = null;
        test.each(test.window.contentItem, i => !hit && match(i), i => hit = i);
        return hit;
    }
    readonly property var songs: [
        ["Luz de Neon", "Clara Ventura", 176, "neon"], ["Ferrugem", "Os Tardes", 221, "c0"], ["Mares do Sul", "Tide Avenue", 242, "c1"],
        ["Estática", "Ruído Branco", 178, "c2"], ["Campo Aberto", "Odara", 195, "c3"], ["Horizonte Fino", "Tide Avenue", 213, "c4"],
        ["Violeta", "Lumen", 188, "c5"], ["Farol", "Clara Ventura", 201, "c6"], ["Breu", "Lumen", 240, "c7"]]
    readonly property var verses: ["A cidade acende devagar", "e eu conto as janelas pra não te ligar", "Luz de neon no teu olhar",
        "pinta de azul o que eu não sei falar", "Se a noite for curta demais", "eu guardo o resto num refrão", "", "Volta e me diz que ainda é cedo para a gente se perder de novo nessa avenida"]

    function relief(): var { return test.find(i => i.aside !== undefined && i.shownRatio !== undefined); }
    function setSong(title: string, cover: string): void {
        const row = Object.assign({}, MusicPlayer.current, { title: title, coverUrl: cover ? "file://" + test.covers + "/" + cover + ".png" : "" });
        MusicPlayer.current = row;
    }
    function lyrics(): void {
        test.each(test.window.contentItem, i => i.verseSize !== undefined, r => {
            for (const c of r.children) if (c.sourceSyncedLines !== undefined)
                c.sourceSyncedLines = test.verses.map((t, i) => ({ time: 111 + (i - 2) * 6 + 5, text: t }));
        });
    }
    function base(w: int, h: int): void {
        window.width = w;
        window.height = h;
        MusicPlayer.state = "playing";
        MusicPlayer.durationMs = 176000;
        MusicPlayer.positionMs = 123000;
        MusicStore.nowPlayingTab = "";
        test.setSong("Luz de Neon", "neon");
    }
    function centred(): void {
        // Icon and words are one group in the middle of their button.
        let worst = 0, count = 0;
        test.each(test.window.contentItem, i => i.wheelVolume !== undefined && i.contentItem, b => {
            const g = b.contentItem.children[0];
            if (!g || g.width <= 0) return;
            const c = g.mapToItem(b, g.width / 2, g.height / 2);
            worst = Math.max(worst, Math.abs(c.x - b.width / 2), Math.abs(c.y - b.height / 2));
            count++;
        });
        test.check("contents are centred in " + count + " buttons (" + worst.toFixed(3) + " px)", count >= 12 && worst <= 0.5, worst);
    }
    // name, prepare, [then: checks before the picture]
    readonly property var cases: [
        ["title", () => test.base(1280, 800), () => {
            const r = test.relief(), t = test.find(i => i.arrange !== undefined);
            test.check("opens on the title", MusicStore.nowPlayingTab === "", MusicStore.nowPlayingTab);
            test.check("a short title is 172 px", t.size === 172, t.size);
            test.check("the island is at its place", Math.abs(r.peakX - 884) < 1 && Math.abs(r.peakY - 330) < 1 && Math.abs(r.peakR - 244) < 1, [r.peakX, r.peakY, r.peakR]);
            test.centred();
        }],
        ["paused", () => { test.base(1280, 800); MusicPlayer.state = "paused"; }, () => {
            const m = test.find(i => i.settling !== undefined && i.pulse !== undefined && i.step !== undefined);
            const s = test.find(i => i.scrubbed !== undefined && i.amplitude !== undefined && i.endless !== undefined);
            test.check("paused: nothing ticks", !m.ticking && m.pulse === 0 && m.beat === 0, [m.ticking, m.pulse, m.beat]);
            test.check("paused: the wave is flat", s.amplitude === 0, s.amplitude);
            s.scrubbed(0.5);
            test.check("dragging moves the marker", Math.abs(s.ratio - 0.5) < 0.001, s.ratio);
            s.released();
            test.check("release seeks", Math.abs(MusicPlayer.positionMs - 88000) < 1, MusicPlayer.positionMs);
        }],
        ["lyrics", () => { test.base(1280, 800); MusicStore.nowPlayingTab = "lyrics"; lyricsSoon.start(); }, () => {
            const r = test.relief();
            test.check("the island moved aside", Math.abs(r.asideX - 272) < 1.5 && Math.abs(r.asideY - 272) < 1.5 && Math.abs(r.asideR - 184) < 1, [r.asideX, r.asideY, r.asideR]);
        }],
        ["lyrics-long", () => { test.base(1280, 800); MusicPlayer.positionMs = 147000; MusicStore.nowPlayingTab = "lyrics"; lyricsSoon.start(); }],
        ["lyrics-browse", () => { test.base(1280, 800); MusicStore.nowPlayingTab = "lyrics"; lyricsSoon.start(); browseSoon.start(); }],
        ["lyrics-none", () => { test.base(1280, 800); MusicStore.nowPlayingTab = "lyrics"; }],
        ["queue", () => { test.base(1280, 800); MusicStore.nowPlayingTab = "queue"; }, () => {
            const q = test.find(i => i.beginDrag !== undefined && i.topAt !== undefined);
            test.check("the queue starts at the next song", q.upcoming === 8, q.upcoming);
            q.beginDrag(1, 120);
            q.pointerY = 120 + 69 * 2;
            q.updateDrag();
            q.endDrag();
            const order = [1, 2, 3, 4].map(i => MusicPlayer.queue.get(i).title).join(",");
            test.check("dragging reorders", order === "Ferrugem,Estática,Campo Aberto,Mares do Sul", order);
            MusicPlayer.queueMove(4, 2);
        }],
        ["related", () => { test.base(1280, 800); MusicStore.nowPlayingTab = "related"; lyricsSoon.start(); }],
        ["long-title", () => { test.base(1280, 800); test.setSong("Everything I Wanted to Say Before the Lights Went Out Tonight in the City", "c6"); }],
        ["mid-title", () => { test.base(1280, 800); test.setSong("Os Últimos Românticos", "c7"); }],
        ["long-title-panel", () => { test.base(1280, 800); test.setSong("Everything I Wanted to Say Before the Lights Went Out", "c3"); MusicStore.nowPlayingTab = "queue"; }],
        ["no-cover", () => { test.base(1280, 800); test.setSong("Luz de Neon", ""); }],
        ["endless", () => { test.base(1280, 800); MusicPlayer.durationMs = 0; }],
        ["wide", () => test.base(1920, 1080)],
        ["wide-queue", () => { test.base(1920, 1080); MusicStore.nowPlayingTab = "queue"; }],
        ["narrow", () => test.base(1000, 720)],
        ["narrow-queue", () => { test.base(1000, 720); MusicStore.nowPlayingTab = "queue"; }],
        ["low", () => test.base(1280, 600)],
        ["low-queue", () => { test.base(1280, 600); MusicStore.nowPlayingTab = "queue"; }],
        ["small", () => test.base(480, 760)]
    ]
    readonly property var wanted: (Quickshell.env("RELIEF_CASES") || "").split(",").filter(Boolean)
    readonly property var run: wanted.length ? cases.filter(c => wanted.includes(c[0])) : cases
    function related(): void {
        test.each(test.window.contentItem, i => i.columns !== undefined && i.origin !== undefined, r => {
            for (const c of r.children) if (c.sourceItems !== undefined) {
                c.sourceLoading = false;
                c.sourceItems = [{ videoId: "local:21", title: "Mares do Sul", artists: ["Tide Avenue"], thumbnail: "file://" + test.covers + "/c1.png" },
                    { type: "artist", title: "Odara", browseId: "x", thumbnail: "file://" + test.covers + "/c3.png" },
                    { type: "artist", title: "Tide Avenue", browseId: "y", thumbnail: "file://" + test.covers + "/c4.png" },
                    { videoId: "local:22", title: "Estática", artists: ["Ruído Branco"], thumbnail: "file://" + test.covers + "/c2.png" },
                    { type: "playlist", title: "Noite Elétrica", browseId: "z", thumbnail: "file://" + test.covers + "/c5.png" },
                    { type: "album", title: "Farol e outras luzes", browseId: "w", thumbnail: "file://" + test.covers + "/c6.png" }];
            }
        });
    }
    Timer { id: lyricsSoon; interval: 250; onTriggered: { test.lyrics(); test.related(); } }
    Timer { id: browseSoon; interval: 900; onTriggered: test.find(i => i.verseSize !== undefined)?.browse() }

    Component.onCompleted: {
        const entry = Qt.createComponent("music.qml");
        if (entry.status !== Component.Ready) {
            console.error(entry.errorString());
            Qt.callLater(() => Qt.exit(1));
            return;
        }
        window = entry.createObject(test).window;
        window.width = 1280;
        window.height = 800;
    }
    Timer {
        running: test.step < 0
        repeat: true
        interval: 100
        onTriggered: {
            if (!test.window || !MusicStore.preferencesReady) return;
            const colors = JSON.parse(Quickshell.env("RELIEF_COLORS") || "{}");
            for (const k in colors) Appearance.m3colors[k] = colors[k];
            if (Quickshell.env("RELIEF_STILL")) Config.options.appearance.animationMultiplier = 0;
            test.songs.forEach((s, i) => MusicPlayer.queue.append(MusicPlayer.normalizeTrack({ videoId: "local:" + i, title: s[0], artists: [s[1]], duration: s[2],
                thumbnail: "file://" + test.covers + "/" + s[3] + ".png", coverUrl: "file://" + test.covers + "/" + s[3] + ".png" }, "Seu Mix")));
            MusicPlayer.applyCurrentFromQueue(0);
            MusicPlayer.bumpQueueVersion();
            MusicStore.npStyle = "relief";
            MusicStore.nowPlayingTab = "queue";
            MusicStore.nowPlayingOpen = true;
            test.step = 0;
            test.next();
        }
    }
    function next(): void {
        if (test.step >= test.run.length) {
            console.info(test.failures === 0 ? "RESULT PASS" : "RESULT FAIL " + test.failures);
            Qt.exit(test.failures === 0 ? 0 : 1);
            return;
        }
        if (test.step > 0 || test.wanted.length) test.run[test.step][1]();
        else Qt.callLater(test.run[0][1]);
        settle.restart();
    }
    Timer {
        id: settle
        interval: Number(Quickshell.env("RELIEF_WAIT") || 1900)
        onTriggered: {
            const c = test.run[test.step];
            const done = () => { if (c.length > 2) c[2](); test.step++; test.next(); };
            if (!test.out) return done();
            test.window.contentItem.children[0].grabToImage(r => {
                r.saveToFile(test.out + "/" + c[0] + ".png");
                done();
            });
        }
    }
}
