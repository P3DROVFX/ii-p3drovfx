//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
import QtQuick
import Quickshell
import qs.music
import "music/MusicStatsLogic.js" as Logic

// Play counts: the pure log and the clock observer of MusicStats. Run by test_stats.py.
ShellRoot {
    id: root
    function check(ok, name): void { console.warn((ok ? "PASS " : "FAIL ") + name); }

    function logic(): void {
        const jan = new Date(2026, 0, 15).getTime();
        const dec = new Date(2026, 11, 15).getTime();
        const d = Logic.empty();
        const a = { id: "a", title: "A", artists: ["X", "Y"], artistIds: ["ix", "iy"], cover: "c", duration: 200 };
        Logic.addPlay(d, a, jan);
        Logic.addPlay(d, a, dec);
        Logic.addPlay(d, { id: "b", title: "B", artists: ["Y"], artistIds: ["iy"], duration: 100 }, dec);
        Logic.addPlay(d, { id: "b", title: "B", artists: ["Y"], artistIds: ["iy"], duration: 100 }, dec);
        Logic.addSeconds(d, "a", 90, dec);
        check(Logic.countsAfter(200) === 100 && Logic.countsAfter(1000) === 240 && Logic.countsAfter(30) === 20, "counts_after");
        check(Logic.topTracks(d, "2026-12", 5)[0].videoId === "b" && Logic.topTracks(d, "2026-12", 5)[1].playCount === 1, "month_ranking");
        check(Logic.topTracks(d, "2025", 5).length === 0 && Logic.topTracks(d, "2026", 1).length === 1, "year_and_limit");
        const top = Logic.topArtists(d, "all", 5);
        check(top[0].title === "Y" && top[0].plays === 4 && top[0].browseId === "iy", "artists");
        const t = Logic.totals(d, "2026-12");
        check(t.seconds === 90 && t.plays === 3 && t.tracks === 2 && t.artists === 2, "totals");
        Logic.addPlay(d, { id: "local:x", title: "L", artists: ["Z"], duration: 60 }, dec);
        check(Logic.topTracks(d, "all", 5, id => id === "a").length === 1
            && Logic.totals(d, "all", "local").plays === 1 && Logic.totals(d, "all", "online").plays === 4, "source_filter");
        const old = Logic.empty(), now = dec;
        for (let i = 0; i < 3; i++) Logic.addPlay(old, a, now - 90 * 86400000);
        for (let i = 0; i < 2; i++) Logic.addPlay(old, { id: "n", title: "N", artists: ["X"] }, now - 5 * 86400000);
        check(Logic.forgotten(old, 9, null, now).map(t => t.videoId).join() === "a"
            && Logic.newFinds(old, 9, null, now).map(t => t.videoId).join() === "n", "smart_lists");
        check(Object.keys(Logic.parse("{broken").tracks).length === 0
            && Logic.parse(JSON.stringify(d)).tracks.a.n === 2, "parse");
        Logic.setEpisode(d, "e", 5000, 3600000, dec);
        const early = !d.episodes.e;
        Logic.setEpisode(d, "e", 900000, 3600000, dec);
        const kept = d.episodes.e?.p === 900000;
        Logic.setEpisode(d, "e", 3590000, 3600000, dec);
        check(early && kept && !d.episodes.e, "episode_mark");
    }

    // Plays `seconds` of a track, one second per tick.
    function listen(id, seconds, extra): void {
        MusicPlayer.positionMs = 0;
        MusicPlayer.current = Object.assign({ videoId: id, title: id, artists: ["X"], durationMs: 100000 }, extra || {});
        MusicPlayer.durationMs = MusicPlayer.current.durationMs;
        MusicPlayer.trackSerial++;
        MusicPlayer.state = "playing";
        MusicPlayer.positionMs = 1;
        for (let i = 1; i <= seconds; i++) MusicPlayer.positionMs = i * 1000;
    }

    function observer(): void {
        MusicIntegrations.ready = true;
        MusicStats.reset();
        listen("short", 20);
        check(MusicStats.playsOf("short") === 0, "skip_is_not_a_play");
        listen("full", 60);
        listen("full", 60);
        check(MusicStats.playsOf("full") === 2, "half_is_a_play");
        listen("seeked", 5);
        MusicPlayer.positionMs = 90000;
        check(MusicStats.playsOf("seeked") === 0, "seek_is_not_listening");
        listen("ep", 60, { isEpisode: true, durationMs: 3600000 });
        MusicPlayer.state = "paused";
        check(MusicStats.episodePosition("ep") === 60000 && MusicStats.playsOf("ep") === 0, "episode_resume");
        MusicStats.save();
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        property int tries: 0
        onTriggered: {
            if (!MusicStats.ready && tries++ < 50) return;
            running = false;
            root.check(MusicStats.ready && MusicStats.writable, "ready");
            root.logic();
            root.observer();
            console.warn("DONE");
            Qt.exit(0);
        }
    }
}
