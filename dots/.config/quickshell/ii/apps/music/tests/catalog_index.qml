//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Offline smoke and QML benchmark for MusicCatalogIndex.searchTracks(query, limit).
// Uses MUSIC_FAKE=empty and a synthetic 20,000-track catalog in isolated XDG dirs.
// No screenshots, no IPC, no network, no graphical shell.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music
import "legacy_bench/SourceHelpers.js" as LegacySH

ApplicationWindow {
    id: win
    visible: false
    width: 320
    height: 240

    readonly property bool runLegacyBench: Quickshell.env("CATALOG_BENCH_LEGACY") === "1"
    property bool done: false
    property bool failed: false
    property int stepIndex: 0
    property int catalogSize: 20000
    property var localCatalog: null
    property var serverCatalog: null

    readonly property var syntheticSources: ({
        folders: [
            { path: "/music/rock", count: 10000, offline: false },
            { path: "/music/mpb", count: 10000, offline: false }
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
            skipShort: false,
            quality: "original",
            report: false
        },
        scanning: false
    })

    function assertTrue(cond, msg) {
        if (!cond) {
            failed = true;
            done = true;
            console.log("FAIL " + msg);
            Qt.exit(1);
        }
        return cond;
    }

    function pass(name) {
        console.log("PASS " + name);
    }

    function idsOf(list) {
        const out = [];
        for (let i = 0; i < (list || []).length; i++) {
            const item = list[i];
            out.push(String((item && (item.videoId || item.id)) || ""));
        }
        return out;
    }

    function sameIds(a, b) {
        if (a.length !== b.length) return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false;
        }
        return true;
    }

    function buildLocalCatalog(total) {
        const genres = ["Rock", "Jazz", "MPB", "Electronic", "Ambient", "Classical", "Folk", "Soul"];
        const artists = [
            "Clara Ventura", "Trio Oeste", "Estúdio Sul", "Banda Aurora",
            "Caetano Veloso", "Elis Regina", "Djavan", "Marisa Monte",
            "Móveis Coloniais", "Café Noturno", "Sérgio Mendes", "Céu"
        ];
        const albums = [
            "Night Drive", "Rainy Room", "Coração Urbano", "Manhã Dourada",
            "Silêncio Ativo", "Horizonte", "Ondas do Norte", "Memória"
        ];
        const tracks = new Array(total);
        for (let i = 0; i < total; i++) {
            const g = genres[i % genres.length];
            const a = artists[i % artists.length];
            const al = albums[i % albums.length];
            const isMpb = (i % 2) === 1;
            tracks[i] = {
                videoId: "local:trk-" + i,
                title: "Faixa Sintética " + i + " " + al,
                artist: a,
                album: al + " Vol. " + (1 + (i % 20)),
                albumId: "local:alb-" + (i % 500),
                discNumber: 1 + (i % 2),
                trackNumber: 1 + (i % 15),
                durationSeconds: 180 + (i % 120),
                thumbnail: "",
                folder: isMpb ? ("/music/mpb/dir" + (i % 40)) : ("/music/rock/dir" + (i % 40)),
                filename: (i < 10 ? "0" : "") + (i % 100) + "_faixa_" + i + ".flac",
                format: "flac",
                genre: g,
                added: 1730000000 + i,
                playCount: i % 17,
                liked: (i % 5) === 0
            };
        }

        // Plant deterministic fixtures across the array (including near the end)
        // to exercise diacritics, multi-token cross-field search, ranking, and source isolation.
        tracks[120] = {
            videoId: "local:rank-artist",
            title: "Bossa Instrumental",
            artist: "Aurora",
            album: "Estudos",
            durationSeconds: 200,
            thumbnail: "",
            folder: "/music/mpb/special",
            filename: "01_bossa.flac",
            format: "flac",
            genre: "MPB",
            added: 1730001000,
            playCount: 2,
            liked: false
        };
        tracks[121] = {
            videoId: "local:rank-sub",
            title: "Noite de Aurora Azul",
            artist: "Trio Oeste",
            album: "Céu Aberto",
            durationSeconds: 210,
            thumbnail: "",
            folder: "/music/mpb/special",
            filename: "02_noite.flac",
            format: "flac",
            genre: "MPB",
            added: 1730001001,
            playCount: 4,
            liked: false
        };
        tracks[122] = {
            videoId: "local:rank-prefix",
            title: "Aurora Boreal",
            artist: "Trio Oeste",
            album: "Norte",
            durationSeconds: 215,
            thumbnail: "",
            folder: "/music/mpb/special",
            filename: "03_boreal.flac",
            format: "flac",
            genre: "MPB",
            added: 1730001002,
            playCount: 1,
            liked: false
        };
        tracks[total - 5] = {
            videoId: "local:rank-exact",
            title: "Aurora",
            artist: "Clara Ventura",
            album: "Prisma",
            durationSeconds: 195,
            thumbnail: "",
            folder: "/music/rock/special",
            filename: "04_exact.flac",
            format: "flac",
            genre: "Rock",
            added: 1730020000,
            playCount: 9,
            liked: false
        };
        tracks[total - 4] = {
            videoId: "local:accent-cancao",
            title: "Canção do Café",
            artist: "João Gilberto",
            album: "Chega de Saudade",
            durationSeconds: 165,
            thumbnail: "",
            folder: "/music/mpb/special",
            filename: "cancao_do_cafe.flac",
            format: "flac",
            genre: "MPB",
            added: 1730020001,
            playCount: 15,
            liked: true
        };
        tracks[total - 3] = {
            videoId: "local:only-token",
            title: "Sinal Exclusivo localonlytoken",
            artist: "Estúdio Local",
            album: "Arquivo Local",
            durationSeconds: 140,
            thumbnail: "",
            folder: "/music/rock/special",
            filename: "localonlytoken.flac",
            format: "flac",
            genre: "Rock",
            added: 1730020002,
            playCount: 1,
            liked: false
        };

        return {
            tracks: tracks,
            playlists: [
                {
                    id: "pl:local-1",
                    title: "Mix Local",
                    videoIds: ["local:accent-cancao", "local:rank-exact"]
                }
            ],
            history: ["local:accent-cancao"]
        };
    }

    function buildServerCatalog() {
        return {
            offline: false,
            tracks: [
                {
                    videoId: "jf-nas1:srv-1",
                    title: "Canção do Servidor jfonlytoken",
                    artist: "Orquestra Remota",
                    album: "Ao Vivo no NAS",
                    albumId: "jf-nas1:alb-1",
                    durationSeconds: 225,
                    thumbnail: "",
                    folder: "/media/music/live",
                    filename: "01_servidor.flac",
                    format: "flac",
                    genre: "Jazz",
                    added: 1730100000,
                    playCount: 5,
                    liked: false
                },
                {
                    videoId: "jf-nas1:srv-2",
                    title: "Aurora",
                    artist: "Orquestra Remota",
                    album: "Nascer do Sol",
                    albumId: "jf-nas1:alb-2",
                    durationSeconds: 198,
                    thumbnail: "",
                    folder: "/media/music/studio",
                    filename: "02_aurora.flac",
                    format: "flac",
                    genre: "Jazz",
                    added: 1730100001,
                    playCount: 8,
                    liked: true
                }
            ],
            playlists: [
                {
                    id: "jf-nas1:pl-1",
                    title: "Servidor Favoritas",
                    videoIds: ["jf-nas1:srv-1"],
                    entryIds: ["entry-1"],
                    editable: true,
                    readOnly: false
                }
            ],
            history: ["jf-nas1:srv-2"]
        };
    }

    function median(values) {
        const sorted = values.slice().sort((a, b) => a - b);
        const mid = Math.floor(sorted.length / 2);
        return (sorted.length % 2) === 0
            ? (sorted[mid - 1] + sorted[mid]) / 2
            : sorted[mid];
    }

    function runBenchmark() {
        const queries = [
            "cancao",
            "joao gilberto",
            "aurora",
            "faixa sintetica 1234",
            "clara night drive",
            "cafe",
            "rock"
        ];
        const limit = 50;

        // Force a true cold build on MusicCatalogIndex (normalize + index build + query)
        MusicCatalogIndex.invalidate();
        const coldT0 = Date.now();
        const coldRes = MusicCatalogIndex.searchTracks("cancao", limit);
        const coldMs = Date.now() - coldT0;
        if (!assertTrue(coldRes.length >= 1, "cold query returned no results")) return;

        // Repeated identical query (warm cache / steady-state)
        const repeatTimes = [];
        let lastIds = null;
        for (let r = 0; r < 10; r++) {
            const t0 = Date.now();
            const res = MusicCatalogIndex.searchTracks("aurora", limit);
            repeatTimes.push(Date.now() - t0);
            const ids = idsOf(res);
            if (lastIds !== null) {
                if (!assertTrue(sameIds(lastIds, ids), "repeated query changed results on iter " + r)) return;
            }
            lastIds = ids;
        }
        const repeatMedian = median(repeatTimes);
        const repeatTotal = repeatTimes.reduce((a, b) => a + b, 0);

        // Multi-query sweep on MusicCatalogIndex
        const idxSweepTimes = [];
        let idxSampleCount = 0;
        for (let round = 0; round < 3; round++) {
            const t0 = Date.now();
            for (let i = 0; i < queries.length; i++) {
                idxSampleCount += MusicCatalogIndex.searchTracks(queries[i], limit).length;
            }
            idxSweepTimes.push(Date.now() - t0);
        }
        const idxSweepMedian = median(idxSweepTimes);

        console.log(
            "BENCH index tracks=" + catalogSize
            + " cold_ms=" + coldMs
            + " repeat_median_ms=" + repeatMedian
            + " repeat_total_10x_ms=" + repeatTotal
            + " sweep_7q_median_ms=" + idxSweepMedian
            + " hits=" + idxSampleCount
        );

        if (runLegacyBench) {
            const tracks = MusicSources.tracks;

            // Verify exact ID and ordering equivalence across all 7 benchmark queries
            for (let i = 0; i < queries.length; i++) {
                const q = queries[i];
                const idxIds = idsOf(MusicCatalogIndex.searchTracks(q, limit));
                const legIds = idsOf(LegacySH.searchTracks(tracks, q, limit));
                if (!sameIds(idxIds, legIds)) {
                    let mismatch = "len index=" + idxIds.length + " legacy=" + legIds.length;
                    const minLen = Math.min(idxIds.length, legIds.length);
                    for (let k = 0; k < minLen; k++) {
                        if (idxIds[k] !== legIds[k]) {
                            mismatch += " first_diff@" + k + " index=" + idxIds[k] + " legacy=" + legIds[k];
                            break;
                        }
                    }
                    assertTrue(false, "legacy equivalence failed for query '" + q + "': " + mismatch);
                    return;
                }
            }
            pass("legacy_equivalence_7q");

            const legColdT0 = Date.now();
            const legColdRes = LegacySH.searchTracks(tracks, "cancao", limit);
            const legColdMs = Date.now() - legColdT0;
            if (!assertTrue(legColdRes.length >= 1, "legacy cold query returned no results")) return;

            const legRepeatTimes = [];
            for (let r = 0; r < 5; r++) {
                const t0 = Date.now();
                LegacySH.searchTracks(tracks, "aurora", limit);
                legRepeatTimes.push(Date.now() - t0);
            }
            const legRepeatMedian = median(legRepeatTimes);

            const legSweepTimes = [];
            let legSampleCount = 0;
            for (let round = 0; round < 3; round++) {
                const t0 = Date.now();
                for (let i = 0; i < queries.length; i++) {
                    legSampleCount += LegacySH.searchTracks(tracks, queries[i], limit).length;
                }
                legSweepTimes.push(Date.now() - t0);
            }
            const legSweepMedian = median(legSweepTimes);

            const speedup = idxSweepMedian > 0
                ? (legSweepMedian / idxSweepMedian).toFixed(2)
                : "inf";
            console.log(
                "BENCH legacy tracks=" + catalogSize
                + " cold_ms=" + legColdMs
                + " repeat_median_ms=" + legRepeatMedian
                + " sweep_7q_median_ms=" + legSweepMedian
                + " hits=" + legSampleCount
                + " sweep_speedup=" + speedup + "x"
            );
        } else {
            console.log("BENCH legacy skipped=true reason=CATALOG_LEGACY_SH_unset");
        }

        pass("benchmark_completed");
    }

    function runStep() {
        if (done) return;

        if (stepIndex === 0) {
            if (!MusicStore.preferencesReady || !MusicSources.initialized) return;
            localCatalog = buildLocalCatalog(catalogSize);
            serverCatalog = buildServerCatalog();
            MusicSources.applySources(syntheticSources);
            MusicSources.select("local", true);
            MusicSources.applyCatalog("local", localCatalog);
            if (!assertTrue(MusicSources.current === "local", "expected current=local, got " + MusicSources.current)) return;
            if (!assertTrue(MusicSources.tracks.length === catalogSize, "expected 20000 local tracks, got " + MusicSources.tracks.length)) return;
            pass("catalog_20k_loaded");
            stepIndex = 1;
            return;
        }

        if (stepIndex === 1) {
            // Empty / whitespace queries
            if (!assertTrue(MusicCatalogIndex.searchTracks("", 20).length === 0, "empty query must return []")) return;
            if (!assertTrue(MusicCatalogIndex.searchTracks("   \t  ", 20).length === 0, "whitespace query must return []")) return;
            pass("empty_query");

            // Diacritics / accents / cross-field multi-token
            const qCancao = idsOf(MusicCatalogIndex.searchTracks("cancao", 20));
            if (!assertTrue(qCancao.indexOf("local:accent-cancao") >= 0, "cancao did not find Canção do Café")) return;

            const qJoao = idsOf(MusicCatalogIndex.searchTracks("Joao Gilberto", 20));
            if (!assertTrue(qJoao.indexOf("local:accent-cancao") >= 0, "Joao Gilberto did not find João Gilberto")) return;

            const qCafe = idsOf(MusicCatalogIndex.searchTracks("cafe", 20));
            if (!assertTrue(qCafe.indexOf("local:accent-cancao") >= 0, "cafe did not find Café")) return;

            const qMultiField = idsOf(MusicCatalogIndex.searchTracks("gilberto saudade cancao", 20));
            if (!assertTrue(qMultiField.indexOf("local:accent-cancao") >= 0, "cross-field multi-token failed")) return;

            pass("accents_and_tokens");
            stepIndex = 2;
            return;
        }

        if (stepIndex === 2) {
            // Ranking: exact title (placed at total - 5) must beat prefix, substring, and artist matches
            const ranked = idsOf(MusicCatalogIndex.searchTracks("aurora", 20));
            if (!assertTrue(ranked.length >= 4, "expected >=4 aurora hits, got " + ranked.length)) return;
            if (!assertTrue(ranked[0] === "local:rank-exact", "expected exact title first, got " + ranked[0])) return;
            const iPrefix = ranked.indexOf("local:rank-prefix");
            const iSub = ranked.indexOf("local:rank-sub");
            const iArtist = ranked.indexOf("local:rank-artist");
            if (!assertTrue(iPrefix > 0, "prefix match missing from top 20")) return;
            if (!assertTrue(iSub > iPrefix, "prefix match should rank before substring match")) return;
            if (!assertTrue(iArtist > iSub, "substring title match should rank before artist-only match")) return;
            pass("ranking_order");

            // Limit enforcement
            const lim5 = MusicCatalogIndex.searchTracks("faixa", 5);
            const lim25 = MusicCatalogIndex.searchTracks("faixa", 25);
            if (!assertTrue(lim5.length === 5, "limit 5 expected 5, got " + lim5.length)) return;
            if (!assertTrue(lim25.length === 25, "limit 25 expected 25, got " + lim25.length)) return;
            pass("limit_enforced");

            // Repeated query consistency + index reuse (must not rebuild)
            const buildsBeforeRepeat = MusicCatalogIndex.stats().trackIndexBuilds;
            const r1 = idsOf(MusicCatalogIndex.searchTracks("joao cafe", 15));
            const r2 = idsOf(MusicCatalogIndex.searchTracks("joao cafe", 15));
            const r3 = idsOf(MusicCatalogIndex.searchTracks("joao cafe", 15));
            const buildsAfterRepeat = MusicCatalogIndex.stats().trackIndexBuilds;
            if (!assertTrue(r1.length > 0 && sameIds(r1, r2) && sameIds(r2, r3), "repeated queries inconsistent")) return;
            if (!assertTrue(buildsBeforeRepeat === buildsAfterRepeat, "repeated queries rebuilt track index (" + buildsBeforeRepeat + " -> " + buildsAfterRepeat + ")")) return;
            pass("repeated_queries");

            stepIndex = 3;
            return;
        }

        if (stepIndex === 3) {
            // Run JS QML Qt Date.now benchmark before mutating catalog
            runBenchmark();
            if (done) return;
            stepIndex = 4;
            return;
        }

        if (stepIndex === 4) {
            // Likes update: flip liked on local:rank-exact and re-apply catalog
            const before = MusicCatalogIndex.searchTracks("aurora", 5);
            const buildsBeforeLike = MusicCatalogIndex.stats().trackIndexBuilds;
            if (!assertTrue(before.length > 0 && before[0].videoId === "local:rank-exact", "missing rank-exact before like update")) return;
            if (!assertTrue(before[0].liked === false, "expected rank-exact initially unliked")) return;

            const updatedTracks = localCatalog.tracks.slice();
            updatedTracks[catalogSize - 5] = Object.assign({}, updatedTracks[catalogSize - 5], { liked: true });
            const updatedLocal = Object.assign({}, localCatalog, { tracks: updatedTracks });
            MusicSources.applyCatalog("local", updatedLocal);

            const after = MusicCatalogIndex.searchTracks("aurora", 5);
            const buildsAfterLike = MusicCatalogIndex.stats().trackIndexBuilds;
            if (!assertTrue(after.length > 0 && after[0].videoId === "local:rank-exact", "missing rank-exact after like update")) return;
            if (!assertTrue(after[0].liked === true, "expected rank-exact liked=true after update")) return;
            if (!assertTrue(buildsAfterLike > buildsBeforeLike, "likes update did not invalidate track index")) return;
            pass("likes_update");

            // Playlist update via applyPlaylistDelta (add/update + delete) must invalidate playlists without rebuilding track index
            const trackBuildsBeforePl = MusicCatalogIndex.stats().trackIndexBuilds;
            const plVerBefore = MusicCatalogIndex.playlistsVersion;
            const deltaAdd = MusicSources.applyPlaylistDelta("local", {
                playlist: {
                    id: "pl:local-2",
                    title: "Nova Lista Café",
                    videoIds: ["local:accent-cancao", "local:rank-prefix"]
                }
            });
            if (!assertTrue(deltaAdd === true, "applyPlaylistDelta add returned false")) return;
            if (!assertTrue(MusicCatalogIndex.playlistsVersion > plVerBefore, "playlist add did not bump playlistsVersion")) return;
            const hasNewPl = (MusicSources.playlists || []).some(p => p && p.id === "pl:local-2" && p.videoIds.length === 2);
            if (!assertTrue(hasNewPl, "new playlist pl:local-2 missing after delta")) return;
            const afterPlAdd = idsOf(MusicCatalogIndex.searchTracks("cancao", 10));
            if (!assertTrue(afterPlAdd.indexOf("local:accent-cancao") >= 0, "track search broken after playlist add")) return;
            if (!assertTrue(MusicCatalogIndex.stats().trackIndexBuilds === trackBuildsBeforePl, "playlist add unexpectedly rebuilt track index")) return;

            const deltaDel = MusicSources.applyPlaylistDelta("local", {
                deletedPlaylistId: "pl:local-2"
            });
            if (!assertTrue(deltaDel === true, "applyPlaylistDelta delete returned false")) return;
            const stillHasPl = (MusicSources.playlists || []).some(p => p && p.id === "pl:local-2");
            if (!assertTrue(!stillHasPl, "deleted playlist pl:local-2 still present")) return;
            pass("playlist_update");

            stepIndex = 5;
            return;
        }

        if (stepIndex === 5) {
            // Switch local -> Jellyfin: must invalidate immediately BEFORE server catalog loads
            MusicSources.select("jf-nas1", true);
            const midSwitch = MusicCatalogIndex.searchTracks("localonlytoken", 20);
            if (!assertTrue(midSwitch.length === 0, "stale local tracks leaked immediately after select(jf-nas1)")) return;

            MusicSources.applyCatalog("jf-nas1", serverCatalog);
            const srvHits = MusicCatalogIndex.searchTracks("jfonlytoken", 20);
            if (!assertTrue(srvHits.length === 1 && srvHits[0].videoId === "jf-nas1:srv-1", "expected jfonlytoken hit on Jellyfin")) return;
            const srvAurora = MusicCatalogIndex.searchTracks("aurora", 20);
            if (!assertTrue(srvAurora.length === 1 && srvAurora[0].videoId === "jf-nas1:srv-2", "expected only jf-nas1 aurora track")) return;
            pass("switch_local_to_jellyfin_invalidation");

            // No leakage in either direction
            if (!assertTrue(MusicCatalogIndex.searchTracks("localonlytoken", 20).length === 0, "local track leaked into Jellyfin")) return;
            if (!assertTrue(MusicCatalogIndex.searchTracks("joao gilberto", 20).length === 0, "local artist leaked into Jellyfin")) return;

            MusicSources.select("local", true);
            if (!assertTrue(MusicCatalogIndex.searchTracks("jfonlytoken", 20).length === 0, "stale Jellyfin track leaked after select(local)")) return;
            MusicSources.applyCatalog("local", localCatalog);
            if (!assertTrue(MusicCatalogIndex.searchTracks("jfonlytoken", 20).length === 0, "Jellyfin track leaked into local")) return;
            const backLocal = MusicCatalogIndex.searchTracks("localonlytoken", 20);
            if (!assertTrue(backLocal.length === 1 && backLocal[0].videoId === "local:only-token", "local track missing after switch back")) return;
            pass("no_source_leakage");

            done = true;
            Qt.exit(0);
        }
    }

    Timer {
        id: driver
        interval: 20
        repeat: true
        running: !win.done
        onTriggered: win.runStep()
    }
}
