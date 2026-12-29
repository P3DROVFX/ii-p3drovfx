.pragma library

// Prototype fixture data for Mix visual harness (Para codar + 10 tracks + 9 transitions).
// Used only by tests/mix_shot.qml; never imported by app code.

var COVERS_DIR = "";   // set by mix_shot.qml

var ORIG_TRACKS = [
    { videoId: "mix_t0", title: "Luz de Neon",     artist: "Clara Ventura", cv: "cv1",  duration: 176, bpm: 124, camelot: "8A",  energy: 0.70 },
    { videoId: "mix_t1", title: "Estática",        artist: "Ruído Branco",  cv: "cv5",  duration: 178, bpm: 126, camelot: "9A",  energy: 0.78 },
    { videoId: "mix_t2", title: "Violeta",         artist: "Lumen",         cv: "cv7",  duration: 188, bpm: 118, camelot: "9B",  energy: 0.62 },
    { videoId: "mix_t3", title: "Mares do Sul",    artist: "Tide Avenue",   cv: "cv3",  duration: 242, bpm: 98,  camelot: "2A",  energy: 0.35 },
    { videoId: "mix_t4", title: "Horizonte Fino",  artist: "Tide Avenue",   cv: "cv8",  duration: 213, bpm: 102, camelot: "3A",  energy: 0.44 },
    { videoId: "mix_t5", title: "Corte Seco",      artist: "Lumen",         cv: "cv4",  duration: 167, bpm: 128, camelot: "10A", energy: 0.90 },
    { videoId: "mix_t6", title: "Rota 116",        artist: "Odara",         cv: "cv12", duration: 207, bpm: 116, camelot: "7A",  energy: 0.58 },
    { videoId: "mix_t7", title: "Campo Aberto",    artist: "Odara",         cv: "cv2",  duration: 195, bpm: 122, camelot: "8B",  energy: 0.66 },
    { videoId: "mix_t8", title: "Tarde Laranja",   artist: "Os Tardes",     cv: "cv6",  duration: 250, bpm: 104, camelot: "4A",  energy: 0.48 },
    { videoId: "mix_t9", title: "Ferrugem",        artist: "Os Tardes",     cv: "cv10", duration: 221, bpm: 96,  camelot: "2B",  energy: 0.30 }
];

var CUSTOM_ORDER_INDICES = [0, 1, 5, 2, 7, 6, 4, 8, 9, 3];

var PAIR_PRESETS = [
    ["custom", "blend",         8],
    ["auto",   "echo_out",      4],
    ["auto",   "melt",         16],
    ["auto",   "club_overlap", 16],
    ["cut",    "no_transition", 0],
    ["auto",   "surge",         4],
    ["nomix",  "no_mix",        0],
    ["custom", "rise",          8],
    ["auto",   "wave",          8]
];

var SIDEBAR_PLAYLISTS = [
    { playlistId: "PL_codar",  title: "Para codar",       subtitle: "Playlist · sua", cover: "cv7" },
    { playlistId: "PL_dom",    title: "Domingo lento",    subtitle: "Playlist · sua", cover: "cv3" },
    { playlistId: "PL_treino", title: "Treino pesado",    subtitle: "Playlist · sua", cover: "cv4" },
    { playlistId: "PL_viagem", title: "Viagem de carro",  subtitle: "Playlist · sua", cover: "cv8" },
    { playlistId: "PL_verao",  title: "Noites de verão",  subtitle: "Playlist · sua", cover: "cv1" },
    { playlistId: "PL_depois", title: "Ouvir depois",     subtitle: "Playlist · sua", cover: "cv6" }
];

function _toTrack(t) {
    var url = COVERS_DIR ? COVERS_DIR + t.cv + ".png" : "";
    return {
        videoId: t.videoId,
        title: t.title,
        artists: [{ name: t.artist, id: "art_" + t.videoId }],
        artistsText: t.artist,
        artistNames: [t.artist],
        thumbnail: url,
        coverUrl: url,
        thumbnails: [{ url: url, width: 512, height: 512 }],
        duration: t.duration,
        duration_seconds: t.duration,
        durationText: Math.floor(t.duration / 60) + ":" + String(t.duration % 60).padStart(2, "0"),
        bpm: t.bpm,
        camelot: t.camelot,
        energy: t.energy,
        localPath: ""
    };
}

function origTracks() {
    return ORIG_TRACKS.map(_toTrack);
}

function orderedTracks() {
    return CUSTOM_ORDER_INDICES.map(function (i) { return _toTrack(ORIG_TRACKS[i]); });
}

function analysisMap() {
    var out = {};
    for (var i = 0; i < ORIG_TRACKS.length; i++) {
        var t = ORIG_TRACKS[i];
        var barSec = (60.0 / Math.max(t.bpm, 40)) * 4.0;
        var outCue = Math.max(10, t.duration - 8 * barSec - 8);
        out[t.videoId] = {
            videoId: t.videoId,
            bpm: t.bpm,
            camelot: t.camelot,
            key: t.camelot,
            energyAvg: t.energy,
            energyIn: Math.max(0.1, t.energy - 0.08),
            energyOut: Math.max(0.1, t.energy - 0.05),
            duration: t.duration,
            outroStartSec: outCue,
            defaultOutCue: outCue,
            defaultInCue: 0.0,
            lastActiveSec: Math.max(1, t.duration - 1.2)
        };
    }
    return out;
}

function makeWave(deckB, bpm, duration) {
    var seed = deckB ? 7.7 : 3.1, fps = 40, arr = [];
    function r(q) { var v = Math.sin(q * 127.1 + seed * 311.7) * 43758.5453; return v - Math.floor(v); }
    for (var i = 0; i < Math.floor(duration * fps); i++) {
        var b = i / fps * bpm / 60, n = Math.floor(b), ph = b - n;
        var sect = 0.62 + 0.3 * Math.sin(n / 16 + seed);
        var kick = Math.exp(-ph * 5.5) * (n % 4 === 0 ? 1 : 0.84), hat = Math.exp(-Math.abs(ph - 0.5) * 12) * 0.34;
        arr.push(Math.round(Math.max(0.03, Math.min(1, Math.max(kick, hat, 0.12 + 0.24 * r(Math.floor(b * 6))) * sect)) * 1000) / 1000);
    }
    return arr;
}

function makeTransitions(catalog) {
    var patches = (catalog && catalog.patches) ? catalog.patches : {};
    var ord = CUSTOM_ORDER_INDICES.map(function (i) { return ORIG_TRACKS[i]; });
    var out = [];
    for (var i = 0; i < PAIR_PRESETS.length; i++) {
        var row = PAIR_PRESETS[i];
        var kind = row[0], preset = row[1], bars = row[2];
        var a = ord[i], b = ord[i + 1];
        var base = patches[preset] ? JSON.parse(JSON.stringify(patches[preset])) : {};
        var mode = kind === "cut" ? "none" : (kind === "nomix" ? "bypass" : (kind === "custom" ? "custom" : "auto"));
        var tr = Object.assign({}, base, {
            schema_version: 2,
            from_track_id: a.videoId,
            to_track_id: b.videoId,
            fromVideoId: a.videoId,
            toVideoId: b.videoId,
            mode: mode,
            bypass: kind === "nomix",
            preset_name: preset,
            presetName: preset,
            bars: bars,
            out_start_sec: Math.max(10, a.duration - Math.max(1, bars) * (60 / a.bpm) * 4),
            in_start_sec: 0.0,
            beatmatch_mode: (kind === "cut" || kind === "nomix") ? "off" : "ramp",
            beatmatch: !(kind === "cut" || kind === "nomix")
        });
        out.push(tr);
    }
    return out;
}

function playlistState(catalog, mixEnabled) {
    return {
        version: 1,
        playlistId: "PL_codar",
        mixEnabled: mixEnabled !== false,
        customOrder: CUSTOM_ORDER_INDICES.map(function (i) { return ORIG_TRACKS[i].videoId; }),
        originalOrder: ORIG_TRACKS.map(function (t) { return t.videoId; }),
        transitions: makeTransitions(catalog)
    };
}

function transitionData(catalog, pairIndex) {
    var idx = Math.max(0, Math.min(PAIR_PRESETS.length - 1, pairIndex || 0));
    var ord = CUSTOM_ORDER_INDICES.map(function (i) { return ORIG_TRACKS[i]; });
    var a = ord[idx], b = ord[idx + 1];
    var amap = analysisMap();
    var tr = makeTransitions(catalog)[idx];
    var anaA = Object.assign({}, amap[a.videoId], {
        waveform: makeWave(false, a.bpm, Number(amap[a.videoId]?.duration || 180)),
        peaks: []
    });
    var anaB = Object.assign({}, amap[b.videoId], {
        waveform: makeWave(true, b.bpm, Number(amap[b.videoId]?.duration || 180)),
        peaks: []
    });
    return {
        transition: tr,
        analysisA: anaA,
        analysisB: anaB,
        autoInfo: {
            preset: tr.preset_name,
            bars: tr.bars,
            harmonic: true,
            bpmDiff: Math.abs(a.bpm - b.bpm)
        }
    };
}

function playlistsSummary() {
    return SIDEBAR_PLAYLISTS.map(function (p) {
        var url = COVERS_DIR ? COVERS_DIR + p.cover + ".png" : "";
        return {
            playlistId: p.playlistId,
            title: p.title,
            subtitle: p.subtitle,
            thumbnails: [{ url: url, width: 512, height: 512 }],
            coverUrl: url
        };
    });
}
